import Foundation
import SlideCore

/// 既存の図解の文字を、データと表示用に保存された図形の両方で直す。配置は計算し直さない。
struct DiagramEditor {
    private let editor: PartEditor
    private let writer: PPTXWriter
    private var original: [String: Diagram.Node] = [:], changed: [String: Diagram.Node] = [:]

    static func patch(relationship id: String, from old: Diagram, to new: Diagram, for editor: PartEditor) throws {
        var diagram = DiagramEditor(editor); try diagram.compare(old.nodes, new.nodes); try diagram.apply(id)
    }
    private init(_ editor: PartEditor) { self.editor = editor; writer = editor.writer }

    private mutating func compare(_ old: [Diagram.Node], _ new: [Diagram.Node]) throws {
        guard old.map(\.id) == new.map(\.id) else { throw SlideError.unsafeEdit(detail: "図解の項目の増減と並べ替えは、配置の計算が要るため保存できません") }
        for (before, after) in zip(old, new) {
            original[before.id] = before
            if before.text != after.text { try ModelValidation.text(after.text); try Self.check(after.text, against: before.text); changed[after.id] = after }
            try compare(before.children, after.children)
        }
    }
    /// 表示用の図形には計算済みの書式がある。文字の内容だけを変えられる。
    private static func check(_ new: TextBody, against old: TextBody) throws {
        func plain(_ style: TextStyle) -> TextStyle { var result = style; result.language = nil; return result }
        var before = old, after = new; before.paragraphs = []; after.paragraphs = []
        let runs = old.paragraphs.flatMap(\.runs), styles = (runs.isEmpty ? [.init()] : runs.map { plain($0.style) }) + old.paragraphs.map { plain($0.endTextStyle) }
        let paragraphs = old.paragraphs.isEmpty ? [Paragraph()] : old.paragraphs
        guard before == after, new.paragraphs.allSatisfy({ item in
            paragraphs.contains { $0.style == item.style && plain($0.defaultTextStyle) == plain(item.defaultTextStyle) && plain($0.endTextStyle) == plain(item.endTextStyle) }
                && item.runs.allSatisfy { run in runs.contains(run) || styles.contains(plain(run.style)) && run.link == nil && run.field == nil && run.equation == nil }
        }) else { throw SlideError.unsafeEdit(detail: "図解で変えられるのは文字の内容だけです。書式は変えられません") }
    }

    private func target(_ rels: MarkupNode, _ id: String, from source: String) throws -> String {
        guard let relationship = rels.children.first(where: { $0.attr("Id") == id }), relationship.attr("TargetMode") != "External", let target = relationship.attr("Target") else { throw SlideError.unsafeEdit(detail: "図解のパーツがありません") }
        let path = try OPCPackage.resolve(target, from: source)
        guard writer.referenceCounts[path, default: 0] <= 1 else { throw SlideError.unsafeEdit(detail: "複数の要素が同じ図解を参照しています") }
        return path
    }
    private func apply(_ id: String) throws {
        guard !changed.isEmpty else { return }
        let path = try target(editor.rels, id, from: editor.path), root = try writer.parse(path), strict = root.namespaces.values.contains(NS.strictA) || root.namespace.contains("purl.oclc.org"), rels = try writer.relationships(path)
        func items(_ list: String, _ name: String) -> [MarkupNode] { root.children.first { $0.namespace == root.namespace && $0.name == list }?.children.filter { $0.namespace == root.namespace && $0.name == name } ?? [] }
        let patcher = TextPatcher(xml: .init(strict: strict), link: { _ in throw SlideError.unsafeEdit(detail: "図解の文字にはリンクを付けられません") }, fieldID: { throw SlideError.unsafeEdit(detail: "図解の文字にはフィールドを加えられません") }) { element in
            writer.warnings.add(.droppedContent, part: path, element: element, message: "未対応の行内要素が、段落と一緒に出力から消えます", feature: "OBJ-001", slideID: editor.slideID)
        }
        var placeholders: Set<String> = []
        for point in items("ptLst", "pt") {
            guard let id = point.attr("modelId"), let node = changed[id] else { continue }
            guard let text = point.children.first(where: { $0.namespace == root.namespace && $0.name == "t" }) else { throw SlideError.unsafeEdit(detail: "図解の文字の原本構造がありません") }
            try patcher.patch(text, from: original[id]!.text, to: node.text)
            // 案内の文字ではなくなる。
            if let settings = point.children.first(where: { $0.namespace == root.namespace && $0.name == "prSet" }), ["1", "true"].contains(settings.attr("phldr")) { settings.set("phldr", nil); placeholders.insert(id) }
        }
        if let drawing = try drawing(root, rels: rels, path: path) {
            var shown: [String: [(order: Int, id: String)]] = [:]
            for link in items("cxnLst", "cxn") where link.attr("type") == "presOf" {
                if let source = link.attr("srcId"), let shape = link.attr("destId"), original[source] != nil { shown[shape, default: []].append((link.attr("destOrd").flatMap(Int.init) ?? 0, source)) }
            }
            try patchDrawing(drawing, shown: shown.mapValues { list in list.enumerated().sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }.map(\.element.id) }, placeholders: placeholders)
        }
        writer.put(path, root.xml)
    }
    /// 表示用の図形への関連は、スライドかデータのパーツにある。
    private func drawing(_ root: MarkupNode, rels: MarkupNode, path: String) throws -> String? {
        guard let id = root.descendants("dataModelExt", ns: diagramDrawingNamespace).first.flatMap({ $0.attr("relId") ?? $0.rel("id") }) else { return nil }
        let isOnSlide = editor.rels.children.contains { $0.attr("Id") == id && $0.attr("Type")?.hasSuffix("/diagramDrawing") == true }
        return try isOnSlide ? target(editor.rels, id, from: editor.path) : target(rels, id, from: path)
    }

    // MARK: 表示用の図形

    private func patchDrawing(_ path: String, shown: [String: [String]], placeholders: Set<String>) throws {
        let root = try writer.parse(path)
        func paragraphs(_ text: TextBody) -> [String] { text.paragraphs.isEmpty ? [""] : text.paragraphs.map(\.plainText) }
        for shape in root.descendants("sp", ns: diagramDrawingNamespace) {
            guard let id = shape.attr("modelId"), let items = shown[id], items.contains(where: { changed[$0] != nil }), let body = shape.child("txBody", ns: diagramDrawingNamespace) else { continue }
            let nodes = body.named("p"), texts = nodes.map(Self.plainText), expected = items.flatMap { paragraphs(original[$0]!.text) }
            var result: [MarkupNode] = [], position = 0
            guard texts == expected || items.count == 1 && placeholders.contains(items[0]) && texts == [""] else { throw SlideError.unsafeEdit(detail: "図解のデータと、表示用に保存された図形の文字が対応していません") }
            for item in items {
                let count = items.count == 1 ? nodes.count : paragraphs(original[item]!.text).count, own = Array(nodes[position..<position + count]); position += count
                guard let new = changed[item] else { result += own; continue }
                for (index, text) in (new.text.paragraphs.isEmpty ? [Paragraph()] : new.text.paragraphs).enumerated() {
                    let node = index < own.count ? own[index] : own.last!.copy()
                    if index >= own.count { Self.continueItem(node) }
                    Self.set(node, text); result.append(node)
                }
            }
            let index = body.content.firstIndex { if case .node(let child) = $0 { child === nodes[0] } else { false } }!
            body.remove(["p"]); body.content.insert(contentsOf: result.map(MarkupNode.Content.node), at: min(index, body.content.count))
        }
        writer.put(path, root.xml)
    }
    private static func runs(_ paragraph: MarkupNode) -> [MarkupNode] { paragraph.children.filter { $0.isA && ["r", "fld", "br"].contains($0.name) } }
    private static func plainText(_ paragraph: MarkupNode) -> String { runs(paragraph).map { $0.name == "br" ? "\n" : $0.child("t")?.text ?? "" }.joined() }
    /// 一つの項目の二つ目からの段落には、行頭記号を付けない。PowerPointがデータから描くときと同じ。
    private static func continueItem(_ paragraph: MarkupNode) {
        guard let style = paragraph.child("pPr"), let index = style.content.firstIndex(where: { if case .node(let node) = $0 { ["buChar", "buAutoNum", "buBlip"].contains(node.name) } else { false } }) else { return }
        style.content[index] = .node(PPTXXML(strict: paragraph.namespace == NS.strictA).a("buNone")); style.set("indent", "0")
    }
    /// 図形の書式を保って、文字だけを入れ替える。
    private static func set(_ paragraph: MarkupNode, _ new: Paragraph) {
        guard plainText(paragraph) != new.plainText else { return }
        let existing = runs(paragraph), xml = PPTXXML(strict: paragraph.namespace == NS.strictA)
        if existing.count == new.runs.count, zip(existing, new.runs).allSatisfy({ $0.name == "r" && $0.child("t") != nil && !$1.text.contains("\n") }) {
            for (node, run) in zip(existing, new.runs) { node.child("t")!.content = [.text(run.text)] }; return
        }
        let format = existing.first?.child("rPr") ?? paragraph.child("endParaRPr")
        func make(_ name: String, _ children: [MarkupNode]) -> MarkupNode {
            var properties: [MarkupNode] = []
            if let format { let copy = xml.a("rPr"); copy.attributes = format.attributes; copy.attributeNames = format.attributeNames; copy.namespaces.merge(format.namespaces) { _, new in new }; copy.content = format.copy().content; properties = [copy] }
            return xml.a(name, [:], properties + children)
        }
        var made: [MarkupNode] = []
        for (index, line) in new.plainText.components(separatedBy: "\n").enumerated() {
            if index > 0 { made.append(make("br", [])) }
            if !line.isEmpty { let text = xml.a("t"); text.content = [.text(line)]; made.append(make("r", [text])) }
        }
        paragraph.remove(["r", "fld", "br"])
        let index = paragraph.content.firstIndex { if case .node(let child) = $0 { child.isA && child.name == "endParaRPr" } else { false } } ?? paragraph.content.count
        paragraph.content.insert(contentsOf: made.map(MarkupNode.Content.node), at: index)
    }
}
