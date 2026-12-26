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

@Test func convertWritesTheSameResultSynchronouslyAndAsynchronously() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appending(path: "source.odp"); try fixture("libreoffice.odp").write(to: source)
    func sync(_ name: String) throws -> WriteResult { try Presentation.convert(source, to: folder.appending(path: name), as: .pptx, writeOptions: .init(losses: .report)) }
    let first = try sync("sync.pptx"), second = try await Presentation.convert(source, to: folder.appending(path: "async.pptx"), as: .pptx, writeOptions: .init(losses: .report))
    #expect(first.data == second.data && first.warnings == second.warnings)
    #expect(try Data(contentsOf: folder.appending(path: "sync.pptx")) == first.data)
    let throughSet = try await CodecSet.all.convert(source, to: folder.appending(path: "set.pptx"), as: .pptx, writeOptions: .init(losses: .report)); #expect(throughSet.data == first.data)
    // 読み取りの警告も返す。
    let deck = try Presentation(contentsOf: source); #expect(first.warnings.starts(with: deck.readWarnings))
    // 失敗したときは、保存先を作らない。
    let output = folder.appending(path: "wrong.odp")
    await #expect(throws: SlideError.self) { try await Presentation.convert(source, to: output, as: .pptx) }
    #expect(!FileManager.default.fileExists(atPath: output.path))
    for format in [PresentationFormat.keynote, .ppt, .sxi] { #expect(throws: SlideError.self) { try deck.write(as: format) } }
}

@Test(arguments: [PresentationFormat.odp, .keyx]) func conversionReportsSectionsAndCustomShows(_ format: PresentationFormat) throws {
    let data = try changedFixture { parts in
        let path = "ppt/presentation.xml", text = String(decoding: parts[path]!, as: UTF8.self), p14 = "http://schemas.microsoft.com/office/powerpoint/2010/main"
        let id = try #require(text.firstMatch(of: /<p:sldId [^>]*\bid="(\d+)"/)?.1)
        let show = "<p:custShowLst><p:custShow name=\"架空\" id=\"0\"><p:sldLst/></p:custShow></p:custShowLst>"
        let sections = "<p:extLst><p:ext uri=\"{521415D9-36F7-43E2-AB2F-B90AF26B5E84}\"><p14:sectionLst xmlns:p14=\"\(p14)\"><p14:section name=\"章\" id=\"{00000000-0000-4000-8000-000000000001}\"><p14:sldIdLst><p14:sldId id=\"\(id)\"/></p14:sldIdLst></p14:section></p14:sectionLst></p:ext></p:extLst>"
        parts[path] = Data(text.replacing(/<p:notesSz[^>]*\/>/, with: { "\($0.output)\(show)" }).replacing("</p:presentation>", with: "\(sections)</p:presentation>").utf8)
    }
    let found = try Presentation(data: data).write(as: format, options: .init(losses: .report)).warnings.filter { $0.code == .droppedContent }.compactMap { $0.feature }
    #expect(found.contains("DOC-005") && found.contains("DOC-006"))
    let plain = try Presentation(data: fixture("python-pptx.pptx")).write(as: format, options: .init(losses: .report)).warnings.compactMap { $0.feature }
    #expect(!plain.contains("DOC-005") && !plain.contains("DOC-006"))
}
/// ショーの設定は、変えていないときと、繰り返しや範囲の指定がないときには報告しない。
@Test func conversionReportsShowSettings() throws {
    func features(_ data: Data, _ format: PresentationFormat) throws -> Set<String> {
        Set(try Presentation(data: data).write(as: format, options: .init(losses: .report)).warnings.filter { $0.code == .droppedContent }.compactMap { $0.feature?.rawValue }).intersection(["SHW-003", "SHW-004"])
    }
    let shows: [(String, Set<String>)] = [
        ("<p:showPr loop=\"1\"><p:present/><p:sldAll/></p:showPr>", ["SHW-003"]), ("<p:showPr><p:kiosk/><p:sldAll/></p:showPr>", ["SHW-003"]),
        ("<p:showPr><p:present/><p:sldRg st=\"1\" end=\"1\"/></p:showPr>", ["SHW-004"]), ("<p:showPr showNarration=\"1\" loop=\"0\"><p:present/><p:sldAll/></p:showPr>", [])
    ]
    for (xml, expected) in shows {
        let data = try changedFixture { $0["ppt/presProps.xml"] = $0["ppt/presProps.xml"]!.replacingUTF8("<p:extLst>", xml + "<p:extLst>") }
        #expect(try features(data, .keyx) == expected, "\(xml)")
        // 繰り返しはODPにも保存できる。
        #expect(try features(data, .odp) == (xml.contains("loop=\"1\"") ? [] : expected), "\(xml)")
        #expect(try features(data, .pptm) == [])
    }
    let settings: [(String, Set<String>)] = [("presentation:endless=\"true\"", ["SHW-003"]), ("presentation:start-page=\"p\"", ["SHW-004"]), ("presentation:endless=\"true\" presentation:show=\"s\"", ["SHW-003", "SHW-004"]), ("presentation:mouse-visible=\"false\"", [])]
    for (attributes, expected) in settings {
        let data = try changedFixture("libreoffice.odp") { $0["content.xml"] = $0["content.xml"]!.replacingUTF8("presentation:mouse-visible=\"false\"", attributes) }
        #expect(try features(data, .keyx) == expected, "\(attributes)"); #expect(try features(data, .pptx) == expected.subtracting(["SHW-003"]), "\(attributes)")
        #expect(try features(data, .odp) == [])
    }
}
@Test func conversionReportsWhatItPlacesOrFlattens() throws {
    let legacy = try Presentation(data: try fixture("libreoffice-legacy.ppt")), result = try legacy.write(as: .pptx, options: .init(losses: .report))
    #expect(result.warnings.filter { $0.feature == "GEO-001" }.map(\.code) == [.substitutedContent, .substitutedContent])
    let slide = try Presentation(data: result.data).slides[0], frames = slide.elements.compactMap(\.frame)
    #expect(frames.count == slide.elements.count && zip(frames, frames.dropFirst()).allSatisfy { $0.y + $0.height <= $1.y + 0.01 } && frames.last!.y + frames.last!.height <= legacy.size.height)
    // 新しい要素の位置の指定漏れは、これまでどおり誤りとして返す。
    let slides = Presentation(slides: [Slide(elements: [Element(content: .shape(.init(.rectangle)))])])
    #expect(throws: SlideError.self) { try slides.write(as: .odp, options: .init(losses: .report)) }; #expect(throws: SlideError.self) { try slides.write(options: .init(losses: .report)) }
    // Keynoteのグラフの番号と、題名の枠。
    for (number, kind, grouping, isFlattened) in [(1, Chart.Kind.column, Chart.Grouping.clustered, false), (7, .bar, .stacked, false), (15, .area, .clustered, true), (17, .column, .stacked, true), (25, .doughnut, .clustered, false), (26, .doughnut, .clustered, true)] {
        var deck = try Presentation(data: try fixture("remaining-native.keynote.zip"))
        let index = try #require(deck.slides[0].elements.firstIndex { if case .chart = $0.content { true } else { false } })
        guard case .chart(var chart) = deck.slides[0].elements[index].content else { return }
        chart.kind = .init(rawValue: "keynote:\(number)"); deck.slides[0].elements[index].content = .chart(chart)
        let written = try deck.write(as: .pptx, options: .init(losses: .report)), output = try Presentation(data: written.data)
        #expect(output.slides[0].elements.contains { if case .chart(let value) = $0.content { value.kind == kind && value.grouping == grouping } else { false } }, "\(number)")
        #expect(written.warnings.contains { $0.feature == "CHT-003" } == isFlattened, "\(number)")
    }
    let formula = try Presentation(data: try Presentation(data: try fixture("keynote-formula-15.4.key.zip")).write(as: .pptx, options: .init(losses: .report)).data)
    #expect(formula.slides[0].elements.compactMap(\.placeholder?.kind) == [.title])
    #expect(formula.slides[0].elements.prefix(3).allSatisfy { $0.stroke?.fill == Fill.none })
}
