import Foundation
import SlideCore

/// 一枚のページに、モデルの変更だけを当てる。
final class ODPPageEditor {
    let session: ODPEditSession
    let index: Int
    let page: MarkupNode
    let old: Slide
    let new: Slide
    let trace = ODPTrace()
    var context: ODPWritingContext { session.context }
    var styles: ODPStyleEditor { session.styles }
    private var oldElements: [String: Element] = [:]
    private var links: (old: ([String: String], [String: Element]), new: ([String: String], [String: Element])) = (([:], [:]), ([:], [:]))

    init(_ session: ODPEditSession, index: Int, page: MarkupNode, old: Slide, new: Slide) throws {
        self.session = session; self.index = index; self.page = page; self.old = old; self.new = new
        let parser = session.document.parser(slideID: old.id, options: session.document.options); parser.trace = trace
        _ = try parser.read(page, descriptor: session.document.descriptors[index])
        for (id, node) in trace.elements { if let name = Self.identifier(node) { context.identifiers[id] = name } }
        func collect(_ element: Element) { oldElements[element.id] = element; element.absoluteChildren.forEach(collect) }
        old.elements.forEach(collect)
        context.identify(old.elements); links.old = (context.shapeIDs, context.connectionTargets)
        context.identify(new.elements); links.new = (context.shapeIDs, context.connectionTargets)
    }
    static func identifier(_ node: MarkupNode) -> String? { node.odf("http://www.w3.org/XML/1998/namespace", "id") ?? node.odf(ODF.draw, "id") }

    /// 継承した値も重ねた、元の要素の文字の書式。二段目からの段落を書くときに使う。
    private lazy var resolved: [String: Element] = {
        guard let page = try? session.document.decode(index, options: session.document.options, resolves: true) else { return [:] }
        var conversion = session.document.conversion, result: [String: Element] = [:]
        guard let slide = try? conversion.slide(page.result.slide) else { return [:] }
        func collect(_ element: Element) { result[element.id] = element; element.children.forEach(collect) }
        slide.elements.forEach(collect); return result
    }()
    func levels(_ id: String) -> [TextLevelStyle] { if case .shape(let shape)? = resolved[id]?.content { shape.text?.levelStyles ?? [] } else { [] } }
    func levels(_ id: String, row: Int, column: Int) -> [TextLevelStyle] { if case .table(let table)? = resolved[id]?.content, table.rows.indices.contains(row), table.rows[row].indices.contains(column) { table.rows[row][column].text.levelStyles } else { [] } }

    // MARK: 前後の比較

    /// 警告を残さずに書き出す。
    func quietly<T>(_ body: () throws -> T) rethrows -> T {
        let warnings = context.warnings; context.warnings = .init(stage: .write); defer { context.warnings = warnings }
        return try body()
    }
    /// 元の値と新しい値を同じ規則で書き出す。元からある損失は、新しい損失に数えない。
    func pair<T>(_ before: () throws -> T, _ after: () throws -> T) throws -> (old: T, new: T) {
        func key(_ warning: SlideDiagnostic) -> [String] { [warning.message, warning.location.sourceElement, warning.feature.map { "\($0)" } ?? ""] }
        let warnings = context.warnings
        defer { context.warnings = warnings; (context.shapeIDs, context.connectionTargets) = links.new }
        context.warnings = .init(stage: .write); (context.shapeIDs, context.connectionTargets) = links.old
        let first = try before(), known = Set(context.warnings.result.map(key))
        context.warnings = .init(stage: .write); (context.shapeIDs, context.connectionTargets) = links.new
        let second = try after()
        for warning in context.warnings.result where !known.contains(key(warning)) { warnings.add(warning) }
        return (first, second)
    }
    /// `attribute`の指す書式に、違いだけを当てる。
    func restyle(_ node: MarkupNode, _ attribute: String, family: String, from old: ODFNode?, to new: ODFNode?, inherited: String? = nil) {
        guard old != new else { return }
        node.setODF(attribute, styles.name(node.value(attribute) ?? inherited, family: family, from: old, to: new))
    }
    private func lossCount() -> Int { context.warnings.result.reduce(0) { $0 + $1.count } }
    func unsafe(_ message: String, _ element: String) -> SlideError { .unsafeEdit(detail: "\(message): \(element)") }

    // MARK: ページ

    func edit() throws {
        guard old.layoutID == new.layoutID else { throw SlideError.unsafeEdit(detail: "ODPのスライドのレイアウトは変えられません") }
        let before = page.xml, losses = lossCount()
        if old.name != new.name { page.setODF("draw:name", new.name.isEmpty ? nil : context.pageNames[new.id]) }
        let style = try pair({ try context.pageStyle(old, isNew: false) }, { try context.pageStyle(new, isNew: false) })
        restyle(page, "draw:style-name", family: "drawing-page", from: style.old, to: style.new)
        try editTiming()
        try editElements()
        try editComments()
        try editNotes()
        // 要素ごとの確認は、要素を書くときに済んでいる。
        if old.elements == new.elements, page.xml == before, lossCount() == losses { throw unsafe("この変更はODPに書けません", new.id) }
    }
    private static func isTime(_ node: MarkupNode) -> Bool { node.namespace == ODF.anim || node.matches("presentation:animations") }
    private func editTiming() throws {
        let isCleared = !old.animations.isEmpty && new.animations.isEmpty
        guard old.animations == new.animations || isCleared else { throw unsafe("ODPのアニメーションは、すべて消すことだけができます", new.id) }
        if isCleared { page.remove(where: Self.isTime) }
        let timing = try quietly { (try context.transitionTiming(old), try context.transitionTiming(new)) }
        guard timing.0 != timing.1 || isCleared && !timing.1.isEmpty else { return }
        /// 切り替えの指定だけを除く。
        func strip(_ node: MarkupNode) {
            for child in node.children { strip(child) }
            node.remove { $0.matches("anim:transitionFilter") && $0.odf(ODF.smil, "targetElement") == nil || $0.matches("anim:par") && $0.children.isEmpty }
        }
        for node in page.children where Self.isTime(node) { strip(node) }
        page.remove { $0.matches("anim:par") && $0.children.isEmpty }
        guard !timing.1.isEmpty else { return }
        let start = ODFNode("anim:par", ["smil:begin": "0s"], timing.1).markup
        if let root = page.children.first(where: { $0.matches("anim:par") && $0.odf(ODF.presentation, "node-type") == "timing-root" }) { root.content.insert(.node(start), at: 0) }
        else { page.insert([ODFNode("anim:par", ["presentation:node-type": "timing-root"]).markup], before: { $0.matches("presentation:notes") }); page.children.first { $0.matches("anim:par") && $0.children.isEmpty }?.content = [.node(start)] }
    }
    private func editElements() throws {
        func ids(_ elements: [Element]) -> Set<String> { elements.reduce(into: []) { $0.insert($1.id); $0.formUnion(ids($1.children)) } }
        let present = ids(new.elements), gone = ids(old.elements).subtracting(present)
        func check(_ element: Element) throws {
            if case .connector(let connector) = element.content { for end in [connector.start, connector.end] { switch end { case .edge(_, let id), .site(_, let id): guard present.contains(id) else { throw SlideError.invalidModel(detail: "接続先の要素がありません: \(id)") }; case .point: break } } }
            try element.children.forEach(check)
        }
        try new.elements.forEach(check)
        if !gone.isEmpty {
            var targets: Set<String> = []
            for node in page.children where Self.isTime(node) { node.walk { for (key, value) in $0.attributes where key.hasSuffix("|targetElement") || key.hasSuffix("|shape-id") { targets.insert(value) } } }
            for id in gone.sorted() where trace.elements[id].flatMap(Self.identifier).map(targets.contains) ?? false { throw unsafe("動きの付いた要素は消せません。先にアニメーションを消してください", id) }
            var refers = false
            for id in gone { trace.elements[id]?.walk { node in if let href = node.odf(ODF.xlink, "href"), !href.isEmpty, !href.hasPrefix("#"), !href.contains(":") { refers = true } } }
            if refers { context.warnings.add(.orphanedParts, part: "content.xml", element: "page", message: "削除した要素の未参照パーツを保全のため残します", slideID: new.id) }
        }
        try editList(page, old: old.elements, new: new.elements)
        // 新しくつないだ相手に、名前と接続点を付ける。
        for (id, name) in context.shapeIDs.sorted(by: { $0.key < $1.key }) {
            guard let node = output[id] ?? trace.elements[id], let target = context.connectionTargets[id] else { continue }
            if node.odf("http://www.w3.org/XML/1998/namespace", "id") == nil { node.setODF("xml:id", name) }; if node.odf(ODF.draw, "id") == nil { node.setODF("draw:id", name) }
            if ODPWritingContext.ownSites(target) != nil, let geometry = node.child("enhanced-geometry", ns: ODF.draw), geometry.value("draw:glue-points") == nil, case .shape(let shape) = target.content {
                geometry.setODF("draw:glue-points", try quietly { try context.geometry(shape.geometry, of: target)["draw:glue-points"] })
            }
        }
        for id in ConnectionMap(new.elements).detached.subtracting(ConnectionMap(old.elements).detached).sorted() {
            context.warnings.add(.connectorDetached, part: "content.xml", element: "connector", message: "接続線の端点が接続先の図形から離れています", feature: "GEO-005", slideID: new.id, elementID: id)
        }
    }
    /// 書き出した要素。IDから引く。
    private var output: [String: MarkupNode] = [:]
    /// 並びの中の要素だけを差し替える。ほかの子の位置は変えない。
    private func editList(_ container: MarkupNode, old: [Element], new: [Element]) throws {
        let nodes = try new.map { element -> MarkupNode in
            let node = try oldElements[element.id].flatMap { previous in try trace.elements[element.id].map { try edited($0, old: previous, new: element) } } ?? generated(element)
            output[element.id] = node; return node
        }
        let slots = Set(old.compactMap { trace.elements[$0.id].map(ObjectIdentifier.init) }), isSlot = { (node: MarkupNode) in slots.contains(ObjectIdentifier(node)) }
        if old.map(\.id) == new.map(\.id) {
            var next = 0
            container.content = container.content.map { item in if case .node(let node) = item, isSlot(node) { defer { next += 1 }; return .node(nodes[next]) } else { return item } }
            return
        }
        let start = container.index(where: isSlot); container.remove(where: isSlot)
        if let start { container.content.insert(contentsOf: nodes.map(MarkupNode.Content.node), at: min(start, container.content.count)) }
        else { container.insert(nodes) { node in Self.isTime(node) || node.matches("presentation:notes") || node.matches("office:annotation") } }
    }
    private func generated(_ element: Element, replacing node: MarkupNode? = nil) throws -> MarkupNode {
        let result = try context.node(element, inheritance: nil, base: .inlined).markup
        if let name = node.flatMap(Self.identifier) { result.setODF("xml:id", name); result.setODF("draw:id", name) }
        func record(_ element: Element, _ node: MarkupNode) {
            output[element.id] = node
            for (child, node) in zip(element.children, node.children.filter { $0.namespace == ODF.draw }) { record(child, node) }
        }
        record(element, result); return result
    }

    // MARK: 要素

    private static func kind(_ element: Element) -> Int {
        switch element.content { case .shape: ODPWritingContext.equationRuns(element) == nil ? 0 : 1; case .connector: 2; case .image: 3; case .table: 4; case .chart: 5; case .media: 6; case .group: 7; case .model3D: 8; case .diagram: 9; case .opaque: 10 }
    }
    /// 画像の上下反転は、回転と左右反転で書く。
    private static func written(_ element: Element) -> Element {
        var element = element
        if case .image = element.content, element.isFlippedVertically { element.isFlippedVertically = false; element.isFlippedHorizontally.toggle(); element.rotation += 180 }
        return element
    }
    private func edited(_ original: MarkupNode, old: Element, new: Element) throws -> MarkupNode {
        guard old != new else { return original }
        try OperationCancellation.check()
        guard Self.kind(old) == Self.kind(new) else { return try generated(new, replacing: original) }
        if Self.kind(new) == 1, case .shape(let a) = old.content, case .shape(let b) = new.content, a.text?.paragraphs != b.text?.paragraphs { return try generated(new, replacing: original) }
        let before = original.xml, losses = lossCount()
        var node = original.shallow(), hasNewObject = false
        let a = Self.written(old), b = Self.written(new), isShape = !(node.name == "frame" || node.name == "g")
        // 名前・説明・リンク
        if a.name != b.name { node.setODF("draw:name", b.name.isEmpty ? nil : b.name) }
        if a.isHidden != b.isHidden { node.setODF("drawooo:display", b.isHidden ? "none" : nil) }
        func add(_ created: [MarkupNode], after names: [String]) {
            let position = isShape || node.name == "g" ? (node.content.lastIndex { if case .node(let n) = $0 { names.contains { n.matches($0) } } else { false } }.map { $0 + 1 } ?? 0) : node.content.count
            node.content.insert(contentsOf: created.map(MarkupNode.Content.node), at: position)
        }
        if a.alternativeText != b.alternativeText { node.remove { $0.matches("svg:desc") }; add(context.description(b).map(\.markup), after: ["svg:title"]) }
        if a.link != b.link { node.remove { $0.matches("office:event-listeners") }; add(try context.listeners(b).map(\.markup), after: ["svg:title", "svg:desc"]) }
        if a.placeholder != b.placeholder { node.setODF("presentation:class", ODPWritingContext.frameClass(b)) }
        if a.scene3D != b.scene3D || a.shape3D != b.shape3D { context.lose("GEO-012", "立体の書式は残りません", element: b.id) }
        // 書式
        switch b.content {
        case .table: guard a.fill == b.fill, a.stroke == b.stroke, a.effects == b.effects else { throw unsafe("表の塗りと線はセルに指定します", b.id) }
        case .chart: guard a.fill == b.fill else { throw unsafe("チャートの要素の塗りの保存は未対応です", b.id) }
        case .group: guard a.fill == b.fill, a.stroke == b.stroke else { throw unsafe("グループには塗りと線を指定できません", b.id) }
        default: break
        }
        if case .group = b.content { if a.effects != b.effects { context.lose("PNT-009", "グループ全体の効果は残りません", element: b.id) } }
        else {
            let style = try pair({ try context.ownStyle(a) }, { try context.ownStyle(b) }), isPresentation = node.value("presentation:style-name") != nil
            restyle(node, isPresentation ? "presentation:style-name" : "draw:style-name", family: isPresentation ? "presentation" : "graphic", from: style.old, to: style.new)
            if a.fill != b.fill, let name = node.value("draw:text-style-name") { node.setODF("draw:text-style-name", styles.withoutFill(name)) }
        }
        // 位置と中身
        switch (a.content, b.content) {
        case (.shape(let x), .shape(let y)):
            try place(node, a, b)
            if Self.kind(b) == 0 { node = try shape(node, original: original, x, y, old: a, new: b) }
        case (.connector, .connector): node = try connector(node, old: a, new: b)
        case (.image(let x), .image(let y)):
            try place(node, a, b)
            if x.asset != y.asset || x.vector != y.vector || x.mask != y.mask { try replaceImages(node, with: context.content(y, of: b)) }
        case (.table(let x), .table(let y)):
            try place(node, a, b)
            if x != y {
                guard let table = original.child("table", ns: ODF.table) else { throw unsafe("表の位置を特定できません", b.id) }
                let result = try self.table(table, old: x, new: y, element: b)
                node = node.replacing([ObjectIdentifier(table): [result]]); dropPreview(node)
            }
        case (.chart(let x), .chart(let y)):
            try place(node, a, b)
            if x != y || a.frame?.size != b.frame?.size { hasNewObject = try chart(original, old: x, new: y, a, b); if hasNewObject { dropPreview(node) } }
        case (.media(let x), .media(let y)): try place(node, a, b); if x != y { node = try media(node, old: x, new: y, a, b) }
        case (.group, .group): try editList(node, old: a.absoluteChildren, new: b.absoluteChildren)
        default:
            // 中身を解釈しない要素は、位置と共通の属性だけを変える。
            guard a.content == b.content else { throw unsafe("解釈していない要素の中身は変えられません", b.id) }
            try place(node, a, b)
        }
        if node.xml == before, !hasNewObject, lossCount() == losses, !Self.isTiny(old, new) { throw unsafe("この変更はODPに書けません", new.id) }
        return node
    }
    /// 書き出しの桁に現れない位置の違い。
    private static func isTiny(_ a: Element, _ b: Element) -> Bool {
        guard let x = a.frame, let y = b.frame, abs(x.x - y.x) + abs(x.y - y.y) + abs(x.width - y.width) + abs(x.height - y.height) + abs(a.rotation - b.rotation) < 1e-4 else { return false }
        var a = a; a.frame = b.frame; a.rotation = b.rotation
        if case .group = a.content { return true }
        return a == b
    }
    private func place(_ node: MarkupNode, _ a: Element, _ b: Element) throws {
        let hasNewFlip = a.isFlippedHorizontally != b.isFlippedHorizontally || a.isFlippedVertically != b.isFlippedVertically
        guard a.frame != b.frame || a.rotation != b.rotation || ODPWritingContext.turnsBackwards(a) != ODPWritingContext.turnsBackwards(b) else { return }
        if node.value("presentation:class") != nil { node.setODF("presentation:user-transformed", "true") }
        if let x = a.frame, let y = b.frame, a.rotation == b.rotation, !hasNewFlip, node.value("draw:transform") == nil {
            for (key, from, to) in [("svg:x", x.x, y.x), ("svg:y", x.y, y.y), ("svg:width", x.width, y.width), ("svg:height", x.height, y.height)] where from != to {
                node.setODF(key, try ODFValue.points(to))
            }
            return
        }
        let values = try context.placement(b)
        for key in ["svg:x", "svg:y", "svg:width", "svg:height", "draw:transform"] { node.setODF(key, values[key]) }
        // 行列に入っていた反転も、図形の属性に書き直す。
        if let geometry = node.child("enhanced-geometry", ns: ODF.draw), case .shape = b.content { node.content = node.replacing([ObjectIdentifier(geometry): [mirrored(geometry, b)]]).content }
    }
    private func mirrored(_ geometry: MarkupNode, _ element: Element) -> MarkupNode {
        let result = geometry.shallow()
        result.setODF("draw:mirror-horizontal", element.isFlippedHorizontally ? "true" : nil); result.setODF("draw:mirror-vertical", element.isFlippedVertically ? "true" : nil); return result
    }
    private func replaceImages(_ node: MarkupNode, with images: [ODFNode]) {
        let position = node.index { $0.matches("draw:image") } ?? 0
        node.remove { $0.matches("draw:image") }; node.content.insert(contentsOf: images.map { .node($0.markup) }, at: min(position, node.content.count))
    }
    /// 中身が変わると古くなる、代わりの画像を外す。
    private func dropPreview(_ node: MarkupNode) {
        for image in node.children(ODF.draw, "image") {
            guard let href = image.odf(ODF.xlink, "href") else { continue }
            let path = (href.hasPrefix("./") ? String(href.dropFirst(2)) : href).removingPercentEncoding ?? href
            if path.hasPrefix("ObjectReplacements/") || path.hasPrefix("Pictures/TablePreview"), context.existingParts.contains(path) { session.removed.insert(path) }
        }
        node.remove { $0.matches("draw:image") }
    }

    private func shape(_ node: MarkupNode, original: MarkupNode, _ x: Shape, _ y: Shape, old: Element, new: Element) throws -> MarkupNode {
        var node = node
        let box = node.children.first { $0.matches("draw:text-box") }, container = box ?? original
        if x.text != y.text {
            let isOutline = (box != nil || original.matches("draw:custom-shape")) && original.value("presentation:class") == "outline"
            let content = try text(container, old: x.text, new: y.text, isOutline: isOutline, levels: { self.levels(old.id) }, element: new.id)
            // 名前や説明の変更は`node`にあるので、文字の部分だけを移す。
            if let box { let copy = box.shallow(); copy.content = content; node = node.replacing([ObjectIdentifier(box): [copy]]) } else { move(text: content, into: node) }
            if !(y.text?.plainText.isEmpty ?? true) { node.setODF("presentation:placeholder", nil) }
        }
        let hasNewFlip = old.isFlippedHorizontally != new.isFlippedHorizontally || old.isFlippedVertically != new.isFlippedVertically
        let geometry = node.child("enhanced-geometry", ns: ODF.draw)
        if x.geometry == y.geometry, !hasNewFlip {
            guard x.isTextBox == y.isTextBox else { throw unsafe("文字枠と図形の切り替えはODPに書けません", new.id) }
            // 自分で書いた形は、大きさに合わせて作り直す。
            if let geometry, old.frame?.size != new.frame?.size, let previous = try? quietly({ try context.geometry(x.geometry, of: old) }), ODFNode(geometry) == previous {
                node = node.replacing([ObjectIdentifier(geometry): [try context.geometry(y.geometry, of: new).markup]])
            }
            return node
        }
        if let geometry, node.name == "custom-shape" { return node.replacing([ObjectIdentifier(geometry): [x.geometry == y.geometry ? mirrored(geometry, new) : try context.geometry(y.geometry, of: new).markup]]) }
        // 枠や四角形を、任意の形を持てる図形にする。
        let result = node.shallow(named: "draw:custom-shape")
        for key in ["draw:corner-radius", "svg:rx", "svg:ry", "draw:kind"] { result.setODF(key, nil) }
        if let box = result.children.first(where: { $0.matches("draw:text-box") }) {
            let paragraphs = box.content.filter { if case .node(let n) = $0 { n.namespace == ODF.text } else { false } }
            result.remove { $0 === box }; result.content += paragraphs
        }
        result.content.append(.node(try context.geometry(y.geometry == .inherited ? .rectangle : y.geometry, of: new).markup)); return result
    }
    private static func isText(_ node: MarkupNode) -> Bool { node.namespace == ODF.text && ["p", "h", "list"].contains(node.name) }
    private func move(text content: [MarkupNode.Content], into node: MarkupNode) {
        let paragraphs = content.filter { if case .node(let n) = $0 { Self.isText(n) } else { false } }
        let position = node.index(where: Self.isText); node.remove(where: Self.isText)
        node.content.insert(contentsOf: paragraphs, at: min(position ?? node.index { $0.matches("draw:enhanced-geometry") } ?? node.content.count, node.content.count))
    }
    private func connector(_ node: MarkupNode, old: Element, new: Element) throws -> MarkupNode {
        let ends = try pair({ try context.node(old, inheritance: nil, base: .inlined) }, { try context.node(new, inheritance: nil, base: .inlined) })
        let ignored: Set<String> = ["draw:style-name", "draw:name", "drawooo:display", "xml:id", "draw:id"]
        let keys = Set(ends.old.attributes.keys).union(ends.new.attributes.keys).subtracting(ignored).filter { ends.old[$0] != ends.new[$0] }
        guard !keys.isEmpty else { return node }
        let result = node.shallow(named: node.name == "line" && ends.new.name == "draw:connector" ? "draw:connector" : nil)
        for key in keys { result.setODF(key, ends.new[key]) }
        // 元の道筋は、端点が変わると合わない。
        for key in ["svg:d", "svg:viewBox", "draw:line-skew"] { result.setODF(key, nil) }
        return result
    }
    private func media(_ node: MarkupNode, old: Media, new: Media, _ a: Element, _ b: Element) throws -> MarkupNode {
        guard let plugin = node.child("plugin", ns: ODF.draw) else { throw unsafe("メディアの位置を特定できません", b.id) }
        let parts = try pair({ try context.media(old, of: a) }, { try context.media(new, of: b) }), copy = plugin.shallow()
        for key in Set(parts.old[0].attributes.keys).union(parts.new[0].attributes.keys) where parts.old[0][key] != parts.new[0][key] { copy.setODF(key, parts.new[0][key]) }
        let previous = Dictionary(parts.old[0].children.map { ($0["draw:name"] ?? "", $0["draw:value"]) }, uniquingKeysWith: { a, _ in a })
        for parameter in parts.new[0].children where previous[parameter["draw:name"] ?? ""] != parameter["draw:value"] {
            copy.remove { $0.matches("draw:param") && $0.value("draw:name") == parameter["draw:name"] }; copy.content.append(.node(parameter.markup))
        }
        let result = node.replacing([ObjectIdentifier(plugin): [copy]])
        if old.poster != new.poster {
            result.remove { $0.matches("draw:image") }
            let position = (result.index { $0.matches("draw:plugin") } ?? -1) + 1; result.content.insert(contentsOf: parts.new.dropFirst().map { .node($0.markup) }, at: position)
        }
        return result
    }

    // MARK: コメントとノート

    private func editComments() throws {
        guard old.comments != new.comments else { return }
        let nodes = page.children(ODF.office, "annotation")
        guard nodes.count == old.comments.count else { throw unsafe("コメントの位置を特定できません", new.id) }
        let generated = try pair({ try old.comments.map(context.comment) }, { try new.comments.map(context.comment) }), pairs = alignment(old.comments, new.comments)
        let results = new.comments.indices.map { j -> MarkupNode in
            guard let i = pairs[j] else { return generated.new[j].markup }
            if old.comments[i] == new.comments[j] { return nodes[i] }
            // モデルにない属性は、元のコメントから引き継ぐ。
            let result = generated.new[j].markup, known = generated.old[i].markup
            for (key, value) in nodes[i].attributes where known.attributes[key] == nil && result.attributes[key] == nil {
                result.attributes[key] = value; let name = nodes[i].attributeNames[key]; result.attributeNames[key] = name
                if let prefix = name?.split(separator: ":").first.map(String.init), let uri = nodes[i].namespaces[prefix] { result.namespaces[prefix] = uri }
            }
            return result
        }
        let position = page.index { $0.matches("office:annotation") }; page.remove { $0.matches("office:annotation") }
        if let position { page.content.insert(contentsOf: results.map(MarkupNode.Content.node), at: min(position, page.content.count)) }
        else { page.insert(results) { Self.isTime($0) || $0.matches("presentation:notes") } }
    }
    private func editNotes() throws {
        guard old.notes != new.notes else { return }
        guard !session.storage.notesOmitted else { throw unsafe("ノートを読まずに開いた文書では、ノートを変えられません", new.id) }
        let node = page.child("notes", ns: ODF.presentation)
        guard let notes = new.notes else {
            guard let node else { return }
            guard node.children.allSatisfy({ $0.matches("draw:page-thumbnail") || $0.matches("draw:frame") && $0.value("presentation:class") == "notes" }) else { throw unsafe("ノートのページにほかの内容があるため、ノートを消せません", new.id) }
            page.remove { $0 === node }; return
        }
        let master = page.value("draw:master-page-name").map { "\($0)-notes" }
        context.notesStyle = master.flatMap { session.document.styles.hasNamed($0, family: "presentation") ? $0 : nil }
        guard let node else { page.content.append(.node(try context.notes(notes, base: .inlined).markup)); return }
        let frames = node.children(ODF.draw, "frame"), known = frames.filter { $0.odf(ODF.presentation, "class") == "notes" }
        let boxes = (known.isEmpty ? frames : known).flatMap { frame in frame.children(ODF.draw, "text-box").map { (frame, $0) } }
        if boxes.isEmpty { node.content += try context.notes(notes, base: .inlined).children.filter { $0.name == "draw:frame" }.map { .node($0.markup) }; return }
        var rest = old.notes ?? .init(); rest.paragraphs = notes.paragraphs
        guard boxes.count == 1, rest == notes else { throw unsafe("ノートの枠の書式は変えられません", new.id) }
        let (frame, box) = boxes[0], copy = box.shallow(), result = frame.shallow()
        copy.content = try text(box, old: old.notes, new: notes, isOutline: false, levels: { [] }, element: "")
        result.content = frame.replacing([ObjectIdentifier(box): [copy]]).content; if !notes.plainText.isEmpty { result.setODF("presentation:placeholder", nil) }
        node.content = node.replacing([ObjectIdentifier(frame): [result]]).content
    }
}
