import Foundation
import Testing
import SwiftSlides

private let dataPart = "ppt/diagrams/data1.xml", drawingPart = "ppt/diagrams/drawing1.xml"
private let dataNS = "http://schemas.openxmlformats.org/drawingml/2006/diagram", drawingNS = "http://schemas.microsoft.com/office/drawing/2008/diagram"
private func deck() throws -> Presentation { try Presentation(data: fixture("smartart.pptx")) }
private func edit(_ p: inout Presentation, _ body: (inout Diagram) throws -> Void) throws {
    let index = try #require(p.slides[0].elements.firstIndex { $0.diagram != nil }); try p.slides[0].elements[index].editDiagram(body)
}
private func diagram(_ p: Presentation) throws -> Diagram { try #require(p.slides[0].elements.compactMap(\.diagram).first) }
private func root(_ data: Data, _ part: String) throws -> MarkupNode { try MarkupNode.parse(#require(parts(data)[part]), part: part, limits: .init()) }
private func shown(_ data: Data) throws -> [[String]] { try root(data, drawingPart).descendants("txBody", ns: drawingNS).map { $0.named("p").map { $0.descendants("t").map(\.text).joined() } } }

@Test func savedDrawingIsFoundFromTheSlide() throws {
    let p = try deck(), value = try diagram(p)
    #expect(value.layoutName == "架空のカード" && value.nodes.map(\.text.plainText) == ["受付", "審査", "契約", "[テキスト]"] && value.nodes[1].children.map(\.text.plainText) == ["信用", "上限"])
    #expect(p.readWarnings.allSatisfy { $0.feature != "OBJ-001" }); #expect(try p.write().data == fixture("smartart.pptx"))
}
@Test func diagramTextIsEditedInTheDataAndTheDrawing() throws {
    let before = try parts(fixture("smartart.pptx")); var p = try deck()
    try edit(&p) { $0.nodes[0].text.paragraphs[0].runs[0].content = .text("申込 <受付>"); $0.nodes[1].children[0].text = .init("信用\n調査"); $0.nodes[1].children[1].text.replaceText("上限", with: "上限額") }
    let result = try p.write(), after = try parts(result.data), q = try Presentation(data: result.data)
    #expect(result.warnings.isEmpty); #expect(before.keys.sorted() == after.keys.sorted() && before.filter { after[$0.key] != $0.value }.keys.sorted() == [dataPart, drawingPart])
    #expect(try diagram(q).nodes.map(\.text.plainText) == ["申込 <受付>", "審査", "契約", "[テキスト]"]); #expect(try diagram(q).nodes[1].children.map(\.text.plainText) == ["信用\n調査", "上限額"])
    #expect(try shown(result.data) == [["申込 <受付>"], ["審査", "信用", "調査", "上限額"], ["契約"], ["[テキスト]"]])
    // 表示用の図形の書式は変わらない。
    let old = try root(fixture("smartart.pptx"), drawingPart).descendants("txBody", ns: drawingNS), new = try root(result.data, drawingPart).descendants("txBody", ns: drawingNS)
    for (a, b) in zip(old, new) { #expect(a.child("bodyPr")?.xml == b.child("bodyPr")?.xml && a.named("p").first?.child("pPr")?.xml == b.named("p").first?.child("pPr")?.xml) }
    #expect(new[1].named("p").dropFirst().allSatisfy { $0.child("pPr")?.attr("marL") == "171450" && $0.child("r")?.child("rPr")?.attr("sz") == "1600" })
    // 項目の二つ目の段落には行頭記号がない。
    #expect(new[1].named("p").map { $0.child("pPr")?.child("buChar") != nil } == [false, true, false, true])
    #expect(try q.write().data == result.data)
}
@Test func diagramTextCanSpanRunsAndBeEmptied() throws {
    var p = try deck()
    try edit(&p) { $0.nodes[0].text.paragraphs[0].runs.append(.init("と確認")); $0.nodes[2].text = .init(""); $0.nodes[3].text = .init("納品\n検収") }
    let data = try p.write().data
    #expect(try shown(data) == [["受付と確認"], ["審査", "信用", "上限"], [""], ["納品", "検収"]])
    let settings = try root(data, dataPart).descendants("prSet", ns: dataNS)
    #expect(settings.count > 10 && settings.allSatisfy { $0.attr("phldr") != "1" })
    var q = try Presentation(data: data); try edit(&q) { $0.nodes[2].text = .init("契約書") }
    #expect(try shown(q.write().data)[2] == ["契約書"])
}
@Test func diagramWithoutASavedDrawingIsEdited() throws {
    let data = try rewritten(fixture("smartart.pptx")) { files in
        let text = String(decoding: files[dataPart]!, as: UTF8.self), range = text.range(of: "<dgm:extLst>")!.lowerBound..<text.range(of: "</dgm:extLst>")!.upperBound
        files[dataPart] = Data(text.replacingCharacters(in: range, with: "").utf8)
    }
    var p = try Presentation(data: data); try edit(&p) { $0.nodes[0].text = .init("申込") }
    #expect(try diagram(Presentation(data: p.write().data)).nodes[0].text.plainText == "申込")
}
@Test func impossibleDiagramEditsAreRefused() throws {
    let changes: [(String, (inout Diagram) -> Void)] = [
        ("追加", { $0.nodes.append(.init(id: "x", text: .init("新"))) }), ("削除", { $0.nodes.removeLast() }), ("並べ替え", { $0.nodes.swapAt(0, 2) }), ("子の削除", { $0.nodes[1].children.removeAll() }),
        ("太字", { $0.nodes[0].text.paragraphs[0].runs[0].style.font.size = 30 }), ("段落", { $0.nodes[0].text.paragraphs[0].style.alignment = .right }), ("余白", { $0.nodes[0].text.insets = .init(top: 1, left: 1, bottom: 1, right: 1) }),
        ("リンク", { $0.nodes[0].text.paragraphs[0].runs[0].link = .external("https://example.com") }), ("制御文字", { $0.nodes[0].text = .init("a\u{1}") })
    ]
    for (name, change) in changes { var p = try deck(); try edit(&p, change); #expect(throws: SlideError.self, "\(name)") { try p.write() } }
    var resized = try deck(); let index = try #require(resized.slides[0].elements.firstIndex { $0.diagram != nil }); resized.slides[0].elements[index].frame?.width += 10
    #expect(throws: SlideError.self) { try resized.write() }
    // データと表示用の図形が食い違う資料は、触らない図形なら直せる。
    let stale = try rewritten(fixture("smartart.pptx")) { $0[drawingPart] = Data(String(decoding: $0[drawingPart]!, as: UTF8.self).replacingOccurrences(of: "受付", with: "別の文字").utf8) }
    var p = try Presentation(data: stale); try edit(&p) { $0.nodes[0].text = .init("申込") }; #expect(throws: SlideError.self) { try p.write() }
    p = try Presentation(data: stale); try edit(&p) { $0.nodes[2].text = .init("契約書") }; #expect(try shown(p.write().data)[0] == ["別の文字"])
    // 同じ図解を二つの要素が参照している。
    var shared = try deck(); shared.slides.append(try #require(shared.slides.first))
    let twice = try rewritten(fixture("smartart.pptx")) { files in
        let path = "ppt/slides/_rels/slide2.xml.rels", text = String(decoding: files[path]!, as: UTF8.self)
        files[path] = Data(text.replacingOccurrences(of: "</Relationships>", with: "<Relationship Id=\"rId901\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/diagramData\" Target=\"../diagrams/data1.xml\"/></Relationships>").utf8)
    }
    p = try Presentation(data: twice); try edit(&p) { $0.nodes[0].text = .init("申込") }; #expect(throws: SlideError.self) { try p.write() }
}
