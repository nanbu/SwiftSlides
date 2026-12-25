import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 120, width: 840, height: 300)
private extension Element { var line: Connector? { if case .connector(let value) = content { value } else { nil } } }
private func nodes(_ count: Int) -> [ShapeDiagram.Node] { (1...count).map { .init("項目\($0)") } }
private func made(_ diagram: ShapeDiagram, frame: Rect = frame) throws -> (slide: Slide, shapes: [Element], lines: [Element]) {
    var slide = Slide(); let id = try slide.addShapeDiagram(diagram, frame: frame), group = try #require(slide.elements.first { $0.id == id })
    #expect(slide.elements.count == 1 && group.frame == frame)
    return (slide, group.children.filter { $0.text != nil }, group.children.filter { $0.text == nil })
}
private func ends(_ line: Element) throws -> [Connector.End] { let connector = try #require(line.line); return [connector.start, connector.end] }
private func expectApart(_ shapes: [Element], _ gap: Double, _ name: String) throws {
    let boxes = try shapes.map { try #require($0.frame) }
    for (i, a) in boxes.enumerated() {
        #expect(a.x >= frame.x - 0.001 && a.y >= frame.y - 0.001 && a.x + a.width <= frame.x + frame.width + 0.001 && a.y + a.height <= frame.y + frame.height + 0.001, "\(name)")
        for b in boxes[..<i] { #expect(max(abs(a.x + a.width / 2 - b.x - b.width / 2) - (a.width + b.width) / 2, abs(a.y + a.height / 2 - b.y - b.height / 2) - (a.height + b.height) / 2) >= gap - 0.001, "\(name)") }
    }
}

@Test func diagramsOfShapesAreLaidOut() throws {
    var (_, shapes, lines) = try made(.init(.process, nodes: nodes(3)))
    #expect(shapes.map(\.frame) == [Rect(x: 60, y: 120, width: 264, height: 300), Rect(x: 348, y: 120, width: 264, height: 300), Rect(x: 636, y: 120, width: 264, height: 300)])
    #expect(try lines.map(ends) == [[.edge(.right, of: shapes[0].id), .edge(.left, of: shapes[1].id)], [.edge(.right, of: shapes[1].id), .edge(.left, of: shapes[2].id)]])
    #expect(lines.allSatisfy { $0.stroke?.endArrow == .triangle } && shapes.allSatisfy { $0.text?.autofit == .shrinkText() && $0.text?.paragraphs[0].runs[0].style.color == .theme(.background1) })
    (_, shapes, lines) = try made(.init(.list, nodes: nodes(4), spacing: 20))
    #expect(shapes.map(\.frame) == (0..<4).map { Rect(x: 60, y: 120 + Double($0) * 80, width: 840, height: 60) } && lines.isEmpty)
    let tree = [ShapeDiagram.Node("社長", children: [.init("営業", children: [.init("東"), .init("西")]), .init("開発")])]
    (_, shapes, lines) = try made(.init(.hierarchy, nodes: tree, spacing: 30))
    #expect(shapes.map { $0.text!.plainText } == ["社長", "営業", "東", "西", "開発"] && lines.count == 4 && lines.allSatisfy { $0.stroke?.endArrow == Arrowhead.none })
    #expect(shapes[1].frame!.x == (shapes[2].frame!.x + shapes[3].frame!.x) / 2 && shapes[0].frame!.x == (shapes[1].frame!.x + shapes[4].frame!.x) / 2 && shapes[4].frame!.y == shapes[1].frame!.y)
    for count in 1...12 {
        (_, shapes, lines) = try made(.init(.cycle, nodes: nodes(count), spacing: 10))
        #expect(shapes.count == count && lines.count == [1: 0, 2: 1][count, default: count]); try expectApart(shapes, 10, "循環\(count)")
        // 線はどの図形の内側も通らない。
        for line in lines { let a = line.frame!, points = (1..<20).map { t in (a.x + a.width * (line.isFlippedHorizontally ? 1 - Double(t) / 20 : Double(t) / 20), a.y + a.height * (line.isFlippedVertically ? 1 - Double(t) / 20 : Double(t) / 20)) }
            #expect(points.allSatisfy { p in shapes.allSatisfy { let b = $0.frame!; return !(p.0 > b.x + 0.01 && p.0 < b.x + b.width - 0.01 && p.1 > b.y + 0.01 && p.1 < b.y + b.height - 0.01) } }, "循環\(count)") }
        if count == 2 { #expect(lines[0].stroke?.startArrow == .triangle && lines[0].stroke?.endArrow == .triangle) }
        #expect(shapes[0].frame!.y == frame.y && abs(shapes[0].frame!.x + shapes[0].frame!.width / 2 - 480) < 0.001)
    }
    for kind in [ShapeDiagram.Kind.process, .list, .hierarchy] { try expectApart(made(.init(kind, nodes: tree + nodes(3), spacing: 12)).shapes, 12, kind.rawValue) }
}
@Test func childrenBecomeBullets() throws {
    var diagram = ShapeDiagram(.process, nodes: [.init("準備", children: [.init("設計", children: [.init("調査")]), .init("発注\n確認")]), .init("実行")], textStyle: .init(font: .init(size: 14), color: .rgb("112233")))
    diagram.geometry = .ellipse; diagram.stroke = .init(color: .black, width: 2); diagram.connectorStroke.endArrow = .none
    let shapes = try made(diagram).shapes, text = try #require(shapes[0].text)
    #expect(text.paragraphs.map(\.plainText) == ["準備", "設計", "調査", "発注", "確認"] && text.paragraphs.map(\.style.level) == [nil, 1, 2, 1, 1] && text.paragraphs[1].style.bullet == .character("•"))
    #expect(shapes[1].text?.paragraphs[0].style.alignment == .center && text.paragraphs[0].style.alignment == .left && shapes[0].stroke?.width == 2 && text.paragraphs[2].runs[0].style == diagram.textStyle)
    // 塗りがアクセント色でなければ、文字の色を決めない。
    #expect(try made(.init(.list, nodes: nodes(1), fill: .none)).shapes[0].text?.paragraphs[0].runs[0].style.color == nil)
}
@Test func diagramsOfShapesRoundTrip() throws {
    var p = Presentation()
    for kind in [ShapeDiagram.Kind.process, .cycle, .hierarchy, .list] {
        var slide = Slide(); let id = try slide.addShapeDiagram(.init(kind, nodes: [.init("受付", children: [.init("確認")]), .init("審査"), .init("契約")]), frame: frame)
        slide.addAnimation(.entrance(.fade), to: id); p.slides.append(slide)
    }
    let result = try p.write(), q = try Presentation(data: result.data); #expect(result.warnings.isEmpty && q.readWarnings.allSatisfy { $0.feature == "ANI-005" })
    for (a, b) in zip(p.slides, q.slides) {
        #expect(a.elements[0].children.map(\.text) == b.elements[0].children.map(\.text) && a.elements[0].children.map { $0.line?.geometry } == b.elements[0].children.map { $0.line?.geometry })
        #expect(b.animations.count == 1 && b.elements[0].children.filter { $0.line != nil }.allSatisfy { if case .site = $0.line!.start, case .site = $0.line!.end { true } else { false } })
    }
    #expect(try q.write().data == result.data)
}
@Test func impossibleDiagramsOfShapesAreRefused() throws {
    var deep = ShapeDiagram.Node("底"); for _ in 0..<40 { deep = .init("段", children: [deep]) }
    let cases: [(String, ShapeDiagram, Rect)] = [
        ("空", .init(.process, nodes: []), frame), ("種類", .init(.init(rawValue: "venn"), nodes: nodes(2)), frame), ("幅", .init(.process, nodes: nodes(40)), frame), ("高さ", .init(.list, nodes: nodes(20)), frame),
        ("循環の大きさ", .init(.cycle, nodes: nodes(60), spacing: 60), frame), ("階層の幅", .init(.hierarchy, nodes: nodes(40)), frame), ("負の間隔", .init(.list, nodes: nodes(2), spacing: -1), frame), ("無限の間隔", .init(.list, nodes: nodes(2), spacing: .infinity), frame),
        ("無限の枠", .init(.list, nodes: nodes(2)), Rect(x: 0, y: 0, width: .infinity, height: 10)), ("深さ", .init(.process, nodes: [deep]), frame), ("数", .init(.cycle, nodes: nodes(1001), spacing: 0), frame), ("枠なし", .init(.cycle, nodes: nodes(1)), Rect(x: 0, y: 0, width: 0, height: 0))
    ]
    for (name, diagram, frame) in cases { var slide = Slide(); #expect(throws: SlideError.self, "\(name)") { try slide.addShapeDiagram(diagram, frame: frame) }; #expect(slide.elements.isEmpty, "\(name)") }
}
