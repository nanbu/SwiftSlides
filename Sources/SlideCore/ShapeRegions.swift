import Foundation

/// 平面の三次曲線。直線も同じ形で持つ。
struct PlaneCurve {
    var p0: Point, p1: Point, p2: Point, p3: Point
    var isLine: Bool
    init(_ p0: Point, _ p1: Point, _ p2: Point, _ p3: Point) { self.p0 = p0; self.p1 = p1; self.p2 = p2; self.p3 = p3; isLine = false }
    init(line p0: Point, _ p3: Point) {
        self.p0 = p0; self.p3 = p3; isLine = true
        p1 = .init(x: p0.x + (p3.x - p0.x) / 3, y: p0.y + (p3.y - p0.y) / 3); p2 = .init(x: p0.x + (p3.x - p0.x) * 2 / 3, y: p0.y + (p3.y - p0.y) * 2 / 3)
    }
    func point(_ t: Double) -> Point {
        if t == 0 { return p0 }; if t == 1 { return p3 }
        let s = 1 - t
        if isLine { return .init(x: p0.x * s + p3.x * t, y: p0.y * s + p3.y * t) }
        let a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t
        return .init(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
    }
    func derivative(_ t: Double) -> Point {
        if isLine { return .init(x: p3.x - p0.x, y: p3.y - p0.y) }
        let s = 1 - t, a = 3 * s * s, b = 6 * s * t, c = 3 * t * t
        return .init(x: a * (p1.x - p0.x) + b * (p2.x - p1.x) + c * (p3.x - p2.x), y: a * (p1.y - p0.y) + b * (p2.y - p1.y) + c * (p3.y - p2.y))
    }
    func part(_ from: Double, _ to: Double) -> PlaneCurve {
        let a = point(from), b = point(to)
        if isLine { return .init(line: a, b) }
        let k = (to - from) / 3, d = derivative(from), e = derivative(to)
        return .init(a, .init(x: a.x + d.x * k, y: a.y + d.y * k), .init(x: b.x - e.x * k, y: b.y - e.y * k), b)
    }
    var reversed: PlaneCurve { var result = PlaneCurve(p3, p2, p1, p0); result.isLine = isLine; return result }
    /// xかyの向きが変わる位置。
    var turns: [Double] {
        guard !isLine else { return [] }
        func roots(_ v0: Double, _ v1: Double, _ v2: Double, _ v3: Double) -> [Double] {
            let a = v1 - v0, b = v2 - v1, c = v3 - v2, q = a - 2 * b + c, r = 2 * (b - a), scale = max(abs(a), abs(b), abs(c))
            guard scale > 0 else { return [] }
            if abs(q) < 1e-12 * scale { return abs(r) < 1e-12 * scale ? [] : [-a / r] }
            let discriminant = r * r - 4 * q * a; guard discriminant >= 0 else { return [] }
            let s = -0.5 * (r + (r < 0 ? -1 : 1) * discriminant.squareRoot())
            return s == 0 ? [0] : [s / q, a / s]
        }
        return (roots(p0.x, p1.x, p2.x, p3.x) + roots(p0.y, p1.y, p2.y, p3.y)).filter { $0 > 1e-9 && $0 < 1 - 1e-9 }.sorted()
    }
    /// 原点から見た、符号のある面積。閉じた輪郭で足し合わせる。
    var area: Double {
        let a = p0.x * (6 * p1.y + 3 * p2.y + p3.y), b = 3 * (p1.x * (-2 * p0.y + p2.y + p3.y) - p2.x * (p0.y + p1.y - 2 * p3.y)), c = p3.x * (p0.y + 3 * p1.y + 6 * p2.y)
        return (a + b - c) / 20
    }
}
private func distance(_ a: Point, _ b: Point) -> Double { hypot(a.x - b.x, a.y - b.y) }

/// 一つの図形の塗られる範囲。輪郭ごとに偶奇で塗り、輪郭どうしは重ねる。
struct ShapeRegion { var contours: [[PlaneCurve]] }

/// 図形の境界を互いに切り分け、両側がどの図形の中かを調べて、条件に合う範囲の輪郭をつなぐ。
struct RegionSolver {
    struct Unresolved: Error {}
    typealias Loop = [PlaneCurve]
    /// xとyのどちらも向きを変えない部分。
    private struct Piece { var curve: PlaneCurve, segment: Int, from: Double, to: Double, contour: Int }
    private struct Edge { var a: Int, b: Int, piece: Int, from: Double, to: Double, covering: [Int], left: UInt64 = 0, right: UInt64 = 0 }

    private let tolerance: Double
    private var segments: [PlaneCurve] = [], pieces: [Piece] = [], shapes: [Int] = [], vertices: [Point] = [], edges: [Edge] = []

    init(_ regions: [ShapeRegion], tolerance: Double) throws {
        self.tolerance = tolerance
        for (shape, region) in regions.enumerated() {
            for contour in region.contours {
                for curve in contour {
                    var last = 0.0
                    for t in curve.turns + [1] where t > last { pieces.append(.init(curve: curve.part(last, t), segment: segments.count, from: last, to: t, contour: shapes.count)); last = t }
                    segments.append(curve)
                }
                shapes.append(shape)
            }
        }
        try split(); try classify()
    }
    /// 境界の両側に現れる、図形の重なり方。
    var masks: [UInt64] { Set(edges.flatMap { [$0.left, $0.right] }).subtracting([0]).sorted() }

    // MARK: 交点

    private static func box(_ a: Point, _ b: Point, _ c: Point, _ d: Point, _ margin: Double) -> Bool {
        min(a.x, b.x) <= max(c.x, d.x) + margin && min(c.x, d.x) <= max(a.x, b.x) + margin && min(a.y, b.y) <= max(c.y, d.y) + margin && min(c.y, d.y) <= max(a.y, b.y) + margin
    }
    /// 曲線の上で、点に最も近い位置。
    private static func nearest(_ curve: PlaneCurve, _ p: Point) -> (t: Double, distance: Double) {
        if curve.isLine {
            let d = curve.derivative(0), length = d.x * d.x + d.y * d.y, t = length > 0 ? max(0, min(1, ((p.x - curve.p0.x) * d.x + (p.y - curve.p0.y) * d.y) / length)) : 0
            return (t, distance(curve.point(t), p))
        }
        var best = (t: 0.0, distance: Double.infinity)
        for i in 0...16 { let t = Double(i) / 16, d = distance(curve.point(t), p); if d < best.distance { best = (t, d) } }
        var low = max(0, best.t - 1.0 / 16), high = min(1, best.t + 1.0 / 16)
        for _ in 0..<60 { let a = low + (high - low) / 3, b = high - (high - low) / 3; if distance(curve.point(a), p) <= distance(curve.point(b), p) { high = b } else { low = a } }
        for t in [(low + high) / 2, low, high] { let d = distance(curve.point(t), p); if d < best.distance { best = (t, d) } }
        return best
    }
    private func hits(_ a: PlaneCurve, _ b: PlaneCurve, flatness: Double) -> [(Double, Double)] {
        guard Self.box(a.p0, a.p3, b.p0, b.p3, tolerance) else { return [] }
        var result: [(Double, Double)] = []
        for (t, p) in [(0.0, a.p0), (1.0, a.p3)] where Self.box(p, p, b.p0, b.p3, tolerance) { let near = Self.nearest(b, p); if near.distance <= tolerance { result.append((t, near.t)) } }
        for (t, p) in [(0.0, b.p0), (1.0, b.p3)] where Self.box(p, p, a.p0, a.p3, tolerance) { let near = Self.nearest(a, p); if near.distance <= tolerance { result.append((near.t, t)) } }
        // 重なって続く部分は、両端だけで切る。
        if let first = result.min(by: { $0.0 < $1.0 }), let last = result.max(by: { $0.0 < $1.0 }), distance(a.point(first.0), a.point(last.0)) > tolerance * 2,
           [0.25, 0.5, 0.75].allSatisfy({ Self.nearest(b, a.point(first.0 + (last.0 - first.0) * $0)).distance <= tolerance }) { return result }
        func refine(_ t: Double, _ u: Double) {
            var t = max(0, min(1, t)), u = max(0, min(1, u))
            for _ in 0..<30 {
                let p = a.point(t), q = b.point(u), d = a.derivative(t), e = b.derivative(u), x = q.x - p.x, y = q.y - p.y, determinant = d.y * e.x - d.x * e.y
                guard abs(determinant) > 1e-14 * (hypot(d.x, d.y) * hypot(e.x, e.y)) else { break }
                let dt = (y * e.x - x * e.y) / determinant, du = (d.x * y - d.y * x) / determinant, nt = max(0, min(1, t + dt)), nu = max(0, min(1, u + du))
                let moved = abs(nt - t) + abs(nu - u); t = nt; u = nu; if moved < 1e-15 { break }
            }
            if distance(a.point(t), b.point(u)) <= tolerance * 0.01 { result.append((t, u)) }
        }
        func isFlat(_ c: PlaneCurve, _ from: Double, _ to: Double) -> Bool {
            if c.isLine || to - from < 1e-7 { return true }
            let p = c.point(from), q = c.point(to), length = distance(p, q); guard length > flatness else { return true }
            return [0.25, 0.5, 0.75].allSatisfy { let m = c.point(from + (to - from) * $0); return abs((q.x - p.x) * (m.y - p.y) - (q.y - p.y) * (m.x - p.x)) / length <= flatness }
        }
        func search(_ a0: Double, _ a1: Double, _ b0: Double, _ b1: Double) {
            let p = a.point(a0), q = a.point(a1), r = b.point(b0), s = b.point(b1)
            guard Self.box(p, q, r, s, 0) else { return }
            let flatA = isFlat(a, a0, a1), flatB = isFlat(b, b0, b1), am = (a0 + a1) / 2, bm = (b0 + b1) / 2
            if flatA, flatB {
                let d = Point(x: q.x - p.x, y: q.y - p.y), e = Point(x: s.x - r.x, y: s.y - r.y), determinant = d.y * e.x - d.x * e.y
                guard abs(determinant) > 1e-14 * hypot(d.x, d.y) * hypot(e.x, e.y) else { return }
                let x = r.x - p.x, y = r.y - p.y, t = (y * e.x - x * e.y) / determinant, u = (d.x * y - d.y * x) / determinant
                if (-0.5...1.5).contains(t), (-0.5...1.5).contains(u) { refine(a0 + (a1 - a0) * t, b0 + (b1 - b0) * u) }
            } else if flatB || !flatA && a1 - a0 >= b1 - b0 { search(a0, am, b0, b1); search(am, a1, b0, b1) } else { search(a0, a1, b0, bm); search(a0, a1, bm, b1) }
        }
        search(0, 1, 0, 1); return result
    }
    private mutating func split() throws {
        var cuts = [[Double]](repeating: [0, 1], count: pieces.count), extent = 0.0
        for piece in pieces { for p in [piece.curve.p0, piece.curve.p3] { extent = max(extent, abs(p.x), abs(p.y)) } }
        for i in pieces.indices {
            try OperationCancellation.check()
            for j in pieces.indices where j > i { for (t, u) in hits(pieces[i].curve, pieces[j].curve, flatness: max(extent * 1e-6, tolerance * 0.01)) { cuts[i].append(t); cuts[j].append(u) } }
        }
        var grid: [[Int]: [Int]] = [:]
        func cell(_ p: Point) -> [Int] { [Int((p.x / tolerance).rounded(.down)), Int((p.y / tolerance).rounded(.down))] }
        func vertex(_ p: Point) -> Int {
            let c = cell(p)
            for x in -1...1 { for y in -1...1 { if let found = grid[[c[0] + x, c[1] + y]]?.first(where: { distance(vertices[$0], p) <= tolerance }) { return found } } }
            vertices.append(p); grid[c, default: []].append(vertices.count - 1); return vertices.count - 1
        }
        var known: [[Int]: [Int]] = [:]
        for (index, piece) in pieces.enumerated() {
            var last = 0.0, start = vertex(piece.curve.p0)
            for t in cuts[index].sorted() where t > last {
                let end = vertex(piece.curve.point(t)); guard end != start else { if t == 1 { break }; continue }
                let key = [min(start, end), max(start, end)], middle = piece.curve.point((last + t) / 2)
                if let same = known[key]?.first(where: { let edge = edges[$0]; return Self.nearest(pieces[edge.piece].curve.part(edge.from, edge.to), middle).distance <= tolerance * 3 }) { edges[same].covering.append(index) }
                else { known[key, default: []].append(edges.count); edges.append(.init(a: start, b: end, piece: index, from: last, to: t, covering: [index])) }
                last = t; start = end
            }
        }
    }

    // MARK: 内と外

    /// 点から正の向きへ伸ばした線が、曲線と交わるか。曲線は向きを変えないので、多くて一度だけ交わる。
    private static func crosses(_ c: PlaneCurve, _ p: Point, horizontally: Bool) -> Bool {
        let (a0, a1, b0, b1, along, across) = horizontally ? (c.p0.y, c.p3.y, c.p0.x, c.p3.x, p.y, p.x) : (c.p0.x, c.p3.x, c.p0.y, c.p3.y, p.x, p.y)
        guard along >= min(a0, a1), along < max(a0, a1) else { return false }
        if min(b0, b1) > across { return true }; if max(b0, b1) <= across { return false }
        var low = 0.0, high = 1.0
        for _ in 0..<60 { let t = (low + high) / 2, q = c.point(t), value = horizontally ? q.y : q.x; if (value > along) == (a1 > a0) { high = t } else { low = t } }
        let q = c.point((low + high) / 2); return (horizontally ? q.x : q.y) > across
    }
    private mutating func classify() throws {
        for index in edges.indices {
            if index.isMultiple(of: 64) { try OperationCancellation.check() }
            let edge = edges[index], curve = pieces[edge.piece].curve, t = (edge.from + edge.to) / 2, p = curve.point(t), d = curve.derivative(t), horizontally = abs(d.y) >= abs(d.x)
            var plus = [Bool](repeating: false, count: shapes.count), minus = plus
            for (i, piece) in pieces.enumerated() where Self.crosses(piece.curve, p, horizontally: horizontally) && !edge.covering.contains(i) { plus[piece.contour].toggle(); minus[piece.contour].toggle() }
            for i in edge.covering { minus[pieces[i].contour].toggle() }
            func mask(_ inside: [Bool]) -> UInt64 { zip(shapes, inside).reduce(0) { $1.1 ? $0 | 1 << UInt64($1.0) : $0 } }
            let isPlusLeft = horizontally ? d.y < 0 : d.x > 0
            edges[index].left = mask(isPlusLeft ? plus : minus); edges[index].right = mask(isPlusLeft ? minus : plus)
        }
    }

    // MARK: 輪郭

    /// 条件に合う範囲の輪郭。範囲は進む向きの同じ側にある。
    func loops(where isInside: (UInt64) -> Bool) throws -> [Loop] {
        struct Step { var edge: Int, forward: Bool }
        let steps = edges.indices.compactMap { index -> Step? in
            let left = isInside(edges[index].left), right = isInside(edges[index].right)
            return left == right ? nil : .init(edge: index, forward: left)
        }
        func start(_ s: Step) -> Int { s.forward ? edges[s.edge].a : edges[s.edge].b }
        func end(_ s: Step) -> Int { s.forward ? edges[s.edge].b : edges[s.edge].a }
        func curve(_ s: Step) -> PlaneCurve { let e = edges[s.edge], c = pieces[e.piece].curve.part(e.from, e.to); return s.forward ? c : c.reversed }
        var leaving: [Int: [Int]] = [:], arriving: [Int: [Int]] = [:]
        for (i, step) in steps.enumerated() { leaving[start(step), default: []].append(i); arriving[end(step), default: []].append(i) }
        // 頂点の周りの並び順は、少し離れた円の上で比べる。接する曲線もここでは分かれている。
        var next = [Int](repeating: -1, count: steps.count)
        for (vertex, incoming) in arriving {
            let outgoing = leaving[vertex] ?? []; guard outgoing.count == incoming.count else { throw Unresolved() }
            if outgoing.count == 1 { next[incoming[0]] = outgoing[0]; continue }
            let center = vertices[vertex], away = incoming.map { curve(steps[$0]).reversed } + outgoing.map { curve(steps[$0]) }
            let radius = away.map { distance($0.p3, center) }.min()! / 2
            let angles = away.map { c -> Double in
                var low = 0.0, high = 1.0
                for _ in 0..<50 { let t = (low + high) / 2; if distance(c.point(t), center) < radius { low = t } else { high = t } }
                let p = c.point(high); return atan2(p.y - center.y, p.x - center.x)
            }
            var used: Set<Int> = []
            for (i, step) in incoming.enumerated() {
                func turn(_ j: Int) -> Double { let d = (angles[i] - angles[incoming.count + j]).truncatingRemainder(dividingBy: 2 * .pi); return d <= 0 ? d + 2 * .pi : d }
                let best = outgoing.indices.min { turn($0) < turn($1) }!
                guard used.insert(best).inserted else { throw Unresolved() }
                next[step] = outgoing[best]
            }
        }
        guard !next.contains(-1) else { throw Unresolved() }
        var visited = [Bool](repeating: false, count: steps.count), result: [Loop] = []
        for first in steps.indices where !visited[first] {
            var path: [(segment: Int, from: Double, to: Double, start: Point)] = [], i = first
            while !visited[i] {
                visited[i] = true
                let edge = edges[steps[i].edge], piece = pieces[edge.piece], a = piece.from + (piece.to - piece.from) * edge.from, b = piece.from + (piece.to - piece.from) * edge.to
                path.append((piece.segment, steps[i].forward ? a : b, steps[i].forward ? b : a, vertices[start(steps[i])])); i = next[i]
            }
            guard i == first else { throw Unresolved() }
            if let loop = simplified(path) { result.append(loop) }
        }
        return result
    }
    /// 交点のために切った曲線を、切る前の一本に戻す。
    private func simplified(_ path: [(segment: Int, from: Double, to: Double, start: Point)]) -> Loop? {
        let count = path.count
        func continues(_ i: Int) -> Bool {
            let a = path[(i + count - 1) % count], b = path[i]
            return a.segment == b.segment && abs(a.to - b.from) < 1e-7 && (a.to > a.from) == (b.to > b.from)
        }
        let first = path.indices.first { !continues($0) } ?? 0
        var parts: [(segment: Int, from: Double, to: Double, start: Point)] = []
        for k in 0..<count { let i = (first + k) % count; if k > 0, continues(i) { parts[parts.count - 1].to = path[i].to } else { parts.append(path[i]) } }
        var loop = parts.indices.map { i -> PlaneCurve in
            let part = parts[i], end = parts[(i + 1) % parts.count].start, source = segments[part.segment]
            if source.isLine { return .init(line: part.start, end) }
            var c = source.part(part.from, part.to)
            // 端を頂点に合わせた分だけ、隣の制御点も動かす。
            c.p1.x += part.start.x - c.p0.x; c.p1.y += part.start.y - c.p0.y; c.p2.x += end.x - c.p3.x; c.p2.y += end.y - c.p3.y; c.p0 = part.start; c.p3 = end; return c
        }
        // 一直線に続く辺をまとめる。
        var i = 0
        while loop.count > 2, i < loop.count {
            let j = (i + 1) % loop.count, a = loop[i], b = loop[j], x = b.p3.x - a.p0.x, y = b.p3.y - a.p0.y, length = hypot(x, y)
            let isStraight = a.isLine && b.isLine && length > 0 && abs(x * (a.p3.y - a.p0.y) - y * (a.p3.x - a.p0.x)) / length <= tolerance && (a.p3.x - a.p0.x) * (b.p3.x - b.p0.x) + (a.p3.y - a.p0.y) * (b.p3.y - b.p0.y) > 0
            if isStraight { loop[i] = .init(line: a.p0, b.p3); loop.remove(at: j); if j < i { i -= 1 } } else { i += 1 }
        }
        // 丸めの隙間からできた、見えない細さの範囲は捨てる。
        let perimeter = loop.reduce(0) { $0 + distance($1.p0, $1.point(0.5)) + distance($1.point(0.5), $1.p3) }
        return abs(loop.area) <= tolerance * 2 * perimeter ? nil : loop
    }
    /// 離れた範囲ごとに、外側の輪郭と、その中の穴に分ける。
    static func components(_ loops: [Loop]) -> [[Loop]] {
        var result = loops.filter { $0.area > 0 }.sorted { $0.area < $1.area }.map { [$0] }
        for hole in loops where hole.area < 0 {
            let p = hole[0].point(0.5)
            if let owner = result.firstIndex(where: { contains($0[0], p) }) { result[owner].append(hole) }
        }
        return result
    }
    static func contains(_ loop: Loop, _ p: Point) -> Bool {
        loop.reduce(false) { inside, curve in
            var last = 0.0, result = inside
            for t in curve.turns + [1] where t > last { if crosses(curve.part(last, t), p, horizontally: true) { result.toggle() }; last = t }
            return result
        }
    }
}
extension [PlaneCurve] {
    var area: Double { reduce(0) { $0 + $1.area } }
}
