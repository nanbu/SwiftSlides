import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

@Test func featureCapabilitiesRequireExactEvidenceScope() throws {
    let pptx = try CodecSet.all.capabilities(for: .pptx)
    let font = pptx.capability(for: "TXT-003", operation: .read, profile: .ooxmlTransitional)
    #expect(font.status == .partial)
    // 詳細宣言のない機能は、形式全体のpartialや別profileから補完しない。
    #expect(pptx.capability(for: "TXT-003", operation: .read, profile: .ooxmlStrict).status == .unverified)
    #expect(pptx.capability(for: "TXT-003", operation: .create, profile: .ooxmlTransitional).status == .partial)
    #expect(pptx.capability(for: "TXT-003", operation: .edit, profile: .ooxmlTransitional).status == .unverified)
    #expect(pptx.capability(for: "TXT-003", operation: .read, profile: "futureProfile").status == .unverified)
    #expect(pptx.capability(for: "FUTURE-001", operation: .read, profile: .ooxmlTransitional).notes.isEmpty)
    let pptm = try CodecSet.all.capabilities(for: .pptm)
    #expect(pptm.capability(for: "TXT-003", operation: .read, profile: .ooxmlTransitional).status == .unverified)
    #expect(pptm.capability(for: "SEC-005", operation: .edit, profile: .ooxmlTransitional).status == .partial)
    #expect(try CodecSet.all.capabilities(for: .keynote)[.read] == .partial)
    let result = try JSONDecoder().decode(CodecCapabilities.self, from: JSONEncoder().encode(pptx))
    #expect(result == pptx)
}

@Test func legacyCapabilitiesRemainDecodableAndUnknownCodesSurvive() throws {
    let oldCapabilities = Data(#"{"format":"pptx","operations":[],"notes":"legacy"}"#.utf8)
    let capabilities = try JSONDecoder().decode(CodecCapabilities.self, from: oldCapabilities)
    #expect(capabilities.features.isEmpty)
    let oldFeature = Data(#"{"feature":"TXT-001","profile":"odf13","operation":"read","status":"partial","evidence":[{"id":"E01"}],"notes":"n"}"#.utf8)
    #expect(try JSONDecoder().decode(FeatureCapability.self, from: oldFeature) == .init(feature: "TXT-001", profile: .odf13, operation: .read, status: .partial, notes: "n"))
    #expect(capabilities[.read] == .unverified)
    let future = SlideDiagnostic(code: "future.code", feature: "FUTURE-001", stage: .read, action: .unverified,
                                 location: .init(part: "future.xml", sourceElement: "future"), message: "未検証")
    #expect(try JSONDecoder().decode(SlideDiagnostic.self, from: JSONEncoder().encode(future)) == future)
    #expect(String(decoding: try JSONEncoder().encode(future.code), as: UTF8.self) == #""future.code""#)
}

@Test func ambiguousFeatureDeclarationsRemainUnverified() {
    let row = FeatureCapability(feature: "TXT-001", profile: .ooxmlTransitional, operation: .read, status: .supported)
    let capabilities = CodecCapabilities(format: .pptx, operations: [.read: .supported], features: [row, row])
    let result = capabilities.capability(for: "TXT-001", operation: .read, profile: .ooxmlTransitional)
    #expect(result.status == .unverified)
    #expect(result.notes.isEmpty)
}

@Test func diagnosticAggregationKeepsDistinctSubjects() {
    let collector = WarningCollector(stage: .read)
    for (feature, slide, element) in [("OBJ-011", "256", "2"), ("OBJ-011", "256", "2"),
                                      ("OBJ-011", "256", "3"), ("OBJ-011", "257", "2"), ("OBJ-009", "256", "2")] {
        collector.add(.unsupportedContent, part: "slide.xml", element: "graphicFrame", message: "原本保持",
                      feature: .init(rawValue: feature), slideID: slide, elementID: element)
    }
    #expect(collector.result.count == 4)
    #expect(collector.result.map(\.count) == [2, 1, 1, 1])
    #expect(collector.result.map(\.count).reduce(0, +) == 5)
    // 区切り文字を含む未知名でも別の位置として集約する。
    collector.add(.unsupportedContent, part: "a|b", element: "c", message: "保持")
    collector.add(.unsupportedContent, part: "a", element: "b|c", message: "保持")
    #expect(collector.result.count == 6)
}

@Test func readAndWriteDiagnosticsCarryKnownIdentity() throws {
    let source = try fixture("unknown.pptx")
    let read = try Presentation.read(source)
    #expect(read.warnings == read.presentation.readWarnings && read.warnings.allSatisfy { $0.stage == .read })
    let opaque = try #require(read.warnings.first { $0.feature == "OBJ-011" })
    #expect(opaque.stage == .read)
    #expect(opaque.action == .preserved)
    #expect(opaque.location.part == "ppt/slides/slide2.xml")
    #expect(opaque.location.slideID == read.presentation.slides[1].id)
    #expect(opaque.location.elementID == read.presentation.slides[1].elements[0].id)
    #expect(opaque.location.sourceElement == "graphicFrame")
    var presentation = try Presentation(data: lossyFixture())
    try presentation.slides[0].elements[0].editText { $0 = .init("更新本文") }
    let write = try presentation.write(options: .init(losses: .report))
    let text = try #require(write.warnings.first { $0.feature == "TXT-002" })
    #expect(text.stage == .write)
    #expect(text.action == .dropped)
    #expect(text.location.slideID == presentation.slides[0].id)
    #expect(text.location.elementID == presentation.slides[0].elements[0].id)
    #expect(text.location.sourceElement == "inline")
    #expect(write.warnings.allSatisfy { $0.stage == .write })
    #expect(throws: SlideError.self) { try presentation.write() }
    #expect(try read.presentation.write().warnings.isEmpty)
    #expect(try read.presentation.write().data == source)
}

@Test func diagnosticFeatureDoesNotGuessForeignNamespaceOrMessages() throws {
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml"
        parts[path] = Data(String(decoding: parts[path]!, as: UTF8.self)
            .replacingOccurrences(of: "</p:sld>", with: "<u:timing xmlns:u=\"urn:fictional:extension\"/><p:timing/><p:transition/></p:sld>").utf8)
    }
    let result = try Presentation.read(data)
    let diagnostic = try #require(result.warnings.first { $0.location.sourceElement == "timing" })
    #expect(diagnostic.feature == nil)
    let timing = try #require(result.warnings.first { $0.feature == "ANI-005" })
    #expect(timing.action == .preserved)
    #expect(timing.location.slideID == result.presentation.slides[0].id)
    #expect(result.warnings.contains { $0.feature == "ANI-001" && $0.location.sourceElement == "transition" })
    let warning = SlideDiagnostic(code: .unsupportedPart, part: "foreign.xml", element: "signature", message: "署名は検証しません")
    #expect(warning.action == .preserved)
    #expect(warning.feature == nil)
}

@Test func signatureMacrosAndOmissionHaveDistinctActions() throws {
    let signed = try changedFixture { $0["_xmlsignatures/sig1.xml"] = Data("fake signature".utf8) }
    let signature = try #require(Presentation.read(signed).warnings.first { $0.feature == "SEC-006" })
    #expect(signature.action == .unverified)
    let macro = try #require(Presentation.read(fixture("macro.pptm")).warnings.first { $0.feature == "SEC-005" })
    #expect(macro.action == .preserved)
    let omitted = try Presentation.read(fixture(), options: .init(includesNotes: false))
    let note = try #require(omitted.warnings.first { $0.code.rawValue == "notesOmitted" })
    #expect(note.action == .omitted)
    #expect(note.location.slideID == omitted.presentation.slides[0].id)
}
