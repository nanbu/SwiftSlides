import Foundation
import SlideCore

/// 既存のODPを、変えた部分だけ書き換えて保存する。
struct ODPEditor {
    let presentation: Presentation
    let storage: Preservation
    let options: WriteOptions
    init(_ presentation: Presentation, storage: Preservation, options: WriteOptions) { self.presentation = presentation; self.storage = storage; self.options = options }

    private var isUnchanged: Bool {
        let p = presentation
        return !p.removesSignatures && p.snapshot == storage.original
    }
    func write() throws -> WriteResult {
        try OperationCancellation.check()
        if isUnchanged { return .init(data: storage.data, warnings: []) }
        try ModelValidation.presentation(presentation)
        guard presentation.signatureStatus == .unsigned else { throw SlideError.unsafeEdit(detail: "署名付き文書は編集保存できません。removeSignatures()で署名を取り除いてください") }
        guard storage.archive.entries["flat.xml"] == nil else { throw SlideError.unsafeEdit(detail: "Flat ODPは編集保存できません") }
        guard presentation.macroProject == nil else { throw SlideError.unsafeEdit(detail: "ODPにはVBAのマクロを保存できません") }
        guard presentation.masters == storage.originalMasters else { throw SlideError.unsafeEdit(detail: "ODPのマスターとテーマは変えられません") }
        guard !presentation.slides.isEmpty else { throw SlideError.invalidModel(detail: "ODPには、スライドが1枚以上必要です") }
        let session = try ODPEditSession(presentation, storage: storage)
        let data = try session.write(compress: options.compress), warnings = session.context.warnings.result
        try options.checkLosses(warnings)
        return .init(data: data, warnings: warnings)
    }
}

/// 一回の編集で共有する、元の文書と書き出しの状態。
final class ODPEditSession {
    let presentation: Presentation
    let storage: Preservation
    let document: ODPDocument
    let context: ODPWritingContext
    let styles: ODPStyleEditor
    private var content: XMLPatch
    private let pagesContainer: MarkupNode
    private let pageNodes: [MarkupNode]
    /// 中身を書き直したパーツ。
    var patched: [String: Data] = [:]
    var removed: Set<String> = []
    /// 名前を変えたスライド。元の名前から新しい名前を引く。
    private var renames: [String: String] = [:]
    private let indices: [String: Int]

    init(_ presentation: Presentation, storage: Preservation) throws {
        self.presentation = presentation; self.storage = storage
        document = try ODPDocument(storage.data, options: .init(limits: storage.limits, includesNotes: !storage.notesOmitted), archive: storage.archive)
        let bytes = try storage.archive.read("content.xml")
        content = try XMLPatch(bytes, part: "content.xml", limits: storage.limits, pruning: [ODF.draw + "|page"])
        guard let body = content.root.child("body", ns: ODF.office)?.child("presentation", ns: ODF.office) else { throw SlideError.corruptedContainer(detail: "ODP presentation本体がありません") }
        for (prefix, uri) in body.namespaces { if let standard = ODFNode.namespaces[prefix], standard != uri { throw SlideError.unsafeEdit(detail: "接頭辞\(prefix)が別の名前空間を指すため、編集できません") } }
        pagesContainer = body; pageNodes = body.children(ODF.draw, "page")
        context = ODPWritingContext(presentation)
        context.existingParts = Set(storage.archive.paths)
        context.common.taken = document.styles.allNames; context.automatic.taken = document.styles.allNames
        context.isTaken = { bytes.range(of: Data("\"\($0)\"".utf8)) != nil }
        styles = ODPStyleEditor(content.root.child("automatic-styles", ns: ODF.office), names: context.automatic)
        indices = Dictionary(uniqueKeysWithValues: document.descriptors.map { ($0.id, $0.index) })
    }

    private enum Output { case original(Int), node(MarkupNode) }
    func write(compress: Bool) throws -> Data {
        let slides = presentation.slides, old = storage.originalSlides
        context.namePages(slides)
        for slide in slides {
            guard let i = indices[slide.id], old[i].name != slide.name, !old[i].name.isEmpty else { continue }
            renames[old[i].name] = context.pageNames[slide.id]
        }
        try checkReferences()
        for slide in old where context.pageNames[slide.id] == nil { context.removedPageNames[slide.id] = slide.name }
        var outputs: [Output] = [], master = pageNodes[0].odf(ODF.draw, "master-page-name")
        for slide in slides {
            try OperationCancellation.check()
            context.slideID = slide.id
            if let i = indices[slide.id] {
                master = pageNodes[i].odf(ODF.draw, "master-page-name")
                let followsRename = Self.links(slide).contains { id in indices[id].map { renames[old[$0].name] != nil } ?? false }
                guard slide != old[i] || followsRename else { outputs.append(.original(i)); continue }
                let node = try load(i)
                if slide != old[i] { try ODPPageEditor(self, index: i, page: node, old: old[i], new: slide).edit() }
                outputs.append(.node(node))
            } else {
                context.notesStyle = master.map { "\($0)-notes" }.flatMap { document.styles.hasNamed($0, family: "presentation") ? $0 : nil }
                outputs.append(.node(try context.page(slide, inheritance: nil, base: .inlined, masterName: master).markup))
            }
        }
        context.slideID = nil
        // 名前のないページや同じ名前のページへ、新しくリンクしたとき。
        for (position, slide) in slides.enumerated() where context.usedPages.contains(slide.id) {
            guard case .original(let i) = outputs[position], old[i].name != context.pageNames[slide.id] else { continue }
            let node = try load(i); node.setODF("draw:name", context.pageNames[slide.id]); outputs[position] = .node(node)
        }
        for slide in old where !slides.contains(where: { $0.id == slide.id }) {
            guard let i = indices[slide.id] else { continue }
            var refers = false; try load(i).walk { node in if let href = node.odf(ODF.xlink, "href"), !href.isEmpty, !href.hasPrefix("#"), !href.contains(":") { refers = true } }
            if refers { context.warnings.add(.orphanedParts, part: "content.xml", element: "page", message: "削除したスライドの未参照パーツを保全のため残します", slideID: slide.id) }
        }
        try assemble(outputs)
        try editStyles(firstMaster: { () -> String? in if case .original(let i) = outputs[0] { pageNodes[i].odf(ODF.draw, "master-page-name") } else if case .node(let n) = outputs[0] { n.odf(ODF.draw, "master-page-name") } else { nil } }())
        try editMetadata()
        return try package(compress: compress)
    }
    /// 名前を変えたページへのリンクを直した、書き換え用のページ。
    private func load(_ index: Int) throws -> MarkupNode {
        let node = try document.pageIndex.page(document.pages[index], limits: storage.limits, keepsOrder: true)
        if !renames.isEmpty {
            node.walk { node in
                guard let href = node.odf(ODF.xlink, "href"), href.hasPrefix("#") else { return }
                let name = String(href.dropFirst()); if let new = renames[name] ?? name.removingPercentEncoding.flatMap({ renames[$0] }) { node.setODF("xlink:href", "#" + new) }
            }
        }
        return node
    }
    static func links(_ slide: Slide) -> [String] {
        var result: [String] = []
        func add(_ link: Link?) { if case .slide(let id)? = link { result.append(id) } }
        func text(_ body: TextBody?) { for p in body?.paragraphs ?? [] { for r in p.runs { add(r.link) } } }
        func visit(_ element: Element) {
            add(element.link)
            switch element.content { case .shape(let shape): text(shape.text); case .table(let table): for row in table.rows { for cell in row { text(cell.text) } }; default: break }
            element.children.forEach(visit)
        }
        slide.elements.forEach(visit); text(slide.notes); return result
    }
    /// 消したスライドや名前を変えたスライドへの、直せない参照を確かめる。
    private func checkReferences() throws {
        let kept = Set(presentation.slides.map(\.id)), old = storage.originalSlides
        for slide in presentation.slides { for id in Self.links(slide) where !kept.contains(id) && indices[id] != nil { throw SlideError.invalidModel(detail: "リンク先のスライドがありません: \(id)") } }
        let gone = Set(old.filter { !kept.contains($0.id) }.map(\.name)).union(renames.keys)
        guard !gone.isEmpty else { return }
        for settings in pagesContainer.children(ODF.presentation, "settings") {
            var names = [settings.odf(ODF.presentation, "start-page")].compactMap { $0 }
            for show in settings.children { names += (show.odf(ODF.presentation, "pages") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            if let name = names.first(where: gone.contains) { throw SlideError.unsafeEdit(detail: "スライドショーの設定が参照するスライドは、名前の変更や削除ができません: \(name)") }
        }
    }

    // MARK: 組み立て

    private func assemble(_ outputs: [Output]) throws {
        let ranges = document.pages.map(\.range), scope = pagesContainer.namespaces
        func bytes(_ output: Output) -> Data { switch output { case .original(let i): content.slice(ranges[i]); case .node(let node): Data(node.xml(in: scope).utf8) } }
        if presentation.slides.map(\.id) == document.descriptors.map(\.id) {
            for (i, output) in outputs.enumerated() { if case .node = output { content.replace(ranges[i], with: bytes(output)) } }
        } else {
            for (a, b) in zip(ranges, ranges.dropFirst()) where String(decoding: content.slice(a.upperBound..<b.lowerBound), as: UTF8.self).contains(where: { !$0.isWhitespace }) { throw SlideError.unsafeEdit(detail: "ページの間に内容があるため、並びを変えられません") }
            content.replace(ranges[0].lowerBound..<ranges[ranges.count - 1].upperBound, with: outputs.reduce(into: Data()) { $0 += bytes($1) })
        }
        // 使った書式だけを足す。
        var names: Set<String> = []
        func collect(_ node: MarkupNode) { node.walk { for (key, value) in $0.attributes where key.hasSuffix("style-name") { names.insert(value) } } }
        for case .node(let node) in outputs { collect(node) }
        let edited = styles.styles.filter { names.contains($0.name) }.map(\.node), added = context.automatic.nodes.filter { ($0["style:name"]).map(names.contains) ?? false }.map(\.markup)
        try Self.append(edited + added, to: "automatic-styles", before: ["body"], in: &content)
        try editSettings()
        if content.isChanged { patched["content.xml"] = content.data }
        definitions(usedBy: edited + added)
    }
    private func editSettings() throws {
        if !presentation.sections.isEmpty { context.warnings.add(.droppedContent, part: "content.xml", element: "page", message: "セクションはODPに保存できません", feature: "DOC-005") }
        if let print = presentation.printSettings, print != .init() { context.warnings.add(.droppedContent, part: "content.xml", element: "settings", message: "印刷の設定はODPに保存できません", feature: "SHW-007") }
        guard presentation.showSettings != storage.original.showSettings else { return }
        ODPShowSettings.losses(presentation.showSettings, context.warnings)
        if let node = pagesContainer.child("settings", ns: ODF.presentation) {
            let range = try content.ranges([node])[0]; ODPShowSettings.update(node, presentation.showSettings)
            content.replace(range, with: Data(node.xml(in: pagesContainer.namespaces).utf8))
        } else if let settings = ODPShowSettings.node(presentation.showSettings) { try content.append(settings.markup.xml(in: pagesContainer.namespaces), to: pagesContainer) }
    }
    /// 共通の定義のうち、`styles.xml`へ足すもの。
    private var shared: [ODFNode] = []
    private func definitions(usedBy nodes: [MarkupNode]) { shared = Self.definitions(usedBy: nodes, in: context.common) }
    static func definitions(usedBy nodes: [MarkupNode], in styles: ODFStyles) -> [ODFNode] {
        var names: Set<String> = []
        for node in nodes { node.walk { node in for key in ["draw:fill-gradient-name", "draw:fill-image-name", "draw:opacity-name", "draw:stroke-dash", "draw:marker-start", "draw:marker-end"] { if let name = node.value(key) { names.insert(name) } } } }
        return names.sorted().compactMap { styles.definitions[$0] }
    }
    static func append(_ nodes: [MarkupNode], to container: String, before following: [String], in patch: inout XMLPatch) throws {
        guard !nodes.isEmpty else { return }
        if let node = patch.root.child(container, ns: ODF.office) { try patch.append(nodes.map { $0.xml(in: node.namespaces) }.joined(), to: node); return }
        let created = ODFNode("office:\(container)").markup; created.content = nodes.map(MarkupNode.Content.node)
        guard let next = patch.root.children.first(where: { $0.namespace == ODF.office && following.contains($0.name) }) else { try patch.append(created.xml(in: patch.root.namespaces), to: patch.root); return }
        try patch.insert(created.xml(in: patch.root.namespaces), before: next)
    }
    /// 用紙の大きさ・最初の番号と、新しい塗りや線の定義。
    private func editStyles(firstMaster: String?) throws {
        let hasNewSize = presentation.size != storage.originalSize
        let hasNewNumber = presentation.firstSlideNumber != document.styles.layoutValue(master: firstMaster, "style:first-page-number").flatMap(Int.init)
        guard !shared.isEmpty || hasNewSize || hasNewNumber else { return }
        var patch = try XMLPatch(storage.archive.read("styles.xml"), part: "styles.xml", limits: storage.limits)
        try Self.append(shared.map(\.markup), to: "styles", before: ["automatic-styles", "master-styles"], in: &patch)
        if hasNewSize || hasNewNumber {
            let pages = Set(pageNodes.compactMap { $0.odf(ODF.draw, "master-page-name") }), masters = patch.root.child("master-styles", ns: ODF.office)?.children(ODF.style, "master-page") ?? []
            func layouts(_ names: Set<String>) -> Set<String> { Set(masters.filter { $0.odf(ODF.style, "name").map(names.contains) ?? false }.compactMap { $0.odf(ODF.style, "page-layout-name") }) }
            let sized = hasNewSize ? layouts(pages) : [], numbered = hasNewNumber ? layouts(firstMaster.map { [$0] } ?? []) : []
            guard !hasNewSize || !sized.isEmpty, !hasNewNumber || !numbered.isEmpty else { throw SlideError.unsafeEdit(detail: "用紙の書式がないため、スライドの大きさと番号を変えられません") }
            let nodes = (patch.root.child("automatic-styles", ns: ODF.office)?.children(ODF.style, "page-layout") ?? []).filter { sized.union(numbered).contains($0.odf(ODF.style, "name") ?? "") }
            for (node, range) in zip(nodes, try patch.ranges(nodes)) {
                let copy = node.copy, name = node.odf(ODF.style, "name")!, parent = patch.root.child("automatic-styles", ns: ODF.office)!.namespaces
                if copy.child("page-layout-properties", ns: ODF.style) == nil { copy.content.insert(.node(ODFNode("style:page-layout-properties").markup), at: 0) }
                let properties = copy.child("page-layout-properties", ns: ODF.style)!, size = presentation.size
                if sized.contains(name) {
                    properties.setODF("fo:page-width", try ODFValue.points(size.width)); properties.setODF("fo:page-height", try ODFValue.points(size.height))
                    properties.setODF("style:print-orientation", size.width >= size.height ? "landscape" : "portrait")
                }
                if numbered.contains(name) { properties.setODF("style:first-page-number", presentation.firstSlideNumber.map(String.init)) }
                patch.replace(range, with: Data(copy.xml(in: parent).utf8))
            }
        }
        patched["styles.xml"] = patch.data
    }
    private func editMetadata() throws {
        let m = presentation.metadata, old = storage.originalMetadata
        guard m != old else { return }
        guard storage.archive.entries["meta.xml"] != nil else {
            context.parts["meta.xml"] = try ODFNode("office:document-meta", ["office:version": version], [ODFNode("office:meta", [:], ODPWriter.metadata(m, context.warnings))]).document; context.types["meta.xml"] = "text/xml"; return
        }
        var patch = try XMLPatch(storage.archive.read("meta.xml"), part: "meta.xml", limits: storage.limits)
        guard let node = patch.root.child("meta", ns: ODF.office) else { try patch.append(ODFNode("office:meta", [:], ODPWriter.metadata(m, context.warnings)).markup.xml(in: patch.root.namespaces), to: patch.root); patched["meta.xml"] = patch.data; return }
        let range = try patch.ranges([node])[0]
        func set(_ name: String, _ values: [String]) {
            let i = node.index { $0.matches(name) } ?? node.content.count
            node.remove { $0.matches(name) }; node.content.insert(contentsOf: values.map { .node(ODFNode(name, text: $0).markup) }, at: min(i, node.content.count))
        }
        ODPWriter.losses(m, since: old, context.warnings)
        // 読めない値を消さないように、変えた項目だけを書く。作った人と保存した人は、組で意味が決まる。
        let people = ["meta:initial-creator", "dc:creator"], changesPeople = m.creator != old.creator || m.lastModifiedBy != old.lastModifiedBy
        for (new, old) in zip(try ODPWriter.properties(m), try ODPWriter.properties(old)) where people.contains(new.name) ? changesPeople : new.value != old.value {
            set(new.name, new.value.map { [$0] } ?? [])
        }
        if m.customProperties != old.customProperties { try ODPCustomProperties.update(node, to: m.customProperties) }
        patch.replace(range, with: Data(node.xml(in: patch.root.namespaces).utf8)); patched["meta.xml"] = patch.data
    }
    var version: String { content.root.odf(ODF.office, "version") ?? "1.3" }

    private func package(compress: Bool) throws -> Data {
        if presentation.removesSignatures { removed.formUnion(presentation.signatureParts) }
        var parts: [String: Data] = [:], unchanged: Set<String> = []
        for path in storage.archive.paths where !path.hasSuffix("/") && !removed.contains(path) { parts[path] = Data(); unchanged.insert(path) }
        for (path, data) in patched.merging(context.parts, uniquingKeysWith: { $1 }) { parts[path] = data; unchanged.remove(path) }
        parts["mimetype"] = try storage.archive.read("mimetype")
        let added = context.types.keys.filter { storage.archive.entries[$0] == nil }.sorted()
        if !added.isEmpty || !removed.isEmpty {
            var patch = try XMLPatch(storage.archive.read("META-INF/manifest.xml"), part: "META-INF/manifest.xml", limits: storage.limits)
            let root = patch.root, prefix = root.qualifiedName.contains(":") ? String(root.qualifiedName.split(separator: ":")[0]) : "manifest"
            let entries = root.children(ODF.manifest, "file-entry"), stale = entries.filter { $0.odf(ODF.manifest, "full-path").map(removed.contains) ?? false }
            for range in try patch.ranges(stale) { patch.replace(range, with: Data()) }
            let known = Set(entries.compactMap { $0.odf(ODF.manifest, "full-path") })
            let xml = added.filter { !known.contains($0) }.map { path -> String in
                let node = MarkupNode(name: "file-entry", namespace: ODF.manifest, qualifiedName: "\(prefix):file-entry", namespaces: [prefix: ODF.manifest])
                for (key, value) in [("full-path", path), ("media-type", context.types[path]!)] { node.attributes["\(ODF.manifest)|\(key)"] = value; node.attributeNames["\(ODF.manifest)|\(key)"] = "\(prefix):\(key)" }
                return node.xml(in: root.namespaces)
            }.joined()
            try patch.append(xml, to: root)
            parts["META-INF/manifest.xml"] = patch.data; unchanged.remove("META-INF/manifest.xml")
        }
        return try ZIPWriter.write(parts, compress: compress, original: storage.archive, unchanged: unchanged, leading: "mimetype")
    }
}
