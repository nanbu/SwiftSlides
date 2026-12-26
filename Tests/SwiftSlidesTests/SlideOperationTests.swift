import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private let box = Rect(x: 20, y: 20, width: 200, height: 40)

/// 文字・図形・表・グループ・ノートから、二枚目へリンクする三枚の文書。
private func linkedDeck() throws -> Presentation {
    var deck = Presentation(slides: [Slide(id: "a", name: "A"), Slide(id: "b", name: "B"), Slide(id: "c", name: "C")])
    func linked(_ text: String) -> TextBody { var body = TextBody(text); body.paragraphs[0].runs[0].link = .slide("b"); return body }
    let shape = deck.slides[0].addShape(text: linked("図形の文字"))
    try deck.slides[0].editElement(id: shape) { $0.link = .slide("b") }
    var cell = TableCell(); cell.text = linked("表の文字")
    deck.slides[0].addTable(Table(rows: [[cell, "そのまま"]], columnWidths: [100, 100]), frame: box)
    var child = Element(content: .shape(.init(text: linked("グループの文字"))), frame: box); child.link = .slide("c")
    deck.slides[0].elements.append(Element(content: .group(.init(children: [child], childFrame: box)), frame: box))
    deck.slides[0].notes = linked("ノートの文字")
    deck.slides[1].addText("消すスライド", frame: box); deck.slides[2].addText("残すスライド", frame: box)
    return deck
}
private extension Slide {
    @discardableResult mutating func addShape(text: TextBody) -> String { addShape(.rectangle, frame: box, text: text) }
}
private func links(_ deck: Presentation) -> [Link] {
    func text(_ body: TextBody?) -> [Link] { body?.paragraphs.flatMap { $0.runs.compactMap(\.link) } ?? [] }
    func element(_ e: Element) -> [Link] {
        var result = [e.link].compactMap { $0 } + e.children.flatMap(element)
        if case .shape(let shape) = e.content { result += text(shape.text) }
        if case .table(let table) = e.content { result += table.rows.flatMap { $0.flatMap { text($0.text) } } }
        return result
    }
    return deck.slides.flatMap { $0.elements.flatMap(element) + text($0.notes) }
}

@Test func slidesAndElementsAreFoundByID() throws {
    var deck = try linkedDeck()
    let nested = try #require(deck.slides[0].elements.last?.children.first?.id)
    #expect(deck.slide(id: "b")?.name == "B" && deck.slide(id: "missing") == nil)
    #expect(deck.slide(id: "a")?.element(id: nested)?.plainText == "グループの文字" && deck.slides[0].element(id: "missing") == nil)
    try deck.moveSlide(id: "a", to: 2); #expect(deck.slides.map(\.id) == ["b", "c", "a"])
    try deck.moveSlide(id: "a", to: 0); #expect(deck.slides.map(\.id) == ["a", "b", "c"])
    try deck.moveSlide(id: "b", to: 1); #expect(deck.slides.map(\.id) == ["a", "b", "c"])
    let before = deck
    for index in [-1, 3] { #expect(throws: SlideError.self) { try deck.moveSlide(id: "a", to: index) } }
    #expect(throws: SlideError.slideNotFound(id: "missing")) { try deck.moveSlide(id: "missing", to: 0) }
    #expect(throws: SlideError.slideNotFound(id: "missing")) { try deck.removeSlide(id: "missing") }
    #expect(deck == before)
}

@Test(arguments: [PresentationFormat.pptx, .odp])
func removedSlidesTakeTheirLinksWithThem(_ format: PresentationFormat) throws {
    var fresh = try linkedDeck(); try fresh.removeSlide(id: "b")
    #expect(links(fresh) == [.slide("c")] && fresh.plainText.contains("表の文字"))
    #expect(try Presentation(data: fresh.write(as: format).data).slides.map(\.name) == ["A", "C"])

    // 読み直した文書では、リンク先と関連が原本にある。
    var saved = try Presentation(data: linkedDeck().write(as: format, options: .init(losses: .report)).data)
    let count = links(saved).count, target = saved.slides[1].id
    #expect(count >= 4)
    var dangling = saved; dangling.slides.remove(at: 1)
    #expect(throws: SlideError.self) { try dangling.write() }
    try saved.removeSlide(id: target)
    #expect(links(saved).count == 1)
    let output = try Presentation(data: saved.write().data)
    #expect(output.slides.map(\.name) == ["A", "C"] && links(output).count == 1 && output.plainText.contains("グループの文字"))
    // 残ったリンクは、残ったスライドを指す。
    guard case .slide(let kept)? = links(output).first else { Issue.record("リンクがありません"); return }
    #expect([output.slides[1].id, output.storage?.slidePaths[output.slides[1].id]].contains(kept))
}

@Test func linksCanBeRemovedInOneSaveAndTheSlideInTheNext() throws {
    var deck = try Presentation(data: linkedDeck().write().data)
    let target = deck.slides[1].id
    var unlinked = deck; try unlinked.removeSlide(id: target)
    unlinked.slides.insert(deck.slides[1], at: 1)
    deck = try Presentation(data: unlinked.write().data)
    #expect(links(deck).count == 1 && deck.slides.count == 3)
    deck.slides.remove(at: 1)
    #expect(try Presentation(data: deck.write().data).slides.count == 2)
}

@Test func removingSlidesFromDuplicatesKeepsTheRestSavable() throws {
    for source in [try linkedDeck(), try Presentation(data: linkedDeck().write().data)] {
        var deck = source; let ids = deck.slides.map(\.id)
        let copy = try deck.duplicateSlide(id: ids[0])
        // 複製もリンクも残る状態から、リンク先だけを消す。
        var first = deck; try first.removeSlide(id: ids[1])
        #expect(try Presentation(data: first.write().data).slides.count == 3)
        // 複製とリンク先の両方を消す。
        var both = deck; try both.removeSlide(id: copy); try both.removeSlide(id: ids[1])
        #expect(try Presentation(data: both.write().data).slides.map(\.name) == ["A", "C"])
        // リンクを残したまま消すと拒否する。
        var dangling = deck; dangling.slides.removeAll { $0.id == ids[1] }
        #expect(throws: SlideError.self) { try dangling.write() }
    }
}

@Test func unmodeledReferencesStillRefuseRemoval() throws {
    let data = try linkedDeck().write().data
    var all = try parts(data)
    let main = "ppt/presentation.xml", root = try MarkupNode.parse(all[main]!, part: main, limits: .init())
    let id = try #require(root.descendants("sldId").dropFirst().first?.rel("id"))
    root.content.append(.node(try MarkupNode.fragment("<p:custShowLst><p:custShow name=\"架空\" id=\"0\"><p:sldLst><p:sld r:id=\"\(id)\"/></p:sldLst></p:custShow></p:custShowLst>")))
    all[main] = Data(root.xml.utf8)
    var deck = try Presentation(data: ZIPWriter.write(all, compress: true))
    try deck.removeSlide(id: deck.slides[1].id)
    #expect(throws: SlideError.self) { try deck.write() }
}

@Test func everyAdderTakesANameAndAlternativeText() throws {
    let png = try Image(data: fixture("fixture.png"))
    var slide = Slide()
    let first = slide.addText("文字", frame: box, name: "n0", alternativeText: "a0")
    let second = slide.addShape(frame: box, name: "n1", alternativeText: "a1")
    slide.addLine(from: .init(x: 0, y: 0), to: .init(x: 9, y: 9), name: "n2", alternativeText: "a2")
    slide.addImage(png, frame: box, name: "n3", alternativeText: "a3")
    slide.addTable(Table(rows: [["地域", "\(120)"]], columnWidths: [100, 100]), frame: box, name: "n4", alternativeText: "a4")
    slide.addChart(Chart(.column, categories: ["Q1"]), frame: box, name: "n5", alternativeText: "a5")
    try slide.addConnector(from: .edge(.right, of: first), to: .edge(.left, of: second), name: "n6", alternativeText: "a6")
    try slide.addShapeDiagram(ShapeDiagram(.process, nodes: [.init("一")]), frame: box, name: "n7", alternativeText: "a7")
    slide.addEquation(Equation(.text("x")), frame: box, name: "n8", alternativeText: "a8")
    #expect(slide.elements.map(\.name) == (0...8).map { "n\($0)" } && slide.elements.map(\.alternativeText) == (0...8).map { "a\($0)" })
    slide.addTable(Table(rows: [], columnWidths: []), frame: box)
    #expect(slide.elements.last?.name == "" && slide.elements.last?.alternativeText == nil)
}

@Test func tablesCanBeWrittenWithLiterals() throws {
    let table = Table(rows: [["地域", "売上"], ["東", TableCell("120", fill: .solid(.black))]], columnWidths: [120, 80])
    #expect(table == Table(columnWidths: [120, 80], rowHeights: [29.2, 29.2], rows: [[TableCell("地域"), TableCell("売上")], [TableCell("東"), TableCell("120", fill: .solid(.black))]]))
    var deck = Presentation(slides: [Slide()]); deck.slides[0].addTable(table, frame: Rect(x: 60, y: 120, width: 200, height: 58.4), alternativeText: "地域別の売上")
    let read = try Presentation(data: deck.write().data).slides[0].elements[0]
    #expect(read.table?.rows[1][1].text.plainText == "120" && read.alternativeText == "地域別の売上")
}
