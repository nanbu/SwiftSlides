import Foundation
import SlideCore

/// ODF ZIP presentationのcodec。
package struct ODPCodec: PresentationCodec {
    package let format = PresentationFormat.odp
    package init() {}
    package var capabilities: CodecCapabilities {
        .init(format:.odp,operations:[.inspect:.partial,.read:.partial,.create:.partial,.edit:.partial,.preserve:.partial,.convert:.partial,.render:.unsupported,.play:.unsupported],notes:"ODF 1.2/1.3/1.4 ZIPを読み、変えた部分だけを書き換える。新規作成と変換はODF 1.3で書く。書式索引の限定解決を別途返す。",features:ODPFeatureCapabilities.features(for:.odp))
    }
    package func read(_ data: Data, options: ReadOptions = .init()) throws -> ReadResult { try ODPDocument(data,options:options).read() }
    package func inspect(_ data: Data, options: InspectOptions = .init()) throws -> PresentationSummary { try ODPDocument(data,options:.init(limits:options.limits,includesNotes:false)).summary }
    package func write(_ presentation: Presentation, options: WriteOptions = .init()) throws -> WriteResult { try ODPWriter(presentation: presentation, options: options).write() }
}
extension Codec {
    /// ODPの読み書き。
    public static let odp = Codec(ODPCodec())
}

struct ODPDocument: Sendable {
    var cacheStatistics: ReadingCacheStatistics? { archive.cacheStatistics.adding(pageIndex.cacheStatistics) }
    let data: Data
    let archive: PackageArchive
    let options: ReadOptions
    let styles: ODPStyleIndex
    let pages: [ODPPageLocation]
    let pageIndex: ODPPageIndex
    let descriptors: [SlideDescriptor]
    let summary: PresentationSummary
    let showSettings: SlideShowSettings?
    let initialWarnings: [SlideDiagnostic]
    /// 最初のページのマスターページの名前。
    let firstMaster: String?
    /// ページから名前で参照する、日付とフッターの文字。
    let declarations: [String: String]
    /// 表示の設定や縮小画像ではない、内容としてのパーツか。
    static func isContent(_ part: String) -> Bool { ["Basic/","Dialogs/","Scripts/"].contains(where: part.hasPrefix) || part.hasSuffix("signatures.xml") }
    init(_ data: Data, options: ReadOptions, archive supplied: PackageArchive? = nil) throws {
        self.data = data; self.options = options
        let archive = try supplied ?? (data.starts(with:[0x50,0x4b]) ? PackageArchive(data,limits:options.limits) : FlatODP.archive(data,limits:options.limits)); self.archive = archive
        guard String(data:try archive.read("mimetype"),encoding:.utf8) == ODF.mime else { throw SlideError.unrecognizedFormat }
        func tree(_ part: String, rootName: String) throws -> MarkupNode {
            let node = try MarkupNode.parse(archive.read(part),part:part,limits:options.limits)
            guard node.namespace == ODF.office, node.name == rootName,
                  let version = node.odf(ODF.office,"version"), ["1.2","1.3","1.4"].contains(version) else { throw SlideError.unsupportedContainer(detail: "ODP root/version: \(part)") }
            return node
        }
        let manifest = try MarkupNode.parse(archive.read("META-INF/manifest.xml"),part:"META-INF/manifest.xml",limits:options.limits)
        guard manifest.namespace == ODF.manifest, manifest.name == "manifest" else { throw SlideError.corruptedContainer(detail: "不正なODF manifest") }
        guard let mv = manifest.odf(ODF.manifest,"version"), ["1.2","1.3","1.4"].contains(mv) else { throw SlideError.unsupportedContainer(detail: "ODF manifest version") }
        var types: [String:String] = [:]
        for entry in manifest.children(ODF.manifest,"file-entry") {
            guard let path = entry.odf(ODF.manifest,"full-path"), let type = entry.odf(ODF.manifest,"media-type"), types[path] == nil else { throw SlideError.corruptedContainer(detail: "不正または重複ODF manifest entry") }
            if !entry.descendants("encryption-data",ns:ODF.manifest).isEmpty { throw SlideError.unsupportedContainer(detail: "暗号化ODP") }
            if path != "/", !path.hasSuffix("/"), archive.entries[path] == nil { throw SlideError.missingPart(path: path) }
            types[path] = type
        }
        guard types["/"] == ODF.mime, types["content.xml"] == "text/xml", types["styles.xml"] == "text/xml" else { throw SlideError.corruptedContainer(detail: "必須ODP manifest entryがありません") }
        let contentBytes = try archive.read("content.xml")
        let content = try MarkupNode.parse(contentBytes,part:"content.xml",limits:options.limits,pruning:[ODF.draw+"|page"]), styleRoot = try tree("styles.xml",rootName:"document-styles")
        guard content.namespace == ODF.office, content.name == "document-content" else { throw SlideError.corruptedContainer(detail: "ODP content root") }
        guard content.odf(ODF.office,"version") == styleRoot.odf(ODF.office,"version"), content.odf(ODF.office,"version") == mv else { throw SlideError.corruptedContainer(detail: "ODF version不一致") }
        let styles = try ODPStyleIndex(content:content,styles:styleRoot,limits:options.limits); self.styles = styles
        guard let body = content.child("body",ns:ODF.office), let presentation = body.child("presentation",ns:ODF.office) else { throw SlideError.corruptedContainer(detail: "ODP presentation本体がありません") }
        let pageNodes = presentation.children(ODF.draw,"page")
        guard let first = pageNodes.first else { throw SlideError.corruptedContainer(detail: "ODPページがありません") }
        firstMaster = first.odf(ODF.draw,"master-page-name"); let size = try styles.pageSize(master:firstMaster)
        let indexedBytes = try XMLSubtreeIndex.utf8(contentBytes)
        let ranges = try XMLSubtreeIndex.ranges(indexedBytes,selected:Set(pageNodes.compactMap(\.sourceElementIndex)))
        pageIndex = try .init(archive:archive,initial:indexedBytes,cacheBytes:options.indexedCacheBytes)
        var pages: [ODPPageLocation] = [], descriptors: [SlideDescriptor] = [], ids: Set<String> = []
        let reservedPageIDs = Set(pageNodes.compactMap { $0.odf("http://www.w3.org/XML/1998/namespace","id") ?? $0.odf(ODF.draw,"id") })
        for (i,page) in pageNodes.enumerated() {
            try OperationCancellation.check()
            var id: String
            if let original = page.odf("http://www.w3.org/XML/1998/namespace","id") ?? page.odf(ODF.draw,"id") { id = original }
            else {
                id = "odf-page-\(i+1)"
                while reservedPageIDs.contains(id) || ids.contains(id) { id += "-generated" }
            }
            guard ids.insert(id).inserted else { throw SlideError.corruptedContainer(detail: "重複ODP page ID") }
            let pageSize = try styles.pageSize(master:page.odf(ODF.draw,"master-page-name"))
            _ = pageSize
            guard let ordinal = page.sourceElementIndex, let range = ranges[ordinal] else { throw SlideError.corruptedContainer(detail: "ODP page位置なし") }
            pages.append(.init(range:range,namespaces:page.namespaces)); descriptors.append(.init(id:id,name:page.odf(ODF.draw,"name") ?? "",index:i))
        }
        self.pages = pages; self.descriptors = descriptors
        var metadata = Metadata(), hiddenProperties: [String] = []
        if archive.entries["meta.xml"] != nil {
            let meta = try tree("meta.xml",rootName:"document-meta")
            if let node = meta.child("meta",ns:ODF.office) {
                metadata.title = node.child("title",ns:NS.dc)?.text; metadata.subject = node.child("subject",ns:NS.dc)?.text
                let author = node.child("initial-creator",ns:ODF.meta)?.text, modifier = node.child("creator",ns:NS.dc)?.text
                // 空の`initial-creator`は、作った人が分からないことを表す。
                metadata.creator = author == "" ? nil : author ?? modifier; metadata.lastModifiedBy = modifier
                metadata.created = DocumentDate.date(node.child("creation-date",ns:ODF.meta)?.text); metadata.modified = DocumentDate.date(node.child("date",ns:NS.dc)?.text)
                metadata.lastPrinted = DocumentDate.date(node.child("print-date",ns:ODF.meta)?.text)
                metadata.revision = node.child("editing-cycles",ns:ODF.meta)?.text; metadata.language = node.child("language",ns:NS.dc)?.text
                let keywords = node.children(ODF.meta,"keyword").map(\.text); metadata.keywords = keywords.isEmpty ? nil : keywords.joined(separator:", "); metadata.description = node.child("description",ns:NS.dc)?.text
                for item in ODPCustomProperties.items(node) { if let property = item.property { metadata.customProperties.append(property) } else { hiddenProperties.append(ODPCustomProperties.name(item.node) ?? "") } }
            }
        }
        let parts = archive.paths.map { path -> PackagePart in let e = archive.entries[path]!; return .init(path:path,contentType:types[path].flatMap { $0.isEmpty ? Asset.contentType(forExtension:String(path.split(separator:".").last ?? "")) : $0 },compressedSize:e.compressedSize,expandedSize:e.expandedSize) }
        self.summary = .init(format:.odp,size:size,slideCount:pages.count,metadata:metadata,parts:parts)
        var warnings: [SlideDiagnostic] = [], declarations: [String: String] = [:]
        showSettings = ODPShowSettings.read(presentation.child("settings",ns:ODF.presentation))
        for node in presentation.children where !(node.namespace == ODF.draw && node.name == "page") {
            if node.namespace == ODF.presentation, ["footer-decl","date-time-decl","header-decl"].contains(node.name) {
                declarations["\(node.name.dropLast(5))|\(node.odf(ODF.presentation,"name") ?? "")"] = node.text
            } else if node.matches("presentation:settings"), node.children.isEmpty {
                var features: [FeatureID?] = []
                if node.odf(ODF.presentation,"start-page") != nil || node.odf(ODF.presentation,"show") != nil { features.append("SHW-004") }
                for feature in features.isEmpty ? [nil] : features { warnings.append(.init(code:.uninterpretedFormatting,part:"content.xml",element:node.name,message:"スライドショーの設定を原本に保持します",feature:feature)) }
            } else { warnings.append(.init(code:.unsupportedContent,part:"content.xml",element:node.name,message:"ページ以外のpresentation内容を原本に保持します",feature:"SHW-004")) }
        }
        for node in content.children where !["automatic-styles","font-face-decls","body"].contains(node.name) || node.namespace != ODF.office {
            if node.matches("office:scripts"), node.children.isEmpty { continue }
            warnings.append(.init(code:.unsupportedContent,part:"content.xml",element:node.name,message:"未解釈のODP文書内容を原本に保持します",feature:node.name == "scripts" ? "SEC-005" : "OBJ-009"))
        }
        warnings.append(.init(code:.uninterpretedFormatting,part:"styles.xml",element:"master-styles",message:"マスターの図形と継承した書式はモデルに含めません。別の形式への変換では使います"))
        for part in parts where !["mimetype","content.xml","styles.xml","meta.xml","META-INF/manifest.xml"].contains(part.path) && !(part.contentType?.hasPrefix("image/") ?? false) && !part.path.hasSuffix("/") {
            warnings.append(.init(code:.unsupportedPart,part:part.path,element:"part",message:"未解釈ODPパーツを原本に保持します",feature:Self.isContent(part.path) ? part.path.hasPrefix("META-INF/") ? "SEC-006" : "SEC-005" : nil))
        }
        for name in hiddenProperties { warnings.append(.init(code:.unsupportedContent,part:"meta.xml",element:"user-defined",message:"型で表せない独自のプロパティを原本に保持します: \(name)",feature:"MTA-002")) }
        initialWarnings = warnings; self.declarations = declarations
    }
    func nativeSlide(at index: Int) throws -> (slide: NativeDetails.Slide, warnings: [SlideDiagnostic]) {
        guard pages.indices.contains(index) else { throw SlideError.invalidModel(detail: "reader index範囲外") }
        return try decode(index,options:options).0
    }
    func contentType(of path: String) -> String? { summary.parts.first { $0.path == path }?.contentType }
    /// 共通モデルの値。元形式の型に置き場所のない値も補う。
    func slide(at index: Int) throws -> SlideReadResult {
        guard pages.indices.contains(index) else { throw SlideError.invalidModel(detail: "reader index範囲外") }
        let (native,parser) = try decode(index,options:options); var conversion = conversion, slide = try conversion.slide(native.slide)
        parser.finish(&slide); return .init(slide:slide,warnings:native.warnings)
    }
    func parser(slideID: String, options: ReadOptions, part: String = "content.xml", resolves: Bool = false) -> ODPPageParser {
        .init(archive:archive,styles:styles,options:options,slideID:slideID,contentTypes:Dictionary(uniqueKeysWithValues:summary.parts.compactMap { part in part.contentType.map { (part.path,$0) } }),
              pageIDs:Dictionary(descriptors.map { ($0.name,$0.id) },uniquingKeysWith:{ first,_ in first }),part:part,resolves:resolves)
    }
    func decode(_ index: Int, options: ReadOptions, resolves: Bool = false) throws -> (result: (slide: NativeDetails.Slide, warnings: [SlideDiagnostic]), parser: ODPPageParser) {
        let node = try pageIndex.page(pages[index],limits:options.limits), parser = parser(slideID:descriptors[index].id,options:options,resolves:resolves)
        var result = try parser.read(node,descriptor:descriptors[index])
        let size = try styles.pageSize(master:node.odf(ODF.draw,"master-page-name"))
        if size != summary.size { result.slide.sizeOverride = size }
        return (result,parser)
    }
    func read() throws -> ReadResult {
        var slides: [SlideCore.Slide] = [], warnings = initialWarnings, conversion = conversion
        var remainingCells = options.limits.maxTableCells, remainingText = options.limits.maxExpandedBytes
        for index in pages.indices {
            var bounded = options; bounded.limits.maxTableCells = remainingCells; bounded.limits.maxExpandedBytes = remainingText
            let (result,parser) = try decode(index,options:bounded)
            remainingCells -= parser.tableCells; remainingText -= parser.textBytes
            var slide = try conversion.slide(result.slide); parser.finish(&slide)
            slides.append(slide); warnings += result.warnings
        }
        var p = Presentation(size:summary.size,slides:slides,metadata:summary.metadata); p.masters = []; p.showSettings = showSettings; p.firstSlideNumber = styles.layoutValue(master:firstMaster,"style:first-page-number").flatMap(Int.init)
        let storage = Preservation(data:data,archive:archive,mainPart:"content.xml",limits:options.limits,original:p,slidePaths:Dictionary(uniqueKeysWithValues:slides.map { ($0.id,"content.xml") }),notesPaths:[:],notesOmitted:!options.includesNotes)
        var details = NativeDetailSource { [options] in try ODPDocument($0,options:options) }
        details.appearance = { [self] in try ODPAppearance.collect($0,self) }
        p.preserve(storage,format:.odp,warnings:warnings,parts:summary.parts,details:details)
        return .init(presentation:p)
    }
}

extension ODPCodec: SlideReadingCodec {
    package func openSlides(_ data: Data, options: ReadOptions) throws -> any PresentationSlideSource { try ODPDocument(data,options:options) }
}
extension ODPDocument: NativeSlideSource {
    var slideDescriptors: [SlideDescriptor] { descriptors }
    func asset(at path: String) throws -> Data { try archive.read(path) }
}


extension ODPCodec: FileSlideReadingCodec {
    package func openSlides(contentsOf url: URL, options: ReadOptions, cacheBytes: Int) throws -> any PresentationSlideSource {
        try ODPDocument(Data(), options: options, archive: PackageArchive(contentsOf: url, limits: options.limits, cacheBytes: cacheBytes))
    }
}
