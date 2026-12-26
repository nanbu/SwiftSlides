import Foundation
import SlideCore

/// 順番を保ったまま、似たものどうしを組にする。返す配列は、新しい並びの各位置に対応する元の位置。
/// scoreは一致が100、組にできない相手が0。
func alignSequence(_ old: Int, _ new: Int, score: (Int, Int) -> Int) -> [Int?] {
    var result = [Int?](repeating: nil, count: new), start = 0, oldEnd = old, newEnd = new
    while start < min(old, new), score(start, start) == 100 { result[start] = start; start += 1 }
    while oldEnd > start, newEnd > start, score(oldEnd - 1, newEnd - 1) == 100 { oldEnd -= 1; newEnd -= 1; result[newEnd] = oldEnd }
    let n = oldEnd - start, m = newEnd - start
    guard n > 0, m > 0 else { return result }
    // 大きすぎる表は作らず、先頭からの位置で組にする。
    guard n <= 250_000 / m else {
        for i in 0..<min(n, m) where score(start + i, start + i) > 0 { result[start + i] = start + i }
        return result
    }
    var best = [Int](repeating: 0, count: (n + 1) * (m + 1)), scores = [Int](repeating: 0, count: n * m)
    for i in stride(from: n - 1, through: 0, by: -1) { for j in stride(from: m - 1, through: 0, by: -1) {
        let value = score(start + i, start + j); scores[i * m + j] = value
        best[i * (m + 1) + j] = max(best[(i + 1) * (m + 1) + j], best[i * (m + 1) + j + 1], value > 0 ? value + best[(i + 1) * (m + 1) + j + 1] : 0)
    } }
    var i = 0, j = 0
    while i < n, j < m {
        let value = scores[i * m + j], here = best[i * (m + 1) + j]
        if value > 0, here == value + best[(i + 1) * (m + 1) + j + 1] { result[start + j] = start + i; i += 1; j += 1 }
        else if here == best[(i + 1) * (m + 1) + j] { i += 1 } else { j += 1 }
    }
    return result
}

/// 文字領域を、段落とrunの単位で書き換える。
struct TextPatcher {
    let xml: PPTXXML
    let link: (Link) throws -> String
    let fieldID: () throws -> String
    /// モデルに現れない内容が一緒に消えるときに呼ぶ。
    let lose: (_ element: String) -> Void

    // MARK: 領域

    func make(_ text: TextBody, p: Bool) throws -> MarkupNode {
        let node = p ? xml.p("txBody") : xml.a("txBody")
        node.content = [.node(xml.a("bodyPr")), .node(xml.a("lstStyle"))]
        try patch(node, from: .init(), to: text); return node
    }
    func patch(_ node: MarkupNode, from old: TextBody, to new: TextBody) throws {
        if let properties = node.child("bodyPr") { try xml.patchBody(properties, from: old, to: new) }
        else { let properties = xml.a("bodyPr"); try xml.patchBody(properties, from: old, to: new); node.content.insert(.node(properties), at: 0) }
        if old.levelStyles != new.levelStyles {
            let order = ["bodyPr", "lstStyle", "p"]
            if node.child("lstStyle") == nil { node.insert(xml.a("lstStyle"), order: order) }
            try xml.patchLevels(node.child("lstStyle")!, from: old.levelStyles, to: new.levelStyles)
        }
        guard old.paragraphs != new.paragraphs || node.child("p") == nil else { return }
        let nodes = node.named("p")
        // 原本の空の領域は、段落なしのモデルとして渡されることがある。
        guard nodes.count == old.paragraphs.count else { throw SlideError.unsafeEdit(detail: "段落と原本の対応が不明です") }
        let before = old.paragraphs, after = new.paragraphs.isEmpty ? [Paragraph()] : new.paragraphs
        let oldText = before.map(\.plainText), newText = after.map(\.plainText)
        var map = alignSequence(before.count, after.count) { i, j in
            before[i] == after[j] ? 100 : oldText[i] == newText[j] ? 60 : Self.resemble(oldText[i], newText[j]) ? 30 : 1
        }
        reuseMoved(&map, before, after)
        for (index, paragraph) in nodes.enumerated() where !map.contains(index) { reportInline(paragraph) }
        var result: [MarkupNode] = []
        for (index, paragraph) in after.enumerated() {
            try OperationCancellation.check()
            if let source = map[index] {
                if before[source] != paragraph { try patch(nodes[source], from: before[source], to: paragraph) }
                result.append(nodes[source])
            } else { let made = xml.a("p"); try patch(made, from: .init(), to: paragraph); result.append(made) }
        }
        let position = node.content.firstIndex { if case .node(let child) = $0 { child.isA && child.name == "p" } else { false } } ?? node.content.count
        node.remove(["p"]); node.content.insert(contentsOf: result.map(MarkupNode.Content.node), at: min(position, node.content.count))
    }
    /// 領域を取り除く前に、一緒に消える内容を記録する。
    func reportRemoval(_ node: MarkupNode) { for paragraph in node.named("p") { reportInline(paragraph) } }
    private func reportInline(_ paragraph: MarkupNode) {
        for child in paragraph.children where !Self.isRun(child) && !(child.isA && ["pPr", "endParaRPr"].contains(child.name)) { lose(child.name) }
    }
    private static func resemble(_ a: String, _ b: String) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return false }
        let shorter = min(a.utf8.count, b.utf8.count)
        return a.contains(b) || b.contains(a) || (a.commonPrefix(with: b).utf8.count + String(a.reversed()).commonPrefix(with: String(b.reversed())).utf8.count) * 2 >= shorter
    }
    /// 並べ替えただけの内容は、元のノードをそのまま使う。
    private func reuseMoved<T: Equatable>(_ map: inout [Int?], _ old: [T], _ new: [T]) {
        var unused = Set(old.indices).subtracting(map.compactMap(\.self))
        for index in new.indices where map[index] == nil {
            guard !unused.isEmpty else { return }
            if let source = unused.sorted().first(where: { old[$0] == new[index] }) { map[index] = source; unused.remove(source) }
        }
    }

    // MARK: 段落

    private static func isRun(_ node: MarkupNode) -> Bool { node.isA && ["r", "fld", "br"].contains(node.name) || (try? PPTXReader.equationRoot(node, part: "")) != nil }
    private func patch(_ node: MarkupNode, from old: Paragraph, to new: Paragraph) throws {
        if old.style != new.style || old.defaultTextStyle != new.defaultTextStyle {
            let properties = node.child("pPr") ?? xml.a("pPr")
            try xml.patchParagraphStyle(properties, from: old.style, to: new.style)
            if old.defaultTextStyle != new.defaultTextStyle {
                let defaults = properties.child("defRPr") ?? xml.a("defRPr")
                try xml.patchStyle(defaults, from: old.defaultTextStyle, to: new.defaultTextStyle)
                if properties.child("defRPr") == nil { properties.insert(defaults, order: PPTXXML.paragraphOrder) }
            }
            if node.child("pPr") == nil { node.content.insert(.node(properties), at: 0) }
        }
        if old.endTextStyle != new.endTextStyle {
            let end = node.child("endParaRPr") ?? xml.a("endParaRPr")
            try xml.patchStyle(end, from: old.endTextStyle, to: new.endTextStyle)
            if node.child("endParaRPr") == nil { node.content.append(.node(end)) }
        }
        if old.runs != new.runs { try patchRuns(node, from: old.runs, to: new.runs) }
    }
    private func patchRuns(_ node: MarkupNode, from old: [TextRun], to new: [TextRun]) throws {
        var nodes: [MarkupNode] = [], attached: [Int: [MarkupNode]] = [:]
        for child in node.children where !(child.isA && ["pPr", "endParaRPr"].contains(child.name)) {
            if Self.isRun(child) { nodes.append(child) } else { attached[nodes.count - 1, default: []].append(child) }
        }
        guard nodes.count == old.count else { throw SlideError.unsafeEdit(detail: "文字と原本の対応が不明です") }
        let runs = new.flatMap { old.contains($0) ? [$0] : Self.split($0) }
        var map = alignSequence(old.count, runs.count) { i, j in
            let a = old[i], b = runs[j]
            if a == b { return 100 }
            if a.equation != nil, a.equation == b.equation { return 60 }
            guard Self.kind(a) == Self.kind(b), a.equation == nil else { return 0 }
            if a.text == b.text { return 60 }
            let near = Self.resemble(a.text, b.text)
            return a.style == b.style && a.link == b.link ? (near ? 50 : 30) : near ? 20 : 1
        }
        reuseMoved(&map, old, runs)
        let used = Set(map.compactMap(\.self))
        var result: [MarkupNode] = [], positions: [Int: Int] = [:]
        for (index, run) in runs.enumerated() {
            if let source = map[index] {
                if old[source] != run { try update(nodes[source], from: old[source], to: run) }
                positions[source] = index; result.append(nodes[source]); continue
            }
            // 分かれたrunは分かれる前の、そうでなければ同じ書式のrunの、未対応の属性を引き継ぐ。
            let previous = map[..<index].last { $0 != nil } ?? nil, next = map[(index + 1)...].first { $0 != nil } ?? nil
            let near = (Array((previous ?? 0)...(max(previous ?? 0, next ?? old.count - 1))) as [Int]).filter { old.indices.contains($0) && old[$0].equation == nil }
            let origin = run.text.isEmpty || run.text == "\n" ? nil : near.first { !used.contains($0) && old[$0].text.contains(run.text) } ?? near.first { old[$0].text.contains(run.text) }
            let distance = { (i: Int) in abs(i - (previous ?? 0)) }
            let template = origin ?? old.indices.filter { old[$0].equation == nil && old[$0].style == run.style }.min { distance($0) < distance($1) }
            // 残るrunの、型で表せない効果までは写さない。
            let copiesHiddenEffects = template.map { used.contains($0) && old[$0].style.effects?.hasUnmodeledEffects == true && run.style.effects?.hasUnmodeledEffects != true } ?? false
            result.append(try make(run, like: (copiesHiddenEffects ? nil : template).map { (nodes[$0].child("rPr"), old[$0]) }))
        }
        var trailing: [Int: [MarkupNode]] = [:]
        for (index, children) in attached.sorted(by: { $0.key < $1.key }) {
            let anchor = index < 0 ? nil : (0...index).reversed().first { positions[$0] != nil }.flatMap { positions[$0] }
            trailing[anchor ?? -1, default: []] += children
        }
        let properties = node.child("pPr"), end = node.child("endParaRPr")
        let body = (trailing[-1] ?? []) + result.enumerated().flatMap { [$0.element] + (trailing[$0.offset] ?? []) }
        node.content = ([properties].compactMap(\.self) + body + [end].compactMap(\.self)).map(MarkupNode.Content.node)
    }

    // MARK: run

    private static func kind(_ run: TextRun) -> Int { switch run.content { case .text(let text): text == "\n" ? 1 : 0; case .field: 2; case .equation: 3 } }
    private static func split(_ run: TextRun) -> [TextRun] {
        guard case .text(let text) = run.content, text != "\n", text.contains("\n") else { return [run] }
        var result: [TextRun] = []
        for (index, piece) in text.components(separatedBy: "\n").enumerated() {
            if index > 0 { result.append(.init("\n", style: run.style)) }
            if !piece.isEmpty { result.append(.init(piece, style: run.style, link: run.link)) }
        }
        return result
    }
    private func make(_ run: TextRun, like template: (MarkupNode?, TextRun)?) throws -> MarkupNode {
        let node: MarkupNode
        switch run.content {
        case .text("\n"): node = xml.a("br")
        case .text(let text): node = xml.a("r", [:], [Self.text(xml, text)])
        case .field(let field):
            node = xml.a("fld", ["id": try fieldID(), "type": try Self.type(field)], [Self.text(xml, field.cachedText)])
        case .equation(let equation): return try EquationXML.make(equation, run, xml: xml)
        }
        reportRuby(run)
        let copied = template?.0?.copy(), properties = copied ?? xml.a("rPr")
        try patchProperties(properties, from: copied == nil ? .init("") : template!.1, to: run)
        if copied != nil || !properties.isBlank { node.content.insert(.node(properties), at: 0) }
        return node
    }
    private func update(_ node: MarkupNode, from old: TextRun, to new: TextRun) throws {
        if new.equation != nil { try EquationXML.patch(node, from: old, to: new, xml: xml); return }
        reportRuby(new)
        if old.style != new.style || old.link != new.link {
            let properties = node.child("rPr") ?? xml.a("rPr")
            try patchProperties(properties, from: old, to: new)
            if node.child("rPr") == nil { node.content.insert(.node(properties), at: 0) }
        }
        if let field = new.field, field.kind != old.field?.kind { node.set("type", try Self.type(field)) }
        if old.text != new.text, new.text != "\n" {
            if let text = node.child("t") { text.content = [.text(new.text)] } else { node.content.append(.node(Self.text(xml, new.text))) }
        }
    }
    private func reportRuby(_ run: TextRun) { if run.ruby != nil { xml.lose?("ruby", "PPTXにはふりがなを保存できません。元の文字は残します", "TXT-016") } }
    private func patchProperties(_ node: MarkupNode, from old: TextRun, to new: TextRun) throws {
        try xml.patchStyle(node, from: old.style, to: new.style)
        guard old.link != new.link else { return }
        guard let value = new.link, new.text != "\n" else { node.remove(["hlinkClick"]); return }
        let click = node.child("hlinkClick") ?? xml.a("hlinkClick")
        click.setRel("id", try link(value), strict: xml.strict)
        if case .slide = value { click.set("action", "ppaction://hlinksldjump") } else { click.set("action", nil) }
        if node.child("hlinkClick") == nil { node.insert(click, order: PPTXXML.runOrder) }
    }
    private static func text(_ xml: PPTXXML, _ value: String) -> MarkupNode { let node = xml.a("t"); node.content = [.text(value)]; return node }
    private static func type(_ field: TextField) throws -> String {
        guard !field.kind.rawValue.isEmpty else { throw SlideError.invalidModel(detail: "フィールドの種類がありません") }
        return field.kind.rawValue
    }
}
