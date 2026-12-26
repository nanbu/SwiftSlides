import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private let moment = Date(timeIntervalSince1970: 1_798_300_800)
private let portable = Metadata(title: "題名 & <版>", subject: "主題", creator: "作成者", description: "説明", keywords: "語", lastModifiedBy: "保存者", created: moment,
                                modified: moment.addingTimeInterval(60.25), lastPrinted: moment.addingTimeInterval(120), revision: "7", language: "ja-JP")

private func replaced(_ data: Data, _ path: String, _ xml: String) throws -> Data {
    var all = try parts(data); all[path] = Data(xml.utf8); return try ZIPWriter.write(all, compress: true, leading: all["mimetype"] == nil ? nil : "mimetype")
}

@Test func documentDatesRoundTripWithoutTheLocalTimeZone() throws {
    #expect(try DocumentDate.string(moment) == "2026-12-26T16:00:00Z")
    #expect(DocumentDate.date("2026-12-27T01:00:00+09:00") == moment && DocumentDate.date("2026-12-26T16:00:00") == moment)
    for seconds in [0, -0.5, -86_400.25, 1_798_300_800.123, -62_135_596_800, 253_402_300_798] {
        let read = try #require(DocumentDate.date(DocumentDate.string(Date(timeIntervalSince1970: seconds))))
        #expect(abs(read.timeIntervalSince1970 - seconds) < 0.0006)
    }
    #expect(DocumentDate.date("昨日") == nil)
    for invalid in [Date.distantFuture.addingTimeInterval(1e13), Date(timeIntervalSince1970: .nan)] {
        #expect(throws: SlideError.self) { try Presentation(slides: [Slide()], metadata: .init(created: invalid)).write() }
    }
}

@Test func everyPropertyRoundTripsInPowerPoint() throws {
    var all = portable; all.category = "分類"; all.contentStatus = "下書き"; all.version = "1.2"; all.identifier = "urn:example:1"
    let data = try Presentation(slides: [Slide()], metadata: all).write().data
    #expect(try Presentation(data: data).metadata == all && Presentation.inspect(data).metadata == all)
    // 一つだけ変えると、ほかの要素のXMLは変わらない。
    var deck = try Presentation(data: data); deck.metadata.category = nil; deck.metadata.modified = moment
    let output = try deck.write().data
    #expect(try Presentation(data: output).metadata == deck.metadata)
    let xml = String(decoding: try #require(parts(output)["docProps/core.xml"]), as: UTF8.self)
    #expect(!xml.contains("category") && xml.contains("<dcterms:modified xsi:type=\"dcterms:W3CDTF\">2026-12-26T16:00:00Z</dcterms:modified>"))
}

@Test func unspecifiedPropertiesAreNotInvented() throws {
    for format in [PresentationFormat.pptx, .odp] {
        let data = try Presentation(slides: [Slide()]).write(as: format).data
        #expect(try Presentation(data: data).metadata == Metadata())
    }
}

@Test func unreadableDatesStayInTheSource() throws {
    let core = "<cp:coreProperties xmlns:cp=\"\(NS.core)\" xmlns:dc=\"\(NS.dc)\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>前</dc:title><dcterms:created xsi:type=\"dcterms:W3CDTF\">2026</dcterms:created></cp:coreProperties>"
    var deck = try Presentation(data: replaced(Presentation(slides: [Slide()]).write().data, "docProps/core.xml", core))
    #expect(deck.metadata == Metadata(title: "前"))
    deck.metadata.title = "後"
    let xml = String(decoding: try #require(parts(deck.write().data)["docProps/core.xml"]), as: UTF8.self)
    #expect(xml.contains(">2026</dcterms:created>") && xml.contains("後"))
}

@Test func propertiesRoundTripInOpenDocument() throws {
    let data = try Presentation(slides: [Slide()], metadata: portable).write(as: .odp).data
    #expect(try Presentation(data: data).metadata == portable)
    var deck = try Presentation(data: data); deck.metadata.revision = "8"; deck.metadata.lastModifiedBy = "次の保存者"; deck.metadata.lastPrinted = nil
    #expect(try Presentation(data: deck.write().data).metadata == deck.metadata)
}

@Test func openDocumentReportsPropertiesItCannotKeep() throws {
    for metadata in [Metadata(category: "分類"), Metadata(contentStatus: "下書き"), Metadata(version: "1"), Metadata(identifier: "x"), Metadata(revision: "第2版")] {
        let deck = Presentation(slides: [Slide()], metadata: metadata)
        #expect(throws: SlideError.self) { try deck.write(as: .odp) }
        #expect(try deck.write(as: .odp, options: .init(losses: .report)).warnings.filter { $0.code == .droppedContent }.map(\.feature) == ["MTA-001"])
        var saved = try Presentation(data: Presentation(slides: [Slide()]).write(as: .odp).data); saved.metadata = metadata
        #expect(throws: SlideError.self) { try saved.write() }
    }
    // 空の値は失う内容ではない。
    #expect(try Presentation(slides: [Slide()], metadata: Metadata(category: "")).write(as: .odp).warnings.allSatisfy { $0.feature != "MTA-001" })
}

@Test func openDocumentAuthorsStayDistinct() throws {
    func saved(_ metadata: Metadata) throws -> Metadata { try Presentation(data: Presentation(slides: [Slide()], metadata: metadata).write(as: .odp).data).metadata }
    for metadata in [Metadata(creator: "A"), Metadata(lastModifiedBy: "B"), Metadata(creator: "A", lastModifiedBy: "B")] { #expect(try saved(metadata) == metadata) }
    // `initial-creator`のない文書では、保存した人を作った人としても読む。
    let base = try Presentation(slides: [Slide()]).write(as: .odp).data
    let meta = "<office:document-meta xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" xmlns:dc=\"\(NS.dc)\" office:version=\"1.3\"><office:meta><dc:creator>B</dc:creator></office:meta></office:document-meta>"
    let deck = try Presentation(data: replaced(base, "meta.xml", meta))
    #expect(deck.metadata == Metadata(creator: "B", lastModifiedBy: "B"))
    for (creator, modifier) in [("A", "B"), (nil, "B"), ("B", "C"), (nil, nil)] as [(String?, String?)] {
        var edited = deck; edited.metadata.creator = creator; edited.metadata.lastModifiedBy = modifier
        let output = try edited.write().data
        #expect(try Presentation(data: output).metadata == edited.metadata)
        if creator == nil, modifier == nil { #expect(!String(decoding: try #require(parts(output)["meta.xml"]), as: UTF8.self).contains("creator")) }
    }
}
