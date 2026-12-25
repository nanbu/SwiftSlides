import CoreFoundation
import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private let draw = "urn:oasis:names:tc:opendocument:xmlns:drawing:1.0", svg = "urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0", textNS = "urn:oasis:names:tc:opendocument:xmlns:text:1.0"
private let producer = "libreoffice.odp"
private let sharp = Color.rgb("CC0011")

/// 読み直すと変わるIDと、空の文字を除いて比べる。
private func differences(_ before: [Slide], _ after: [Slide]) throws -> [String] {
    func flatten(_ value: Any, _ path: String, into result: inout [String: String]) {
        if let object = value as? [String: Any] { for (key, item) in object where !["id", "asset", "layoutID", "pixelWidth", "pixelHeight"].contains(key) { flatten(item, path + "." + key, into: &result) } }
        else if let list = value as? [Any] { if list.isEmpty { result[path] = "[]" }; for (i, item) in list.enumerated() { flatten(item, path + "[\(i)]", into: &result) } }
        else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { result[path] = String(format: "%.2f", number.doubleValue) }
        else { result[path] = "\(value)" }
    }
    var a: [String: String] = [:], b: [String: String] = [:]
    flatten(try JSONSerialization.jsonObject(with: JSONEncoder().encode(before)), "", into: &a); flatten(try JSONSerialization.jsonObject(with: JSONEncoder().encode(after)), "", into: &b)
    return Set(a.keys).union(b.keys).sorted().compactMap { a[$0] == b[$0] || $0.contains(".link.slide") || $0.contains(".edge.of") || $0.contains(".site.of") ? nil : "\($0): \(a[$0] ?? "なし") → \(b[$0] ?? "なし")" }
}
/// 変えて保存し、読み直した値がモデルと同じことと、指定したパーツのほかはbytesまで同じことを確かめる。
@discardableResult private func edit(_ name: String = producer, _ data: Data? = nil, parts changed: Set<String> = ["content.xml"], options: WriteOptions = .init(), ignoring: [String] = [], _ change: (inout Presentation) throws -> Void) throws -> Presentation {
    let source = try data ?? fixture(name); var deck = try Presentation(data: source); try change(&deck)
    let output = try deck.write(options: options).data, result = try Presentation(data: output)
    // 空の文字はODPに書けない。
    let expected = deck.slides.map { slide in
        var slide = slide
        for i in slide.elements.indices {
            guard case .table(var table) = slide.elements[i].content else { continue }
            for r in table.rows.indices { for c in table.rows[r].indices { for p in table.rows[r][c].text.paragraphs.indices { table.rows[r][c].text.paragraphs[p].runs.removeAll { $0.content == .text("") } } } }
            slide.elements[i].content = .table(table)
        }
        return slide
    }
    let found = try differences(expected, result.slides).filter { line in !ignoring.contains { line.contains($0) } }
    #expect(found == [])
    let a = try parts(source), b = try parts(output)
    #expect(Set(a.keys).union(b.keys).filter { a[$0] != b[$0] } == changed)
    return result
}
private func contentXML(_ deck: Presentation) throws -> String { String(decoding: try parts(try deck.write().data)["content.xml"]!, as: UTF8.self) }
private func pages(_ xml: String) -> [Substring] { xml.matches(of: /(?s)<draw:page .*?<\/draw:page>/).map(\.output) }
private func shape(_ deck: inout Presentation, _ index: Int, slide: Int = 0, _ change: (inout Shape) throws -> Void) throws {
    guard case .shape(var value) = deck.slides[slide].elements[index].content else { Issue.record("図形ではありません"); return }
    try change(&value); deck.slides[slide].elements[index].content = .shape(value)
}
private func table(_ deck: inout Presentation, _ change: (inout Table) throws -> Void) throws {
    guard case .table(var value) = deck.slides[0].elements[4].content else { Issue.record("表ではありません"); return }
    try change(&value); deck.slides[0].elements[4].content = .table(value)
}
private func chart(_ deck: inout Presentation, _ change: (inout Chart) throws -> Void) throws {
    guard case .chart(var value) = deck.slides[1].elements[0].content else { Issue.record("グラフではありません"); return }
    try change(&value); deck.slides[1].elements[0].content = .chart(value)
}

@Test func odpWithoutChangesReturnsTheOriginalBytes() throws {
    for name in [producer, "styles.odp", "semantic-reading.odp"] {
        let data = try fixture(name), deck = try Presentation(data: data), result = try deck.write()
        #expect(result.data == data && result.warnings.isEmpty)
        #expect(try deck.write(as: .odp).data == data)
        var restored = deck; restored.slides[0].name += "x"; restored.slides[0].name.removeLast()
        #expect(try restored.write().data == data)
    }
}

@Test func odpElementEditKeepsEverythingElse() throws {
    let source = String(decoding: try parts(try fixture(producer))["content.xml"]!, as: UTF8.self)
    var deck = try Presentation(data: try fixture(producer)); deck.slides[0].elements[1].frame?.x += 10
    let xml = try contentXML(deck), before = pages(source), after = pages(xml)
    #expect(before.count == 2 && before[1] == after[1] && before[0] != after[0])
    // ページの外と、ほかの要素の開始タグは元のまま。
    #expect(xml.components(separatedBy: "<draw:page ")[0] == source.components(separatedBy: "<draw:page ")[0])
    func tags(_ page: Substring) -> [String] { page.matches(of: /<draw:[\w-]+ [^>]*?\/?>/).map { String($0.output).replacing(/\/?>$/, with: "") } }
    #expect(tags(after[0]).count == tags(before[0]).count && zip(tags(before[0]), tags(after[0])).filter { $0 != $1 }.count == 1)
    try edit { $0.slides[0].elements[1].frame?.x += 10 }
}

@Test func odpEditKeepsUnknownAttributesAndTheirOrder() throws {
    // LibreOfficeは、同じ意味の二つの属性のうち後のほうを使う。
    let data = try changedFixture(producer) { parts in
        let xml = String(decoding: parts["content.xml"]!, as: UTF8.self)
        let marked = xml.replacing("<draw:enhanced-geometry ", with: "<draw:enhanced-geometry draw:zz=\"1\" xmlns:fict=\"urn:fictional\" fict:aa=\"2\" draw:aa=\"3\" ")
        #expect(marked != xml); parts["content.xml"] = Data(marked.utf8)
    }
    let result = try edit(data: data) { $0.slides[0].elements[1].name = "Renamed"; $0.slides[0].elements[1].fill = .solid(sharp) }
    #expect(result.slides[0].elements[1].fill == .solid(sharp))
    var deck = try Presentation(data: data); deck.slides[0].elements[1].name = "Renamed"
    #expect(try contentXML(deck).contains(/draw:zz="1" fict:aa="2" draw:aa="3"/))
}
@discardableResult private func edit(data: Data, parts changed: Set<String> = ["content.xml"], _ change: (inout Presentation) throws -> Void) throws -> Presentation { try edit(producer, data, parts: changed, change) }

@Test func odpElementPropertiesEdit() throws {
    // 破線の定義は、共通のスタイルに足す。
    try edit(parts: ["content.xml", "styles.xml"]) { deck in
        deck.slides[0].elements[0].alternativeText = "説明 & <文>"; deck.slides[0].elements[0].link = .external("https://example.com/a?b=1&c=2")
        deck.slides[0].elements[1].rotation = 30; deck.slides[0].elements[1].isHidden = true
        deck.slides[0].elements[3].isFlippedHorizontally = true; deck.slides[0].elements[3].fill = Fill.none
        deck.slides[0].elements[3].stroke = Stroke(color: sharp, width: 3, dash: .dash)
        deck.slides[0].elements[5].frame = .init(x: 10, y: 20, width: 30, height: 40)
    }
    let linked = try edit { $0.slides[0].elements[0].link = .slide($0.slides[1].id) }
    #expect(linked.slides[0].elements[0].link == .slide(linked.slides[1].id))
    // 影とグラデーションの定義は、共通のスタイルに足す。
    try edit(parts: ["content.xml", "styles.xml"]) { deck in
        deck.slides[0].elements[1].fill = .gradient(.init(kind: .linear(angle: 90), stops: [.init(0, sharp), .init(1, .white)]))
        deck.slides[0].elements[3].effects = .init(); deck.slides[0].elements[3].effects?.shadow = Shadow(color: .rgb("112233"), blurRadius: 4, distance: 5, angle: 45)
    }
    try edit { deck in try shape(&deck, 1) { $0.geometry = .init("rightArrow") } }
}

@Test func odpColorRemovalAlsoRemovesItsOpacity() throws {
    var deck = try Presentation(data: try fixture(producer)); try shape(&deck, 1) { $0.text?.paragraphs[0].runs[0].style = .init() }
    let xml = try contentXML(deck), name = try #require(xml.firstMatch(of: /<text:span text:style-name="(\w+)">顧客集中/)?.1)
    let style = try #require(xml.firstMatch(of: try Regex("(?s)<style:style [^>]*style:name=\"\(name)\".*?</style:style>")))
    #expect(!xml[style.range].contains("fo:color") && !xml[style.range].contains("loext:opacity"))
}

@Test func odpTextEdit() throws {
    try edit { deck in try shape(&deck, 0) { $0.text?.paragraphs[0].runs.append(.init("太字", style: .init(bold: true, color: sharp))) } }
    try edit { deck in try shape(&deck, 1) { $0.text?.paragraphs[0].runs[0].content = .text("二つ  の空白\tと\n改行"); $0.text?.paragraphs[0].style.alignment = .right } }
    try edit { deck in try shape(&deck, 1) { shape in
        shape.text?.paragraphs.insert(.init("前"), at: 0); shape.text?.paragraphs.append(.init(runs: [.init("記号")], style: .init(leftMargin: 20, indent: -20, bullet: .character("★"))))
        shape.text?.insets = .init(top: 1, left: 2, bottom: 3, right: 4)
    } }
    // 変えない段落は元の要素のまま残る。
    let source = String(decoding: try parts(try fixture("styles.odp"))["content.xml"]!, as: UTF8.self)
    var deck = try Presentation(data: try fixture("styles.odp")); try shape(&deck, 0) { $0.text?.paragraphs.append(.init("最後")) }
    let original = try #require(source.firstMatch(of: /(?s)<text:p[ >].*?<\/text:p>/)).output, changed = try contentXML(deck)
    #expect(MarkupText(String(original)) == MarkupText(String(try #require(changed.firstMatch(of: /(?s)<text:p[ >].*?<\/text:p>/)).output)))
}
/// 空要素の書き方の違いだけをそろえた文字列。
private func MarkupText(_ xml: String) -> String { xml.replacing(/<([\w:-]+)([^<>]*)><\/\1>/) { "<\($0.1)\($0.2)/>" } }

@Test func odpBulletsKeepTheirListWhenOneItemChanges() throws {
    var slide = Slide(name: "List")
    let bullet = ParagraphStyle(leftMargin: 18, indent: -18, bullet: .numbered("arabicPeriod", start: 1)), nested = ParagraphStyle(level: 1, leftMargin: 54, indent: -18, bullet: .character("–"))
    slide.elements = [.init(content: .shape(.init(.rectangle, text: .init(paragraphs: [.init("前"), .init("一", style: bullet), .init("子", style: nested), .init("二", style: bullet), .init("後")]))), frame: .init(x: 10, y: 10, width: 300, height: 200))]
    let data = try Presentation(slides: [slide]).write(as: .odp).data
    func change(_ body: (inout [Paragraph]) -> Void) throws -> String {
        var output = ""
        try edit(data: data) { deck in
            try shape(&deck, 0) { var text = $0.text!; body(&text.paragraphs); $0.text = text }
            output = try contentXML(deck)
        }
        return output
    }
    func lists(_ xml: String) -> Int { xml.components(separatedBy: "<text:list ").count - 1 }
    let count = lists(String(decoding: try parts(data)["content.xml"]!, as: UTF8.self))
    #expect(try lists(change { $0[2].runs = [.init("変えた子")] }) == count)
    // 途中に足しても、番号の続く一つの箇条書きのままにする。
    let inserted = try change { $0.insert(.init("間", style: bullet), at: 3) }
    #expect(lists(inserted) == count)
    _ = try change { $0.remove(at: 2) }; _ = try change { $0[1].style = .init() }; _ = try change { $0.swapAt(0, 4) }; _ = try change { $0.removeAll { $0.style.bullet != nil } }
}

@Test func odpTableEdit() throws {
    try edit(parts: ["content.xml", "Pictures/TablePreview1.svm", "META-INF/manifest.xml"]) { deck in try table(&deck) { table in
        table.rows[0][0].text.paragraphs = [.init("新しい値")]; table.rows[1][1].fill = .solid(sharp); table.rows[1][2].borders.bottom = Stroke(color: sharp, width: 2); table.columnWidths[0] += 12
    } }
    let ignored = ["levelStyles", "insets", ": なし →"]
    try edit(parts: ["content.xml", "Pictures/TablePreview1.svm", "META-INF/manifest.xml"], ignoring: ignored) { deck in try table(&deck) { try $0.insertRows(at: 1); try $0.deleteColumns(at: 0); $0.rows[1][0].text.paragraphs = [.init("追加")] } }
    let merged = try edit(parts: ["content.xml", "Pictures/TablePreview1.svm", "META-INF/manifest.xml"], ignoring: ignored) { deck in try table(&deck) { try $0.merge(.init(rows: 0..<1, columns: 0..<2)) } }
    guard case .table(let value) = merged.slides[0].elements[4].content else { Issue.record("表"); return }
    #expect(value.merges == [.init(rows: 0..<1, columns: 0..<2)])
}

@Test func odpChartEdit() throws {
    let object = Set(["content.xml", "Object 1/content.xml", "ObjectReplacements/Object 1", "META-INF/manifest.xml"])
    let result = try edit(parts: object, ignoring: ["titleStyle", "legend."]) { deck in try chart(&deck) { chart in
        chart.title = "新しい題名"; chart.series[0].fill = .solid(sharp)
        guard case .values(var values) = chart.series[0].data else { Issue.record("値"); return }
        values[0] = 77.5; chart.series[0].data = .values(values); chart.legend = chart.legend == nil ? .init(.bottom) : nil
    } }
    guard case .chart(let value) = result.slides[1].elements[0].content, case .values(let values) = value.series[0].data else { Issue.record("グラフ"); return }
    #expect(values[0] == 77.5 && value.title == "新しい題名")
    try edit(parts: object, ignoring: [": なし →"]) { deck in try chart(&deck) { var series = $0.series[0]; series.name = "追加"; $0.series.append(series) } }
}

@Test func odpSlidesEdit() throws {
    let result = try edit(ignoring: ["insets", ": なし →"]) { deck in
        deck.slides[0].name = "改名"; deck.slides[1].background = .solid(sharp); deck.slides[1].isHidden = true; deck.slides[1].transition = .init(.push(from: .right), duration: .milliseconds(1500))
        deck.slides[0].notes?.paragraphs.append(.init("追記"))
        deck.slides[1].comments.append(SlideComment("確認", author: "架空", created: Date(timeIntervalSince1970: 1_000_000)))
        var added = Slide(name: "追加"); added.addText("新しい頁", frame: .init(x: 40, y: 40, width: 300, height: 60)); deck.slides.insert(added, at: 1)
    }
    #expect(result.slides.map(\.name) == ["改名", "追加", "Metrics"])
    let source = pages(String(decoding: try parts(try fixture(producer))["content.xml"]!, as: UTF8.self))
    var moved = try Presentation(data: try fixture(producer)); moved.slides.swapAt(0, 1)
    #expect(pages(try contentXML(moved)) == source.reversed())
    var removed = try Presentation(data: try fixture(producer)); removed.slides.removeFirst()
    let written = try removed.write()
    #expect(written.warnings.contains { $0.code == .orphanedParts })
    #expect(try pages(String(decoding: parts(written.data)["content.xml"]!, as: UTF8.self)) == [source[1]])
    removed.slides = []
    #expect(throws: SlideError.self) { try removed.write() }
}

@Test func odpRenameKeepsLinksFromOtherSlides() throws {
    var second = Slide(name: "Target"); second.addText("先", frame: .init(x: 10, y: 10, width: 100, height: 40))
    var first = Slide(name: "Source"); first.addText("元", frame: .init(x: 10, y: 10, width: 100, height: 40)); first.elements[0].link = .slide(second.id)
    let data = try Presentation(slides: [first, second]).write(as: .odp).data
    let result = try edit(data: data) { $0.slides[1].name = "名前 #1" }
    #expect(result.slides[0].elements[0].link == .slide(result.slides[1].id))
    var broken = try Presentation(data: data); broken.slides.removeLast()
    #expect(throws: SlideError.self) { try broken.write() }
}

@Test func odpDocumentPropertiesEdit() throws {
    let result = try edit(parts: ["styles.xml", "meta.xml"]) { $0.size = .init(width: 720, height: 540); $0.firstSlideNumber = 5; $0.metadata.title = "題名 & <版>" }
    #expect(result.size == .init(width: 720, height: 540) && result.metadata.title == "題名 & <版>" && result.firstSlideNumber == 5)
    try edit(parts: ["meta.xml"]) { $0.metadata.creator = "架空の作成者" }
}

@Test func odpSignaturesBlockEditingUntilRemoved() throws {
    let signature = "<document-signatures xmlns=\"urn:oasis:names:tc:opendocument:xmlns:digitalsignature:1.0\"/>"
    let data = try changedFixture(producer) { $0["META-INF/documentsignatures.xml"] = Data(signature.utf8) }
    var deck = try Presentation(data: data)
    #expect(deck.signatureStatus != .unsigned)
    #expect(try deck.write().data == data)
    deck.slides[0].name = "変更"
    #expect(throws: SlideError.self) { try deck.write() }
    deck.removeSignatures()
    let output = try parts(try deck.write().data)
    #expect(output["META-INF/documentsignatures.xml"] == nil)
}

/// 理由の文言まで確かめる。別の検査が先に断っても合格にしない。
private func rejects(_ reason: String, _ data: Data? = nil, options: ReadOptions = .init(), sourceLocation: SourceLocation = #_sourceLocation, _ change: (inout Presentation) throws -> Void) throws {
    var deck = try Presentation(data: try data ?? fixture(producer), options: options); try change(&deck)
    do { _ = try deck.write(); Issue.record("保存できてしまいました: \(reason)", sourceLocation: sourceLocation) }
    catch let error as SlideError { #expect("\(error)".contains(reason), "\(error)", sourceLocation: sourceLocation) }
}
/// content.xmlの文字列を置き換えた文書。
private func rewritten(_ name: String = "styles.odp", part: String = "content.xml", pairs: [(String, String)]) throws -> Data {
    try changedFixture(name) { parts in
        var xml = String(decoding: parts[part]!, as: UTF8.self)
        for (old, new) in pairs { try #require(xml.contains(old)); xml = xml.replacingOccurrences(of: old, with: new) }
        parts[part] = Data(xml.utf8)
    }
}

@Test func odpRejectsEditsItCannotWrite() throws {
    try rejects("文字枠と図形の切り替え") { deck in try shape(&deck, 0) { $0.isTextBox = true } }
    try rejects("表") { deck in try table(&deck) { $0.rows[0].removeLast() } }
    try rejects("表の塗りと線はセルに指定") { $0.slides[0].elements[4].fill = .solid(sharp) }
    try rejects("表のスタイルは変えられません") { deck in try table(&deck) { $0.style = .init(rawValue: "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}") } }
    try rejects("グループには") { $0.slides[0].elements[6].stroke = Stroke(color: sharp, width: 1) }
    let other = try Presentation(data: try fixture()).masters
    try rejects("マスターとテーマは変えられません") { $0.masters = other }
    try rejects("レイアウトは変えられません") { $0.slides[0].layoutID = "other" }
    try rejects("VBAのマクロを保存できません") { $0.macroProject = .init(data: Data([1]), contentType: "application/vnd.ms-office.vbaProject") }
    try rejects("寸法") { $0.slides[0].elements[1].frame?.width = -1 }
    try rejects("寸法") { $0.slides[0].elements[1].frame?.x = .nan }
    try rejects("ノートを読まずに開いた", options: .init(includesNotes: false)) { $0.slides[0].notes = .init("変更") }
    try rejects("接続先の要素があり") { deck in
        guard case .connector(var line) = deck.slides[0].elements[2].content else { Issue.record("線"); return }
        line.end = .edge(.left, of: "missing"); deck.slides[0].elements[2].content = .connector(line)
    }
    try rejects("チャートの要素の塗り") { $0.slides[1].elements[0].fill = .solid(sharp) }
    // 書けない効果は、損失として断る。許すと、残せる部分だけを書く。
    var deck = try Presentation(data: try fixture(producer)); deck.slides[0].elements[1].effects = .init(); deck.slides[0].elements[1].effects?.reflection = .init()
    #expect(throws: SlideError.self) { try deck.write() }
    #expect(try deck.write(options: .init(losses: .report)).warnings.contains { $0.code == .droppedContent })
}

@Test func odpRejectsEditsNextToContentItDoesNotUnderstand() throws {
    // 解釈していない行内要素のある段落は、書式だけを変えられる。
    let inline = try rewritten(pairs: [("Hello<text:s", "Hello<text:fictional/><text:s")])
    try rejects("解釈していない内容を含む段落", inline) { deck in try shape(&deck, 0) { $0.text?.paragraphs[0].runs[0].content = .text("変更") } }
    var styled = try Presentation(data: inline); try shape(&styled, 0) { $0.text?.paragraphs.append(.init("最後")) }
    #expect(try contentXML(styled).contains("<text:fictional"))
    // 中身を解釈しない要素は、位置だけを変えられる。
    let opaque = try rewritten(pairs: [("<draw:g xml:id", "<draw:fictional svg:x=\"1cm\" svg:y=\"1cm\" svg:width=\"2cm\" svg:height=\"2cm\"/><draw:g xml:id")])
    // ノートのページにほかの内容があるとき。
    let crowded = try rewritten(pairs: [("<presentation:notes>", "<presentation:notes><draw:rect svg:x=\"0pt\" svg:y=\"0pt\" svg:width=\"1pt\" svg:height=\"1pt\"/>")])
    try rejects("ほかの内容があるため、ノートを消せません", crowded) { $0.slides[0].notes = nil }
    try rejects("ノートの枠の書式は変えられません") { $0.slides[0].notes?.insets = .init(top: 1, left: 1, bottom: 1, right: 1) }
    var moved = try Presentation(data: opaque); let index = try #require(moved.slides[0].elements.firstIndex { if case .opaque = $0.content { true } else { false } })
    moved.slides[0].elements[index].name = "Named"
    #expect(try contentXML(moved).contains("<draw:fictional"))
    // 二つの枠が同じグラフを参照している文書。
    let shared = try changedFixture(producer) { parts in
        let xml = String(decoding: parts["content.xml"]!, as: UTF8.self), frame = try #require(xml.firstMatch(of: /(?s)<draw:frame (?:(?!<draw:frame ).)*?<draw:object .*?<\/draw:frame>/)).output
        parts["content.xml"] = Data(xml.replacingOccurrences(of: frame, with: frame + frame).utf8)
    }
    try rejects("ほかの要素と共有しているグラフ", shared) { deck in for i in 0..<2 { guard case .chart(var value) = deck.slides[1].elements[i].content else { Issue.record("グラフ"); return }; value.title = "題名 \(i)"; deck.slides[1].elements[i].content = .chart(value) } }
}

@Test func odpRejectsEditsOfAnimatedContent() throws {
    let timing = "<anim:par xmlns:anim=\"urn:oasis:names:tc:opendocument:xmlns:animation:1.0\" xmlns:smil=\"urn:oasis:names:tc:opendocument:xmlns:smil-compatible:1.0\" presentation:node-type=\"timing-root\"><anim:seq presentation:node-type=\"main-sequence\"><anim:par smil:begin=\"next\"><anim:par smil:begin=\"0s\"><anim:par smil:begin=\"0s\" presentation:node-type=\"on-click\" presentation:preset-class=\"entrance\" presentation:preset-id=\"ooo-entrance-appear\"><anim:set smil:begin=\"0s\" smil:dur=\"0.001s\" smil:targetElement=\"rect-one\" smil:attributeName=\"visibility\" smil:to=\"visible\"/></anim:par></anim:par></anim:par></anim:seq></anim:par>"
    let data = try rewritten(pairs: [("<presentation:notes>", timing + "<presentation:notes>")])
    let deck = try Presentation(data: data)
    #expect(!deck.slides[0].animations.isEmpty)
    try rejects("動きの付いた要素は消せません", data) { $0.slides[0].elements.removeFirst() }
    try rejects("すべて消すことだけができます", data) { $0.slides[0].animations.append($0.slides[0].animations[0]) }
    let result = try edit(data: data) { $0.slides[0].elements[0].frame?.x += 5 }
    #expect(result.slides[0].animations.count == deck.slides[0].animations.count)
    let cleared = try edit(data: data) { $0.slides[0].animations = []; $0.slides[0].elements.removeFirst() }
    #expect(cleared.slides[0].animations.isEmpty)
}

@Test func odpEditPlanListsChangedParts() throws {
    var deck = try Presentation(data: try fixture(producer))
    let copy = try deck.planWrite()
    #expect(copy.canSave && copy.changedPartCount == 0 && copy.profile == nil && copy.actions.contains { $0.part == "content.xml" })
    deck.slides[0].elements[1].name = "Renamed"
    #expect(try deck.planWrite().actions.filter { $0.kind != .copy }.map(\.part) == ["content.xml"])
    // 形式を変えるときは、すべて新しいパーツになる。
    let converted = try deck.planWrite(as: .pptx, options: .init(losses: .report))
    #expect(!converted.actions.isEmpty && converted.actions.allSatisfy { $0.kind == .create })
}

@Test func odpSubtitleKeepsNoBulletInPPTX() throws {
    var deck = Presentation()
    try deck.addSlide(layout: .title) { try $0.setText("題名", in: .title); try $0.setText("副題", in: .subtitle) }
    let odp = try Presentation(data: try deck.write(as: .odp).data), result = try Presentation(data: try odp.write(as: .pptx).data)
    let layout = try #require(result.masters.first?.layouts.first { $0.id == result.slides[0].layoutID })
    let frame = try #require(layout.elements.first { $0.placeholder?.kind == .subtitle })
    #expect(frame.text?.levelStyles.count == 9 && frame.text?.levelStyles.allSatisfy { $0.paragraph.bullet == Bullet.none } == true)
}

@Test func odpFillEditClearsTheCopyInTheParagraphStyle() throws {
    // LibreOfficeは、図形の塗りを段落書式にも書き、そちらを優先して読む。
    var deck = try Presentation(data: try fixture(producer))
    let before = try contentXML(deck), index = try #require(deck.slides[0].elements.firstIndex { $0.text?.plainText == "実行" })
    func paragraphStyle(_ xml: String) throws -> String {
        let shape = try #require(xml.matches(of: /(?s)<draw:custom-shape.*?<\/draw:custom-shape>/).map { String($0.output) }.first { $0.contains("実行") })
        let name = String(try #require(shape.firstMatch(of: /draw:text-style-name="([^"]+)"/)).output.1)
        return try #require(xml.matches(of: /(?s)<style:style .*?<\/style:style>/).map { String($0.output) }.first { $0.contains("style:name=\"\(name)\"") && $0.contains("style:family=\"paragraph\"") })
    }
    let original = try paragraphStyle(before); #expect(original.contains("draw:fill=\"gradient\""))
    deck.slides[0].elements[index].fill = .solid(sharp); let after = try contentXML(deck), edited = try paragraphStyle(after)
    #expect(!edited.contains("draw:fill") && edited.contains("fo:text-align=\"left\"") && after.contains(original))
    // 塗り以外の変更では、段落書式に触れない。
    deck = try Presentation(data: try fixture(producer))
    deck.slides[0].elements[index].frame?.x += 5
    #expect(try paragraphStyle(try contentXML(deck)) == original)
}

@Test func odpMediaCommentsTransitionsAndPicturesEdit() throws {
    func blank(_ elements: [Element]) -> Slide { var slide = Slide(); slide.elements = elements; return slide }
    let picture = try Image(data: fixture("fixture.png")), frame = Rect(x: 40, y: 40, width: 80, height: 60)
    var first = blank([Element(id: "a", name: "Sound", content: .media(.init(audio: Asset(data: Data("Fictional audio".utf8), contentType: "audio/mpeg"))), frame: frame),
                       Element(id: "p", name: "Picture", content: .image(picture), frame: .init(x: 200, y: 40, width: 80, height: 60)),
                       Element(id: "s", name: "Box", content: .shape(.init(.rectangle)), frame: .init(x: 40, y: 200, width: 80, height: 60)),
                       Element(id: "t", name: "Box 2", content: .shape(.init(.rectangle)), frame: .init(x: 240, y: 300, width: 80, height: 60))])
    let line = try first.addConnector(from: .edge(.right, of: "s"), to: .edge(.left, of: "t")); first.transition = .init(.fade, duration: .seconds(1))
    for text in ["一", "二"] { first.addComment(text, author: .init("架空 花子", initials: "花"), created: Date(timeIntervalSince1970: 1_700_000_000)) }
    let data = try Presentation(slides: [first]).write(as: .odp).data, source = try Presentation(data: data)
    func change(_ parts: Set<String> = ["content.xml"], _ body: (inout Slide) throws -> Void) throws -> Slide { try edit("作成", data, parts: parts) { try body(&$0.slides[0]) }.slides[0] }
    #expect(source.slides[0].comments.count == 2 && source.slides[0].transition != nil)
    let quiet = try change { slide in guard case .media(var media) = slide.elements[0].content else { return }; media.playback.loops = true; media.playback.volume = 0.25; slide.elements[0].content = .media(media) }
    guard case .media(let media) = quiet.elements[0].content else { Issue.record("音声"); return }
    #expect(media.playback.loops && media.playback.volume == 0.25)
    #expect(try change { $0.comments[1].text = .init("直した") }.comments.map(\.text.plainText) == ["一", "直した"])
    #expect(try change { $0.comments.removeFirst() }.comments.map(\.text.plainText) == ["二"])
    #expect(try change { $0.comments = [] }.comments.isEmpty)
    #expect(try change { $0.transition = nil }.transition == nil)
    #expect(try change { $0.transition = .init(.push(from: .left), duration: .seconds(2)) }.transition?.effect == .push(from: .left))
    // 画像の差し替え。
    var deck = source; var bytes = try fixture("fixture.png"); bytes.append(0)
    deck.slides[0].elements[1].content = .image(try Image(data: bytes))
    let replaced = try Presentation(data: try deck.write().data)
    guard case .image(let result) = replaced.slides[0].elements[1].content else { Issue.record("画像"); return }
    #expect(try replaced.data(for: result.asset) == bytes)
    // 接続線のつなぎ先。
    let index = try #require(source.slides[0].elements.firstIndex { if case .connector = $0.content { true } else { false } }); _ = line
    let moved = try change { slide in
        guard case .connector(var connector) = slide.elements[index].content else { return }
        connector.end = .edge(.top, of: slide.elements[3].id); slide.elements[index].content = .connector(connector)
    }
    guard case .connector(let connector) = moved.elements[index].content else { Issue.record("線"); return }
    #expect(connector.end == .edge(.top, of: moved.elements[3].id) && connector.start == .edge(.right, of: moved.elements[2].id))
}

@Test func odpRotationAndFlipsSurviveBothFormats() throws {
    var slide = Slide()
    for (i, (angle, h, v)) in [(0.0, false, false), (30, false, false), (30, true, false), (30, false, true), (30, true, true), (0, true, false), (200, true, false)].enumerated() {
        var element = Element(id: "r\(i)", name: "R\(i)", content: .shape(.init("rightArrow", text: .init("AB"))), frame: .init(x: 40 + Double(i) * 90, y: 100, width: 70, height: 30))
        element.rotation = angle; element.isFlippedHorizontally = h; element.isFlippedVertically = v; slide.elements.append(element)
    }
    let odp = try Presentation(data: try Presentation(slides: [slide]).write(as: .odp).data), pptx = try Presentation(data: try odp.write(as: .pptx).data)
    for result in [odp, pptx] {
        for (a, b) in zip(slide.elements, result.slides[0].elements) {
            #expect(abs(a.rotation - b.rotation) < 0.01 && a.isFlippedHorizontally == b.isFlippedHorizontally && a.isFlippedVertically == b.isFlippedVertically, "\(a.name)")
            #expect(abs(a.frame!.x - b.frame!.x) < 0.02 && abs(a.frame!.y - b.frame!.y) < 0.02 && abs(a.frame!.width - b.frame!.width) < 0.02, "\(a.name)")
        }
    }
}
