import Foundation
import SlideCore

extension ODPPageEditor {
    /// 箇条書きとしての位置と記号。
    private struct ListState: Hashable {
        var level: Int, bullet: Bullet?, margin: Double?, indent: Double?
        init(_ style: ParagraphStyle) { level = style.level ?? 0; bullet = style.bullet; margin = style.leftMargin; indent = style.indent }
    }
    private func leaves(_ nodes: [ODFNode]) -> [ODFNode] { nodes.flatMap { $0.name == "text:p" ? [$0] : leaves($0.children) } }
    private func definition(_ leaf: ODFNode, _ key: String = "text:style-name") -> ODFNode? { leaf[key].flatMap { context.automatic.definitions[$0] }.map { var node = $0; node["style:name"] = nil; return node } }
    private static func isText(_ node: MarkupNode) -> Bool { node.namespace == ODF.text && ["p", "h", "list"].contains(node.name) }

    /// 文字を入れる要素の、新しい中身。変わらない段落は元のまま使う。
    func text(_ container: MarkupNode, old: TextBody?, new: TextBody?, isOutline: Bool, levels: () -> [TextLevelStyle], repeatsBase: Bool = false, element: String) throws -> [MarkupNode.Content] {
        let before = old?.paragraphs ?? [], after = new?.paragraphs ?? [], sources = trace.paragraphs[ObjectIdentifier(container)] ?? []
        guard before != after else { return container.content }
        guard sources.count == before.count else { throw unsafe("段落の位置を特定できません", element) }
        let base = levels()
        func generate(_ paragraphs: [Paragraph]) throws -> [ODFNode] { try context.body(TextBody(paragraphs: paragraphs), levels: base, isOutline: isOutline, repeatsBase: repeatsBase, element: element) }
        let generated = try pair({ try generate(before) }, { try generate(after) }), oldLeaves = leaves(generated.old), newLeaves = leaves(generated.new), pairs = alignment(before, after)
        let paragraphs = try after.indices.map { j -> MarkupNode in
            guard let i = pairs[j] else { return newLeaves[j].markup }
            return before[i] == after[j] ? sources[i] : try paragraph(sources[i], old: before[i], new: after[j], from: definition(oldLeaves[i]), to: definition(newLeaves[j]), element: element)
        }
        // 最上位の段落と箇条書きが受け持つ範囲。
        let positions = Dictionary(uniqueKeysWithValues: sources.enumerated().map { (ObjectIdentifier($1), $0) })
        var segments: [(node: MarkupNode, range: Range<Int>, list: String?)] = [], listNames: [Int: String] = [:]
        for node in container.children where Self.isText(node) {
            var found: [Int] = []
            func visit(_ node: MarkupNode, _ list: String?) { let list = node.name == "list" ? node.value("text:style-name") ?? list : list; if let i = positions[ObjectIdentifier(node)] { found.append(i); listNames[i] = list } else { node.children.forEach { visit($0, list) } } }
            visit(node, nil)
            guard let first = found.first else { continue }
            segments.append((node, first..<first + found.count, nil))
        }
        // 段落の数と箇条書きの位置が同じなら、入れ子を保って段落だけを差し替える。
        var starts: [Int: Int] = [:]
        for (s, segment) in segments.enumerated() {
            guard let j = pairs.firstIndex(of: segment.range.lowerBound), j + segment.range.count <= after.count else { continue }
            if segment.range.enumerated().allSatisfy({ k, i in pairs[j + k] == i && ListState(before[i].style) == ListState(after[j + k].style) }) { starts[j] = s }
        }
        /// 差し替えで済まない範囲。
        func rebuilt() -> [Range<Int>] {
            var result: [Range<Int>] = [], j = 0
            while j < after.count {
                if let s = starts[j] { j += segments[s].range.count; continue }
                let first = j; while j < after.count, starts[j] == nil { j += 1 }
                result.append(first..<j)
            }
            return result
        }
        // 箇条書きが二つに分かれると番号が振り直されるので、隣の箇条書きも一緒に組み直す。
        var isSettled = false
        while !isSettled {
            isSettled = true
            for range in rebuilt() {
                let nodes = try quietly { try generate(Array(after[range])) }
                if nodes.first?.name == "text:list", let (j, _) = starts.first(where: { j, s in j + segments[s].range.count == range.lowerBound && segments[s].node.name == "list" }) { starts[j] = nil; isSettled = false; break }
                if nodes.last?.name == "text:list", let s = starts[range.upperBound], segments[s].node.name == "list" { starts[range.upperBound] = nil; isSettled = false; break }
            }
        }
        // 元の箇条書きの書式を使えるところでは、そのまま使う。
        var known: [ListState: String] = [:]
        for (i, name) in listNames { let state = ListState(before[i].style); if case .numbered(_, let start)? = before[i].style.bullet, start != 1 { continue }; known[state] = min(name, known[state] ?? name) }
        var result: [MarkupNode] = [], j = 0
        let ranges = Dictionary(uniqueKeysWithValues: rebuilt().map { ($0.lowerBound, $0) })
        while j < after.count {
            if let s = starts[j] {
                let segment = segments[s]
                if segment.range.count == 1, sources[segment.range.lowerBound] === segment.node { result.append(paragraphs[j]) }
                else { result.append(segment.node.replacing(Dictionary(uniqueKeysWithValues: segment.range.enumerated().filter { paragraphs[j + $0] !== sources[$1] }.map { (ObjectIdentifier(sources[$1]), [paragraphs[j + $0]]) }))) }
                j += segment.range.count; continue
            }
            let range = ranges[j]!; var next = range.lowerBound
            for node in try quietly({ try generate(Array(after[range])) }) {
                let count = leaves([node]).count, items = next..<next + count; next += count
                guard node.name == "text:list" else { result.append(paragraphs[items.lowerBound]); continue }
                func build(_ node: ODFNode, _ leaf: inout Int) -> MarkupNode {
                    if node.name == "text:p" { defer { leaf += 1 }; return paragraphs[leaf] }
                    let result = node.markup; result.content = node.children.map { .node(build($0, &leaf)) }; return result
                }
                var leaf = items.lowerBound; let list = build(node, &leaf), names = Set(items.map { known[ListState(after[$0].style)] })
                if node["text:style-name"] != nil, names.count == 1, let name = names.first, let name { list.setODF("text:style-name", name) }
                result.append(list)
            }
            j = range.upperBound
        }
        var content = container.content
        let first = container.index(where: Self.isText) ?? container.index { $0.matches("draw:enhanced-geometry") } ?? content.count
        let isOld = { (item: MarkupNode.Content) in if case .node(let node) = item { Self.isText(node) } else { false } }
        let head = content[..<first].filter { !isOld($0) }.count; content.removeAll(where: isOld)
        content.insert(contentsOf: result.map(MarkupNode.Content.node), at: head); return content
    }

    private static func textProperties(_ style: ODFNode?) -> ODFNode? { style?.child("style:text-properties") }
    /// 一つの段落に、段落の書式と文字の変更を当てる。
    private func paragraph(_ source: MarkupNode, old: Paragraph, new: Paragraph, from: ODFNode?, to: ODFNode?, element: String) throws -> MarkupNode {
        let node = source.shallow(), hasNewRuns = old.runs != new.runs
        if hasNewRuns, trace.unknown.contains(ObjectIdentifier(source)) { throw unsafe("解釈していない内容を含む段落の文字は変えられません", element) }
        let runs = trace.runs[ObjectIdentifier(source)] ?? [], pairs = alignment(old.runs, new.runs)
        let name = node.value("text:style-name"), base = styles.original(name, family: "paragraph")
        let ownText = base?.children.first { $0.matches("style:text-properties") }
        let hasNewStyle = Self.textProperties(from) != Self.textProperties(to) || old.runs.isEmpty != new.runs.isEmpty || new.runs.enumerated().contains { j, run in pairs[j].map { old.runs[$0].style != run.style } ?? true }
        // 段落の書式にある文字の指定は、runごとの値と食い違わないよう、runへ移す。
        let moves = hasNewStyle && ownText != nil
        if moves || from != to {
            let style = styles.base(name, family: "paragraph")
            var before = from
            if moves { style.remove { $0.matches("style:text-properties") }; before?.children.removeAll { $0.name == "style:text-properties" } }
            ODPStyleEditor.apply(from: before, to: to, on: style); node.setODF("text:style-name", styles.register(style, family: "paragraph"))
        }
        guard hasNewRuns || moves else { return node }
        guard runs.count == old.runs.count else { throw unsafe("段落の文字の位置を特定できません", element) }
        node.content = try quietly {
            try new.runs.enumerated().flatMap { j, run -> [MarkupNode.Content] in
                guard let i = pairs[j] else { return try context.run(run, element: element).map(Self.markup) }
                return try self.run(runs[i], old: old.runs[i], new: run, paragraph: moves ? ownText : nil, element: element)
            }
        }
        return node
    }
    private static func markup(_ content: ODFNode.Content) -> MarkupNode.Content { switch content { case .text(let text): .text(text); case .node(let node): .node(node.markup) } }
    private func run(_ source: ODPTrace.Run, old: TextRun, new: TextRun, paragraph: MarkupNode?, element: String) throws -> [MarkupNode.Content] {
        let content = try plainRun(source, old: old, new: new, paragraph: paragraph, element: element)
        guard let ruby = new.ruby else { return content }
        // 元のふりがなの書式を引き継ぐ。
        let node = source.ruby?.shallow() ?? ODFNode("text:ruby").markup, base = ODFNode("text:ruby-base").markup
        let text = source.ruby?.children.first { $0.matches("text:ruby-text") }?.shallow() ?? ODFNode("text:ruby-text").markup
        node.setODF("xml:id", nil); base.content = content; text.content = [.text(ruby.text)]; node.content = [.node(base), .node(text)]
        return [.node(node)]
    }
    private func plainRun(_ source: ODPTrace.Run, old: TextRun, new: TextRun, paragraph: MarkupNode?, element: String) throws -> [MarkupNode.Content] {
        var isAtom = false; if case .text = new.content {} else { isAtom = true }
        var content = isAtom && old.content == new.content ? source.content : try context.content(new, element: element).map(Self.markup)
        func wrap(_ node: MarkupNode) { let copy = node.shallow(); copy.setODF("xml:id", nil); copy.content = content; content = [.node(copy)] }
        let from = try context.ownStyle(old.style, element: element), to = try context.ownStyle(new.style, element: element), links = source.chain.filter { $0.name == "a" }
        if from == to, old.link == new.link, paragraph == nil { source.chain.reversed().forEach(wrap); return content }
        if old.link == new.link { links.reversed().forEach(wrap) } else if let link = new.link { wrap(ODFNode("text:a", ["xlink:href": try context.target(link), "xlink:type": "simple"]).markup) }
        // 重なったspanを一つにまとめ、元の指定に違いを当てる。
        let spans = source.chain.filter { $0.name == "span" }
        guard var style = spans.first.map({ styles.base($0.value("text:style-name"), family: "text") }) ?? Optional(ODFNode("style:style", ["style:family": "text"]).markup) else { return content }
        for span in spans.dropFirst() {
            let inner = styles.base(span.value("text:style-name"), family: "text")
            if inner.value("style:parent-style-name") == nil { inner.setODF("style:parent-style-name", style.value("style:parent-style-name")) }
            Self.fill(inner, from: style.children.first { $0.matches("style:text-properties") }); style = inner
        }
        Self.fill(style, from: paragraph); ODPStyleEditor.apply(from: from, to: to, on: style)
        guard let name = styles.register(style, family: "text") else { return content }
        let span = (spans.last ?? ODFNode("text:span").markup).shallow(); span.setODF("text:style-name", name); wrap(span)
        return content
    }
    /// 持っていない文字の指定を補う。
    private static func fill(_ style: MarkupNode, from source: MarkupNode?) {
        guard let source else { return }
        guard let own = style.children.first(where: { $0.matches("style:text-properties") }) else { style.content.append(.node(source.copy)); return }
        for (key, value) in source.attributes where own.attributes[key] == nil { own.attributes[key] = value; own.attributeNames[key] = source.attributeNames[key] }
        own.namespaces.merge(source.namespaces) { own, _ in own }
        for child in source.children where !own.children.contains(where: { $0.name == child.name }) { own.content.append(.node(child.copy)) }
    }
}
