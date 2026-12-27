import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private func deck(_ count: Int = 4) -> Presentation { Presentation(slides: (1...count).map { Slide(name: "\($0)枚目") }) }
private func layout(_ p: Presentation) -> [[String]] { p.sections.map { section in section.slideIDs.compactMap { p.slide(id: $0)?.name } } }

@Test func sectionsAreCreatedAndRead() throws {
    var p = deck()
    let id = try p.addSection("本題", startingAt: p.slides[1].id); try p.addSection("まとめ", startingAt: p.slides[3].id); p.sections.append(.init("空"))
    #expect(p.sections.map(\.name) == ["Default Section", "本題", "まとめ", "空"] && p.sections[1].id == id)
    let q = try saved(p)
    #expect(q.sections.map(\.id) == p.sections.map(\.id) && layout(q) == [["1枚目"], ["2枚目", "3枚目"], ["4枚目"], []])
    #expect(!q.readWarnings.contains { $0.location.sourceElement == "extLst" })
    var all = deck(); try all.addSection("全部", startingAt: all.slides[0].id); #expect(try layout(saved(all)) == [["1枚目", "2枚目", "3枚目", "4枚目"]])
    #expect(throws: SlideError.slideNotFound(id: "x")) { try all.addSection("a", startingAt: "x") }
}
@Test func sectionsAreEditedInExistingFiles() throws {
    var p = try saved(deck()); try p.addSection("後半", startingAt: p.slides[2].id); p = try saved(p)
    #expect(layout(p) == [["1枚目", "2枚目"], ["3枚目", "4枚目"]])
    // 消したセクションのスライドは、前のセクションに入る。
    p.sections[0].name = "前半"; p.sections.remove(at: 1); p = try saved(p)
    #expect(p.sections.map(\.name) == ["前半"] && layout(p)[0].count == 4)
    // 新しいスライドと移したスライドは、直前のスライドに従う。
    try p.addSection("後半", startingAt: p.slides[2].id); p.slides.insert(Slide(name: "新"), at: 2); p.slides.append(p.slides.remove(at: 0))
    #expect(try layout(saved(p)) == [["2枚目", "新"], ["3枚目", "4枚目", "1枚目"]])
    p = try saved(p); p.sections = []; p = try saved(p); #expect(p.sections.isEmpty)
    #expect(try !String(decoding: parts(p.write().data)["ppt/presentation.xml"]!, as: UTF8.self).contains("extLst"))
}
@Test func showAndPrintSettingsRoundTrip() throws {
    let shows: [SlideShowSettings] = [.init(), .init(mode: .window(showsScrollbar: false), range: .slides(1..<3), loops: true, playsNarration: false, playsAnimations: false, usesTimings: false, penColor: .rgb("FF0000")),
                                      .init(mode: .kiosk(restartAfter: .seconds(60))), .init(mode: .kiosk())]
    let prints: [PrintSettings] = [.init(), .init(content: .handouts(slidesPerPage: 6), colorMode: .grayscale, includesHiddenSlides: true, scalesToFitPaper: true, framesSlides: true), .init(content: .notes, colorMode: .blackAndWhite), .init(content: .outline)]
    for (show, print) in zip(shows, prints) {
        var p = deck(); p.showSettings = show; p.printSettings = print
        var q = try saved(p); #expect(q.showSettings == show && q.printSettings == print)
        q.showSettings = nil; q.printSettings = nil; q = try saved(q); #expect(q.showSettings == nil && q.printSettings == nil)
        q.showSettings = show; q.printSettings = print; q = try saved(q); #expect(q.showSettings == show && q.printSettings == print)
    }
    #expect(try saved(deck()).showSettings == nil)
}
@Test(arguments: ["python-pptx.pptx", "strict.pptx"]) func settingsKeepUnknownExtensions(_ name: String) throws {
    let data = try changedFixture(name) { $0["ppt/presProps.xml"] = $0["ppt/presProps.xml"]!.replacingUTF8("<p:extLst>", "<p:showPr loop=\"1\"><p:present/><p:sldAll/><p:extLst><p:ext uri=\"{X}\"/></p:extLst></p:showPr><p:extLst>") }
    var p = try Presentation(data: data); #expect(p.showSettings == .init(loops: true, playsNarration: false))
    p.showSettings?.loops = false; p.printSettings = .init(framesSlides: true)
    let root = try slideRoot(p.write().data, "ppt/presProps.xml")
    #expect(root.children.prefix(2).map(\.name) == ["prnPr", "showPr"] && root.child("showPr")?.descendants("ext").first?.attr("uri") == "{X}" && root.child("extLst") != nil)
    #expect(try Presentation(data: p.write().data).printSettings == p.printSettings)
}
@Test func showRangeCountsFromZeroInTheModelAndOneInTheFile() throws {
    var p = deck(); p.showSettings = .init(mode: .kiosk(restartAfter: .milliseconds(1500)), range: .slides(1..<4))
    let data = try p.write().data, show = try slideRoot(data, "ppt/presProps.xml").child("showPr")
    #expect(show?.child("sldRg")?.attr("st") == "2" && show?.child("sldRg")?.attr("end") == "4" && show?.child("kiosk")?.attr("restart") == "1500")
    for (first, last) in [("0", "2"), ("3", "2")] {
        let broken = try Presentation(data: changedFixture("python-pptx.pptx") { $0["ppt/presProps.xml"] = $0["ppt/presProps.xml"]!.replacingUTF8("<p:extLst>", "<p:showPr><p:present/><p:sldRg st=\"\(first)\" end=\"\(last)\"/></p:showPr><p:extLst>") })
        #expect(broken.showSettings?.range == .all && broken.readWarnings.contains { $0.feature?.rawValue == "SHW-004" })
    }
}
@Test func impossibleSettingsAreRefused() throws {
    for range in [SlideShowSettings.SlideRange.slides(-1..<1), .slides(2..<2), .slides(0..<5), .customShow(id: 1)] {
        var p = deck(); p.showSettings = .init(range: range); #expect(throws: SlideError.self) { try p.write() }
    }
    var p = deck(); p.printSettings = .init(content: .handouts(slidesPerPage: 5)); #expect(throws: SlideError.self) { try p.write() }
    p = deck(); p.showSettings = .init(mode: .kiosk(restartAfter: .seconds(-1))); #expect(throws: SlideError.self) { try p.write() }
}
@Test func settingsConvertToODP() throws {
    var p = deck(); p.showSettings = .init(mode: .window(), loops: true, playsAnimations: false, usesTimings: false)
    let data = try p.write(as: .odp).data; var q = try Presentation(data: data)
    #expect(q.showSettings == p.showSettings); #expect(try q.write().data == data)
    q.showSettings?.loops = false; q = try saved(q); #expect(q.showSettings?.loops == false && q.showSettings?.mode == .window())
    q.showSettings = nil; q = try saved(q); #expect(q.showSettings == nil)
    q.showSettings = .init(loops: true); q = try saved(q); #expect(q.showSettings == .init(loops: true))
    #expect(try Presentation(data: q.write(as: .pptx).data).showSettings == .init(loops: true))
    func losses(_ p: Presentation, _ format: PresentationFormat) throws -> Set<String> { try Set(p.write(as: format, options: .init(losses: .report)).warnings.compactMap { $0.feature?.rawValue }).intersection(["DOC-005", "SHW-003", "SHW-004", "SHW-005", "SHW-007"]) }
    p.showSettings = .init(mode: .kiosk(), range: .slides(0..<2), penColor: .black); p.printSettings = .init(framesSlides: true); try p.addSection("a", startingAt: p.slides[0].id)
    for format in [PresentationFormat.odp, .keyx] { #expect(try losses(p, format) == ["DOC-005", "SHW-003", "SHW-004", "SHW-005", "SHW-007"]) }
    q.showSettings = p.showSettings; q.printSettings = p.printSettings; try q.addSection("a", startingAt: q.slides[0].id)
    #expect(try losses(q, .odp) == ["DOC-005", "SHW-003", "SHW-004", "SHW-005", "SHW-007"])
    // ODPからPPTXへは、加えた設定もそのまま移る。
    #expect(try Presentation(data: q.write(as: .pptx).data).printSettings == p.printSettings && Presentation(data: q.write(as: .pptx).data).sections.count == 1)
}
/// どの項目を変えても、原本をそのまま返さず、保存計画も古いと分かる。
@Test(arguments: [PresentationFormat.pptx, .odp]) func everyDocumentValueCountsAsAChange(_ format: PresentationFormat) throws {
    let original = try Presentation(data: deck().write(as: format).data), data = try original.write().data
    let edits: [(inout Presentation) -> Void] = [{ $0.metadata.customProperties = [.init(name: "a", value: .text("b"))] }, { $0.sections = [.init("a", slideIDs: $0.slides.map(\.id))] }, { $0.showSettings = .init(loops: true) }, { $0.printSettings = .init(content: .notes) }, { $0.firstSlideNumber = 3 }]
    for edit in edits {
        var p = original; edit(&p)
        #expect(p != original); #expect(try p.modelFingerprint() != original.modelFingerprint())
        let result = try p.write(options: .init(losses: .report)); #expect(result.data != data || !result.warnings.isEmpty)
    }
}
