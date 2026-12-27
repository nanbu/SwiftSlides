import Foundation

/// 図形の結合と分割のしかた。
public enum ShapeMerge: String, Sendable, Hashable, Codable, CaseIterable {
    /// 接合。すべての範囲を一つにする。
    case union
    /// 型抜き/合成。奇数個の図形が重なる範囲だけを残す。
    case combine
    /// 重なり抽出。すべての図形が重なる範囲だけを残す。
    case intersect
    /// 単純型抜き。最初の図形から、ほかの図形の範囲を取り除く。
    case subtract
    /// 切り出し。重なりの境界で、離れた範囲ごとの図形に分ける。
    case fragment
}
extension Slide {
    /// 図形を結合または分割し、できた図形のIDを返す。失敗したら何も変えない。
    ///
    /// 結果は編集できる自由曲線で、最初の図形の書式・回転・描画順を引き継ぐ。ほかの図形は取り除く。曲線は曲線のまま残る。
    /// グループの中の図形、輪郭を計算できない組込図形、結果に残せない文字を持つ図形は拒否する。
    @discardableResult public mutating func mergeShapes(ids: [String], _ operation: ShapeMerge) throws -> [String] {
        guard (2...64).contains(ids.count), Set(ids).count == ids.count else { throw SlideError.invalidModel(detail: "結合する図形は、重複のない2〜64個です") }
        let sources = try ids.map { id in
            guard let element = elements.first(where: { $0.id == id }) else { throw element(id: id) == nil ? SlideError.elementNotFound(id: id) : SlideError.unsafeEdit(detail: "グループの中の図形は結合できません") }
            return element
        }
        for (index, element) in sources.enumerated() where index > 0 || operation == .fragment {
            if element.text?.paragraphs.contains(where: { !$0.runs.isEmpty }) == true { throw SlideError.unsafeEdit(detail: "結果に残せない文字があります。先に文字を移すか消してください: \(element.id)") }
        }
        let first = sources[0], base = try ShapePlacement(first), regions = try sources.map { try ShapePlacement($0).region(in: base) }
        let extent = regions.flatMap(\.contours).joined().reduce(0) { max($0, abs($1.p0.x), abs($1.p0.y)) }
        func solve(_ tolerance: Double) throws -> [[RegionSolver.Loop]] {
            let solver = try RegionSolver(regions, tolerance: tolerance), all: UInt64 = ids.count == 64 ? .max : 1 << UInt64(ids.count) - 1
            func whole(_ isInside: (UInt64) -> Bool) throws -> [[RegionSolver.Loop]] { let loops = try solver.loops(where: isInside); return loops.isEmpty ? [] : [loops] }
            return switch operation {
            case .union: try whole { $0 != 0 }
            case .combine: try whole { !$0.nonzeroBitCount.isMultiple(of: 2) }
            case .intersect: try whole { $0 == all }
            case .subtract: try whole { $0 == 1 }
            case .fragment: try solver.masks.flatMap { mask in RegionSolver.components(try solver.loops { $0 == mask }) }
            }
        }
        // 1EMUより細かいずれは、保存できないので同じ位置とみなす。
        let tolerance = max(2 / 12_700, extent * 1e-9)
        var results: [[RegionSolver.Loop]]?
        for scale in [1.0, 0.1, 10] where results == nil { do { results = try solve(tolerance * scale) } catch is RegionSolver.Unresolved {} }
        guard let results else { throw SlideError.unsafeEdit(detail: "図形の境界の重なりを解けません。位置を少しずらしてください") }
        guard !results.isEmpty else { throw SlideError.invalidModel(detail: "結果に残る範囲がありません") }

        var made: [Element] = []
        for loops in results {
            var element = first; let (frame, path) = base.path(loops)
            guard case .shape(var shape) = element.content else { continue }
            if !made.isEmpty { element.id = UUID().uuidString }
            shape.geometry = .init(path); element.content = .shape(shape); element.frame = frame; made.append(element)
        }
        var candidate = self
        for id in ids.dropFirst() { try candidate.removeElement(id: id) }
        // 形が変わると接続点の番号は意味を失うので、線をいまの位置で切り離す。
        candidate.elements.disconnect { end, target in if case .site = end { target == first.id } else { false } }
        let index = candidate.elements.firstIndex { $0.id == first.id }!
        candidate.elements.replaceSubrange(index...index, with: made)
        self = candidate; return made.map(\.id)
    }
}
/// 図形の座標と、スライドの座標の対応。
struct ShapePlacement {
    let frame: Rect, turn: (cos: Double, sin: Double), flip: (x: Double, y: Double), contours: [[PlaneCurve]]
    var center: Point { .init(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2) }

    init(_ element: Element) throws {
        guard case .shape(let shape) = element.content else { throw SlideError.invalidModel(detail: "結合できるのは図形だけです: \(element.id)") }
        guard let frame = element.frame, shape.geometry != .inherited else { throw SlideError.invalidModel(detail: "位置または形をレイアウトから継承する図形は結合できません: \(element.id)") }
        self.frame = frame; let angle = element.rotation * .pi / 180
        turn = element.rotation.truncatingRemainder(dividingBy: 90) == 0 ? (cos(angle).rounded(), sin(angle).rounded()) : (cos(angle), sin(angle))
        flip = (element.isFlippedHorizontally ? -1 : 1, element.isFlippedVertically ? -1 : 1)
        let commands: [[ShapePath.Command]], scale: (Double, Double)
        if case .path(let path) = shape.geometry.kind {
            guard !path.hasUnmodeledContent else { throw SlideError.unsafeEdit(detail: "型で表せない内容を持つ自由曲線は結合できません: \(element.id)") }
            commands = [path.curvedCommands]; scale = (path.size.width > 0 ? frame.width / path.size.width : 1, path.size.height > 0 ? frame.height / path.size.height : 1)
        } else {
            guard let outline = shape.geometry.outline(size: .init(width: frame.width, height: frame.height)) else { throw SlideError.invalidModel(detail: "この組込図形の輪郭は計算できません: \(shape.geometry.preset ?? "")") }
            commands = outline.contours.filter(\.isFilled).map(\.commands); scale = (1, 1)
        }
        contours = commands.map { commands in
            var result: [PlaneCurve] = [], start = Point(x: 0, y: 0), current = start
            func at(_ p: Point) -> Point { .init(x: p.x * scale.0 - frame.width / 2, y: p.y * scale.1 - frame.height / 2) }
            func line(to p: Point) { if p != current { result.append(.init(line: current, p)); current = p } }
            for command in commands {
                switch command {
                case .move(let p): line(to: start); start = at(p); current = start
                case .line(let p): line(to: at(p))
                case .quadratic(let p, let c):
                    let end = at(p), c = at(c), a = current
                    result.append(.init(a, .init(x: a.x + (c.x - a.x) * 2 / 3, y: a.y + (c.y - a.y) * 2 / 3), .init(x: end.x + (c.x - end.x) * 2 / 3, y: end.y + (c.y - end.y) * 2 / 3), end)); current = end
                case .cubic(let p, let c, let d): let end = at(p); result.append(.init(current, at(c), at(d), end)); current = end
                case .arc: break
                case .close: line(to: start)
                }
            }
            line(to: start); return result
        }
        guard frame.width.isFinite, frame.height.isFinite, abs(contours.joined().reduce(0) { $0 + abs($1.area) }) > 0 else { throw SlideError.invalidModel(detail: "塗る範囲のない図形は結合できません: \(element.id)") }
    }
    private func placed(_ p: Point) -> Point { let x = p.x * flip.x, y = p.y * flip.y; return .init(x: center.x + x * turn.cos - y * turn.sin, y: center.y + x * turn.sin + y * turn.cos) }
    private func local(_ p: Point) -> Point { let x = p.x - center.x, y = p.y - center.y; return .init(x: (x * turn.cos + y * turn.sin) * flip.x, y: (y * turn.cos - x * turn.sin) * flip.y) }
    /// 最初の図形の、回す前の座標で表した範囲。
    func region(in base: ShapePlacement) -> ShapeRegion {
        func move(_ p: Point) -> Point { base.local(placed(p)) }
        return .init(contours: contours.map { $0.map { $0.isLine ? .init(line: move($0.p0), move($0.p3)) : .init(move($0.p0), move($0.p1), move($0.p2), move($0.p3)) } })
    }
    /// 輪郭を囲む枠と、その中の自由曲線。
    func path(_ loops: [RegionSolver.Loop]) -> (Rect, ShapePath) {
        let points = loops.joined().flatMap { curve in ([0, 1] + curve.turns).map(curve.point) }
        let x = points.map(\.x).min()!, y = points.map(\.y).min()!, size = Size(width: points.map(\.x).max()! - x, height: points.map(\.y).max()! - y)
        func at(_ p: Point) -> Point { .init(x: p.x - x, y: p.y - y) }
        var path = ShapePath(size: size)
        for loop in loops {
            path.move(to: at(loop[0].p0))
            for (index, curve) in loop.enumerated() {
                if !curve.isLine { path.addCurve(to: at(curve.p3), control1: at(curve.p1), control2: at(curve.p2)) } else if index < loop.count - 1 { path.addLine(to: at(curve.p3)) }
            }
            path.close()
        }
        let middle = placed(.init(x: x + size.width / 2, y: y + size.height / 2))
        return (.init(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height), path)
    }
}
