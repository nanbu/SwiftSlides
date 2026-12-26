import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private let mainTypes: [PresentationFormat: String] = [
    .potx: "application/vnd.openxmlformats-officedocument.presentationml.template.main+xml",
    .ppsx: "application/vnd.openxmlformats-officedocument.presentationml.slideshow.main+xml",
]
private func mainType(_ data: Data) throws -> String? {
    let package = try OPCPackage(data, limits: .init()); return package.type(of: package.mainPart)
}

@Test(arguments: [PresentationFormat.potx, .ppsx])
func templatesAndShowsAreCreatedAndRead(_ format: PresentationFormat) throws {
    let data = try textPresentation().write(as: format).data
    #expect(try mainType(data) == mainTypes[format])
    #expect(try PresentationFormat.detect(data) == format)
    let read = try Presentation(data: data)
    #expect(read.sourceFormat == format); #expect(read.plainText == "Hello")
    #expect(try Presentation.inspect(data).format == format)
    #expect(try read.write().data == data)
}
@Test(arguments: ["fixture.potx", "fixture.ppsx"])
func templateAndShowFixturesKeepTheirKind(_ name: String) throws {
    let data = try fixture(name), format = try #require(PresentationFormat(fileExtension: (name as NSString).pathExtension))
    var p = try Presentation(data: data)
    #expect(p.sourceFormat == format); #expect(try p.write().data == data)
    try p.slides[0].elements[0].editText { $0 = .init("Changed") }
    let edited = try p.write().data
    #expect(try mainType(edited) == mainTypes[format])
    #expect(try Presentation(data: edited).slides[0].elements[0].text?.plainText == "Changed")
}
/// 種類だけを変える保存は、ほかのパーツと、型で表せない内容を残す。
@Test func changingTheKindKeepsEveryOtherPart() throws {
    let data = try fixture("fixture.potx"), result = try Presentation(data: data).write(as: .pptx)
    #expect(result.warnings.isEmpty); #expect(try PresentationFormat.detect(result.data) == .pptx)
    let before = try PackageArchive(data), after = try PackageArchive(result.data)
    #expect(before.paths.sorted() == after.paths.sorted())
    for path in before.paths where path != "[Content_Types].xml" { #expect(try before.compressedBytes(path) == after.compressedBytes(path)) }
    #expect(try Presentation(data: result.data).write(as: .ppsx).warnings.isEmpty)
}
@Test func slidesAreImportedFromATemplate() throws {
    var template = Presentation(size: .standard); template = try Presentation(data: fixture("fixture.potx"))
    var target = Presentation(size: template.size)
    let id = try target.importSlide(id: template.slides[0].id, from: template)
    #expect(try Presentation(data: target.write().data).slides[0].plainText == template.slide(id: template.slides[0].id)?.plainText)
    #expect(target.slide(id: id) != nil)
    let copy = try template.duplicateSlide(id: template.slides[0].id)
    #expect(try Presentation(data: template.write().data).slides.count == template.slides.count); #expect(template.slide(id: copy) != nil)
}
@Test(arguments: [PresentationFormat.potx, .ppsx])
func macrosAreRefusedOutsidePPTM(_ format: PresentationFormat) throws {
    let p = try Presentation(data: fixture("macro.pptm"))
    #expect(throws: SlideError.self) { try p.write(as: format) }
}
@Test func kindsMustMatchTheFileExtension() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".potx")
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(throws: SlideError.outputFormatMismatch(format: .pptx, fileExtension: "potx")) { try textPresentation().write(to: url) }
    _ = try textPresentation().write(to: url, as: .potx)
    #expect(try Presentation(contentsOf: url).sourceFormat == .potx)
    let plan = try textPresentation().planWrite(as: .ppsx)
    #expect(plan.canSave); #expect(plan.profile == .ooxmlTransitional)
    let odp = try Presentation(data: Presentation(contentsOf: url).write(as: .odp).data)
    #expect(odp.plainText == "Hello"); #expect(try PresentationFormat.detect(odp.write(as: .potx).data) == .potx)
}
