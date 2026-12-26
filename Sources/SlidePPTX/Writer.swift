import Foundation
import SlideCore

final class PPTXWriter {
    let presentation: Presentation
    let format: PresentationFormat
    let options: WriteOptions
    var parts: [String:Data] = [:]
    var unchanged: Set<String> = []
    var overrides: [String:String] = [:]
    var slidePaths: [String:String] = [:]
    let warnings = WarningCollector(stage: .write)
    var counter = 0
    var notesMasterPath: String?
    var inventory: PackageGraph?
    /// 消したスライドのパーツと、その参照を調べなくてよいパーツ。
    private var releasedSlides: Set<String> = [], releasedSources: Set<String> = []
    /// 出力から取り除いたパーツ。Content-Typeの指定も消す。
    var removedParts: Set<String> = []
    /// 編集前のマスター。新しいマスターにはない。
    var baselines: [String: SlideMaster] = [:]
    /// レイアウトのIDから、書くパーツを引く。
    var layoutPaths: [String: String] = [:]
    var usedMasterIDs: Set<UInt32>?
    /// スライドごとに、新しい要素のIDから書いた図形の番号を引く。
    var shapeNumbers: [String: [String: String]] = [:]
    var commentAuthorLists: [CommentStyle: CommentAuthors] = [:]
    private var media: [Data: [(type: String, path: String)]] = [:]
    static let mainTypes: [PresentationFormat: String] = [.pptx: "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml", .pptm: "application/vnd.ms-powerpoint.presentation.macroEnabled.main+xml"]
    static let macroType = "application/vnd.ms-office.vbaProject"
    static let macroRelationship = "http://schemas.microsoft.com/office/2006/relationships/vbaProject"
    func graph(_ storage: Preservation) throws -> PackageGraph {
        if let inventory { return inventory }
        let result = try PPTXInventory.build(storage); inventory = result; return result
    }
    init(_ presentation: Presentation, format: PresentationFormat, options: WriteOptions) { self.presentation = presentation; self.format = format; self.options = options }
    func put(_ path: String, _ xml: String, type: String? = nil) { parts[path] = Data(xml.utf8); unchanged.remove(path); if let type { overrides[path] = type } }
    func unique(_ directory: String, _ suffix: String) -> String {
        repeat { counter += 1 } while parts["\(directory)/swiftslides\(counter).\(suffix)"] != nil
        return "\(directory)/swiftslides\(counter).\(suffix)"
    }
    func parse(_ path: String) throws -> MarkupNode { guard var data = parts[path] else { throw SlideError.missingPart(path: path) }; if unchanged.contains(path), let storage = presentation.storage { data = try storage.archive.read(path) }; return try MarkupNode.parse(data, part: path, limits: presentation.storage?.limits ?? .init()) }
    /// パーツの現在のbytes。変えていないパーツは原本から読む。
    func bytes(_ path: String) throws -> Data {
        guard let data = parts[path] else { throw SlideError.missingPart(path: path) }
        return try unchanged.contains(path) ? presentation.storage?.archive.read(path) ?? data : data
    }
    /// 編集前の関連が、それぞれのパーツを指す回数。
    private(set) lazy var referenceCounts: [String: Int] = {
        var result: [String: Int] = [:]
        for name in parts.keys where name.hasSuffix(".rels") {
            guard let source = PPTXInventory.relationshipSource(name), let root = try? parse(name) else { continue }
            for node in root.children where node.attr("TargetMode") != "External" { if let target = node.attr("Target"), let path = try? OPCPackage.resolve(target, from: source) { result[path, default: 0] += 1 } }
        }
        return result
    }()
    func warning(_ part: String, _ element: String, _ message: String,
                 feature: FeatureID? = nil, slideID: String? = nil, elementID: String? = nil) {
        warnings.add(.rewrittenContent,part:part,element:element,message:message,feature:feature,
                     slideID:slideID ?? slidePaths.first(where: { $0.value == part })?.key,elementID:elementID)
    }
    func write() throws -> WriteResult {
        try OperationCancellation.check()
        try ModelValidation.presentation(presentation)
        guard format == .pptm || presentation.macroProject == nil else { throw SlideError.unsafeEdit(detail: "マクロが残っているためPPTXに保存できません。macroProjectをnilにするか、PPTMで保存してください") }
        if let storage = presentation.storage {
            guard presentation.sourceFormat == .pptx || presentation.sourceFormat == .pptm else {
                let source = try presentation.portable(for: format), writer = PPTXWriter(source.presentation, format: format, options: options)
                for warning in source.warnings { writer.warnings.add(warning) }
                return try writer.write()
            }
            if presentation.sourceFormat == format, !presentation.removesSignatures, presentation.macroProject == storage.originalMacroProject, presentation.size == storage.originalSize, presentation.slides == storage.originalSlides, presentation.metadata == storage.originalMetadata, presentation.masters == storage.originalMasters, presentation.firstSlideNumber == storage.originalFirstSlideNumber { return .init(data:storage.data) }
            guard presentation.signatureStatus == .unsigned else { throw SlideError.unsafeEdit(detail: "署名付き文書は編集保存できません。removeSignatures()で署名を取り除いてください") }
            for path in storage.archive.paths where !path.hasSuffix("/") { parts[path] = Data(); unchanged.insert(path) }
            slidePaths = storage.slidePaths
            try installClones(); try planMasters()
            try edit(storage)
        } else {
            try installClones(); try planMasters()
            try create()
        }
        try releaseRemovedSlides()
        try validateCloneDependencies()
        try normalizeClonedLayoutIDs()
        try options.checkLosses(warnings.result)
        return .init(data:try ZIPWriter.write(parts,compress:options.compress,original:presentation.storage?.archive,unchanged:unchanged),warnings:warnings.result)
    }
    func installClones() throws {
        for (id, clone) in presentation.slideClones.sorted(by: { $0.key < $1.key }) {
            for (path, data) in clone.parts {
                if let existing = parts[path], !unchanged.contains(path), existing != data { throw SlideError.unsafeEdit(detail: "取り込みpartのパスが衝突しました") }
                parts[path] = data; unchanged.remove(path)
            }
            overrides.merge(clone.contentTypes, uniquingKeysWith: { first, _ in first })
            slidePaths[id] = clone.slidePath
        }
    }
    func resolveCloneLinks() throws {
        let retained = Set(presentation.slides.map(\.id)), clones = presentation.slideClones
        let shared = Set(clones.filter { retained.contains($0.key) }.flatMap { $0.value.parts.keys })
        for (id, clone) in clones where !retained.contains(id) { releasedSlides.insert(clone.slidePath); releasedSources.formUnion(Set(clone.parts.keys).subtracting(shared)) }
        for (id, clone) in clones {
            for link in clone.links {
                let rels = try relationships(link.part)
                guard let node = rels.children.first(where: { $0.attr("Id") == link.relationshipID }) else { throw SlideError.invalidRelationship(part: link.part, detail: "取り込みリンクがありません") }
                if slidePaths[link.slideID] == nil {
                    guard retained.contains(id) else {
                        rels.content.removeAll { if case .node(let child) = $0 { child === node } else { false } }
                        try saveRelationships(link.part, rels); continue
                    }
                    // 消えた新しいスライドには場所がない。使われないことを、書き換えの後で確かめる。
                    slidePaths[link.slideID] = unique("ppt/slides", "xml")
                }
                let target = slidePaths[link.slideID]!
                if !retained.contains(link.slideID) { releasedSlides.insert(target) }
                node.set("Target", OPCPackage.uri(for: "/" + target) + link.fragment); try saveRelationships(link.part, rels)
            }
        }
    }
    /// 書き換えの後で、消したスライドを指す関連のうち、使われなくなったものを取り除く。まだ使われていれば拒否する。
    func releaseRemovedSlides() throws {
        guard !releasedSlides.isEmpty else { return }
        // これらのパーツは、リンクのほかに別のスライドを指さない。
        let slideLike = ["slide+xml", "slideLayout+xml", "slideMaster+xml", "notesSlide+xml", "diagramData+xml"]
        var types = Dictionary(presentation.packageParts.map { ($0.path, $0.contentType ?? "") }, uniquingKeysWith: { first, _ in first })
        types.merge(overrides) { _, new in new }
        for path in parts.keys.sorted() where path.hasSuffix(".rels") {
            guard let source = PPTXInventory.relationshipSource(path), !releasedSources.contains(source) else { continue }
            let rels = try relationships(source)
            let stale = rels.children.filter { node in
                guard node.attr("TargetMode") != "External", let target = node.attr("Target"), let part = try? OPCPackage.resolve(target, from: source) else { return false }
                return releasedSlides.contains(part)
            }
            guard !stale.isEmpty else { continue }
            var used: Set<String> = []
            func collect(_ node: MarkupNode) { used.formUnion(node.attributes.values); node.children.forEach(collect) }
            if let type = types[source], slideLike.contains(where: type.hasSuffix) { collect(try parse(source)) }
            else { used = Set(stale.compactMap { $0.attr("Id") }) }
            guard stale.allSatisfy({ $0.attr("Id").map(used.contains) == false }) else { throw SlideError.unsafeEdit(detail: "削除スライドを他のパーツが参照しています: \(source)") }
            rels.content.removeAll { if case .node(let node) = $0 { stale.contains { $0 === node } } else { false } }
            try saveRelationships(source, rels)
        }
    }
    func validateCloneDependencies() throws {
        for clone in presentation.slideClones.values {
            for path in clone.parts.keys where path.hasSuffix(".rels") {
                let root = try parse(path)
                guard let source = PPTXInventory.relationshipSource(path) else { throw SlideError.invalidRelationship(part: path, detail: "取り込みrelationshipの位置が不正です") }
                for rel in root.children where rel.attr("TargetMode") != "External" {
                    guard let target = rel.attr("Target"), parts[try OPCPackage.resolve(target, from: source)] != nil else {
                        throw SlideError.invalidRelationship(part: source, detail: "取り込み依存先がありません")
                    }
                }
            }
        }
    }
    func registerClonedMasters(_ main: MarkupNode, rels: MarkupNode, strict: Bool) throws {
        let masters = overrides.filter { $0.value == "application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml" }.keys.sorted()
        guard !masters.isEmpty else { return }
        let list: MarkupNode
        if let existing = main.child("sldMasterIdLst") { list = existing }
        else { list = try MarkupNode.fragment("<p:sldMasterIdLst/>", strict: strict); main.insert(list, order: Self.presentationOrder) }
        for path in masters {
            let rid = try addRelationship(rels, type: "slideMaster", target: "/" + path, strict: strict)
            if list.children.contains(where: { $0.rel("id") == rid }) { continue }
            list.content.append(.node(try MarkupNode.fragment("<p:sldMasterId id=\"\(try nextMasterID())\" r:id=\"\(rid)\"/>", strict: strict)))
        }
    }
    func normalizeClonedLayoutIDs() throws {
        let cloned = Set(presentation.slideClones.values.flatMap { $0.contentTypes.filter { $0.value.hasSuffix("slideMaster+xml") }.keys })
        guard !cloned.isEmpty else { return }
        let masters = Set(presentation.packageParts.filter { $0.contentType?.hasSuffix("slideMaster+xml") == true }.map(\.path))
            .union(overrides.filter { $0.value.hasSuffix("slideMaster+xml") }.keys)
        var used = Set<UInt32>()
        for path in masters.subtracting(cloned) {
            for node in try parse(path).descendants("sldLayoutId") { if let id = node.attr("id").flatMap(UInt32.init) { used.insert(id) } }
        }
        for node in try parse(presentation.storage?.mainPart ?? "ppt/presentation.xml").descendants("sldMasterId") { if let id = node.attr("id").flatMap(UInt32.init) { used.insert(id) } }
        var next: UInt32 = 2_147_483_648
        for path in cloned.sorted() {
            let root = try parse(path)
            for node in root.descendants("sldLayoutId") {
                while used.contains(next), next < UInt32.max { next += 1 }
                guard !used.contains(next) else { throw SlideError.limitExceeded(detail: "slide layout ID") }
                node.set("id", String(next)); used.insert(next)
            }
            put(path, root.xml)
        }
    }
    func relationships(_ source: String) throws -> MarkupNode {
        let path = OPCPackage.relationshipPart(for:source)
        if parts[path] != nil { return try parse(path) }
        return try MarkupNode.parse(Data("<Relationships xmlns=\"\(NS.rels)\"/>".utf8),part:path,limits:.init())
    }
    @discardableResult func addRelationship(_ root: MarkupNode, type: String, target: String, external: Bool = false, strict: Bool = false) throws -> String {
        let target = external ? target : OPCPackage.uri(for: target)
        let uri = type.hasPrefix("http") ? type : "\(strict ? NS.strictR : NS.r)/\(type)"
        if let existing = root.children.first(where:{ $0.attr("Type") == uri && $0.attr("Target") == target && ($0.attr("TargetMode") == "External") == external }), let id = existing.attr("Id") { return id }
        var n = 1; let used = Set(root.children.compactMap { $0.attr("Id") })
        while used.contains("ssrId\(n)") { n += 1 }
        let id = "ssrId\(n)"
        let xml = "<Relationship xmlns=\"\(NS.rels)\" Id=\"\(id)\" Type=\"\(escapeXML(uri))\" Target=\"\(escapeXML(target))\"\(external ? " TargetMode=\"External\"" : "")/>"
        root.content.append(.node(try MarkupNode.parse(Data(xml.utf8),part:"generated relationship",limits:.init())))
        return id
    }
    /// 関連が変わらなければ、元のbytesのまま残す。
    func saveRelationships(_ source: String, _ root: MarkupNode) throws {
        let xml = root.xml
        guard try relationships(source).xml != xml else { return }
        put(OPCPackage.relationshipPart(for: source), xml)
    }
    func linkID(_ link: Link, from source: String, rels: MarkupNode, strict: Bool) throws -> String {
        switch link {
        case .external(let url): return try addRelationship(rels,type:"hyperlink",target:url,external:true,strict:strict)
        case .slide(let target):
            let path = slidePaths[target] ?? target
            guard parts[path] != nil || slidePaths.values.contains(path) else { throw SlideError.invalidModel(detail: "リンク先スライドがありません") }
            // 同じ場所のスライドは名前だけで指す。LibreOfficeは絶対パスを外部のURLとして読む。
            let folder = source.split(separator: "/").dropLast().joined(separator: "/") + "/"
            return try addRelationship(rels,type:"slide",target:path.hasPrefix(folder) && !path.dropFirst(folder.count).contains("/") ? String(path.dropFirst(folder.count)) : "/"+path,strict:strict)
        }
    }
    func assetID(_ asset: Asset, rels: MarkupNode, strict: Bool) throws -> String {
        let types = ["image/svg+xml":"svg","image/png":"png","image/jpeg":"jpg","image/gif":"gif","image/tiff":"tiff","image/bmp":"bmp","image/x-emf":"emf","image/x-wmf":"wmf"]
        if asset.partPath == nil, case .external = asset.location { throw SlideError.unsafeEdit(detail: "外部画像への参照の保存は未対応です") }
        guard let ext = asset.partPath == nil ? types[asset.contentType] : "" else { throw SlideError.invalidModel(detail: "新規画像のContent-Typeが未対応です") }
        return try addRelationship(rels,type:"image",target:"/"+assetPart(asset,extension:ext),strict:strict)
    }
    /// 資源のパーツ。同じbytesの新しい資源は、一つにまとめる。
    func assetPart(_ asset: Asset, extension ext: String) throws -> String {
        if let data = try asset.suppliedData() {
            if let existing = media[data]?.first(where: { $0.type == asset.contentType }) { return existing.path }
            let path = unique("ppt/media",ext); parts[path] = data; overrides[path] = asset.contentType; media[data,default:[]].append((asset.contentType,path)); return path
        }
        guard let source = asset.partPath else { throw SlideError.unsafeEdit(detail: "外部の資源への参照の保存は未対応です") }
        guard parts[source] != nil else { throw SlideError.invalidModel(detail: "資源の元パーツがこの文書にありません") }
        return source
    }
    func slideXML(_ slide: Slide, path: String, strict: Bool = false) throws {
        put(path, PPTXXML.envelope("sld", "<p:cSld><p:spTree>\(PPTXXML.groupHeader())</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>", strict: strict), type: "application/vnd.openxmlformats-officedocument.presentationml.slide+xml")
        let root = try parse(path), editor = try PartEditor(self, path: path, root: root, slideID: slide.id)
        try addRelationship(editor.rels, type: "slideLayout", target: "/" + layoutPath(of: slide), strict: strict)
        editor.inheritance = presentation.inheritance(of: slide)
        try patchCommon(root, editor: editor, name: ("", slide.name), background: (nil, slide.background), elements: ([], slide.elements)); warnDetached(slide, original: nil, path: path)
        shapeNumbers[slide.id] = editor.written
        try patchTransition(root, from: nil, to: slide.transition, editor: editor)
        try TimingEditor(editor, old: nil, new: slide, slideSize: presentation.size).update(root)
        if slide.isHidden { root.set("show", "0") }
        root.set("showMasterSp", slide.showsMasterShapes.map(PPTXXML.flag))
        put(path, root.xml)
        if let notes = slide.notes { let note = try newNotes(notes, slidePath: path, strict: strict); try addRelationship(editor.rels, type: "notesSlide", target: "/" + note, strict: strict) }
        try saveRelationships(path, editor.rels)
    }
    /// この保存で接続点から離れた接続線。元から離れていたものは挙げない。
    func warnDetached(_ slide: Slide, original: Slide?, path: String) {
        for id in ConnectionMap(slide.elements).detached.subtracting(original.map { ConnectionMap($0.elements).detached } ?? []).sorted() {
            warnings.add(.connectorDetached,part:path,element:"cxnSp",message:"接続線の端点が接続先の図形から離れています",feature:"GEO-005",slideID:slide.id,elementID:id)
        }
    }
    func background(_ fill: Fill, xml: PPTXXML) throws -> MarkupNode {
        guard fill != .group else { throw SlideError.invalidModel(detail: "背景にグループの塗りは使えません") }
        return try xml.p("bg",[:],[xml.p("bgPr",[:],[xml.fill(fill),xml.a("effectLst")])])
    }
    func ensureNotesMaster(strict: Bool) throws -> String {
        // Reuse an existing notes master if present. A newly created master gets its own theme reference.
        if let storage = presentation.storage {
            let package = try OPCPackage(storage.data,limits:storage.limits)
            if let path = try package.relationships(from:storage.mainPart).values.first(where:{$0.type == "notesMaster"})?.path { return path }
        }
        if let notesMasterPath { return notesMasterPath }
        if let imported = overrides.keys.sorted().first(where: { overrides[$0] == "application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml" }) {
            notesMasterPath = imported; return imported
        }
        guard !strict else { throw SlideError.unsafeEdit(detail: "ノートのマスターがないStrict文書へのノート追加は未対応です") }
        let path = unique("ppt/notesMasters","xml")
        notesMasterPath = path
        let placeholders = notesPlaceholder(id:2,type:"sldImg",index:2,frame:.init(x:55,y:55,width:430,height:270)) + notesPlaceholder(id:3,type:"body",index:3,frame:.init(x:55,y:345,width:430,height:315)) + notesPlaceholder(id:4,type:"sldNum",index:5,frame:.init(x:430,y:685,width:55,height:25))
        put(path,PPTXXML.envelope("notesMaster","<p:cSld><p:spTree>\(PPTXXML.groupHeader())\(placeholders)</p:spTree></p:cSld>\(PPTXXML.colorMap)<p:notesStyle/>"),type:"application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml")
        let themePath: String
        if parts["ppt/theme/theme1.xml"] != nil { themePath = "ppt/theme/theme1.xml" } else { themePath = unique("ppt/theme","xml"); put(themePath,try PPTXXML().theme(presentation.theme),type:"application/vnd.openxmlformats-officedocument.theme+xml") }
        let rel = try relationships(path); try addRelationship(rel,type:"theme",target:"/"+themePath); try saveRelationships(path,rel)
        return path
    }
    func notesPlaceholder(id: Int, type: String, index: Int, frame: Rect? = nil, text: String = "") -> String {
        let properties = frame.map { PPTXXML().transform(Element(content:.shape(.init()),frame:$0)).xml + "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>" } ?? ""
        return "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"\(type)\"/><p:cNvSpPr/><p:nvPr><p:ph type=\"\(type)\" idx=\"\(index)\"/></p:nvPr></p:nvSpPr><p:spPr>\(properties)</p:spPr>\(text)</p:sp>"
    }
    func newNotes(_ notes: TextBody, slidePath: String, strict: Bool) throws -> String {
        let master = try ensureNotesMaster(strict:strict), path = unique("ppt/notesSlides","xml"), editor = try PartEditor(self,path:path,root:nil,slideID:slidePaths.first { $0.value == slidePath }?.key,strict:strict), rels = editor.rels
        try addRelationship(rels,type:"notesMaster",target:"/"+master,strict:strict); try addRelationship(rels,type:"slide",target:"/"+slidePath,strict:strict)
        let text = try editor.text().make(notes,p:true).xml
        let masterNode = try parse(master)
        let placeholders = masterNode.child("cSld")?.child("spTree")?.named("sp").compactMap { $0.child("nvSpPr")?.child("nvPr")?.child("ph") } ?? []
        let bodies = placeholders.filter { $0.attr("type") == "body" }
        guard bodies.count == 1 else { throw SlideError.unsafeEdit(detail: "ノートmasterの本文placeholderが一意ではありません") }
        var shape = "", id = 2
        for type in ["sldImg", "body", "sldNum"] {
            if let ph = placeholders.first(where: { $0.attr("type") == type }) {
                shape += notesPlaceholder(id:id,type:type,index:Int(ph.attr("idx") ?? "0") ?? 0,text:type == "body" ? text : ""); id += 1
            }
        }
        put(path,PPTXXML.envelope("notes","<p:cSld><p:spTree>\(PPTXXML.groupHeader())\(shape)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>",strict:strict),type:"application/vnd.openxmlformats-officedocument.presentationml.notesSlide+xml")
        try saveRelationships(path,rels); return path
    }
    func contentTypes() throws {
        let path = "[Content_Types].xml"
        let root = parts[path] != nil ? try parse(path) : try MarkupNode.parse(Data("<Types xmlns=\"\(NS.types)\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/></Types>".utf8),part:path,limits:.init())
        for (part,type) in overrides.sorted(by:{$0.key < $1.key}) {
            if let existing = root.children.first(where: { node in
                guard let value = node.attr("PartName") else { return false }
                return (try? OPCPackage.resolve(value, from: "")) == part
            }) { existing.set("ContentType",type) }
            else { let n = try MarkupNode.parse(Data("<Override xmlns=\"\(NS.types)\" PartName=\"\(escapeXML(OPCPackage.uri(for: "/" + part)))\" ContentType=\"\(escapeXML(type))\"/>".utf8),part:path,limits:.init()); root.content.append(.node(n)) }
        }
        if !removedParts.isEmpty {
            root.content.removeAll { item in
                guard case .node(let node) = item else { return false }
                if let value = node.attr("PartName") { return (try? OPCPackage.resolve(value, from: "")).map(removedParts.contains) ?? false }
                return node.attr("ContentType") == "application/vnd.openxmlformats-package.digital-signature-origin"
            }
        }
        put(path,root.xml)
    }
    /// 取り除くパーツを、そのrelationshipファイルと一緒に消す。
    func removePart(_ path: String) {
        for name in [path, OPCPackage.relationshipPart(for: path)] where parts.removeValue(forKey: name) != nil { unchanged.remove(name); overrides[name] = nil; removedParts.insert(name) }
    }
    func removeRelationships(_ source: String, _ root: MarkupNode, to targets: Set<String>) {
        root.content.removeAll { item in
            guard case .node(let node) = item, node.attr("TargetMode") != "External", let target = node.attr("Target") else { return false }
            return (try? OPCPackage.resolve(target, from: source)).map(targets.contains) ?? false
        }
    }
    func removeSignatures() throws {
        let signatures = Set(presentation.signatureParts), root = try relationships("")
        removeRelationships("", root, to: signatures); try saveRelationships("", root)
        for path in signatures { removePart(path) }
    }
    /// マクロのパーツを、値に合わせて加え、置き換え、取り除く。
    func updateMacros(main: String, rels: MarkupNode, original: Asset?) throws {
        guard presentation.macroProject != original else { return }
        // マクロの署名は、マクロのパーツから参照される。
        let old = Set(parts.keys.filter(PPTXReader.isMacroProject))
        for path in old {
            for node in try relationships(path).children where node.attr("TargetMode") != "External" { if let target = node.attr("Target") { removePart(try OPCPackage.resolve(target, from: path)) } }
            removePart(path)
        }
        removeRelationships(main, rels, to: old)
        guard let project = presentation.macroProject else { return }
        guard project.contentType == Self.macroType, let data = try project.suppliedData(), data.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) else { throw SlideError.invalidModel(detail: "マクロにはvbaProject.binのbytesとContent-Typeが必要です") }
        let path = ((main as NSString).deletingLastPathComponent as NSString).appendingPathComponent("vbaProject.bin")
        parts[path] = data; unchanged.remove(path); removedParts.remove(path); overrides[path] = Self.macroType
        try addRelationship(rels, type: Self.macroRelationship, target: "/" + path)
    }
    func create() throws {
        let main = "ppt/presentation.xml", master = "ppt/slideMasters/slideMaster1.xml"
        // 新しいマスターの番号を先に取る。取り込んだマスターとレイアウトは、その後の番号を使う。
        usedMasterIDs = [2_147_483_648]
        let mainRels = try relationships(main); let masterID = try addRelationship(mainRels,type:"slideMaster",target:"/"+master)
        for (i,slide) in presentation.slides.enumerated() { slidePaths[slide.id] = presentation.slideClones[slide.id]?.slidePath ?? "ppt/slides/slide\(i+1).xml" }
        try writeMasters()
        try resolveCloneLinks()
        var list = ""
        for (i,slide) in presentation.slides.enumerated() {
            try OperationCancellation.check()
            let path = slidePaths[slide.id]!
            if let clone = presentation.slideClones[slide.id] {
                if slide != clone.baseline { try patchSlide(slide, original: clone.baseline, path: path, storage: nil, clone: clone) }
            } else { try slideXML(slide,path:path) }
            try writeComments(slide,original:nil,number:String(256+i),strict:false)
            let rid = try addRelationship(mainRels,type:"slide",target:"/"+path); list += "<p:sldId id=\"\(256+i)\" r:id=\"\(rid)\"/>"
        }
        // PowerPoint discovers notes masters through relationships. The optional ID list is omitted.
        for path in overrides.keys.sorted() where overrides[path] == "application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml" { let rid = try addRelationship(mainRels,type:"notesMaster",target:"/"+path); _ = rid }
        let defaults = (1...9).map { "<a:lvl\($0)pPr><a:defRPr sz=\"1800\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill><a:latin typeface=\"+mn-lt\"/><a:ea typeface=\"+mn-ea\"/><a:cs typeface=\"+mn-cs\"/></a:defRPr></a:lvl\($0)pPr>" }.joined()
        put(main,PPTXXML.envelope("presentation","<p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"\(masterID)\"/></p:sldMasterIdLst><p:sldIdLst>\(list)</p:sldIdLst><p:sldSz cx=\"\(PPTXXML.emu(presentation.size.width))\" cy=\"\(PPTXXML.emu(presentation.size.height))\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/><p:defaultTextStyle>\(defaults)</p:defaultTextStyle>"),type:Self.mainTypes[format])
        try saveCommentAuthors(mainRels,strict:false)
        try updateMacros(main:main,rels:mainRels,original:nil)
        let mainNode = try parse(main); mainNode.set("firstSlideNum",presentation.firstSlideNumber.map(String.init)); try registerClonedMasters(mainNode, rels: mainRels, strict: false); put(main, mainNode.xml)
        try saveRelationships(main,mainRels)
        put("docProps/core.xml",try PPTXXML.core(presentation.metadata),type:"application/vnd.openxmlformats-package.core-properties+xml")
        let rootRels = try relationships(""); try addRelationship(rootRels,type:"officeDocument",target:"/"+main); try addRelationship(rootRels,type:NS.rels+"/metadata/core-properties",target:"/docProps/core.xml"); try saveRelationships("",rootRels)
        try contentTypes()
    }
    func edit(_ storage: Preservation) throws {
        let main = try parse(storage.mainPart), strict = main.namespace == NS.strictP
        let mainRels = try relationships(storage.mainPart)
        if presentation.removesSignatures { try removeSignatures() }
        let original = Dictionary(uniqueKeysWithValues:storage.originalSlides.map { ($0.id,$0) })
        let removed = Set(storage.originalSlides.map(\.id)).subtracting(presentation.slides.map(\.id))
        // Refuse removing slides referenced by another retained part. Do not leave dangling navigation.
        let removedPaths = Set(removed.compactMap { storage.slidePaths[$0] })
        if !removedPaths.isEmpty {
            let inventory = try graph(storage)
            if let scope = PPTXInventory.ambiguousScopes(inventory, part: nil, owners: removedPaths).first(where: { $0.slideID.map { !removed.contains($0) } ?? true }) {
                throw SlideError.unsafeEdit(detail: "スライド削除に影響する未知参照を判断できません: \(scope.part) \(scope.path)")
            }
            // どこからも参照されないパーツと、削除スライドだけが使うパーツは、一緒に使われなくなる。
            let reached = Set(inventory.references.filter { $0.kind == .relationship }.compactMap(\.targetPart))
            for path in storage.archive.paths where path.hasSuffix(".rels") {
                if let source = PPTXInventory.relationshipSource(path), !source.isEmpty, !reached.contains(source) { releasedSources.insert(source) }
            }
            releasedSources.formUnion(PPTXInventory.owned(by: removedPaths, in: inventory)); releasedSources.insert(storage.mainPart)
            releasedSlides.formUnion(removedPaths)
            warnings.add(.orphanedParts,part:storage.mainPart,element:"sldIdLst",message:"削除スライドの未参照パーツを保全のため残します")
        }
        for slide in presentation.slides where original[slide.id] == nil && presentation.slideClones[slide.id] == nil { slidePaths[slide.id] = unique("ppt/slides","xml"); parts[slidePaths[slide.id]!] = Data() }
        try writeMasters()
        try resolveCloneLinks()
        var usedIDs = Set(storage.originalSlides.map(\.id)), next: UInt32 = 256, list = "", order: [String] = []
        for slide in presentation.slides {
            try OperationCancellation.check()
            let path = slidePaths[slide.id]!
            let id: String
            if let old = original[slide.id] {
                id = slide.id
                if slide != old { try patchSlide(slide,original:old,path:path,storage:storage) }
            } else {
                if let clone = presentation.slideClones[slide.id] {
                    if slide != clone.baseline { try patchSlide(slide, original: clone.baseline, path: path, storage: storage, clone: clone) }
                } else {
                    try slideXML(slide,path:path,strict:strict)
                }
                while usedIDs.contains(String(next)) { next += 1 }; id = String(next); usedIDs.insert(id)
            }
            try writeComments(slide,original:original[slide.id],number:id,strict:strict)
            // 原本の関連は相対パスのこともあるので、解決した場所で探す。
            let existing = mainRels.children.first { $0.attr("Type")?.hasSuffix("/slide") == true && $0.attr("TargetMode") != "External" && $0.attr("Target").flatMap { try? OPCPackage.resolve($0,from:storage.mainPart) } == path }
            let rid = try existing?.attr("Id") ?? addRelationship(mainRels,type:"slide",target:"/"+path,strict:strict)
            list += "<p:sldId id=\"\(id)\" r:id=\"\(rid)\"/>"; order.append(id)
        }
        if presentation.slides.map(\.id) != storage.originalSlides.map(\.id) {
            let node = try MarkupNode.fragment("<p:sldIdLst>\(list)</p:sldIdLst>",strict:strict)
            if main.child("sldIdLst") != nil { main.replace("sldIdLst",with:node) } else { main.insert(node,order:Self.presentationOrder) }
            if let sections = main.descendants("sectionLst",ns:Self.sectionNamespace).first { Self.updateSections(sections,slides:order) }
            mainRels.content.removeAll { item in guard case .node(let n) = item, let target = n.attr("Target"), n.attr("Type")?.hasSuffix("/slide") == true else { return false }; return (try? OPCPackage.resolve(target,from:storage.mainPart)).map { removedPaths.contains($0) } ?? false }
        }
        if presentation.size != storage.originalSize, let size = main.child("sldSz") { size.set("cx",PPTXXML.emu(presentation.size.width)); size.set("cy",PPTXXML.emu(presentation.size.height)) }
        main.set("firstSlideNum",presentation.firstSlideNumber.map(String.init))
        // Register one notes master relationship; keep any original optional ID list unchanged.
        try registerClonedMasters(main, rels: mainRels, strict: strict)
        for path in overrides.keys.sorted() where overrides[path] == "application/vnd.openxmlformats-officedocument.presentationml.notesMaster+xml" {
            try addRelationship(mainRels,type:"notesMaster",target:"/"+path,strict:strict)
        }
        try saveCommentAuthors(mainRels,strict:strict)
        try updateMacros(main:storage.mainPart,rels:mainRels,original:storage.originalMacroProject)
        if presentation.sourceFormat != format { overrides[storage.mainPart] = Self.mainTypes[format] }
        try saveRelationships(storage.mainPart,mainRels)
        if try parse(storage.mainPart).xml != main.xml { put(storage.mainPart,main.xml) }
        if presentation.metadata != storage.originalMetadata { try patchMetadata(storage) }
        if !overrides.isEmpty || !removedParts.isEmpty { try contentTypes() }
    }
    static let sectionNamespace = "http://schemas.microsoft.com/office/powerpoint/2010/main"
    /// セクションは、連続したスライドの範囲である。並びを変えたスライドと新しいスライドは、直前のスライドのセクションへ入れる。
    static func updateSections(_ list: MarkupNode, slides: [String]) {
        let sections = list.children.filter { $0.name == "section" && $0.namespace == sectionNamespace }
        guard !sections.isEmpty else { return }
        var home: [String: Int] = [:], entries: [String: MarkupNode] = [:]
        for (index, section) in sections.enumerated() { for entry in section.descendants("sldId", ns: sectionNamespace) { if let id = entry.attr("id") { home[id] = index; entries[id] = entry } } }
        // 元のセクションの順を保てる、最も長い並びを残す。
        let known = slides.filter { home[$0] != nil }; var best = [Int](repeating: 1, count: known.count), previous = [Int?](repeating: nil, count: known.count)
        for i in known.indices { for j in 0..<i where home[known[j]]! <= home[known[i]]! && best[j] + 1 > best[i] { best[i] = best[j] + 1; previous[i] = j } }
        var kept: Set<String> = [], cursor = best.indices.max { best[$0] < best[$1] }
        while let index = cursor { kept.insert(known[index]); cursor = previous[index] }
        var members = [[MarkupNode]](repeating: [], count: sections.count), current = 0
        for slide in slides {
            if kept.contains(slide) { current = home[slide]! }
            members[current].append(entries[slide] ?? { let entry = MarkupNode(name: "sldId", namespace: sectionNamespace, qualifiedName: "p14:sldId", namespaces: ["p14": sectionNamespace]); entry.set("id", slide); return entry }())
        }
        for (section, entries) in zip(sections, members) {
            let holder: MarkupNode
            if let existing = section.children.first(where: { $0.name == "sldIdLst" && $0.namespace == sectionNamespace }) { holder = existing }
            else { holder = .init(name: "sldIdLst", namespace: sectionNamespace, qualifiedName: "p14:sldIdLst", namespaces: ["p14": sectionNamespace]); section.content.insert(.node(holder), at: 0) }
            holder.content = entries.map(MarkupNode.Content.node)
        }
    }
    func patchMetadata(_ storage: Preservation) throws {
        let package = try OPCPackage(storage.data,limits:storage.limits)
        let path = try package.relationships(from:"").values.first { $0.type == "core-properties" }?.path
        if let path {
            let node = try parse(path)
            // 読めない値を消さないように、変えた項目だけを書く。
            for property in CoreProperty.all {
                let value = try property.value(presentation.metadata)
                guard value != (try property.value(storage.originalMetadata)) else { continue }
                let existing = node.children.first { $0.name == property.name && $0.namespace == property.namespace }
                if let value {
                    let new = try MarkupNode.parse(Data("<ss \(CoreProperty.namespaces)>\(property.xml(value))</ss>".utf8), part: path, limits: .init()).children[0]
                    if let existing { existing.content = new.content } else { node.content.append(.node(new)) }
                } else { node.content.removeAll { if case .node(let child) = $0 { child === existing } else { false } } }
            }
            put(path,node.xml)
        } else {
            let new = unique("docProps","xml"); put(new,try PPTXXML.core(presentation.metadata),type:"application/vnd.openxmlformats-package.core-properties+xml")
            let root = try relationships(""); try addRelationship(root,type:NS.rels+"/metadata/core-properties",target:"/"+new); try saveRelationships("",root)
        }
    }
    func patchSlide(_ slide: Slide, original: Slide, path: String, storage: Preservation?, clone: SlideClone? = nil) throws {
        let root = try parse(path), editor = try PartEditor(self,path:path,root:root,slideID:slide.id), strict = editor.strict
        if slide.layoutID != original.layoutID {
            guard let relation = editor.rels.children.first(where: { $0.attr("Type")?.hasSuffix("/slideLayout") == true }) else { throw SlideError.unsafeEdit(detail: "スライドのレイアウトの参照がありません") }
            relation.set("Target",OPCPackage.uri(for:"/" + (try layoutPath(of:slide))))
        }
        if slide.isHidden != original.isHidden { root.set("show",slide.isHidden ? "0" : nil) }
        if slide.showsMasterShapes != original.showsMasterShapes { root.set("showMasterSp",slide.showsMasterShapes.map(PPTXXML.flag)) }
        editor.inheritance = presentation.inheritance(of:slide)
        try patchCommon(root,editor:editor,name:(original.name,slide.name),background:(original.background,slide.background),elements:(original.elements,slide.elements),clone:clone,rewritesTiming:TimingEditor.isAffected(old:original,new:slide))
        shapeNumbers[slide.id] = editor.written
        try patchTransition(root,from:original.transition,to:slide.transition,editor:editor)
        try TimingEditor(editor,old:original,new:slide,slideSize:presentation.size).update(root)
        if slide.elements != original.elements { warnDetached(slide,original:original,path:path) }
        if slide.notes != original.notes {
            if clone?.notesOmitted ?? storage?.notesOmitted ?? false { throw SlideError.unsafeEdit(detail: "ノート省略で読んだ文書のノートを編集できません") }
            if let notePath = clone?.notesPath ?? storage?.notesPaths[slide.id] {
                let notesRoot = try parse(notePath), notes = try PartEditor(self,path:notePath,root:notesRoot,slideID:slide.id)
                let bodyShapes = notesRoot.child("cSld")?.child("spTree")?.named("sp").filter { let type = $0.child("nvSpPr")?.child("nvPr")?.child("ph")?.attr("type"); return type == nil || type == "body" } ?? []
                guard bodyShapes.count == 1, let shape = bodyShapes.first else { throw SlideError.unsafeEdit(detail: "複数のノート領域は編集できません") }
                if let body = shape.child("txBody") { try notes.text().patch(body,from:original.notes ?? .init(),to:slide.notes ?? .init()) }
                else { shape.insert(try notes.text().make(slide.notes ?? .init(),p:true),order:["nvSpPr","spPr","style","txBody","extLst"]) }
                put(notePath,notesRoot.xml); try saveRelationships(notePath,notes.rels)
            } else if let notes = slide.notes {
                let notePath = try newNotes(notes,slidePath:path,strict:strict); try addRelationship(editor.rels,type:"notesSlide",target:"/"+notePath,strict:strict)
            }
        }
        // 中のパーツだけが変わったときは、スライドのbytesを残す。
        if try parse(path).xml != root.xml { put(path,root.xml) }
        try saveRelationships(path,editor.rels)
    }
}
