import Foundation
import Testing
import SwiftSlides

let editable = ["python-pptx.pptx", "strict.pptx", "advanced-reading.pptx", "advanced-reading-strict.pptx", "reading-models.pptx", "math-3d.pptx"]
private let everyFixture = editable + ["unknown.pptx", "macro.pptm", "stored.pptx", "relocated.pptx", "math-3d-strict.pptx", "reading-models-strict.pptx"]

private func plain(_ image: Image, _ p: Presentation) throws -> Image {
    var result = Image(asset: .init(data: try p.data(for: image.asset), contentType: image.asset.contentType))
    result.crop = image.crop; result.mask = image.mask; result.adjustments = image.adjustments; return result
}
private func fill(_ value: Fill?, _ p: Presentation) throws -> Fill? {
    guard case .image(var image) = value else { return value }
    image.image = try plain(image.image, p); return .image(image)
}
private func plain(_ text: TextBody, _ p: Presentation) throws -> TextBody {
    var text = text
    for i in text.paragraphs.indices { for j in text.paragraphs[i].runs.indices { text.paragraphs[i].runs[j].style.fill = try fill(text.paragraphs[i].runs[j].style.fill, p) } }
    return text
}
/// IDと資源の場所を除いた内容。画像は元のbytesを持つ値に置き換える。
func content(_ p: Presentation) throws -> [Slide] {
    func elements(_ list: [Element], _ prefix: String) throws -> [Element] {
        try list.enumerated().map { index, e in
            let id = "\(prefix).\(index)"
            var content = e.content
            if case .group(var group) = content { group.children = try elements(group.children, id); content = .group(group) }
            if case .image(let image) = content { content = .image(try plain(image, p)) }
            if case .media(let media) = content {
                let asset = try Asset(data: p.data(for: media.asset), contentType: media.asset.contentType), poster = try media.poster.map { try plain($0, p) }
                content = .media(media.kind == .video ? .init(video: asset, poster: poster, playback: media.playback) : .init(audio: asset, icon: poster, playback: media.playback))
            }
            if case .shape(var shape) = content { shape.text = try shape.text.map { try plain($0, p) }; content = .shape(shape) }
            if case .table(var table) = content {
                for i in table.rows.indices { for j in table.rows[i].indices { table.rows[i][j].fill = try fill(table.rows[i][j].fill, p); table.rows[i][j].text = try plain(table.rows[i][j].text, p) } }
                content = .table(table)
            }
            var result = Element(id: id, name: e.name, content: content, frame: e.frame)
            result.rotation = e.rotation; result.isFlippedHorizontally = e.isFlippedHorizontally; result.isFlippedVertically = e.isFlippedVertically
            result.isHidden = e.isHidden; result.fill = try fill(e.fill, p); result.stroke = e.stroke; result.alternativeText = e.alternativeText
            result.effects = e.effects; result.link = e.link; result.isDecorative = e.isDecorative; result.placeholder = e.placeholder
            return result
        }
    }
    return try p.slides.enumerated().map { index, slide in
        var result = Slide(id: "\(index)", name: slide.name, elements: try elements(slide.elements, "\(index)"), notes: slide.notes, background: try fill(slide.background, p))
        result.isHidden = slide.isHidden; result.showsMasterShapes = slide.showsMasterShapes; result.transition = slide.transition
        if let sound = slide.transition?.sound { result.transition?.sound = .init(data: try p.data(for: sound), contentType: sound.contentType) }
        var places: [String: String] = [:]
        func visit(_ elements: [Element], _ prefix: String) { for (i, e) in elements.enumerated() { places[e.id] = "\(prefix).\(i)"; visit(e.children, "\(prefix).\(i)") } }
        visit(slide.elements, "\(index)")
        result.animations = slide.animations.enumerated().map { number, item in
            func place(_ id: String) -> String { places[id] ?? "?\(id)" }
            let target: SlideAnimation.Target = switch item.target { case .element(let id): .element(place(id)); case .paragraphs(let range, let id): .paragraphs(range, of: place(id)); case .chart(let build, let id): .chart(build, of: place(id)) }
            var start = item.start; if case .onClickOf(let id) = start { start = .onClickOf(place(id)) }
            var copy = SlideAnimation(id: "\(number)", item.effect, target: target, start: start, duration: item.duration, delay: item.delay)
            copy.textBuild = item.textBuild; copy.repeats = item.repeats; copy.autoreverses = item.autoreverses; return copy
        }
        result.comments = slide.comments.enumerated().map { number, item in
            let anchor: SlideComment.Anchor = switch item.anchor { case .slide: .slide; case .element(let id): .element(places[id] ?? "?\(id)"); case .text(let range, let id): .text(range, of: places[id] ?? "?\(id)") }
            // 新しいRunの書式の既定値は、アニメーション以外の比較と同じく、そのまま比べる。
            return .init(id: "\(number)", text: item.text, author: item.author, created: item.created, anchor: anchor, position: item.position, isResolved: item.isResolved,
                replies: item.replies.enumerated().map { .init(id: "\($0)", text: $1.text, author: $1.author, created: $1.created) })
        }
        return result
    }
}
func slideRoot(_ data: Data, _ path: String = "ppt/slides/slide1.xml") throws -> MarkupNode {
    try MarkupNode.parse(#require(parts(data)[path]), part: path, limits: .init())
}
func shapeNodes(_ root: MarkupNode) throws -> [MarkupNode] {
    try #require(root.child("cSld")?.child("spTree")).children.filter { !["nvGrpSpPr", "grpSpPr"].contains($0.name) }
}
private func body(_ paragraphs: [Paragraph]) -> Element { .init(content: .shape(.init(text: .init(paragraphs: paragraphs), isTextBox: true)), frame: .init(x: 40, y: 40, width: 500, height: 200)) }
func saved(_ p: Presentation) throws -> Presentation { try Presentation(data: p.write().data) }

/// 段階1で保存できる値をすべて使う文書。
private func richPresentation() throws -> Presentation {
    var style = TextStyle(font: .init(family: "Fictional Sans", size: 20, eastAsianFamily: "架空ゴシック", complexScriptFamily: "Fictional CS"), bold: true, italic: false, underline: .wavy, color: .theme(.accent2).lightened(by: 0.4), language: "ja-JP")
    style.strikethrough = .single; style.capitalization = .small; style.spacing = 1.5; style.baselineOffset = 0.3; style.kerningThreshold = 12; style.highlight = .rgb("FFFF00")
    style.outline = .init(color: .rgb("112233"), width: 0.5)
    var paragraph = ParagraphStyle(alignment: .justified, level: 2, leftMargin: 18, indent: -9, lineSpacing: .percentage(1.2), spaceBefore: .points(4), spaceAfter: .percentage(0.5), bullet: .numbered("arabicPeriod", start: 3))
    paragraph.tabStops = [.init(72), .init(144.5, alignment: .decimal)]
    var first = Paragraph(runs: [.init("全属性", style: style), .init("\n"), .init("リンク", link: .external("https://example.com/a?b=1&c=2")), .init(field: .init(.slideNumber, cachedText: "1"), style: .init(bold: true))], style: paragraph)
    first.defaultTextStyle = .init(font: .init(size: 15)); first.endTextStyle = .init(font: .init(size: 9), italic: true)
    var text = TextBody(paragraphs: [first, .init(), .init("  前後の空白  ")])
    text.insets = .init(top: 1, left: 2, bottom: 3, right: 4); text.verticalAlignment = .center; text.wrapsText = false
    text.autofit = .shrinkText(scale: 0.85); text.direction = .verticalEastAsian; text.columnCount = 2; text.columnSpacing = 12
    var shape = Element(name: "図形 & <名前>", content: .shape(.init(.roundedRectangle(cornerRadius: 0.2), text: text)), frame: .init(x: 20, y: 30.5, width: 300, height: 120))
    shape.fill = .solid(.theme(.accent1).darkened(by: 0.25).opacity(0.5)); shape.rotation = 30; shape.isFlippedHorizontally = true; shape.isHidden = true; shape.alternativeText = "代替 \"文\""
    shape.stroke = .init(color: .rgb("ABCDEF"), width: 2.25, dash: .systemDashDot); shape.stroke?.cap = .round; shape.stroke?.join = .miter(limit: 8)
    var bare = Element(content: .shape(.init(.ellipse)), frame: .init(x: 1, y: 2, width: 3, height: 4)); bare.fill = Fill.none; bare.stroke = Stroke.none
    var cell = TableCell("角", style: .init(bold: true), fill: .solid(.theme(.accent3)), borders: .init(top: .init(color: .black, width: 3), left: Stroke.none, diagonalDown: .init(color: .blue, width: 1, dash: .dash)), insets: .init(5))
    cell.verticalAlignment = .bottom; cell.textDirection = .rotated270
    var table = Table(columnWidths: [100, 150.5], rowHeights: [30, 40], rows: [[cell, .init("B")], [.init("C\nD"), .init()]], style: .mediumAccent1)
    table.showsTotalRow = true; table.showsBandedRows = false
    let child = Element(content: .shape(.init(.triangle)), frame: .init(x: 5, y: 5, width: 20, height: 20))
    var slide = Slide(name: "名前", elements: [shape, bare, .init(content: .group(.init(children: [child], childFrame: .init(x: 0, y: 0, width: 100, height: 100))), frame: .init(x: 50, y: 50, width: 200, height: 200))], notes: .init("ノート\n二行目"), background: .solid(.theme(.background2)))
    slide.addTable(table, frame: .init(x: 40, y: 300, width: 250.5, height: 70)); slide.elements[3].alternativeText = "表の代替文"
    slide.addLine(from: .init(x: 300, y: 200), to: .init(x: 100, y: 50), stroke: .init(color: .blue, width: 2, startArrow: .oval, endArrow: .stealth))
    slide.addImage(try .init(data: fixture("fixture.png")), frame: .init(x: 5, y: 5, width: 50, height: 50), alternativeText: "画像")
    slide.isHidden = true
    return Presentation(slides: [Slide(name: "表紙"), slide], metadata: .init(title: "架空の資料"))
}

// MARK: 新規作成・未変更・編集

@Test func newPresentationReadsBackAsTheSameModel() throws {
    let p = try richPresentation(), data = try p.write().data
    #expect(try p.write().data == data)
    let q = try Presentation(data: data)
    let before = try content(p), after = try content(q)
    #expect(before.count == after.count)
    for (a, b) in zip(before, after) {
        #expect(a.notes == b.notes && a.background == b.background && a.name == b.name && a.isHidden == b.isHidden)
        #expect(a.elements.count == b.elements.count)
        for (x, y) in zip(a.elements, b.elements) { #expect(x == y) }
    }
    #expect(q.metadata.title == "架空の資料" && q.masters.count == 1 && q.slides.allSatisfy { $0.layoutID == q.masters[0].layouts.last?.id } && q.masters[0].layouts.last?.kind == .blank)
    // 色の計算だけは提供しない。値はすべて読める。
    #expect(q.readWarnings.allSatisfy { $0.feature == "PNT-002" })
    #expect(try q.write().data == data)
}
@Test(arguments: everyFixture)
func unchangedSaveIsByteIdentical(_ name: String) throws {
    let data = try fixture(name), p = try Presentation(data: data)
    #expect(try p.write().data == data)
    // 詳細値を読んでも、値を同じ値で置き換えても、保存結果は変わらない。
    var q = p; _ = try q.nativeDetails(); for slide in p.slides { _ = try q.nativeDetails(ofSlide: slide.id) }
    for i in q.slides.indices { for j in q.slides[i].elements.indices { let same = q.slides[i].elements[j]; q.slides[i].elements[j] = same } }
    #expect(try q.write().data == data)
}
@Test(arguments: editable)
func editingOneElementKeepsEverythingElse(_ name: String) throws {
    let data = try fixture(name), original = try parts(data), p = try Presentation(data: data)
    let path = try #require(p.slides[0].layoutID == nil ? nil : original.keys.sorted().first { $0.hasSuffix("slides/slide1.xml") })
    let before = try shapeNodes(slideRoot(data, path)).map(\.xml)
    for index in p.slides[0].elements.indices {
        if case .opaque = p.slides[0].elements[index].content { continue }
        var q = p; q.slides[0].elements[index].alternativeText = "変更\(index)"
        let result = try q.write()
        #expect(result.warnings.isEmpty)
        let output = try parts(result.data)
        #expect(Set(output.keys) == Set(original.keys))
        for (part, bytes) in original where part != path { #expect(output[part] == bytes, "\(name) \(part)") }
        let nodes = try shapeNodes(slideRoot(result.data, path))
        for (i, xml) in before.enumerated() where i != index { #expect(nodes[i].xml == xml) }
        // 変えた要素も、代替文のほかは元のまま残る。
        try #require(nodes[index].children.first { $0.name.hasPrefix("nv") }?.child("cNvPr")).set("descr", p.slides[0].elements[index].alternativeText)
        #expect(nodes[index].xml == before[index])
        #expect(try content(Presentation(data: result.data)) == content(q))
    }
}
@Test(arguments: editable)
func movingRecoloringAndRetypingReadBackAsEdited(_ name: String) throws {
    var p = try Presentation(data: fixture(name))
    for i in p.slides.indices { for j in p.slides[i].elements.indices {
        if case .opaque = p.slides[i].elements[j].content { continue }
        p.slides[i].elements[j].frame?.x += 3; p.slides[i].elements[j].name += "・変更"; p.slides[i].elements[j].isHidden.toggle()
        guard case .shape(let shape) = p.slides[i].elements[j].content else { continue }
        p.slides[i].elements[j].fill = .solid(.theme(.accent4).opacity(0.5)); p.slides[i].elements[j].stroke = .init(color: .black, width: 2)
        guard shape.text != nil else { continue }
        try p.slides[i].elements[j].editText { text in
            for k in text.paragraphs.indices {
                for r in text.paragraphs[k].runs.indices { if case .text(let value) = text.paragraphs[k].runs[r].content, value != "\n" { text.paragraphs[k].runs[r].content = .text(value + "!"); text.paragraphs[k].runs[r].style.bold = true } }
                text.paragraphs[k].style.alignment = .right
            }
        }
    } }
    #expect(try content(saved(p)) == content(p))
}

// MARK: 段落とrun

/// 未対応の属性と子要素を持つ段落の文書。
private func runFixture() throws -> Data {
    try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        let text = try #require(root.descendants("txBody").first)
        text.content.removeAll { if case .node(let node) = $0 { node.name == "p" } else { false } }
        let xml = """
        <r xmlns:a="\(NS.a)" xmlns:u="urn:fictional:run"><a:p><a:pPr fontAlgn="ctr" algn="ctr"/><a:r><a:rPr lang="ja-JP" dirty="0" u:mark="first" b="1"><a:ln w="9525"/></a:rPr><a:t>売上は増加しました</a:t></a:r><u:note>残す</u:note><a:r><a:rPr u:mark="second" i="1"/><a:t>前年比</a:t></a:r><a:endParaRPr u:mark="end"/></a:p><a:p><a:pPr fontAlgn="base"/><a:r><a:rPr u:mark="third"/><a:t>二つ目の段落</a:t></a:r></a:p></r>
        """
        for node in try MarkupNode.parse(Data(xml.utf8), part: path, limits: .init()).children { text.content.append(.node(node)) }
        parts[path] = Data(root.xml.utf8)
    }
}
private func marks(_ data: Data) throws -> [[String]] {
    try #require(slideRoot(data).descendants("txBody").first).named("p").map { p in
        p.children.filter { $0.name == "r" }.map { "\($0.child("rPr")?.attributes["urn:fictional:run|mark"] ?? "-"):\($0.child("t")?.text ?? "")" }
    }
}
@Test func runEditsKeepUnknownAttributesOfEveryRun() throws {
    let p = try Presentation(data: runFixture())
    func edit(_ change: (inout TextBody) -> Void) throws -> Data {
        var q = p; try q.slides[0].elements[0].editText(change)
        let result = try q.write(); #expect(result.warnings.isEmpty)
        #expect(try content(Presentation(data: result.data)) == content(q))
        #expect(String(decoding: try #require(parts(result.data)["ppt/slides/slide1.xml"]), as: UTF8.self).contains("残す"))
        return result.data
    }
    // 文字と書式の変更
    var data = try edit { $0.paragraphs[0].runs[0].content = .text("売上は減少しました"); $0.paragraphs[0].runs[0].style.italic = true }
    #expect(try marks(data) == [["first:売上は減少しました", "second:前年比"], ["third:二つ目の段落"]])
    let first = try #require(slideRoot(data).descendants("txBody").first?.child("p"))
    #expect(first.child("pPr")?.attr("fontAlgn") == "ctr" && first.child("endParaRPr")?.attributes["urn:fictional:run|mark"] == "end")
    #expect(first.child("r")?.child("rPr")?.attr("dirty") == "0" && first.child("r")?.child("rPr")?.child("ln")?.attr("w") == "9525")
    // runを三つに分けて、真ん中だけ書式を変える
    data = try edit {
        let run = $0.paragraphs[0].runs[0]
        var a = run, b = run, c = run
        a.content = .text("売上は"); b.content = .text("増加"); b.style.color = .rgb("FF0000"); c.content = .text("しました")
        $0.paragraphs[0].runs.replaceSubrange(0..<1, with: [a, b, c])
    }
    #expect(try marks(data)[0] == ["first:売上は", "first:増加", "first:しました", "second:前年比"])
    // 段落の追加・並べ替え・削除
    data = try edit { $0.paragraphs.insert(.init("新しい先頭"), at: 0) }
    #expect(try marks(data).map(\.count) == [1, 2, 1] && marks(data)[2] == ["third:二つ目の段落"])
    data = try edit { $0.paragraphs.swapAt(0, 1) }
    #expect(try marks(data) == [["third:二つ目の段落"], ["first:売上は増加しました", "second:前年比"]])
    data = try edit { $0.paragraphs.removeLast() }
    #expect(try marks(data).count == 1)
    // run内の改行は、改行のrunに分かれる
    var q = p; try q.slides[0].elements[0].editText { $0.paragraphs[1].runs[0].content = .text("二つ目の\n段落") }
    #expect(try saved(q).slides[0].elements[0].text?.paragraphs[1].runs.map(\.text) == ["二つ目の", "\n", "段落"])
}
@Test func unknownFieldIDsStayAndNewOnesAreDeterministic() throws {
    var p = Presentation(slides: [Slide(elements: [body([.init(runs: [.init(field: .init(.slideNumber, cachedText: "1")), .init(field: .init(.date, cachedText: "2026"))])])])])
    let data = try p.write().data
    let ids = try slideRoot(data).descendants("fld").compactMap { $0.attr("id") }
    #expect(ids.count == 2 && Set(ids).count == 2 && ids.allSatisfy { UUID(uuidString: String($0.dropFirst().dropLast())) != nil })
    #expect(try p.write().data == data)
    p = try Presentation(data: data)
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs.insert(.init(field: .init(.slideNumber, cachedText: "3")), at: 0) }
    let edited = try slideRoot(p.write().data).descendants("fld").compactMap { $0.attr("id") }
    #expect(edited.count == 3 && Array(edited[1...]) == ids && !ids.contains(edited[0]))
}

// MARK: 表

@Test func tableRowsAndColumnsKeepUnknownCellContent() throws {
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        for (index, cell) in root.descendants("tc").enumerated() { try #require(cell.child("tcPr")).set("fictional", "cell\(index)") }
        for (index, column) in root.descendants("gridCol").enumerated() { column.set("fictional", "column\(index)") }
        parts[path] = Data(root.xml.utf8)
    }
    let p = try Presentation(data: data), index = try #require(p.slides[0].elements.firstIndex { $0.table != nil }), table = try #require(p.slides[0].elements[index].table)
    let rows = table.rows.count, columns = table.columnWidths.count
    func edit(_ change: (inout Table) throws -> Void) throws -> [[String]] {
        var q = p; try q.slides[0].elements[index].editTable(change)
        let output = try q.write().data
        #expect(try content(Presentation(data: output)) == content(q))
        return try slideRoot(output).descendants("tr").map { $0.named("tc").map { $0.child("tcPr")?.attr("fictional") ?? "新規" } }
    }
    let original = try edit { _ in }
    #expect(original.count == rows && original[0].count == columns)
    let inserted = try edit { $0.rows.insert(Array(repeating: .init("追加"), count: columns), at: 1); $0.rowHeights.insert(20, at: 1) }
    #expect(inserted == [original[0], Array(repeating: "新規", count: columns)] + original[1...])
    #expect(try edit { $0.rows.remove(at: 0); $0.rowHeights.remove(at: 0) } == Array(original[1...]))
    let widened = try edit { for r in $0.rows.indices { $0.rows[r].insert(.init("列\(r)"), at: 1) }; $0.columnWidths.insert(33, at: 1) }
    #expect(widened == original.map { [$0[0], "新規"] + $0[1...] })
    #expect(try edit { for r in $0.rows.indices { $0.rows[r].removeLast() }; $0.columnWidths.removeLast() } == original.map { Array($0.dropLast()) })
}
@Test func mergedTableKeepsItsMergesThroughEdits() throws {
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        let cells = try #require(root.descendants("tr").first).named("tc")
        cells[0].set("gridSpan", "2"); cells[1].set("hMerge", "1"); parts[path] = Data(root.xml.utf8)
    }
    var p = try Presentation(data: data)
    let slide = try #require(p.slides.firstIndex { $0.elements.contains { $0.table?.merges.isEmpty == false } }), index = try #require(p.slides[slide].elements.firstIndex { $0.table?.merges.isEmpty == false })
    let merges = try #require(p.slides[slide].elements[index].table).merges
    try p.slides[slide].elements[index].editTable { $0[0, 0].text = .init("結合したまま変更") }
    let q = try saved(p), table = try #require(q.slides[slide].elements[index].table)
    #expect(table.merges == merges && table[0, 0].text.plainText == "結合したまま変更")
    var r = p; try r.slides[slide].elements[index].editTable { _ = $0.unmerge(merges[0]) }
    #expect(try saved(r).slides[slide].elements[index].table?.merges == [])
    r = p; try r.slides[slide].elements[index].editTable { $0.rows.removeLast(); $0.rowHeights.removeLast() }
    #expect(try saved(r).slides[slide].elements[index].table == r.slides[slide].elements[index].table)
}

// MARK: 損失

@Test func everyLossIsReportedOnceAndPoliciesDecide() throws {
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        for text in root.descendants("txBody").prefix(2) {
            let xml = "<a:p xmlns:a=\"\(NS.a)\" xmlns:u=\"urn:fictional:loss\"><a:r><a:t>追加の段落</a:t></a:r><u:lost/></a:p>"
            text.content.append(.node(try MarkupNode.parse(Data(xml.utf8), part: path, limits: .init())))
        }
        parts[path] = Data(root.xml.utf8)
    }
    var p = try Presentation(data: data)
    for index in 0..<2 { try p.slides[0].elements[index].editText { $0.paragraphs.removeLast() } }
    let error = try #require(throws: SlideError.self) { try p.write() }
    guard case .lossyWrite(let losses) = error else { Issue.record("損失のエラーではありません: \(error)"); return }
    #expect(losses.count == 2 && losses.allSatisfy { $0.action == .dropped && $0.severity == .error && $0.feature == "TXT-002" && $0.location.sourceElement == "lost" })
    #expect(losses.map(\.location.elementID) == p.slides[0].elements[0..<2].map(\.id))
    #expect(throws: error) { try p.write(options: .init(losses: .allow(["IMG-005"]))) }
    for policy in [LossPolicy.report, .allow(["TXT-002"])] {
        let result = try p.write(options: .init(losses: policy))
        #expect(result.warnings.filter { $0.code == .droppedContent }.count == 2)
        #expect(try content(Presentation(data: result.data)) == content(p))
    }
    // 残す編集は損失にならない。
    p = try Presentation(data: data); try p.slides[0].elements[0].editText { $0.paragraphs[0] = .init("一段落目だけ") }
    #expect(try p.write().warnings.isEmpty)
}

// MARK: 拒否

@Test func valuesThatCannotBeSavedYetAreRefusedInNewAndExistingElements() throws {
    let base = try Presentation(data: fixture()), image = try Image(data: fixture("fixture.png"))
    let shape = try #require(base.slides[0].elements.firstIndex { $0.preset == "roundRect" }), picture = try #require(base.slides[0].elements.firstIndex { $0.image != nil })
    let changes: [(String, Int, (inout Element) throws -> Void)] = [
        ("kind", picture, { $0.content = .shape(.init()) })
    ]
    for (name, index, change) in changes {
        var p = base; try change(&p.slides[0].elements[index])
        #expect(throws: SlideError.self, "既存: \(name)") { try p.write(options: .init(losses: .report)) }
        guard name != "kind" else { continue }
        var element = index == shape ? Element(content: .shape(.init()), frame: .init(x: 0, y: 0, width: 10, height: 10)) : Element(content: .image(image), frame: .init(x: 0, y: 0, width: 10, height: 10))
        #expect(throws: Never.self) { try Presentation(slides: [Slide(elements: [element])]).write() }
        try change(&element)
        #expect(throws: SlideError.self, "新規: \(name)") { try Presentation(slides: [Slide(elements: [element])]).write(options: .init(losses: .report)) }
    }
    let slides: [(String, (inout Slide) -> Void)] = [
        ("layout", { $0.layoutID = "ppt/slideLayouts/missing.xml" }),
        ("comment", { $0.comments.append(.init("確認", author: "架空", created: .init(timeIntervalSince1970: 0), anchor: .element("missing"))) })
    ]
    for (name, change) in slides {
        var p = base; change(&p.slides[0])
        #expect(throws: SlideError.self, "スライド: \(name)") { try p.write(options: .init(losses: .report)) }
    }
}
@Test func outOfRangeValuesAreRefused() throws {
    let changes: [(String, (inout Element) throws -> Void)] = [
        ("color", { $0.fill = .solid(.theme("notASlot")) }), ("opacity", { $0.fill = .solid(Color.black.opacity(.nan)) }),
        ("line width", { $0.stroke = .init(color: .black, width: -1) }), ("rotation", { $0.rotation = .infinity }),
        ("adjustment name", { $0.content = .shape(.init(.init("roundRect", adjustments: ["bad name": 1]))) }), ("adjustment", { $0.content = .shape(.init(.init("roundRect", adjustments: ["adj": .nan]))) }),
        ("spacing", { try $0.editText { $0.paragraphs[0].runs[0].style.spacing = .infinity } }), ("columns", { try $0.editText { $0.columnCount = 0 } }),
        ("scale", { try $0.editText { $0.autofit = .shrinkText(scale: 2) } }), ("tab", { try $0.editText { $0.paragraphs[0].style.tabStops = [.init(.nan)] } }),
        ("level", { try $0.editText { $0.paragraphs[0].style.level = 9 } }), ("link", { try $0.editText { $0.paragraphs[0].runs[0].link = .external("") } }),
        ("slide link", { try $0.editText { $0.paragraphs[0].runs[0].link = .slide("missing") } }),
        ("frame", { $0.frame = nil }), ("new placeholder", { $0.placeholder = .init(.title) }), ("group line fill", { $0.stroke = .init(fill: .group) }),
        ("table fill", { $0.content = .table(.init(columnWidths: [10], rowHeights: [10], rows: [[.init()]])); $0.fill = .solid(.white) }),
        ("child frame", { $0.content = .group(.init(children: [], childFrame: .init(x: 0, y: 0, width: 0, height: 10))) }),
        ("group stroke", { $0.content = .group(.init(children: [], childFrame: .init(x: 0, y: 0, width: 10, height: 10))); $0.stroke = .init() }),
        ("duplicate id", { let child = Element(id: $0.id, content: .shape(.init()), frame: $0.frame); $0.content = .group(.init(children: [child], childFrame: .init(x: 0, y: 0, width: 10, height: 10))) }),
        ("field kind", { try $0.editText { $0.paragraphs[0].runs = [.init(field: .init(.init(rawValue: ""), cachedText: "1"))] } }),
        ("font size", { try $0.editText { $0.paragraphs[0].runs[0].style.font.size = 0.5 } }), ("underline", { try $0.editText { $0.paragraphs[0].runs[0].style.underline = .init(rawValue: "zigzag") } }),
        ("supplemental font", { try $0.editText { $0.paragraphs[0].runs[0].style.font.supplementalFamilies = ["Jpan": "架空"] } }),
        ("bullet", { try $0.editText { $0.paragraphs[0].style.bullet = .character("ab") } }), ("numbering", { try $0.editText { $0.paragraphs[0].style.bullet = .numbered("unknown", start: 1) } }),
        ("numbering start", { try $0.editText { $0.paragraphs[0].style.bullet = .numbered("arabicPeriod", start: 0) } })
    ]
    for (name, change) in changes {
        var element = body([.init("A")])
        #expect(throws: Never.self) { try Presentation(slides: [Slide(elements: [element])]).write() }
        try change(&element)
        #expect(throws: SlideError.self, "\(name)") { try Presentation(slides: [Slide(elements: [element])]).write() }
    }
}
@Test func invalidDocumentsAreRefused() throws {
    let source = try Presentation(data: fixture()), picture = try #require(source.slides[0].elements.first { $0.image != nil })
    var script = Theme(); script.bodyFont.supplementalFamilies = ["Japanese": "架空"]
    let documents: [(String, Presentation)] = [
        ("size", .init(size: .init(width: 0, height: 540), slides: [Slide()])), ("slide id", .init(slides: [Slide(id: "a"), Slide(id: "a")])), ("script tag", .init(theme: script, slides: [Slide()])),
        ("background", .init(slides: [Slide(background: .group)])), ("image of another file", .init(slides: [Slide(elements: [picture])]))
    ]
    for (name, document) in documents { #expect(throws: SlideError.self, "\(name)") { try document.write(options: .init(losses: .report)) } }
    let slides: [(String, (inout Slide) -> Void)] = [
        ("comment", { $0.comments = [.init("確認", author: "", created: .init(timeIntervalSince1970: 0))] })
    ]
    for (name, change) in slides {
        var slide = Slide(); change(&slide)
        #expect(throws: SlideError.self, "新規スライド: \(name)") { try Presentation(slides: [slide]).write(options: .init(losses: .report)) }
    }
    // 本文の置き場所が二つあるノートのマスターでは、どちらに書くか決められない。
    var notes = try Presentation(data: changedFixture { parts in
        let path = try #require(parts.keys.first { $0.hasPrefix("ppt/notesMasters/notesMaster") }), root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        for placeholder in root.descendants("ph") where placeholder.attr("type") == "sldNum" { placeholder.set("type", "body") }
        parts[path] = Data(root.xml.utf8)
    })
    #expect(notes.slides[1].notes == nil); notes.slides[1].notes = .init("追加")
    #expect(throws: SlideError.self) { try notes.write() }
}
@Test func identityOfExistingElementsCannotChange() throws {
    var line = Slide(); line.addText("A", frame: .init(x: 0, y: 0, width: 10, height: 10)); line.addLine(from: .init(x: 0, y: 0), to: .init(x: 9, y: 9))
    line.addTable(.init(columnWidths: [10], rowHeights: [10], rows: [[.init("B")]]), frame: .init(x: 0, y: 0, width: 10, height: 10))
    let base = try saved(Presentation(slides: [line]))
    let changes: [(String, Int, (inout Element) -> Void)] = [
        ("placeholder", 0, { $0.placeholder = .init(.title) }), ("text box", 0, { $0.content = .shape(.init(.rectangle, text: $0.text)) }),
        ("connection", 1, { $0.content = .connector(.init(start: .edge(.top, of: "missing"), end: .point(.init(x: 9, y: 9)))) }), ("table frame", 2, { $0.frame = nil })
    ]
    for (name, index, change) in changes {
        var p = base; change(&p.slides[0].elements[index])
        #expect(throws: SlideError.self, "\(name)") { try p.write(options: .init(losses: .report)) }
    }
}

@Test func uninterpretedElementsStayButCannotBeMovedOrCopied() throws {
    let xml = """
    <p:graphicFrame xmlns:p="\(NS.p)" xmlns:a="\(NS.a)"><p:nvGraphicFramePr><p:cNvPr id="900" name="架空の部品"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x="12700" y="25400"/><a:ext cx="127000" cy="254000"/></p:xfrm><a:graphic><a:graphicData uri="urn:fictional:object"><f:object xmlns:f="urn:fictional:object" kind="gauge"/></a:graphicData></a:graphic></p:graphicFrame>
    """
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        try #require(root.child("cSld")?.child("spTree")).content.append(.node(try MarkupNode.parse(Data(xml.utf8), part: path, limits: .init())))
        parts[path] = Data(root.xml.utf8)
    }
    let p = try Presentation(data: data), index = p.slides[0].elements.count - 1, element = p.slides[0].elements[index]
    guard case .opaque = element.content else { Issue.record("未解釈の要素になっていません"); return }
    #expect(element.name == "架空の部品" && element.frame == .init(x: 1, y: 2, width: 10, height: 20))
    #expect(p.readWarnings.contains { $0.location.elementID == element.id || $0.location.sourceElement == "graphicFrame" })
    var q = p; q.slides[0].elements[0].frame?.x += 5; q.slides[0].elements[index].name = "名前だけ変更"
    let nodes = try shapeNodes(slideRoot(q.write().data)), before = try shapeNodes(slideRoot(data))
    #expect(nodes[index].child("graphic")?.xml == before[index].child("graphic")?.xml && nodes[index].child("xfrm")?.xml == before[index].child("xfrm")?.xml)
    q = p; q.slides[0].elements[index].frame?.x += 5
    #expect(throws: SlideError.self) { try q.write(options: .init(losses: .report)) }
    q = p; q.slides[1].elements.append(element)
    #expect(throws: SlideError.self) { try q.write(options: .init(losses: .report)) }
}

// MARK: 接続線・詳細値・複製

@Test func connectorPointsAndFrameAgree() throws {
    var slide = Slide(); let id = slide.addLine(from: .init(x: 10, y: 80), to: .init(x: 110, y: 20))
    var p = try saved(Presentation(slides: [slide]))
    guard case .connector(let line) = p.slides[0].elements[0].content else { Issue.record("接続線ではありません"); return }
    #expect(line.start == .point(.init(x: 10, y: 80)) && line.end == .point(.init(x: 110, y: 20)) && !id.isEmpty)
    p.slides[0].elements[0].content = .connector(.init(start: .point(.init(x: 200, y: 10)), end: .point(.init(x: 100, y: 60))))
    #expect(p.slides[0].elements[0].frame == .init(x: 100, y: 10, width: 100, height: 50) && p.slides[0].elements[0].isFlippedHorizontally)
    #expect(try saved(p).slides[0].elements[0].content == p.slides[0].elements[0].content)
}
@Test func nativeDetailsReturnTheOriginalAfterEdits() throws {
    var p = try Presentation(data: fixture("advanced-reading.pptx")); let slide = p.slides[0].id
    let element = try #require(p.slides[0].elements.first { $0.name == "Pattern" })
    let before = try #require(try p.nativeDetails(ofElement: element.id, onSlide: slide))
    try p.editSlide(id: slide) { try $0.editElement(id: element.id) { $0.fill = .solid(.blue) } }
    #expect(try p.nativeDetails(ofElement: element.id, onSlide: slide) == before)
    #expect(try p.sourceXML(ofElement: element.id, onSlide: slide)?.descendants(named: "pattFill").isEmpty == false)
    #expect(try saved(p).slides[0].elements.first { $0.name == "Pattern" }?.fill == .solid(.blue))
    p.slides.append(Slide(id: "new"))
    #expect(try p.nativeDetails(ofSlide: "new") == nil)
    #expect(throws: SlideError.slideNotFound(id: "missing")) { try p.nativeDetails(ofSlide: "missing") }
    #expect(try Presentation(slides: [Slide(id: "a")]).nativeDetails() == nil)
}
@Test func duplicatedSlidesCanBeEditedLikeTheOriginal() throws {
    // 参照かもしれない未知の属性は取り込めないので、既知の名前空間の未対応属性で確かめる。
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        let run = try #require(root.descendants("r").first), style = run.child("rPr")
        try #require(style).set("smtClean", "0"); parts[path] = Data(root.xml.utf8)
    }
    var p = try Presentation(data: data)
    let copy = try p.duplicateSlide(id: p.slides[0].id), index = try #require(p.slides.firstIndex { $0.id == copy })
    try p.slides[index].elements[0].editText { $0.paragraphs[0].runs[0].content = .text("複製だけ変更") }
    let q = try saved(p)
    #expect(try content(q) == content(p))
    #expect(q.slides[0].elements[0].plainText == p.slides[0].elements[0].plainText && !q.slides[0].elements[0].plainText.contains("複製") && q.slides[index].elements[0].plainText.contains("複製だけ変更"))
    let path = try #require(parts(p.write().data).keys.first { $0.contains("slides/ssclone") && !$0.contains("_rels") })
    #expect(try String(decoding: #require(parts(p.write().data)[path]), as: UTF8.self).contains("smtClean=\"0\""))
}

@Test func elementsRefuseWhatPPTXCanNotHold() throws {
    let frame = Rect(x: 0, y: 0, width: 100, height: 50), shadow = { var e = Effects(); e.shadow = Shadow(color: .black); return e }()
    var chart = Chart(.column, categories: ["A"]); chart.series = [.init(.values([1]))]
    let table = Element(id: "e", content: .table(.init(columnWidths: [100], rowHeights: [50], rows: [[.init("1")]])), frame: frame), graph = Element(id: "e", content: .chart(chart), frame: frame)
    let group = Element(id: "e", content: .group(.init(children: [Element(id: "c", content: .shape(.init(.rectangle)), frame: frame)], childFrame: frame)), frame: frame)
    let picture = Element(id: "e", content: .image(try Image(data: fixture("fixture.png"))), frame: frame)
    func deck(_ element: Element, _ change: (inout Element) -> Void = { _ in }) -> Presentation { var e = element; change(&e); return Presentation(slides: [Slide(elements: [e])]) }
    let created: [(String, Element, (inout Element) -> Void)] = [
        ("表の効果", table, { $0.effects = shadow }), ("チャートの塗り", graph, { $0.fill = .solid(.black) }), ("チャートの線", graph, { $0.stroke = .init(color: .black, width: 1) }), ("チャートの効果", graph, { $0.effects = shadow }), ("グループの厚み", group, { $0.shape3D = .init() })
    ]
    for (name, element, change) in created { _ = try deck(element).write(); #expect(throws: SlideError.self, "\(name)") { try deck(element, change).write() } }
    // 保存済みの要素を変えるとき。
    func refuses(_ name: String, _ element: Element, _ change: (inout Element) throws -> Void) throws {
        var p = try saved(deck(element)); try change(&p.slides[0].elements[0]); #expect(throws: SlideError.self, "\(name)") { try p.write(options: .init(losses: .report)) }
    }
    var changed = try saved(deck(picture)); changed.slides[0].elements[0].content = table.content; #expect(throws: SlideError.unsafeEdit(detail: "要素の種類の変更は未対応です")) { try changed.write() }
    try refuses("切り抜く形", picture) { e in guard case .image(var image) = e.content else { return }; image.mask = .inherited; e.content = .image(image) }
    var model = Slide(); model.addModel3D(.init(.init(data: try box([-1, -1, -1], [1, 1, 1]), contentType: "model/gltf-binary"), poster: try Image(data: fixture("fixture.png"))), frame: frame)
    try refuses("3Dモデルの回転", model.elements[0]) { $0.rotation = 5 }; try refuses("3Dモデルの反転", model.elements[0]) { $0.isFlippedVertically = true }
    // 未解釈の要素は、触らない限り残る。
    var opaque = try Presentation(data: changedFixture { parts in
        let path = "ppt/slides/slide1.xml"; parts[path] = parts[path]!.replacingUTF8("</p:spTree>", "<u:future xmlns:u=\"urn:fictional\"/></p:spTree>")
    })
    guard case .opaque(let value) = opaque.slides[0].elements.last?.content else { Issue.record("未解釈の要素になっていません"); return }
    opaque.slides[0].elements[opaque.slides[0].elements.count - 1].content = .opaque(.init(kind: value.kind, summary: value.summary + "変更")); #expect(throws: SlideError.self) { try opaque.write(options: .init(losses: .report)) }
}
