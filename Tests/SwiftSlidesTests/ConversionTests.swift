import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

/// どの形式でも変わらないはずの内容。
private struct Contents: Equatable {
    var slides: [[String]], tables: [[[String]]], charts: [[Double?]], notes: [String], isHidden: [Bool], size: Size
    init(_ deck: Presentation) {
        func flat(_ elements: [Element]) -> [Element] { elements.flatMap { [$0] + flat($0.children) } }
        func clean(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        slides = deck.slides.map { slide in flat(slide.elements).compactMap { if case .shape(let shape) = $0.content { clean(shape.text?.plainText ?? "") } else { nil } }.filter { !$0.isEmpty }.sorted() }
        tables = deck.slides.flatMap { flat($0.elements) }.compactMap { if case .table(let table) = $0.content { table.rows.map { $0.map { clean($0.text.plainText) } } } else { nil } }
        charts = deck.slides.flatMap { flat($0.elements) }.compactMap { if case .chart(let chart) = $0.content { chart } else { nil } }.flatMap { $0.series.compactMap { if case .values(let values) = $0.data { values } else { nil } } }
        notes = deck.slides.map { clean($0.notes?.plainText ?? "") }; isHidden = deck.slides.map(\.isHidden); size = Size(width: deck.size.width.rounded(), height: deck.size.height.rounded())
    }
}

private let sources = ["python-pptx.pptx", "libreoffice.pptx", "libreoffice-advanced.pptx", "smartart.pptx", "strict.pptx", "macro.pptm", "styles.odp", "libreoffice.odp", "semantic-reading.odp",
                       "native-synthetic.keynote.zip", "native-advanced.keynote.zip", "remaining-native.keynote.zip", "keynote-formula-15.4.key.zip", "libreoffice-legacy.ppt", "legacy-impress.sxi", "legacy-xml.key.zip"]

@Test(arguments: sources, [PresentationFormat.pptx, .odp])
func conversionKeepsTheContents(_ name: String, _ format: PresentationFormat) throws {
    var deck = try Presentation(data: try fixture(name)); if format == .pptx { deck.macroProject = nil }
    let result = try deck.write(as: format, options: .init(losses: .report))

    let converted = try Presentation(data: result.data)
    #expect(converted.sourceFormat == format)
    let before = Contents(deck), after = Contents(converted)
    // 図解は、表示用の図形の集まりになる。
    if name == "smartart.pptx", format == .odp { #expect(after.slides[0].contains("審査 信用 上限")) } else { #expect(before.slides == after.slides) }
    #expect(before.tables == after.tables); #expect(before.charts == after.charts)
    #expect(before.notes == after.notes); #expect(before.isHidden == after.isHidden); #expect(before.size == after.size)
    // 失う内容には機能番号があり、それを認めれば保存できる。
    let losses = result.warnings.filter { [.droppedContent, .substitutedContent].contains($0.code) }
    #expect(losses.allSatisfy { $0.feature != nil }, "\(losses.filter { $0.feature == nil })")
    if losses.isEmpty { _ = try deck.write(as: format) } else {
        #expect(throws: SlideError.self) { try deck.write(as: format) }
        #expect(try deck.write(as: format, options: .init(losses: .allow(Set(losses.compactMap(\.feature))))).data == result.data)
    }
}
