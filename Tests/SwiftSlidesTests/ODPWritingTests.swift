import CoreFoundation
import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

/// 1行ずつの差。IDと、読み直すと変わる資源の置き場所は比べない。
private func differences<T: Encodable>(_ before: T, _ after: T) throws -> [String] {
    func flatten(_ value: Any, _ path: String, into result: inout [String: String]) {
        if let object = value as? [String: Any] { for (key, item) in object where !["id", "asset", "layoutID", "pixelWidth", "pixelHeight"].contains(key) { flatten(item, path + "." + key, into: &result) } }
        else if let list = value as? [Any] { if list.isEmpty { result[path] = "[]" }; for (i, item) in list.enumerated() { flatten(item, path + "[\(i)]", into: &result) } }
        else if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { result[path] = String(format: "%.3f", number.doubleValue) }
        else { result[path] = "\(value)" }
    }
    var a: [String: String] = [:], b: [String: String] = [:]
    flatten(try JSONSerialization.jsonObject(with: JSONEncoder().encode(before)), "", into: &a); flatten(try JSONSerialization.jsonObject(with: JSONEncoder().encode(after)), "", into: &b)
    return Set(a.keys).union(b.keys).sorted().compactMap { a[$0] == b[$0] ? nil : "\($0): \(a[$0] ?? "なし") → \(b[$0] ?? "なし")" }
}
private func trip(_ deck: Presentation) throws -> Presentation { try Presentation(data: deck.write(as: .odp).data) }
private func blank(_ elements: [Element] = []) -> Slide { Slide(name: "Fictional", elements: elements) }
private func shape(_ id: String, _ geometry: ShapeGeometry, _ text: TextBody? = nil, isTextBox: Bool = false, at y: Double = 40) -> Element {
    Element(id: id, name: "Fictional \(id)", content: .shape(.init(geometry, text: text, isTextBox: isTextBox)), frame: .init(x: 40, y: y, width: 240, height: 120))
}

@Test func odpShapesAndPaintsReadBackEqual() throws {
    var elements: [Element] = []
    let shadow = Shadow(color: .rgb("112233").opacity(0.5), blurRadius: 4, distance: 5, angle: 45)
    for (i, geometry) in [ShapeGeometry.rectangle, .ellipse, .init("roundRect", adjustments: ["adj": 25_000]), .init("rightArrow"), .init("wedgeRectCallout", adjustments: ["adj1": 10_000, "adj2": 80_000])].enumerated() {
        var e = shape("p\(i)", geometry, at: 20 + Double(i) * 90)
        e.fill = .solid(.rgb("2364AA").opacity(0.75)); e.stroke = Stroke(color: .rgb("AA0000"), width: 2, dash: .dash); e.rotation = Double(i) * 20; e.isFlippedHorizontally = i == 3
        elements.append(e)
    }
    var path = ShapePath(size: .init(width: 100, height: 60)); path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: 100, y: 30)); path.addCurve(to: .init(x: 0, y: 60), control1: .init(x: 60, y: 60), control2: .init(x: 30, y: 50)); path.close()
    var custom = shape("path", .init(path)); custom.fill = .gradient(.init(kind: .linear(angle: 90), stops: [.init(0, .rgb("FF0000")), .init(0.4, .rgb("00FF00").opacity(0.5)), .init(1, .rgb("0000FF"))])); custom.stroke = Stroke.none; custom.rotation = 30; custom.isFlippedVertically = true
    var radial = shape("radial", .rectangle); radial.fill = .gradient(.radial(from: .white, to: .rgb("123456"))); radial.effects = .init(); radial.effects?.shadow = shadow
    var glow = shape("glow", .rectangle); glow.fill = Fill.none; glow.stroke = Stroke(color: .black, width: 1); glow.effects = .init(); glow.effects?.glow = .init(color: .rgb("FFCC00"), radius: 6); glow.effects?.softEdgeRadius = 3; glow.isHidden = true; glow.isDecorative = true; glow.alternativeText = "Fictional glow"; glow.link = .external("https://example.com/")
    elements += [custom, radial, glow]
    var line = Element(id: "line", name: "Line", content: .connector(.init(start: .point(.init(x: 300, y: 200)), end: .point(.init(x: 100, y: 50)))))
    line.stroke = Stroke(color: .rgb("444444"), width: 3); line.stroke?.endArrow = .triangle; line.stroke?.startArrow = .oval
    let joined = Element(id: "joined", name: "Joined", content: .connector(.init(.init("bentConnector3"), start: .edge(.right, of: "p0"), end: .site(2, of: "p1"))), frame: .init(x: 280, y: 80, width: 30, height: 40))
    elements += [line, joined]
    let group = Element(id: "group", name: "Group", content: .group(.init(children: [shape("g1", .rectangle), shape("g2", .ellipse, at: 200)], childFrame: .init(x: 40, y: 40, width: 240, height: 280))), frame: .init(x: 40, y: 40, width: 240, height: 280))
    elements.append(group)
    let deck = Presentation(slides: [blank(elements)]), result = try trip(deck)
    // 接続先のIDは、ファイルの中の名前になる。
    #expect(try differences(deck.slides, result.slides).filter { !$0.contains(".edge.of:") && !$0.contains(".site.of:") } == [])
    guard case .connector(let connector) = result.slides[0].elements[9].content else { Issue.record("接続線"); return }
    #expect(connector.start == .edge(.right, of: result.slides[0].elements[0].id) && connector.end == .site(2, of: result.slides[0].elements[1].id))
}

@Test func odpTextReadsBackEqual() throws {
    var tabs = ParagraphStyle(leftMargin: 10, indent: 5); tabs.tabStops = [.init(72), .init(144, alignment: .right)]
    var body = TextBody(paragraphs: [
        .init(runs: [.init("太字", style: .init(font: .init(family: "Helvetica", size: 24, eastAsianFamily: "Hiragino Sans"), bold: true, italic: false, color: .rgb("AA2200"))), .init("  二つの空白 と\tタブ\n改行"), .init("link", link: .external("https://example.com/a?b=c"))], style: .init(alignment: .center, lineSpacing: .percentage(1.2), spaceBefore: .points(6), spaceAfter: .points(3))),
        .init(runs: [.init("bullet")], style: .init(leftMargin: 18, indent: -18, bullet: .character("•"))),
        .init(runs: [.init("nested")], style: .init(level: 1, leftMargin: 54, indent: -18, bullet: .numbered("arabicPeriod", start: 3))),
        .init(runs: [.init("plain")], style: tabs),
        .init()
    ])
    var fancy = TextStyle(); fancy.underline = .init(rawValue: "wavyHeavy"); fancy.strikethrough = .double; fancy.capitalization = .small; fancy.highlight = .rgb("FFFF00"); fancy.spacing = 2; fancy.baselineOffset = 0.3; fancy.language = "ja-JP"
    body.paragraphs.append(.init(runs: [.init("fancy", style: fancy), .init(field: .init(.slideNumber, cachedText: "1"))]))
    body.insets = .init(top: 1, left: 2, bottom: 3, right: 4); body.verticalAlignment = .center; body.wrapsText = false; body.autofit = .shrinkText(); body.columnCount = 2; body.columnSpacing = 12
    var vertical = TextBody("縦書き"); vertical.direction = .verticalEastAsian; var level = TextLevelStyle(); level.paragraph.alignment = .right; level.text.font.size = 30; vertical.levelStyles = [level]
    var title = Element(id: "title", name: "Title", content: .shape(.init(.inherited, text: .init("題名")))); title.placeholder = .init(.title)
    var content = Element(id: "content", name: "Content", content: .shape(.init(.inherited, text: .init(paragraphs: [.init("one"), .init("two", style: .init(level: 1)), .init("none", style: .init(bullet: Bullet.none))])))); content.placeholder = .init(.object, index: 1)
    var slide = blank([shape("text", .rectangle, body, isTextBox: true), shape("vertical", .ellipse, vertical, at: 200)]); slide.notes = .init(paragraphs: [.init("note 1"), .init("note 2")])
    var deck = Presentation(slides: [slide])
    try deck.addSlide(layout: .titleAndContent) { $0.name = "Second"; $0.elements = [title, content] }
    let result = try trip(deck)
    // 枠の位置はファイルに書く。本文の枠の種類は、ODPでは一つしかない。
    let found = try differences(deck.slides, result.slides).filter { !$0.contains(".frame.") && !$0.contains(".placeholder.") }
    #expect(found == ["[1].elements[1].content.shape._0.text.paragraphs[2].style.indent: なし → -18.000", "[1].elements[1].content.shape._0.text.paragraphs[2].style.leftMargin: なし → 18.000"])
    #expect(result.slides[1].elements.map { $0.placeholder?.kind } == [.title, .body])
}

@Test func odpTablesPicturesMediaAndSlidesReadBackEqual() throws {
    var table = Table(columnWidths: [100, 140], rowHeights: [30, 40, 30], rows: [[.init("Head"), .init("B")], [.init("1"), .init("2")], [.init("merged"), .init()]]); table.showsHeaderRow = true; table.showsBandedRows = false
    table.rows[0][0].fill = .solid(.rgb("DDEEFF")); table.rows[0][0].borders = .all(.init(color: .rgb("333333"), width: 1)); table.rows[0][1].insets = .init(5); table.rows[0][1].verticalAlignment = .bottom
    table.rows[1][0].value = .init(type: "float", lexicalValue: "1"); table.rows[1][1].text = .init("bold", style: .init(bold: true)); try table.merge(.init(rows: 2..<3, columns: 0..<2))
    let picture = try Image(data: fixture("fixture.png"))
    var image = Element(id: "image", name: "Image", content: .image(picture), frame: .init(x: 300, y: 40, width: 80, height: 60)); image.alternativeText = "Fictional picture"; image.rotation = 15
    if case .image(var value) = image.content { value.crop = .init(top: 0.1, left: 0.2, bottom: 0, right: 0.25); value.adjustments = .init(opacity: 0.5, brightness: 0.2, isGrayscale: true); image.content = .image(value) }
    var media = Media(audio: Asset(data: Data("Fictional audio".utf8), contentType: "audio/mpeg")); media.playback.loops = true; media.playback.volume = 0.5
    let sound = Element(id: "audio", name: "Audio", content: .media(media), frame: .init(x: 300, y: 200, width: 40, height: 40))
    let grid = Element(id: "table", name: "Table", content: .table(table), frame: .init(x: 40, y: 40, width: 240, height: table.rowHeights.reduce(0, +)))
    var first = blank([grid, image, sound]); first.background = .solid(.rgb("FAFAFA")); first.isHidden = true; first.showsMasterShapes = false
    first.transition = .init(.push(from: .bottom), duration: .seconds(0.8)); first.transition?.advancesAfter = .seconds(4)
    first.addComment("Fictional comment", author: .init("Fictional Reviewer", initials: "FR"), created: Date(timeIntervalSince1970: 1_700_000_000)); first.comments[0].position = .init(x: 10, y: 20); first.comments[0].isResolved = true
    let target = TextBody(paragraphs: [Paragraph(runs: [TextRun("jump", link: .slide(first.id))])])
    var second = blank([shape("jump", .rectangle, target)]); second.name = "Second"
    var deck = Presentation(slides: [first, second], metadata: .init(title: "Fictional", subject: "S", creator: "C", description: "D", keywords: "K")); deck.firstSlideNumber = 5
    let result = try trip(deck)
    #expect(result.metadata == deck.metadata && result.firstSlideNumber == 5 && result.size == deck.size)
    // 結合で隠れたセルの空の段落は、書かない。
    #expect(try differences(deck.slides, result.slides).filter { !$0.contains(".rows[2][1].") && !$0.contains(".link.slide.") } == [])
    guard case .shape(let jump) = result.slides[1].elements[0].content else { Issue.record("図形"); return }
    #expect(jump.text?.paragraphs[0].runs[0].link == .slide(result.slides[0].id))
}

@Test func odpChartsReadBackEqual() throws {
    var charts: [Chart] = []
    for kind in [Chart.Kind.column, .bar, .line, .area, .pie, .doughnut, .radar, .stock] {
        var chart = Chart(kind, title: "Fictional \(kind.rawValue)", categories: ["A", "B", "C"])
        for i in 0..<(kind == .pie ? 1 : kind == .stock ? 3 : 2) { chart.addSeries(values: [Double(9 - i), nil, Double(7 - i)], name: "S\(i)") }
        chart.legend = .init(.bottom); chart.valueAxis.minimum = 0; chart.valueAxis.majorGridlines = Stroke(color: .rgb("CCCCCC"), width: 0.5); charts.append(chart)
    }
    var scatter = Chart(.scatter); scatter.addSeries(points: [.init(x: 1, y: 2), .init(x: 3, y: 4.5)], name: "P"); scatter.series[0].trendlines = [.init(.polynomial(order: 3), showsEquation: true)]; scatter.series[0].errorBars = .init(.percentage(0.1)); charts.append(scatter)
    var bubble = Chart(.bubble); bubble.addSeries(points: [.init(x: 1, y: 2, size: 5), .init(x: 3, y: 4, size: 6)], name: "P"); charts.append(bubble)
    var dates = Chart(.line, categories: .dates([.init(year: 2026, month: 1, day: 5), .init(year: 2026, month: 2, day: 5)])); dates.addSeries(values: [1, 2], name: "D"); charts.append(dates)
    var combo = Chart(.column, grouping: .stacked, categories: .nested([["2026", "H1"], ["2026", "H2"], ["2027", "H1"]])); combo.addSeries(values: [1, 2, 3], name: "bars"); combo.addSeries(values: [0.1, 0.2, 0.3], name: "line", kind: .line, axis: .secondary)
    combo.secondaryValueAxis.numberFormat = "0%"; combo.valueAxis.title = "Axis"; combo.series[0].pointStyles[1] = .init(fill: .solid(.rgb("FF0000"))); combo.labels = .init(position: .center); combo.categoryAxis.isReversed = true; combo.columnGap = 0.5; charts.append(combo)
    let deck = Presentation(slides: charts.enumerated().map { i, chart in var s = blank([Element(id: "chart", name: "Chart", content: .chart(chart), frame: .init(x: 40, y: 40, width: 400, height: 300))]); s.name = "Chart \(i)"; return s }), result = try trip(deck)
    // 見た目を決めるために書いた書式は、値になって戻る。
    let found = try differences(deck.slides, result.slides).filter { d in !d.contains(": なし →") || !["Style", ".stroke", ".fill", "columnGap"].contains(where: d.contains) }
    #expect(found == ["[10].elements[0].content.chart._0.categoryAxis.numberFormat: なし → yyyy/mm/dd"])
}

@Test func odpRejectsValuesItCannotWrite() throws {
    func rejects(_ reason: String, sourceLocation: SourceLocation = #_sourceLocation, _ change: (inout Presentation) throws -> Void) rethrows {
        var deck = Presentation(slides: [blank([shape("a", .rectangle, .init("本文")), shape("b", .rectangle, at: 200)])]); try change(&deck)
        #expect(sourceLocation: sourceLocation) { try deck.write(as: .odp, options: .init(losses: .report)) } throws: { "\($0)".contains(reason) || $0.localizedDescription.contains(reason) }
    }
    func edit(_ change: @escaping (inout Element) -> Void) -> (inout Presentation) throws -> Void { { change(&$0.slides[0].elements[0]) } }
    func write(_ change: @escaping (inout TextBody) -> Void) -> (inout Presentation) throws -> Void {
        edit { element in guard case .shape(var value) = element.content, var text = value.text else { return }; change(&text); value.text = text; element.content = .shape(value) }
    }
    let red = Color.rgb("AA0000")
    rejects("スライドが1枚以上") { $0.slides = [] }
    rejects("スライド寸法") { $0.size.width = 0 }
    rejects("スライドID") { $0.slides.append($0.slides[0]) }
    rejects("要素ID") { $0.slides[0].elements[1] = $0.slides[0].elements[0] }
    try rejects("負の寸法", edit { $0.frame?.width = -1 })
    try rejects("非有限", edit { $0.frame?.x = .infinity })
    try rejects("非有限", edit { $0.rotation = .nan })
    try rejects("制御文字", edit { $0.name = "\u{1}" })
    try rejects("制御文字", write { $0 = .init("\u{1}") })
    try rejects("段落レベル", write { $0.paragraphs[0].style.level = 9 })
    try rejects("記号は1文字", write { $0.paragraphs[0].style.bullet = .character("ab") })
    try rejects("開始値", write { $0.paragraphs[0].style.bullet = .numbered("arabicPeriod", start: 0) })
    try rejects("段組み", write { $0.columnCount = 17 })
    try rejects("文字の大きさ", write { $0.paragraphs[0].runs[0].style.font.size = 0 })
    try rejects("リンク先がありません", edit { $0.link = .external("") })
    rejects("線の太さ") { deck in
        var table = Table(columnWidths: [100], rowHeights: [40], rows: [[.init("A")]]); table.rows[0][0].borders.top = Stroke(color: red, width: -1)
        deck.slides[0].elements[0].content = .table(table)
    }
    try rejects("2つ以上", edit { $0.fill = .gradient(.init(kind: .linear(angle: 0, isScaled: false), stops: [.init(0, red)])) })
    try rejects("角度が不正", edit { $0.fill = .gradient(.init(kind: .linear(angle: .nan, isScaled: false), stops: [.init(0, red), .init(1, red)])) })
    rejects("時間が負") { $0.slides[0].transition = SlideTransition(.fade, duration: .seconds(-1)) }
    rejects("時間が負") { $0.slides[0].transition = SlideTransition(.fade); $0.slides[0].transition?.advancesAfter = .seconds(-1) }
    rejects("音量") { $0.slides[0].elements[0].content = .media(Media(audio: Asset(data: Data([1]), contentType: "audio/mpeg"), playback: .init(volume: -1))) }
    rejects("パスが不正") { deck in
        guard case .shape(var value) = deck.slides[0].elements[0].content else { return }
        var path = ShapePath(size: .init(width: 0, height: 10)); path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: 1, y: 1)); value.geometry = .init(path); deck.slides[0].elements[0].content = .shape(value)
    }
    rejects("パーツがありません") { $0.slides[0].elements[0].content = .image(Image(asset: Asset(part: "Pictures/missing.png", contentType: "image/png"))) }
}
