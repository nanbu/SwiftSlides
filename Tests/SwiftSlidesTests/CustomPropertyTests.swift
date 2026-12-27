import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private let sample: [CustomProperty] = [
    .init(name: "案件番号", value: .text("A-<1> & 2")), .init(name: "改訂", value: .integer(3)), .init(name: "大きな数", value: .integer(5_000_000_000)),
    .init(name: "係数", value: .number(1.5)), .init(name: "整数の実数", value: .number(2)), .init(name: "承認", value: .bool(true)), .init(name: "期限", value: .date(Date(timeIntervalSince1970: 1_800_000_000))),
]
private func deck() -> Presentation { var p = textPresentation(); p.metadata.customProperties = sample; return p }
/// どの形式でもそのまま戻る項目。
private let portable = sample.filter { $0.name != "大きな数" }
private let path = "docProps/custom.xml"
private func customXML(_ body: String) -> Data {
    Data("<?xml version=\"1.0\"?><Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/custom-properties\" xmlns:vt=\"http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes\">\(body)</Properties>".utf8)
}
private func property(_ name: String, _ pid: Int, _ value: String, _ extra: String = "") -> String {
    "<property fmtid=\"{D5CDD505-2E9C-101B-9397-08002B2CF9AE}\" pid=\"\(pid)\" name=\"\(name)\"\(extra)>\(value)</property>"
}
/// 型で表せる項目と表せない項目が混じる文書。
private func mixed() throws -> Data {
    var p = textPresentation(); p.metadata.customProperties = portable
    let data = try p.write().data
    var files = try parts(data)
    files[path] = customXML(property("題", 2, "<vt:lpwstr>元</vt:lpwstr>") + property("束", 3, "<vt:vector size=\"1\" baseType=\"i4\"><vt:i4>1</vt:i4></vt:vector>") + property("数", 9, "<vt:i4>1</vt:i4>", " linkTarget=\"x\""))
    return try ZIPWriter.write(files, compress: true)
}

@Test(arguments: [PresentationFormat.pptx, .potx, .odp])
func customPropertiesRoundTrip(_ format: PresentationFormat) throws {
    let data = try deck().write(as: format, options: .init(losses: .allow(["MTA-002"]))).data, read = try Presentation(data: data)
    // Officeは32ビットを超える整数を受け付けないので、実数で保存する。
    var sample = sample; if format != .odp { sample[2].value = .number(5_000_000_000) }
    #expect(read.metadata.customProperties == sample)
    #expect(try Presentation.inspect(data).metadata.customProperties == sample)
    #expect(!read.readWarnings.contains { $0.feature == "MTA-002" })
    #expect(try read.write().data == data)
}
@Test(arguments: [PresentationFormat.pptx, .odp])
func customPropertiesAreEditedInPlace(_ format: PresentationFormat) throws {
    let plain = try textPresentation().write(as: format).data
    var p = try Presentation(data: plain); #expect(p.metadata.customProperties.isEmpty)
    p.metadata.customProperties = portable
    var q = try Presentation(data: p.write().data); #expect(q.metadata.customProperties == portable)
    q.metadata.customProperties[1].value = .integer(4); q.metadata.customProperties.remove(at: 0); q.metadata.customProperties.append(.init(name: "追加", value: .text("")))
    let edited = try Presentation(data: q.write().data)
    #expect(edited.metadata.customProperties == q.metadata.customProperties)
    q = edited; q.metadata.customProperties = []
    #expect(try Presentation(data: q.write().data).metadata.customProperties.isEmpty)
}
@Test func unreadableCustomPropertiesAreKeptAndReported() throws {
    let data = try mixed(); var p = try Presentation(data: data)
    #expect(p.metadata.customProperties == [.init(name: "題", value: .text("元")), .init(name: "数", value: .integer(1))])
    #expect(p.readWarnings.filter { $0.feature == "MTA-002" }.count == 1)
    p.metadata.customProperties[0].value = .text("後"); p.metadata.customProperties.append(.init(name: "新", value: .bool(false)))
    let xml = try #require(try parts(p.write().data)[path].map { String(decoding: $0, as: UTF8.self) })
    #expect(xml.contains("vt:vector") && xml.contains("linkTarget=\"x\"") && xml.contains("pid=\"10\"") && xml.contains("後"))
    p.metadata.customProperties.append(.init(name: "束", value: .text("衝突")))
    #expect(throws: SlideError.self) { try p.write() }
    let converted = try Presentation(data: data).write(as: .odp, options: .init(losses: .report))
    #expect(converted.warnings.filter { $0.feature == "MTA-002" }.count == 1)
    #expect(try Presentation(data: converted.data).metadata.customProperties.count == 2)
}
@Test func invalidCustomPropertiesAreRefused() throws {
    for bad in [[CustomProperty(name: "", value: .text("a"))], [.init(name: "a", value: .integer(1)), .init(name: "A", value: .integer(2))], [.init(name: "a", value: .number(.infinity))], [.init(name: "a", value: .text("\u{01}"))]] {
        var p = textPresentation(); p.metadata.customProperties = bad
        #expect(throws: SlideError.self) { try p.write() }
    }
}
/// Strictの文書には、Strictの名前空間で書く。
@Test func customPropertiesFollowTheStrictNamespace() throws {
    var p = try Presentation(data: fixture("strict.pptx")); p.metadata.customProperties = portable
    let data = try p.write().data
    #expect(try Presentation(data: data).metadata.customProperties == portable)
    let files = try parts(data), name = try #require(files.keys.first { $0.hasPrefix("docProps/") && files[$0]!.range(of: Data("案件番号".utf8)) != nil })
    #expect(String(decoding: files[name]!, as: UTF8.self).contains("http://purl.oclc.org/ooxml/officeDocument/customProperties"))
}
@Test func keynoteReportsCustomProperties() throws {
    #expect(try deck().write(as: .keyx, options: .init(losses: .report)).warnings.contains { $0.feature == "MTA-002" })
}
