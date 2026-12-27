import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

/// 毎回同じ並びを返す乱数。
private struct Seeded: RandomNumberGenerator { var state: UInt64; mutating func next() -> UInt64 { state &+= 0x9E37_79B9_7F4A_7C15; var z = state; z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB; return z ^ z >> 31 } }
private extension Element { var geometry: ShapeGeometry? { if case .shape(let shape) = content { shape.geometry } else { nil } } }
private func shape(_ geometry: ShapeGeometry, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Element { .init(content: .shape(.init(geometry)), frame: .init(x: x, y: y, width: w, height: h)) }
private let origin = shape(.rectangle, 0, 0, 0.002, 0.002)
/// スライドの座標で表した輪郭。
private func contours(_ element: Element) throws -> [[PlaneCurve]] { try ShapePlacement(element).region(in: ShapePlacement(origin)).contours }
private func contains(_ contours: [[PlaneCurve]], _ p: Point) -> Bool { contours.contains { RegionSolver.contains($0, p) } }
/// 穴を引いた面積。輪郭が交わらない図形だけに使う。
private func area(_ element: Element) throws -> Double { abs(try contours(element).joined().reduce(0) { $0 + $1.area }) }
private func merge(_ shapes: [Element], _ operation: ShapeMerge) throws -> [Element] { var slide = Slide(elements: shapes); let ids = try slide.mergeShapes(ids: shapes.map(\.id), operation); return ids.map { slide.element(id: $0)! } }
private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) <= tolerance }

@Test func rectanglesMergeExactly() throws {
    let a = shape(.rectangle, 0, 0, 100, 100), b = shape(.rectangle, 50, 50, 100, 100)
    let expected: [ShapeMerge: [Double]] = [.union: [17500], .combine: [15000], .intersect: [2500], .subtract: [7500], .fragment: [2500, 7500, 7500]]
    for (operation, areas) in expected { #expect(try zip(merge([a, b], operation).map(area).sorted(), areas).allSatisfy { near($0, $1) }, "\(operation)"); #expect(try merge([a, b], operation).count == areas.count) }
    let common = try merge([a, b], .intersect)[0]; #expect(common.frame == .init(x: 50, y: 50, width: 50, height: 50) && common.id == a.id)
    // 辺を共有する長方形は、継ぎ目のない一つの長方形になる。
    let joined = try merge([a, shape(.rectangle, 100, 0, 60, 100)], .union)[0]; #expect(joined.frame == .init(x: 0, y: 0, width: 160, height: 100))
    guard case .path(let path)? = joined.geometry?.kind else { Issue.record("自由曲線ではない"); return }; #expect(path.commands.count == 5)
    // 同じ図形、中に入る図形、離れた図形。
    #expect(try near(area(merge([a, shape(.rectangle, 0, 0, 100, 100)], .union)[0]), 10000)); #expect(throws: SlideError.self) { try merge([a, shape(.rectangle, 0, 0, 100, 100)], .subtract) }
    let hole = try merge([a, shape(.rectangle, 25, 25, 50, 50)], .subtract)[0]; #expect(try near(area(hole), 7500)); #expect(try !contains([contours(hole).flatMap(\.self)], .init(x: 50, y: 50)))
    let apart = shape(.rectangle, 300, 0, 10, 10); #expect(try near(area(merge([a, apart], .union)[0]), 10100)); #expect(try merge([a, apart], .fragment).count == 2); #expect(throws: SlideError.self) { try merge([a, apart], .intersect) }
}
@Test func curvesStayCurves() throws {
    let r = 50.0, a = shape(.ellipse, 0, 0, 100, 100), b = shape(.ellipse, 50, 0, 100, 100), result = try merge([a, b], .intersect)[0]
    // 二つの円が重なるレンズの面積。円は三次曲線の近似なので、その誤差（半径の約0.03%）までを許す。
    let lens = 2 * r * r * acos(0.5) - 25 * (4 * r * r - 2500).squareRoot(); #expect(try near(area(result), lens, lens * 1e-3))
    guard case .path(let path)? = result.geometry?.kind else { Issue.record("自由曲線ではない"); return }
    #expect(path.commands.allSatisfy { if case .line = $0 { false } else { true } } && path.commands.count <= 8)
    // 接するだけの円は、二つの輪郭のまま一つの図形になる。
    #expect(try near(area(merge([a, shape(.ellipse, 100, 0, 100, 100)], .union)[0]), 2 * area(a)))
}
/// 図形・位置・向きを変えて、元の図形から決まる内外と、結果の内外と面積を比べる。
@Test(arguments: 0..<8) func randomShapesAgreeWithTheirSources(_ seed: Int) throws {
    var random = Seeded(state: UInt64(seed) &* 7919 &+ 1); var worst = 0.0
    let names = ShapeGeometry.presetAdjustments.keys.sorted().filter { !["line", "arc", "leftBracket", "rightBracket", "leftBrace", "rightBrace", "bracketPair", "wedgeEllipseCallout"].contains($0) }
    for round in 0..<30 {
        let shapes = (0..<Int.random(in: 2...4, using: &random)).map { _ -> Element in
            // 半分は格子に置き、辺と頂点が重なる場合を多く作る。
            let grid = round.isMultiple(of: 2), step = 20.0
            func value(_ range: ClosedRange<Double>) -> Double { let v = Double.random(in: range, using: &random); return grid ? (v / step).rounded() * step : v }
            var element = shape(.init(names.randomElement(using: &random)!), value(0...100), value(0...100), value(40...160), value(40...160))
            element.rotation = grid ? Double(Int.random(in: 0...3, using: &random)) * 90 : .random(in: 0...360, using: &random)
            element.isFlippedHorizontally = .random(using: &random); element.isFlippedVertically = .random(using: &random); return element
        }
        let sources = try shapes.map(contours), label = "\(seed)-\(round): \(shapes.map { "\($0.geometry!.preset!) \($0.frame!) \($0.rotation)" })"
        var areas: [ShapeMerge: Double] = [:]
        for operation in ShapeMerge.allCases {
            let results: [Element]
            do { results = try merge(shapes, operation) } catch SlideError.invalidModel { results = [] } catch { Issue.record("\(error) \(operation) \(label)"); continue }
            // 図形の色の塗り分けと同じく、一つのパスの中は偶奇で塗る。
            let made = try results.map { try contours($0) }; areas[operation] = try results.reduce(0) { try $0 + area($1) }
            for _ in 0..<60 {
                let p = Point(x: .random(in: -50...300, using: &random), y: .random(in: -50...300, using: &random)), inside = sources.map { contains($0, p) }, count = inside.count { $0 }
                let expected = switch operation { case .union, .fragment: count > 0; case .combine: !count.isMultiple(of: 2); case .intersect: count == inside.count; case .subtract: inside[0] && count == 1 }
                let actual = made.count { contains($0, p) }
                if actual != (expected ? 1 : 0) { Issue.record("内外が違う \(operation) \(p) \(actual) \(label)"); break }
            }
        }
        if let union = areas[.union], let fragment = areas[.fragment] { worst = max(worst, abs(union - fragment) / union); #expect(abs(union - fragment) / union < 1e-5, "\(label)") }
    }
    #expect(worst < 1e-5)
}
@Test func mergedShapesAreSavedAndKeepTheFirstFormat() throws {
    var a = shape(.roundedRectangle, 100, 100, 120, 80); a.fill = .solid(.rgb("336699")); a.rotation = 30; a.name = "土台"; a.content = .shape(.init(.roundedRectangle, text: TextBody("残す文字")))
    let b = shape("star5", 160, 120, 90, 90)
    var source = Slide(elements: [a, b]); try source.addConnector(from: .edge(.right, of: a.id), to: .site(1, of: b.id)); source.elements.append(shape(.rectangle, 0, 0, 5, 5))
    var p = try saved(Presentation(slides: [source]))
    var slide = p.slides[0]; let ids = slide.elements.map(\.id), before = try slide.elements[..<2].map(contours)
    #expect(try slide.mergeShapes(ids: Array(ids[..<2]), .subtract) == [ids[0]]); p.slides[0] = slide; let q = try saved(p), result = q.slides[0].elements[0]
    #expect(q.slides[0].elements.count == 3 && result.name == "土台" && result.rotation == 30 && result.fill == .solid(.rgb("336699")) && result.text?.plainText == "残す文字")
    let made = try contours(result); for x in stride(from: 80.0, to: 270, by: 7.3) { for y in stride(from: 60.0, to: 240, by: 7.3) { #expect(contains(made, .init(x: x, y: y)) == (contains(before[0], .init(x: x, y: y)) && !contains(before[1], .init(x: x, y: y)))) } }
    if case .connector(let connector) = q.slides[0].elements[1].content { if case .point = connector.end {} else { Issue.record("消えた図形への接続が残った") } }
    // 自由曲線になった図形を、もう一度結合できる。ほかの形式にも保存できる。
    var again = q; try again.slides[0].mergeShapes(ids: [result.id, q.slides[0].elements[2].id], .union); #expect(try saved(again).slides[0].elements.count == 2)
    for format in [PresentationFormat.odp, .keyx] { #expect(throws: Never.self) { try again.write(as: format, options: .init(losses: .report)) } }
}
@Test func unsafeMergesChangeNothing() throws {
    let a = shape(.rectangle, 0, 0, 100, 100), b = shape(.ellipse, 50, 50, 100, 100); var labeled = b; labeled.content = .shape(.init(.ellipse, text: TextBody("消える文字")))
    var unplaced = b; unplaced.frame = nil; var inherited = b; inherited.content = .shape(.init(.inherited)); var unknown = ShapePath(size: .init(width: 1, height: 1)); unknown.hasUnmodeledContent = true
    let group = Element(content: .group(.init(children: [b], childFrame: .init(x: 0, y: 0, width: 200, height: 200))), frame: .init(x: 0, y: 0, width: 200, height: 200))
    for other in [labeled, unplaced, inherited, shape(.init(unknown), 0, 0, 10, 10), shape("cloud", 0, 0, 10, 10), shape(.line, 0, 0, 10, 10), group] {
        var slide = Slide(elements: [a, other]); let before = slide
        #expect(throws: SlideError.self) { try slide.mergeShapes(ids: [a.id, other.id == group.id ? b.id : other.id], .union) }; #expect(slide == before)
    }
    var slide = Slide(elements: [a, b]); for ids in [[a.id], [a.id, a.id], [a.id, "ない"], []] { #expect(throws: SlideError.self) { try slide.mergeShapes(ids: ids, .union) } }
    var first = a; first.content = .shape(.init(.rectangle, text: TextBody("題名"))); slide = Slide(elements: [first, b]); #expect(throws: SlideError.self) { try slide.mergeShapes(ids: [first.id, b.id], .fragment) }
}
