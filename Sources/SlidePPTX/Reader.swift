import Foundation
import SlideCore

/// PowerPointのOPCとPresentationMLを読み書きする形式別コーデック。
package struct PPTXCodec: PreservationInspectingCodec, SlideImportingCodec {
    package let format: PresentationFormat
    package init(_ format: PresentationFormat = .pptx) { precondition(format.isPowerPoint); self.format = format }
    package var capabilities: CodecCapabilities {
        .init(format: format, operations: [
            .inspect: .partial, .read: .partial, .create: .partial,
            .edit: .partial, .preserve: .partial, .convert: .partial, .render: .unsupported, .play: .unsupported
        ], notes: "直接指定の基本要素と部分編集。継承外観・再生は未解釈。未知内容は原本保持、危険編集は拒否。詳細は対応台帳を参照。", features: PPTXFeatureCapabilities.features(for: format))
    }
    package func read(_ data: Data, options: ReadOptions = .init()) throws -> ReadResult {
        let reader = try PPTXReader(data, options: options)
        guard reader.package.format == format else { throw SlideError.unrecognizedFormat }
        return try reader.read()
    }
    package func inspect(_ data: Data, options: InspectOptions = .init()) throws -> PresentationSummary {
        let reader = try PPTXReader(data, options: .init(limits: options.limits, includesNotes: false))
        guard reader.package.format == format else { throw SlideError.unrecognizedFormat }
        return try reader.inspect()
    }
    package func write(_ presentation: Presentation, options: WriteOptions = .init()) throws -> WriteResult { try PPTXWriter(presentation, format: format, options: options).write() }
    package func inspectPreservation(_ presentation: Presentation) throws -> PackageGraph {
        guard let storage = presentation.storage else { return .init() }
        guard presentation.sourceFormat == format else { throw SlideError.unrecognizedFormat }
        return try PPTXInventory.build(storage)
    }
    @discardableResult package func importSlide(id: String, from source: Presentation, into destination: inout Presentation,
        at index: Int?, options: SlideImportOptions) throws -> String {
        try PPTXCloner.importSlide(id: id, source: source, destination: &destination, index: index, options: options, duplicate: false, format: format)
    }
    @discardableResult package func duplicateSlide(id: String, in presentation: inout Presentation, at index: Int?) throws -> String {
        let source = presentation
        return try PPTXCloner.importSlide(id: id, source: source, destination: &presentation, index: index, options: .init(), duplicate: true, format: format)
    }
}
extension Codec {
    /// PPTXの読み書き。
    public static let pptx = Codec(PPTXCodec())
    /// マクロを持つPPTMの読み書き。
    public static let pptm = Codec(PPTXCodec(.pptm))
    /// テンプレート（POTX）の読み書き。
    public static let potx = Codec(PPTXCodec(.potx))
    /// スライドショー（PPSX）の読み書き。
    public static let ppsx = Codec(PPTXCodec(.ppsx))
}

struct PPTXReader {
    // 元形式の値を組み立てる場所なので、短い型名は詳細値を指す。
    typealias Element = NativeDetails.Element
    typealias Slide = NativeDetails.Slide
    typealias ThemePart = NativeDetails.ThemePart
    typealias SlideLayoutPart = NativeDetails.SlideLayoutPart
    typealias SlideMasterPart = NativeDetails.SlideMasterPart
    typealias NativeFeatureDescriptor = NativeDetails.NativeFeatureDescriptor
    typealias MediaReference = NativeDetails.MediaReference
    typealias Model3DReference = NativeDetails.Model3DReference
    typealias Diagram = NativeDetails.Diagram
    typealias SlideTransition = NativeDetails.SlideTransition
    typealias TimingNode = NativeDetails.TimingNode
    typealias SlideTiming = NativeDetails.SlideTiming
    typealias SlideComment = NativeDetails.SlideComment
    typealias CommentThread = NativeDetails.CommentThread
    typealias TextStyle = NativeDetails.TextStyle
    typealias TextAppearance = NativeDetails.TextAppearance
    typealias TextRun = NativeDetails.TextRun
    typealias TextField = NativeDetails.TextField
    typealias Paragraph = NativeDetails.Paragraph
    typealias TextBody = NativeDetails.TextBody
    typealias TextStyleLevel = NativeDetails.TextStyleLevel
    typealias TextListStyle = NativeDetails.TextListStyle
    typealias EquationNode = NativeDetails.EquationNode
    typealias Equation = NativeDetails.Equation
    typealias Fill = NativeDetails.Fill
    typealias GradientStop = NativeDetails.GradientStop
    typealias GradientFill = NativeDetails.GradientFill
    typealias PatternFill = NativeDetails.PatternFill
    typealias PictureFill = NativeDetails.PictureFill
    typealias ShapeGeometry = NativeDetails.ShapeGeometry
    typealias ImageCrop = NativeDetails.ImageCrop
    typealias Image = NativeDetails.Image
    typealias StyleReference = NativeDetails.StyleReference
    typealias OuterShadow = NativeDetails.OuterShadow
    typealias VisualEffect = NativeDetails.VisualEffect
    typealias ElementEffects = NativeDetails.ElementEffects
    typealias DrawingEffect = NativeDetails.DrawingEffect
    typealias Rotation3D = NativeDetails.Rotation3D
    typealias Scene3D = NativeDetails.Scene3D
    typealias Bevel3D = NativeDetails.Bevel3D
    typealias Shape3D = NativeDetails.Shape3D
    typealias TableCell = NativeDetails.TableCell
    typealias Table = NativeDetails.Table
    typealias TableCellBorder = NativeDetails.TableCellBorder
    typealias Placeholder = NativeDetails.Placeholder
    typealias ChartPoint = NativeDetails.ChartPoint
    typealias ChartData = NativeDetails.ChartData
    typealias ChartSeries = NativeDetails.ChartSeries
    typealias ChartGroup = NativeDetails.ChartGroup
    typealias ChartAxis = NativeDetails.ChartAxis
    typealias Chart = NativeDetails.Chart
    typealias ChartView3D = NativeDetails.ChartView3D
    typealias ChartSurface = NativeDetails.ChartSurface
    typealias ChartAxisScale = NativeDetails.ChartAxisScale

    /// 原本XMLの写しと詳細値も集める。通常の読み取りでは作らない。
    let collectsDetails: Bool
    let data: Data
    let package: OPCPackage
    let options: ReadOptions
    let extraParts: [String: Data]
    let extraTypes: [String: String]
    let warnings = WarningCollector(stage: .read)
    let tableBudget = TableReadBudget()
    init(_ data: Data, options: ReadOptions, package: OPCPackage? = nil, extraParts: [String: Data] = [:], extraTypes: [String: String] = [:], collectsDetails: Bool = false) throws { self.collectsDetails = collectsDetails; self.extraParts = extraParts; self.extraTypes = extraTypes; self.data = data; self.options = options; self.package = try package ?? OPCPackage(data, limits: options.limits) }
    func tree(_ part: String) throws -> MarkupNode { try MarkupNode.parse(extraParts[part] ?? package.archive.read(part), part: part, limits: options.limits) }
    func xml(_ node: MarkupNode) -> String { collectsDetails ? node.xml : "" }
    func source(_ node: MarkupNode) throws -> SourceXMLNode { collectsDetails ? try .init(node) : .empty }
    func contentType(_ path: String) -> String? { extraTypes[path] ?? package.type(of: path) }
    var conversion: ModelConversion { .init(contentType: contentType) }
    func warn(_ part: String, _ node: MarkupNode, _ code: DiagnosticCode = .unsupportedContent, _ message: String = "未対応の要素を原本に保持します",
              feature: FeatureID? = nil, slideID: String? = nil, elementID: String? = nil) {
        warnings.add(code, part: part, element: node.name, message: message, feature: feature, slideID: slideID, elementID: elementID)
    }
    func header() throws -> (MarkupNode, Size, [(String,String)], [String: Relationship]) {
        let root = try tree(package.mainPart)
        guard root.isP, root.name == "presentation", let size = root.child("sldSz"), let width = size.attr("cx").flatMap(Double.init), let height = size.attr("cy").flatMap(Double.init), width.isFinite, height.isFinite, width > 0, height > 0 else { throw SlideError.corruptedContainer(detail: "不正なpresentationまたはスライド寸法") }
        let rels = try relationships(from: package.mainPart)
        var ids: Set<String> = [], paths: Set<String> = [], result: [(String,String)] = []
        for node in root.child("sldIdLst")?.named("sldId") ?? [] {
            guard let id = node.attr("id"), let n = UInt32(id), n >= 256, n < 2_147_483_648, ids.insert(id).inserted,
                  let rid = node.rel("id"), let rel = rels[rid], rel.type == "slide", let path = rel.path, paths.insert(path).inserted else { throw SlideError.corruptedContainer(detail: "スライドID・参照が不正または重複しています") }
            result.append((id,path))
        }
        return (root,.init(width: width / 12_700, height: height / 12_700),result,rels)
    }
    func metadata() throws -> Metadata {
        let roots = try relationships(from: "")
        var result = Metadata()
        if let part = roots.values.first(where: { $0.type == "core-properties" })?.path {
            let root = try tree(part)
            guard root.namespace == NS.core, root.name == "coreProperties" else { throw SlideError.corruptedContainer(detail: "不正なcore metadata") }
            for property in CoreProperty.all { property.read(root.children.first { $0.namespace == property.namespace && $0.name == property.name }?.text, into: &result) }
        }
        if let part = roots.values.first(where: { CustomPropertiesXML.relationships.contains($0.type) })?.path {
            for item in try CustomPropertiesXML.items(try tree(part), part: part) {
                if let property = item.property { result.customProperties.append(property) }
                else { warnings.add(.unsupportedContent, part: part, element: "property", message: "型で表せない独自のプロパティを原本に保持します: \(item.node.attr("name") ?? "")", feature: "MTA-002") }
            }
        }
        return result
    }
    func slideSize() throws -> Size { try header().1 }
    func inspect() throws -> PresentationSummary {
        let (_,size,slides,_) = try header()
        return .init(format: package.format, size: size, slideCount: slides.count, metadata: try metadata(), parts: package.parts)
    }
    func read() throws -> ReadResult {
        let (root,size,list,_) = try header()
        let metadata = try metadata()
        var conversion = conversion
        var slides: [SlideCore.Slide] = [], slidePaths: [String:String] = [:], notesPaths: [String:String] = [:]
        for (id,path) in list {
            try OperationCancellation.check()
            let slide = try modelSlide(id:id,path:path,conversion:&conversion)
            if let notes = try relationships(from:path).values.first(where: { $0.type == "notesSlide" })?.path { notesPaths[id] = notes }
            slidePaths[id] = path; slides.append(slide)
        }
        for child in root.children where !["sldIdLst","sldSz","notesSz","sldMasterIdLst","notesMasterIdLst","defaultTextStyle"].contains(child.name) && !(child.name == "extLst" && child.children.allSatisfy { $0.attr("uri") == PresentationPropertiesXML.sectionURI }) { warn(package.mainPart,child) }
        for part in package.parts {
            try OperationCancellation.check()
            if part.path.hasPrefix("_xmlsignatures/") { warnings.add(.unsupportedPart, part: part.path, element: "signature", message: "署名は検証しません。removeSignatures()を呼ぶまで編集保存は拒否します", feature: "SEC-006") }
            if Self.isMacroProject(part.path) { warnings.add(.macrosPreserved, part: part.path, element: "VBA", message: "マクロを原本のまま保持します。実行しません", feature: "SEC-005") }
            if let type = part.contentType, ["chart","diagram","oleObject","video","audio"].contains(where: { type.localizedCaseInsensitiveContains($0) }) { warnings.add(.unsupportedPart, part: part.path, element: "part", message: "未解釈パーツを保持します") }
        }
        var presentation = Presentation(size: size, slides: slides, metadata: metadata)
        presentation.masters = try masters(root, relationships: try relationships(from: package.mainPart), conversion: &conversion)
        if let raw = root.attr("firstSlideNum"), Int(raw) == nil { throw SlideError.corruptedContainer(detail: "最初のスライド番号が不正です") }
        presentation.firstSlideNumber = root.attr("firstSlideNum").flatMap(Int.init)
        presentation.sections = sections(root, slides: list.map(\.0))
        if let part = try relationships(from: package.mainPart).values.first(where: { $0.type == "presProps" })?.path {
            let properties = try tree(part)
            presentation.showSettings = showSettings(properties.child("showPr"), part: part); presentation.printSettings = printSettings(properties.child("prnPr"))
        }
        // 別の文書へそのまま代入できるよう、bytesを持つ値にする。
        if let macros = package.parts.first(where: { Self.isMacroProject($0.path) }) { presentation.macroProject = .init(data: try package.archive.read(macros.path), contentType: PPTXWriter.macroType) }
        var storage = Preservation(data: data, archive: package.archive, mainPart: package.mainPart, limits: options.limits, original: presentation, slidePaths: slidePaths, notesPaths: notesPaths, notesOmitted: !options.includesNotes)
        storage.workbookProvider = options.workbookProvider
        presentation.preserve(storage, format: package.format, warnings: warnings.result, parts: package.parts, details: .pptx)
        try OperationCancellation.check()
        return .init(presentation: presentation)
    }
    static func isMacroProject(_ path: String) -> Bool { (path as NSString).lastPathComponent.lowercased() == "vbaproject.bin" }
    func readSlide(id: String, path: String, root: MarkupNode? = nil) throws -> Slide {
        let node = try root ?? tree(path)
        guard node.isP, node.name == "sld", let c = node.child("cSld"), let sp = c.child("spTree") else { throw SlideError.corruptedContainer(detail: "スライド本体がありません: \(path)") }
        let rels = try relationships(from: path)
        var ids: Set<String> = []
        var slide = Slide(id: id, name: c.attr("name") ?? "", elements: try elements(sp, rels: rels, part: path, slideID: id, ids: &ids), background: try fill(c.child("bg")?.child("bgPr"), part: path))
        slide.isHidden = ["0","false"].contains(node.attr("show") ?? "1")
        slide.layoutPath = rels.values.first { $0.type == "slideLayout" }?.path
        slide.showsMasterShapes = boolean(node.attr("showMasterSp"))
        slide.colorMapOverride = node.child("clrMapOvr")?.child("overrideClrMapping")?.attributes
        slide.usesMasterColorMapping = node.child("clrMapOvr").map { $0.child("masterClrMapping") != nil }
        slide.backgroundReference = styleReference(c.child("bg")?.child("bgRef"), part: path)
        slide.themeOverridePath = rels.values.first { $0.type == "themeOverride" }?.path
        if let notes = rels.values.first(where: { $0.type == "notesSlide" })?.path {
            if options.includesNotes {
                let n = try tree(notes)
                guard n.isP, n.name == "notes" else { throw SlideError.corruptedContainer(detail: "不正なnotes: \(notes)") }
                let paragraphs = try (n.child("cSld")?.child("spTree")?.named("sp") ?? []).filter { shape in
                    let kind = shape.child("nvSpPr")?.child("nvPr")?.child("ph")?.attr("type")
                    return kind == "body" || kind == nil
                }.flatMap { shape -> [Paragraph] in guard let tx = shape.child("txBody") else { return [] }; return try text(tx, rels: try relationships(from: notes), part: notes).paragraphs }
                slide.notes = .init(paragraphs: paragraphs)
            } else { warnings.add(.notesOmitted, part: notes, element: "notes", message: "ノート読み取りを省略しました。保存では元パーツを保持します", slideID: id) }
        }
        let commentResult = try comments(rels: rels, part: path, slideID: id)
        slide.comments = commentResult.comments.isEmpty ? nil : commentResult.comments
        let threads = try commentThreads(rels: rels, slideID: id)
        slide.commentThreads = threads.isEmpty ? nil : threads
        slide.media = try media(in: TransitionXML.current(in: node), rels: rels, part: path)
        var native = commentResult.native
        for child in node.children where !(child.isP && ["cSld","clrMapOvr"].contains(child.name)) {
            if TransitionXML.isContainer(child) { slide.transition = try transition(TransitionXML.current(in:node),rels:rels,part:path,slideID:id) }
            else if child.isP, child.name == "transition" { slide.transition = try transition(child,rels:rels,part:path,slideID:id) }
            else if child.isP, child.name == "timing" { slide.timing = try timing(child,part:path,slideID:id) }
            else { if !CommentXML.isReferenceList(child) { warn(path,child,slideID:id) }; native.append(try nativeFeature(child,rels:rels,part:path)) }
        }
        slide.nativeFeatures = native.isEmpty ? nil : native
        if let bgRef = c.child("bg")?.child("bgRef") { warn(path,bgRef,.uninterpretedFormatting,"テーマ背景参照を保持します。実効色は未解決です") }
        return slide
    }
    /// マスターとレイアウトを文書の順に読む。
    func masters(_ root: MarkupNode, relationships: [String: Relationship], conversion: inout ModelConversion) throws -> [SlideMaster] {
        var result: [SlideMaster] = []
        for entry in root.child("sldMasterIdLst")?.named("sldMasterId") ?? [] {
            try OperationCancellation.check()
            guard let id = entry.rel("id"), let path = relationships[id]?.path, relationships[id]?.type == "slideMaster" else { throw SlideError.invalidRelationship(part: package.mainPart, detail: "マスターの参照が不正です") }
            let native = try master(at: path)
            let theme = try native.themePath.map { try ModelConversion.theme(self.theme(at: $0)) } ?? .init()
            result.append(try conversion.master(native, theme: theme, layouts: native.layoutPaths.map { try conversion.layout(layout(at: $0)) }))
        }
        return result
    }
    func themes() throws -> [ThemePart] {
        try package.parts.filter { ["application/vnd.openxmlformats-officedocument.theme+xml", "application/vnd.openxmlformats-officedocument.themeOverride+xml"].contains($0.contentType ?? "") }.map { try theme(at: $0.path) }
    }
    func theme(at path: String) throws -> ThemePart {
        let root = try tree(path)
        let isOverride = root.name == "themeOverride"
        guard root.isA, root.name == "theme" || isOverride, let elements = isOverride ? root : root.child("themeElements") else { throw SlideError.corruptedContainer(detail: "不正なテーマ") }
        func font(_ node: MarkupNode?) -> Font {
            var supplemental: [String:String] = [:]
            for f in node?.named("font") ?? [] { if let script = f.attr("script"), let face = f.attr("typeface") { supplemental[script] = face } }
            return .init(family:node?.child("latin")?.attr("typeface"),eastAsianFamily:node?.child("ea")?.attr("typeface"),complexScriptFamily:node?.child("cs")?.attr("typeface"),supplementalFamilies:supplemental)
        }
        var colors: [String:Color] = [:]
        for slot in elements.child("clrScheme")?.children ?? [] {
            if let c = color(slot,part:path) { colors[slot.name] = c }
        }
        return ThemePart(path:path,name:root.attr("name") ?? "",titleFont:font(elements.child("fontScheme")?.child("majorFont")),bodyFont:font(elements.child("fontScheme")?.child("minorFont")),colors:colors,effectStyles:!collectsDetails ? nil : elements.child("fmtScheme")?.child("effectStyleLst")?.named("effectStyle").map { effects($0,style:nil,part:path) ?? .init(direct: []) },isOverride:isOverride)
    }
    func elements(_ parent: MarkupNode, rels: [String:Relationship], part: String, slideID: String?, ids: inout Set<String>) throws -> [Element] {
        var result: [Element] = []
        for source in parent.children {
            try OperationCancellation.check()
            if source.isP, ["nvGrpSpPr","grpSpPr"].contains(source.name) { continue }
            // 3Dモデルは、互換用の包みの中の枠を読む。
            let node = Model3DXML.frame(in: source) ?? source
            let nvName: String
            let kind: Element.Kind
            switch node.isP ? node.name : "" {
            case "sp": nvName = "nvSpPr"; kind = .shape
            case "cxnSp": nvName = "nvCxnSpPr"; kind = .connector
            case "pic": nvName = "nvPicPr"; kind = .image
            case "graphicFrame": nvName = "nvGraphicFramePr"; kind = node.child("graphic")?.child("graphicData")?.child("tbl") == nil ? .opaque : .table
            case "grpSp": nvName = "nvGrpSpPr"; kind = .group
            default: nvName = ""; kind = .opaque
            }
            let cnv = node.child(nvName)?.child("cNvPr")
            let id: String
            if let raw = cnv?.attr("id") { guard UInt32(raw) != nil, ids.insert(raw).inserted else { throw SlideError.corruptedContainer(detail: "図形IDが不正または重複: \(part)") }; id = raw }
            else { id = "opaque-\(result.count)-\(ids.count)"; guard ids.insert(id).inserted else { throw SlideError.corruptedContainer(detail: "opaque IDの重複") } }
            let props = node.child(kind == .group ? "grpSpPr" : "spPr")
            let xfrm = props?.child("xfrm") ?? node.child("xfrm")
            var e = Element(id: id, name: cnv?.attr("name") ?? "", kind: kind, frame: rect(xfrm), geometry: props?.child("prstGeom").flatMap { $0.attr("prst") }.map { ShapeGeometry($0, adjustments: adjustments(props?.child("prstGeom")?.child("avLst"))) }, fill: try fill(props, part: part), stroke: try stroke(props?.child("ln"), part: part))
            if collectsDetails { e.sourceProperties = try SourceXMLNode(source) }
            e.isHidden = boolean(cnv?.attr("hidden")); e.alternativeText = cnv?.attr("descr").flatMap { $0.isEmpty ? nil : $0 }
            if let link = cnv?.child("hlinkClick") { e.link = try self.link(link, rels: rels, part: part) }
            for ext in cnv?.child("extLst")?.children ?? [] {
                if let value = ext.children.first(where: { $0.name == "decorative" && $0.namespace == "http://schemas.microsoft.com/office/drawing/2017/decorative" }) { e.isDecorative = boolean(value.attr("val")) ?? true }
            }
            if kind == .connector {
                func connection(_ name: String) -> NativeDetails.ConnectionReference? {
                    guard let end = drawingChild(node.child(nvName)?.child("cNvCxnSpPr"), name), let target = end.attr("id"), let site = end.attr("idx").flatMap(Int.init) else { return nil }
                    return .init(elementID: target, site: site)
                }
                e.startConnection = connection("stCxn"); e.endConnection = connection("endCxn")
            }
            e.customGeometry = try customGeometry(props?.child("custGeom"), part: part)
            e.effects = effects(props,style:node.child("style"),part:part)
            e.scene3D = try scene3D(drawingChild(props, "scene3d"), part: part)
            e.shape3D = try shape3D(drawingChild(props, "sp3d"), part: part)
            e.isTextBox = on(node.child("nvSpPr")?.child("cNvSpPr")?.attr("txBox"))
            e.rotation = (xfrm?.attr("rot").flatMap(Double.init) ?? 0) / 60_000
            e.isFlippedHorizontally = on(xfrm?.attr("flipH")); e.isFlippedVertically = on(xfrm?.attr("flipV"))
            if let ph = node.child(nvName)?.child("nvPr")?.child("ph") { e.placeholder = .init(kind: ph.attr("type") ?? "obj", index: ph.attr("idx").flatMap(Int.init)); if slideID != nil { warnings.add(.uninterpretedFormatting, part: part, element: "ph", message: "プレースホルダーのmaster/layout継承値は計算しません") } }
            if let body = node.child("txBody") { e.text = try text(body, rels: rels, part: part) }
            if kind == .image {
                guard let blip = node.child("blipFill")?.child("blip") else { throw SlideError.corruptedContainer(detail: "画像参照がありません") }
                if let embed = blip.rel("embed"), let imageRel = rels[embed], imageRel.type == "image", let path = imageRel.path { e.image = .init(path: path, contentType: contentType(path), alternativeText: cnv?.attr("descr") ?? "") }
                else if let link = blip.rel("link"), let rel = rels[link], rel.isExternal { e.image = .init(externalTarget: rel.target); warn(part, blip, .unsupportedContent, "外部画像の参照を保持し、取得しません") }
                else if blip.rel("embed") == nil, blip.rel("link") == nil, let id = blip.descendants("svgBlip", ns: "http://schemas.microsoft.com/office/drawing/2016/SVG/main").first?.rel("embed"), let path = rels[id]?.path {
                    // 代替画像のないSVG。
                    e.image = .init(path: path, contentType: contentType(path), alternativeText: cnv?.attr("descr") ?? "")
                } else { throw SlideError.corruptedContainer(detail: "画像relationshipが不正です") }
                e.image?.adjustments = imageAdjustments(blip, part: part)
                if let vector = blip.descendants("svgBlip", ns: "http://schemas.microsoft.com/office/drawing/2016/SVG/main").first, let id = vector.rel("embed"), let path = rels[id]?.path, path != e.image?.path { e.image?.vectorPath = path }
                e.image?.crop = try imageCrop(drawingChild(node.child("blipFill"),"srcRect"), part: part)
            }
            if kind == .table, let tbl = node.child("graphic")?.child("graphicData")?.child("tbl") { e.table = try table(tbl, rels: rels, part: part) }
            if kind == .group { e.children = try elements(node, rels: rels, part: part, slideID: slideID, ids: &ids); e.childFrame = rect(xfrm, offset: "chOff", extent: "chExt") }
            if kind == .opaque {
                let graphic = node.child("graphic")?.child("graphicData")
                e.chart = try chart(graphic, rels: rels, part: part)
                e.model3D = try model3D(graphic, picture: node === source ? nil : Model3DXML.fallback(in: source), rels: rels, part: part)
                e.diagram = try diagram(graphic, rels: rels, part: part)
                e.sourceKind = graphic?.children.first?.name ?? node.name
                if collectsDetails { e.setRawXML(source.xml) }
                warn(part,source,feature: "OBJ-011",slideID: slideID,elementID: id) }
            let extraProperties = props?.children.filter { !($0.isA && ["xfrm","prstGeom","custGeom","effectLst","effectDag","solidFill","noFill","gradFill","pattFill","blipFill","ln"].contains($0.name)) } ?? []
            for child in extraProperties { warn(part,child,.uninterpretedFormatting) }
            if let style = node.child("style") { warn(part,style,.uninterpretedFormatting,"テーマ由来の図形書式参照を保持します。実効値は未解決です") }
            for child in node.children where ![nvName,"spPr","grpSpPr","txBody","style","blipFill","xfrm","graphic","sp","cxnSp","pic","graphicFrame","grpSp"].contains(child.name) { warn(part,child) }
            e.media = try media(in: node.child(nvName)?.child("nvPr"), rels: rels, part: part)
            let extra = node.children.filter { ![nvName,"spPr","grpSpPr","txBody","style","blipFill","xfrm","graphic","sp","cxnSp","pic","graphicFrame","grpSp"].contains($0.name) }
                + extraProperties + (node.child(nvName)?.child("nvPr")?.children.filter { !($0.isP && $0.name == "ph") } ?? [])
            if !extra.isEmpty, collectsDetails || kind == .opaque { e.nativeFeatures = try extra.map { try nativeFeature($0, rels: rels, part: part) } }
            result.append(e)
        }
        return result
    }
    func rect(_ node: MarkupNode?, offset: String = "off", extent: String = "ext") -> Rect? {
        guard let off = node?.child(offset), let ext = node?.child(extent), let x = off.attr("x").flatMap(Double.init), let y = off.attr("y").flatMap(Double.init), let w = ext.attr("cx").flatMap(Double.init), let h = ext.attr("cy").flatMap(Double.init) else { return nil }
        return .init(x: x / 12_700, y: y / 12_700, width: w / 12_700, height: h / 12_700)
    }
    func on(_ value: String?) -> Bool { ["1","true","on"].contains(value ?? "") }
    func boolean(_ value: String?) -> Bool? { value.map { !["0","false","off"].contains($0) } }
    func color(_ node: MarkupNode?, part: String) -> Color? {
        guard let node else { return nil }
        for c in node.children where c.isA {
            let base: ColorBase
            switch c.name {
            case "srgbClr": guard let v = c.attr("val") else { warn(part,c,.uninterpretedFormatting); continue }; base = .sRGB(v)
            case "schemeClr": guard let v = c.attr("val") else { warn(part,c,.uninterpretedFormatting); continue }; base = .scheme(v)
            case "sysClr": base = .system(name:c.attr("val") ?? "",fallback:c.attr("lastClr"))
            case "prstClr": base = .preset(c.attr("val") ?? "")
            case "scrgbClr":
                guard let r = percentage(c.attr("r")), let g = percentage(c.attr("g")), let b = percentage(c.attr("b")) else { warn(part,c,.uninterpretedFormatting); continue }; base = .scRGB(red:r,green:g,blue:b)
            case "hslClr":
                guard let h = c.attr("hue").flatMap(Double.init), let sat = percentage(c.attr("sat")), let lum = percentage(c.attr("lum")) else { warn(part,c,.uninterpretedFormatting); continue }; base = .hsl(hue:h / 60_000,saturation:sat,luminance:lum)
            default: warn(part,c,.uninterpretedFormatting,"未解決の色を原本で保持します"); continue
            }
            switch base { case .system, .scRGB, .hsl, .preset: warn(part,c,.uninterpretedFormatting,"この基本色の実効値計算は未対応です",feature:"PNT-001"); default: break }
            if c.children.isEmpty { switch base { case .sRGB(let s): return .rgb(s); case .scheme(let s): return .theme(.init(rawValue: s)); default: break } }
            let transforms = c.children.map { ColorTransform(name:$0.name,value:$0.attr("val"),namespace:$0.isA ? NS.a : $0.namespace) }
            if transforms.contains(where: { !["alpha","alphaMod","alphaOff"].contains($0.name) || !$0.namespace.contains("drawingml") }) { warn(part,c,.uninterpretedFormatting,"色変換は順番ごと保持します。実効値の計算は未対応です",feature:"PNT-002") }
            return .value(.init(base:base,transforms:transforms))
        }
        return nil
    }
    func adjustments(_ node: MarkupNode?) -> [String: Double] {
        var result: [String: Double] = [:]
        for guide in node?.named("gd") ?? [] {
            if let name = guide.attr("name"), let formula = guide.attr("fmla"), formula.hasPrefix("val "), let value = Double(formula.dropFirst(4)), value.isFinite { result[name] = value }
        }
        return result
    }
    func link(_ node: MarkupNode, rels: [String:Relationship], part: String) throws -> Link? {
        guard let id = node.rel("id"), !id.isEmpty else { warn(part, node, .unsupportedContent, "参照先のない動作を原本に保持します", feature: "SHW-001"); return nil }
        guard let rel = rels[id] else { throw SlideError.invalidRelationship(part: part, detail: "テキストリンクの参照がありません") }
        if rel.isExternal { return .external(rel.target) }
        if rel.type == "slide", let path = rel.path { return .slide(path) }
        warn(part, node); return nil
    }
    /// 線なしは明示的な値として返す。塗りの指定がない線はtx1とみなす。
    func stroke(_ node: MarkupNode?, part: String) throws -> Stroke? {
        guard let node else { return nil }
        if node.child("noFill") != nil { return Stroke.none }
        var result = Stroke(fill: conversion.fill(try fill(node, part: part)) ?? .solid(.theme(.text1)), width: node.attr("w").flatMap(Double.init).map { $0 / 12_700 },
                            dash: Stroke.Dash(rawValue: node.child("prstDash")?.attr("val") ?? "solid") ?? .solid)
        result.cap = node.attr("cap").flatMap { ["flat": .flat, "rnd": .round, "sq": .square][$0] }
        if node.child("round") != nil { result.join = .round } else if node.child("bevel") != nil { result.join = .bevel }
        else if let miter = node.child("miter") { result.join = .miter(limit: percentage(miter.attr("lim"))) }
        result.startArrow = Arrowhead(rawValue: node.child("headEnd")?.attr("type") ?? "none") ?? .none
        result.endArrow = Arrowhead(rawValue: node.child("tailEnd")?.attr("type") ?? "none") ?? .none
        for c in node.children where !["solidFill","gradFill","pattFill","prstDash","headEnd","tailEnd","round","bevel","miter"].contains(c.name) { warn(part,c,.uninterpretedFormatting) }
        if node.attributes.keys.contains(where: { !["w","cap"].contains($0) }) { warn(part,node,.uninterpretedFormatting,"線の追加属性を原本で保持します") }
        return result
    }
    func textStyle(_ node: MarkupNode?, part: String) -> TextStyle {
        guard let node else { return .init() }
        var result = TextStyle(font: .init(family: node.child("latin")?.attr("typeface"), size: node.attr("sz").flatMap(Double.init).map { $0 / 100 }, eastAsianFamily: node.child("ea")?.attr("typeface"), complexScriptFamily: node.child("cs")?.attr("typeface")), bold: boolean(node.attr("b")), italic: boolean(node.attr("i")), underline: node.attr("u").map { $0 != "none" }, color: color(node.child("solidFill"), part: part), language: node.attr("lang"))
        result.appearance = textAppearance(node, part: part)
        for key in node.attributes.keys where !["sz","b","i","u","lang","dirty","smtClean","spc","baseline","cap","strike","kern"].contains(key) { warnings.add(.uninterpretedFormatting, part: part, element: key, message: "未対応の文字属性を原本で保持します") }
        for c in node.children where !["latin","ea","cs","solidFill","hlinkClick","ln","effectLst","effectDag","scene3d","sp3d","gradFill","noFill","pattFill","blipFill","highlight"].contains(c.name) { warn(part,c,.uninterpretedFormatting) }
        if result.font.size?.isFinite == false { result.font.size = nil; warn(part,node,.uninterpretedFormatting) }
        return result
    }
    func text(_ node: MarkupNode, rels: [String:Relationship], part: String) throws -> TextBody {
        var paragraphs: [Paragraph] = []
        let body = node.child("bodyPr")
        for p in node.named("p") {
            try OperationCancellation.check()
            let pr = p.child("pPr")
            let ps = paragraphStyle(pr, part: part)
            var runs: [TextRun] = []
            for child in p.children {
                try OperationCancellation.check()
                if let equation = try equation(child, part: part) {
                    var run = TextRun(equation.lexicalText)
                    // 全部の文字がそろっているときだけ、数式の書式として読む。
                    if equation.root.hasUniformRuns, let properties = try EquationXML.runProperties(in: child).first { run.style = EquationXML.style(textStyle(properties, part: part)) }
                    run.equation = equation; runs.append(run); continue
                }
                switch child.isA ? child.name : "" {
                case "r","fld":
                    var run = TextRun(child.child("t")?.text ?? "", style: textStyle(child.child("rPr"), part: part))
                    if let link = child.child("rPr")?.child("hlinkClick"), link.rel("id") != nil { run.link = try self.link(link, rels: rels, part: part) }
                    runs.append(run)
                    if child.name == "fld" {
                        runs[runs.count - 1].field = .init(id: child.attr("id") ?? "", type: child.attr("type") ?? "", cachedText: run.text, paragraphStyle: child.child("pPr").map { styleLevel($0, part: part) })
                        if let field = runs.last?.field, UUID(uuidString:field.id.trimmingCharacters(in:CharacterSet(charactersIn:"{}"))) == nil || !TextFieldEvaluator.supportedTypes.contains(field.type) { warn(part,child,.unsupportedContent,"不正または未対応のフィールドをキャッシュ付きで保持します",feature:"TXT-020") }
                    }
                case "br": runs.append(.init("\n",style: textStyle(child.child("rPr"),part:part)))
                case "pPr","endParaRPr": break
                default: warn(part,child)
                }
            }
            paragraphs.append(.init(runs: runs,style:ps,defaultTextStyle:textStyle(pr?.child("defRPr"),part:part),endTextStyle:textStyle(p.child("endParaRPr"),part:part)))
        }
        var insets: Insets?
        if let body, ["lIns","rIns","tIns","bIns"].contains(where: { body.attr($0) != nil }) {
            func margin(_ key: String, _ fallback: Double) -> Double { (body.attr(key).flatMap(Double.init) ?? fallback) / 12_700 }
            insets = Insets(top:margin("tIns",45_720),left:margin("lIns",91_440),bottom:margin("bIns",45_720),right:margin("rIns",91_440))
        }
        if let body { for (key, value) in body.attributes where !["lIns","rIns","tIns","bIns","anchor","wrap","vert","numCol","spcCol"].contains(key) && !Self.isDefault(key, value) { warnings.add(.uninterpretedFormatting,part:part,element:key,message:"テキスト領域の追加属性を原本で保持します") }; for child in body.children where !["noAutofit","normAutofit","spAutoFit","prstTxWarp"].contains(child.name) { warn(part,child,.uninterpretedFormatting) } }
        var result = TextBody(paragraphs:paragraphs,insets:insets,verticalAlignment:body?.attr("anchor").flatMap(VerticalAlignment.init),wrapsText:body?.attr("wrap").map { $0 != "none" },listStyle:node.child("lstStyle").flatMap { $0.children.isEmpty ? nil : listStyle($0,part:part) })
        if let body {
            if collectsDetails { result.appearance = textAppearance(body, part: part) }
            if body.child("noAutofit") != nil { result.autofit = SlideCore.TextBody.Autofit.none }
            else if let shrink = body.child("normAutofit") { result.autofit = .shrinkText(scale: percentage(shrink.attr("fontScale")) ?? 1) }
            else if body.child("spAutoFit") != nil { result.autofit = .resizeShape }
            result.direction = direction(body.attr("vert"), body, part: part)
            if let warp = body.child("prstTxWarp") {
                if let style = warp.attr("prst").flatMap(TextWarp.Style.init) { result.warp = .init(style, adjustments: adjustments(warp.child("avLst"))) }
                else { warn(part, warp, .uninterpretedFormatting, "未知の文字の変形を原本に保持します", feature: "TXT-019") }
            }
            result.columnCount = body.attr("numCol").flatMap(Int.init); result.columnSpacing = body.attr("spcCol").flatMap(Double.init).map { $0 / 12_700 }
        }
        return result
    }
    func direction(_ raw: String?, _ node: MarkupNode, part: String) -> SlideCore.TextBody.Direction? {
        guard let raw else { return nil }
        let value: SlideCore.TextBody.Direction? = ["horz": .horizontal, "wordArtVert": .vertical, "eaVert": .verticalEastAsian, "vert": .rotated90, "vert270": .rotated270][raw]
        if value == nil { warn(part, node, .uninterpretedFormatting, "未対応の文字の向きを原本で保持します: \(raw)", feature: "TXT-015") }
        return value
    }
    func table(_ node: MarkupNode, rels: [String:Relationship], part: String) throws -> Table {
        let rowNodes = node.named("tr")
        for row in rowNodes { try tableBudget.consume(row.named("tc").count, limit: options.limits.maxTableCells) }
        let widths = node.child("tblGrid")?.named("gridCol").compactMap { $0.attr("w").flatMap(Double.init).map { $0/12_700 } } ?? []
        var rows: [[TableCell]] = [], heights: [Double] = []
        for row in node.named("tr") {
            heights.append((row.attr("h").flatMap(Double.init) ?? 0) / 12_700)
            var cells: [TableCell] = []
            for cell in row.named("tc") {
                let properties = cell.child("tcPr")
                var result = TableCell(fill: try fill(properties,part:part),rowSpan:cell.attr("rowSpan").flatMap(Int.init) ?? 1,columnSpan:cell.attr("gridSpan").flatMap(Int.init) ?? 1,isMergeContinuation:on(cell.attr("hMerge")) || on(cell.attr("vMerge")))
                if let tx = cell.child("txBody") { result.text = try text(tx,rels:rels,part:part) }
                if let properties, ["marL","marR","marT","marB"].contains(where:{ properties.attr($0) != nil }) {
                    func margin(_ key: String, _ fallback: Double) -> Double { (properties.attr(key).flatMap(Double.init) ?? fallback) / 12_700 }
                    result.insets = Insets(top:margin("marT",45_720),left:margin("marL",91_440),bottom:margin("marB",45_720),right:margin("marR",91_440))
                }
                let edges: [(String, TableCellBorder.Edge)] = [("lnL",.left),("lnR",.right),("lnT",.top),("lnB",.bottom),("lnTlToBr",.topLeftToBottomRight),("lnBlToTr",.bottomLeftToTopRight)]
                let borders = try edges.compactMap { name, edge -> TableCellBorder? in
                    guard let border = drawingChild(properties,name) else { return nil }
                    let isNone = drawingChild(border,"noFill") != nil
                    return .init(edge: edge, stroke: isNone ? nil : try stroke(border,part:part), isExplicitlyNone: isNone, rawXML: xml(border))
                }
                result.verticalAlignment = properties?.attr("anchor").flatMap(VerticalAlignment.init)
                if let properties { result.textDirection = direction(properties.attr("vert"), properties, part: part) }
                result.borders = borders.isEmpty ? nil : borders
                for c in properties?.children ?? [] where !(c.isA && ["solidFill","noFill","gradFill","pattFill","blipFill","lnL","lnR","lnT","lnB","lnTlToBr","lnBlToTr"].contains(c.name)) { warn(part,c,.uninterpretedFormatting,"セルの個別辺・追加書式を原本で保持します") }
                cells.append(result)
            }
            rows.append(cells)
        }
        guard !widths.isEmpty, rows.allSatisfy({ $0.count == widths.count }) else { throw SlideError.corruptedContainer(detail: "表の列数が不整合です") }
        var result = Table(columnWidths:widths,rowHeights:heights,rows:rows,styleID:node.child("tblPr")?.child("tableStyleId")?.text)
        let flags = ["firstRow","lastRow","firstCol","lastCol","bandRow","bandCol"]
        if let pr = node.child("tblPr") {
            result.styleFlags = Set(flags.filter { on(pr.attr($0)) })
            if pr.attributes.keys.contains(where: { !flags.contains($0) }) || pr.children.contains(where: { $0.name != "tableStyleId" }) { warn(part,pr,.uninterpretedFormatting,"表の追加書式を原本で保持します") }
        }
        return result
    }
}


extension PPTXCodec: SlideReadingCodec {
    package func openSlides(_ data: Data, options: ReadOptions) throws -> any PresentationSlideSource {
        let reader = try PPTXReader(data,options:options)
        guard reader.package.format == format else { throw SlideError.unrecognizedFormat }
        let (_,size,list,_) = try reader.header()
        return PPTXSlideSource(data:data,package:reader.package,options:options,
            summary:.init(format:format,size:size,slideCount:list.count,metadata:try reader.metadata(),parts:reader.package.parts),list:list)
    }
}
private struct PPTXSlideSource: PresentationSlideSource {
    var cacheStatistics: ReadingCacheStatistics? { package.archive.cacheStatistics }
    let data: Data
    let package: OPCPackage
    let options: ReadOptions
    let summary: PresentationSummary
    let list: [(String,String)]
    var slideDescriptors: [SlideDescriptor] { list.enumerated().map { .init(id:$0.element.0,index:$0.offset) } }
    func slide(at index: Int) throws -> SlideReadResult {
        guard list.indices.contains(index) else { throw SlideError.invalidModel(detail: "reader index範囲外") }
        let reader = try PPTXReader(data,options:options,package:package)
        var conversion = reader.conversion
        let slide = try reader.modelSlide(id:list[index].0,path:list[index].1,conversion:&conversion)
        return .init(slide:slide,warnings:reader.warnings.result)
    }
    func nativeDetails(at index: Int) throws -> NativeDetails.Slide? {
        guard list.indices.contains(index) else { throw SlideError.invalidModel(detail: "reader index範囲外") }
        return try PPTXReader(data,options:options,package:package,collectsDetails:true).readSlide(id:list[index].0,path:list[index].1)
    }
    func asset(at path: String) throws -> Data { try package.archive.read(path) }
}


extension PPTXCodec: FileSlideReadingCodec {
    package func openSlides(contentsOf url: URL, options: ReadOptions, cacheBytes: Int) throws -> any PresentationSlideSource {
        let package = try OPCPackage(archive: PackageArchive(contentsOf: url, limits: options.limits, cacheBytes: cacheBytes), limits: options.limits)
        guard package.format == format else { throw SlideError.unrecognizedFormat }
        let reader = try PPTXReader(Data(), options: options, package: package)
        let (_, size, list, _) = try reader.header()
        return try PPTXSlideSource(data: Data(), package: package, options: options, summary: .init(format: format, size: size, slideCount: list.count, metadata: reader.metadata(), parts: package.parts), list: list)
    }
}
