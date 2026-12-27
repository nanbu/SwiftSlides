import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private func deck(_ body: TextBody) -> Presentation { Presentation(slides: [Slide(elements: [.init(content: .shape(.init(text: body, isTextBox: true)), frame: .init(x: 40, y: 40, width: 500, height: 200))])]) }
private func body(_ p: Presentation) throws -> TextBody { try #require(p.slides[0].elements[0].text) }
private func losses(_ p: Presentation, _ format: PresentationFormat) throws -> [String] { try p.write(as: format, options: .init(losses: .report)).warnings.compactMap { $0.feature?.rawValue }.filter { ["TXT-011", "TXT-016", "TXT-019"].contains($0) } }
private func png() throws -> Asset { try Image(data: fixture("fixture.png")).asset }

// MARK: 文字の変形

@Test func everyWarpRoundTrips() throws {
    for style in TextWarp.Style.allCases {
        var text = TextBody("架空の見出し"); text.warp = .init(style); #expect(try body(saved(deck(text))).warp == .init(style))
    }
    #expect(TextWarp.Style.allCases.count == 41)
}
@Test func warpsAreEditedInPlace() throws {
    var text = TextBody("架空"); text.warp = .init(.archUp, adjustments: ["adj": 9_000_000]); text.autofit = .resizeShape
    var p = try saved(deck(text)); #expect(try body(p).warp == text.warp); #expect(!p.readWarnings.contains { $0.feature == "TXT-019" })
    try p.slides[0].elements[0].editText { $0.warp?.adjustments["adj"] = 8_000_000 }; p = try saved(p); #expect(try body(p).warp?.adjustments == ["adj": 8_000_000])
    try p.slides[0].elements[0].editText { $0.warp = .init(.wave1) }; p = try saved(p); #expect(try body(p).warp == .init(.wave1) && body(p).autofit == .resizeShape)
    try p.slides[0].elements[0].editText { $0.warp = nil }; #expect(try body(saved(p)).warp == nil)
    #expect(try losses(deck(text), .odp) == ["TXT-019"] && losses(deck(text), .keyx) == ["TXT-019"])
    text.warp = TextWarp.none; #expect(try losses(deck(text), .odp).isEmpty)
}
@Test func unknownWarpsAreKept() throws {
    var text = TextBody("架空"); text.warp = .init(.archUp); var files = try parts(deck(text).write().data)
    files["ppt/slides/slide1.xml"] = files["ppt/slides/slide1.xml"]!.replacingUTF8("textArchUp", "textFuture")
    var p = try Presentation(data: ZIPWriter.write(files, compress: true)); #expect(try body(p).warp == nil); #expect(p.readWarnings.contains { $0.feature == "TXT-019" })
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].content = .text("後") }
    #expect(try String(decoding: parts(p.write().data)["ppt/slides/slide1.xml"]!, as: UTF8.self).contains("textFuture"))
    #expect(try losses(p, .odp) == ["TXT-019"])
}

// MARK: 画像の箇条書き記号

private func bulleted() throws -> TextBody { TextBody(paragraphs: [.init("一", style: .init(leftMargin: 20, indent: -20, bullet: .image(try png()))), .init("二", style: .init(leftMargin: 20, indent: -20, bullet: .image(try png())))]) }
private func bulletData(_ p: Presentation, _ bullet: Bullet?) throws -> Data? { if case .image(let asset) = bullet { try p.data(for: asset) } else { nil } }

@Test(arguments: [PresentationFormat.pptx, .odp]) func pictureBulletsRoundTrip(_ format: PresentationFormat) throws {
    let data = try deck(bulleted()).write(as: format).data; var p = try Presentation(data: data)
    #expect(!p.readWarnings.contains { $0.feature == "TXT-011" })
    for paragraph in try body(p).paragraphs { #expect(try bulletData(p, paragraph.style.bullet) == fixture("fixture.png")) }
    #expect(try p.write().data == data)
    // ODPの記号は文字の3/4の高さにする。文字と同じ大きさでは、続く行の記号がつながって見える。
    if format == .odp { #expect(String(decoding: try parts(data)["content.xml"]!, as: UTF8.self).contains("fo:height=\"13.5pt\"")) }
    // 同じ画像は一つのパーツにまとまる。
    #expect(try parts(data).keys.filter { $0.hasSuffix(".png") }.count == 1)
    try p.slides[0].elements[0].editText { $0.paragraphs[0].style.bullet = .character("•"); $0.paragraphs.append(.init("三", style: .init(leftMargin: 20, indent: -20, bullet: $0.paragraphs[1].style.bullet))) }
    let q = try saved(p), list = try body(q).paragraphs
    #expect(list[0].style.bullet == .character("•")); for i in 1...2 { #expect(try bulletData(q, list[i].style.bullet) == fixture("fixture.png")) }
    // もう一方の形式へも、画像のまま移る。
    let other = try Presentation(data: p.write(as: format == .pptx ? .odp : .pptx).data)
    #expect(try bulletData(other, body(other).paragraphs[1].style.bullet) == fixture("fixture.png"))
}
@Test func pictureBulletsWorkInMastersAndCopies() throws {
    var p = deck(TextBody("架空")); p.masters[0].bodyStyles[0].paragraph.bullet = .image(try png())
    p.slides[0].layoutID = p.masters[0].layouts[1].id
    var q = try saved(p); #expect(try bulletData(q, q.masters[0].bodyStyles[0].paragraph.bullet) == fixture("fixture.png"))
    q.masters[0].bodyStyles[1].paragraph.bullet = q.masters[0].bodyStyles[0].paragraph.bullet
    q = try saved(q); #expect(try bulletData(q, q.masters[0].bodyStyles[1].paragraph.bullet) == fixture("fixture.png"))
    #expect(throws: Never.self) { try p.write(as: .odp) }
    let source = try saved(deck(bulleted())); var target = deck(TextBody("先")); let id = try target.importSlide(id: source.slides[0].id, from: source)
    let copied = try saved(target), text = try #require(copied.slides.last?.elements[0].text); #expect(target.slide(id: id) != nil)
    #expect(try bulletData(copied, text.paragraphs[0].style.bullet) == fixture("fixture.png"))
}
@Test func pictureBulletsReportAndRefuse() throws {
    #expect(try losses(deck(bulleted()), .keyx) == ["TXT-011"])
    let svg = TextBody(paragraphs: [.init("一", style: .init(bullet: .image(.init(data: Data("<svg/>".utf8), contentType: "image/svg+xml"))))]); #expect(throws: SlideError.self) { try deck(svg).write() }
}

// MARK: ふりがな

private func rubyBody() -> TextBody { TextBody(paragraphs: [Paragraph(runs: [.init("前の"), .init("漢字", style: .init(bold: true), ruby: .init("かんじ")), .init("と"), .init("東京", link: .external("https://example.com/"), ruby: .init("とうきょう"))])]) }
@Test func rubyRoundTripsInODP() throws {
    let data = try deck(rubyBody()).write(as: .odp).data; var p = try Presentation(data: data)
    #expect(try body(p).paragraphs[0].runs.map(\.ruby?.text) == [nil, "かんじ", nil, "とうきょう"]); #expect(try body(p).plainText == "前の漢字と東京")
    #expect(try body(p).paragraphs[0].runs[1].style.bold == true && body(p).paragraphs[0].runs[3].link == .external("https://example.com/"))
    #expect(try p.write().data == data)
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[1].ruby = .init("カンジ"); $0.paragraphs[0].runs[3].ruby = nil; $0.paragraphs[0].runs[0].ruby = .init("まえ") }
    p = try saved(p); #expect(try body(p).paragraphs[0].runs.map(\.ruby?.text) == ["まえ", "カンジ", nil, nil])
    #expect(try body(p).paragraphs[0].runs[1].style.bold == true && body(p).paragraphs[0].runs[3].link != nil)
}
@Test func rubyKeepsItsSourceStyle() throws {
    let data = try deck(rubyBody()).write(as: .odp).data; var files = try parts(data)
    files["content.xml"] = files["content.xml"]!.replacingUTF8("<text:ruby><text:ruby-base>", "<text:ruby text:style-name=\"Ru1\"><text:ruby-base>")
    var p = try Presentation(data: ZIPWriter.write(files, compress: true)); try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[1].ruby = .init("新") }
    #expect(try String(decoding: parts(p.write().data)["content.xml"]!, as: UTF8.self).components(separatedBy: "text:style-name=\"Ru1\"").count == 3)
    // 文字の書式が途中で変わるふりがなは、読めた文字だけを返し、段落の編集を断る。
    files["content.xml"] = files["content.xml"]!.replacingUTF8("</text:ruby-base>", "<text:span text:style-name=\"X\">字</text:span></text:ruby-base>")
    p = try Presentation(data: ZIPWriter.write(files, compress: true)); #expect(p.readWarnings.contains { $0.feature == "TXT-016" }); #expect(try body(p).plainText.contains("漢字字"))
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].content = .text("後") }; #expect(throws: SlideError.self) { try p.write() }
}
@Test func rubyIsReportedWhereItCannotBeSaved() throws {
    for format in [PresentationFormat.pptx, .keyx] { #expect(try losses(deck(rubyBody()), format) == ["TXT-016"]) }
    #expect(throws: SlideError.self) { try deck(rubyBody()).write() }
    var p = try saved(deck(TextBody("漢字"))); try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].ruby = .init("かんじ") }; #expect(try losses(p, .pptx) == ["TXT-016"])
    #expect(try losses(Presentation(data: deck(rubyBody()).write(as: .odp).data), .pptx) == ["TXT-016"])
    for run in [TextRun("", ruby: .init("a")), TextRun("a\nb", ruby: .init("a")), TextRun("a", ruby: .init(""))] { #expect(throws: SlideError.self) { try deck(TextBody(paragraphs: [Paragraph(runs: [run])])).write(as: .odp) } }
}
