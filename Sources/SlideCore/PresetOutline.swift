import Foundation

/// 組込図形の輪郭を、決まった大きさの点で表したもの。円弧は曲線で近似する。
package struct ShapeOutline: Sendable, Equatable {
    package struct Contour: Sendable, Equatable {
        package var commands: [ShapePath.Command] = []
        package var isFilled = true
        package var isStroked = true
        package init() {}
    }
    package var size: Size
    package var contours: [Contour]
    /// 文字を置く範囲。
    package var textRect: Rect
}

/// 輪郭を点で描く。円弧はすぐに三次曲線へ直す。
private struct OutlinePen {
    var contour = ShapeOutline.Contour()
    private var current = Point(x: 0, y: 0)
    init(filled: Bool = true, stroked: Bool = true) { contour.isFilled = filled; contour.isStroked = stroked }
    mutating func move(_ x: Double, _ y: Double) { current = .init(x: x, y: y); contour.commands.append(.move(current)) }
    mutating func line(_ x: Double, _ y: Double) { current = .init(x: x, y: y); contour.commands.append(.line(current)) }
    mutating func cubic(_ a: Point, _ b: Point, _ end: Point) { current = end; contour.commands.append(.cubic(end, control1: a, control2: b)) }
    mutating func close() { contour.commands.append(.close) }
    mutating func polygon(_ points: [(Double, Double)]) {
        for (i, p) in points.enumerated() { if i == 0 { move(p.0, p.1) } else { line(p.0, p.1) } }
        close()
    }
    /// DrawingMLの`arcTo`。角度は時計回りの度。
    mutating func arc(_ rx: Double, _ ry: Double, _ start: Double, _ sweep: Double) {
        for command in ShapePath.curves(from: current, radiusX: rx, radiusY: ry, start: start, sweep: sweep) {
            contour.commands.append(command)
            if case .cubic(let end, _, _) = command { current = end }
        }
    }
}

extension ShapePath {
    /// 円弧を90度以下の三次曲線に分ける。角度は時計回りの度で、だ円の中心から見た向き。
    package static func curves(from start: Point, radiusX rx: Double, radiusY ry: Double, start startAngle: Double, sweep: Double) -> [Command] {
        guard rx > 0, ry > 0, sweep != 0, sweep.isFinite, startAngle.isFinite else { return [] }
        /// 見た目の角度を、だ円の媒介変数へ直す。
        func parameter(_ degrees: Double) -> Double {
            let turns = (degrees / 360).rounded(.down), a = (degrees - turns * 360) * .pi / 180
            var t = atan2(rx * sin(a), ry * cos(a)); if t < 0 { t += 2 * .pi }
            return t + turns * 2 * .pi
        }
        let sweep = max(-360, min(360, sweep)), from = parameter(startAngle), to = abs(sweep) == 360 ? from + sweep * .pi / 180 : parameter(startAngle + sweep)
        let center = Point(x: start.x - rx * cos(from), y: start.y - ry * sin(from))
        let count = max(1, Int((abs(to - from) / (.pi / 2) - 1e-9).rounded(.up))), step = (to - from) / Double(count), k = 4 / 3 * tan(step / 4)
        return (0..<count).map { index in
            let a = from + step * Double(index), b = a + step
            func point(_ t: Double) -> Point { .init(x: center.x + rx * cos(t), y: center.y + ry * sin(t)) }
            let p = point(a), q = point(b)
            return .cubic(q, control1: .init(x: p.x - k * rx * sin(a), y: p.y + k * ry * cos(a)), control2: .init(x: q.x + k * rx * sin(b), y: q.y - k * ry * cos(b)))
        }
    }
    /// 円弧を曲線へ直した命令。
    package var curvedCommands: [Command] {
        var current = Point(x: 0, y: 0), result: [Command] = []
        for command in commands {
            switch command {
            case .arc(let rx, let ry, let start, let sweep):
                let curves = Self.curves(from: current, radiusX: rx, radiusY: ry, start: start, sweep: sweep)
                if case .cubic(let end, _, _)? = curves.last { current = end }
                result += curves
            case .move(let p), .line(let p), .quadratic(let p, _), .cubic(let p, _, _): current = p; result.append(command)
            case .close: result.append(command)
            }
        }
        return result
    }
}

extension ShapeGeometry {
    /// 調整値の名前と既定値。輪郭を描ける図形だけを持つ。順番は書式の定義と同じ。
    package static let presetAdjustments: [String: [(name: String, value: Double)]] = {
        func one(_ value: Double) -> [(name: String, value: Double)] { [("adj", value)] }
        func many(_ values: Double...) -> [(name: String, value: Double)] { values.enumerated().map { ("adj\($0 + 1)", $1) } }
        var result: [String: [(name: String, value: Double)]] = [
            "roundRect": one(16667), "round1Rect": one(16667), "snip1Rect": one(16667), "round2SameRect": many(16667, 0), "round2DiagRect": many(16667, 0),
            "snip2SameRect": many(16667, 0), "snip2DiagRect": many(0, 16667), "snipRoundRect": many(16667, 16667),
            "triangle": one(50000), "parallelogram": one(25000), "trapezoid": one(25000), "hexagon": one(25000) + [("vf", 115470)], "octagon": one(29289),
            "pentagon": [("hf", 105146), ("vf", 110557)], "heptagon": [("hf", 102572), ("vf", 105210)], "decagon": [("vf", 105146)],
            "homePlate": one(50000), "chevron": one(50000), "plus": one(25000), "donut": one(25000), "frame": [("adj1", 12500)], "corner": many(50000, 50000),
            "rightArrow": many(50000, 50000), "leftArrow": many(50000, 50000), "upArrow": many(50000, 50000), "downArrow": many(50000, 50000),
            "leftRightArrow": many(50000, 50000), "upDownArrow": many(50000, 50000), "notchedRightArrow": many(50000, 50000),
            "star4": one(12500), "star5": one(19098) + [("hf", 105146), ("vf", 110557)], "star6": one(28868) + [("hf", 115470)], "star8": one(37500), "star10": one(42533) + [("hf", 105146)],
            "star12": one(37500), "star16": one(37500), "star24": one(37500), "star32": one(37500),
            "pie": many(0, 16_200_000), "chord": many(2_700_000, 16_200_000), "arc": many(16_200_000, 0), "can": one(25000), "cube": one(25000),
            "wedgeRectCallout": many(-20833, 62500), "wedgeRoundRectCallout": many(-20833, 62500, 16667), "wedgeEllipseCallout": many(-20833, 62500),
            "leftBracket": one(8333), "rightBracket": one(8333), "leftBrace": many(8333, 50000), "rightBrace": many(8333, 50000), "bracketPair": one(16667)
        ]
        for name in ["rect", "ellipse", "rtTriangle", "diamond", "dodecagon", "heart", "line", "flowChartProcess", "flowChartDecision", "flowChartConnector", "flowChartTerminator",
                     "flowChartInputOutput", "flowChartPredefinedProcess", "flowChartManualOperation", "flowChartPreparation", "flowChartManualInput", "flowChartOffpageConnector",
                     "flowChartMerge", "flowChartExtract", "flowChartAlternateProcess", "flowChartDocument", "flowChartDelay"] { result[name] = [] }
        return result
    }()

    /// 組込図形の輪郭。描けない図形ではnil。数値の規則はECMA-376の図形の定義に合わせる。
    package func outline(size: Size) -> ShapeOutline? {
        guard case .preset(let name, let adjustments) = kind, let defaults = Self.presetAdjustments[name] else { return nil }
        let w = size.width, h = size.height, ss = min(w, h), hc = w / 2, vc = h / 2
        func value(_ index: Int) -> Double { adjustments[defaults[index].name] ?? (defaults[index].name == "adj" ? adjustments["adj1"] : nil) ?? defaults[index].value }
        /// 調整値を0〜上限に収めた割合。
        func ratio(_ index: Int, max limit: Double = 50000) -> Double { max(0, min(limit.isFinite ? limit : 0, value(index))) / 100_000 }
        func along(_ length: Double, _ limit: Double = 100_000) -> Double { ss > 0 ? limit * length / ss : 0 }
        var contours: [ShapeOutline.Contour] = [], text = Rect(x: 0, y: 0, width: w, height: h)
        func draw(filled: Bool = true, stroked: Bool = true, _ body: (inout OutlinePen) -> Void) { var pen = OutlinePen(filled: filled, stroked: stroked); body(&pen); contours.append(pen.contour) }
        func polygon(_ points: [(Double, Double)]) { draw { $0.polygon(points) } }
        /// 割合で表した多角形。
        func scaled(_ unit: Double, _ points: [(Double, Double)]) { polygon(points.map { ($0.0 / unit * w, $0.1 / unit * h) }) }
        func ellipse(_ pen: inout OutlinePen, inset: Double = 0, reversed: Bool = false) {
            pen.move(inset, vc); pen.arc(hc - inset, vc - inset, 180, reversed ? -360 : 360); pen.close()
        }
        /// 四隅を丸めるか切り落とした長方形。左上から時計回り。
        func corners(_ radii: [Double], snipped: [Bool]) {
            draw { pen in
                pen.move(radii[0], 0); pen.line(w - radii[1], 0)
                if snipped[1] { pen.line(w, radii[1]) } else { pen.arc(radii[1], radii[1], 270, 90) }
                pen.line(w, h - radii[2]); if snipped[2] { pen.line(w - radii[2], h) } else { pen.arc(radii[2], radii[2], 0, 90) }
                pen.line(radii[3], h); if snipped[3] { pen.line(0, h - radii[3]) } else { pen.arc(radii[3], radii[3], 90, 90) }
                pen.line(0, radii[0]); if snipped[0] { pen.line(radii[0], 0) } else { pen.arc(radii[0], radii[0], 180, 90) }
                pen.close()
            }
            let inset = (radii.max() ?? 0) * (snipped.contains(true) ? 0.5 : 0.29289); text = text.inset(by: .init(inset))
        }
        /// 外側と内側の点が交互に並ぶ星。上の頂点から時計回り。
        func star(_ count: Int, _ outer: Size, _ inner: Size, centerY: Double) {
            polygon((0..<count * 2).map { index in
                let a = Double(index) * .pi / Double(count) - .pi / 2, r = index.isMultiple(of: 2) ? outer : inner
                return (hc + r.width * cos(a), centerY + r.height * sin(a))
            })
            text = .init(x: hc - inner.width * 0.7, y: centerY - inner.height * 0.7, width: inner.width * 1.4, height: inner.height * 1.4)
        }
        func quarter(_ box: Rect) -> Rect { .init(x: box.x + box.width * 0.14645, y: box.y + box.height * 0.14645, width: box.width * 0.7071, height: box.height * 0.7071) }
        /// 右向きの矢印を、向きに合わせて置く。
        func arrow(_ points: [(Double, Double)], vertical: Bool, reversed: Bool) {
            polygon(points.map { p in
                let x = reversed ? (vertical ? h : w) - p.0 : p.0
                return vertical ? (p.1, x) : (x, p.1)
            })
        }
        /// 線の向きを持つ括弧。`flipped`は右側の括弧。
        func bracket(flipped: Bool, _ body: (inout OutlinePen) -> Void) {
            for (filled, stroked) in [(true, false), (false, true)] {
                draw(filled: filled, stroked: stroked) { pen in
                    body(&pen); if filled { pen.close() }
                    if flipped { pen.contour.commands = pen.contour.commands.map { $0.mirrored(width: w) } }
                }
            }
        }
        switch name {
        case "rect", "flowChartProcess": polygon([(0, 0), (w, 0), (w, h), (0, h)])
        case "roundRect": let r = ss * ratio(0); corners([r, r, r, r], snipped: [false, false, false, false])
        case "flowChartAlternateProcess": let r = ss / 6; corners([r, r, r, r], snipped: [false, false, false, false])
        case "round1Rect": corners([0, ss * ratio(0), 0, 0], snipped: [false, false, false, false])
        case "snip1Rect": corners([0, ss * ratio(0), 0, 0], snipped: [true, true, true, true])
        case "round2SameRect": let a = ss * ratio(0), b = ss * ratio(1); corners([a, a, b, b], snipped: [false, false, false, false])
        case "round2DiagRect": let a = ss * ratio(0), b = ss * ratio(1); corners([a, b, a, b], snipped: [false, false, false, false])
        case "snip2SameRect": let a = ss * ratio(0), b = ss * ratio(1); corners([a, a, b, b], snipped: [true, true, true, true])
        case "snip2DiagRect": let a = ss * ratio(0), b = ss * ratio(1); corners([a, b, a, b], snipped: [true, true, true, true])
        case "snipRoundRect": corners([ss * ratio(0), ss * ratio(1), 0, 0], snipped: [false, true, true, true])
        case "ellipse", "flowChartConnector": draw { ellipse(&$0) }; text = quarter(text)
        case "triangle":
            let x = w * ratio(0, max: 100_000); polygon([(0, h), (x, 0), (w, h)]); text = .init(x: x / 2, y: vc, width: hc, height: vc)
        case "rtTriangle": polygon([(0, h), (0, 0), (w, h)]); text = .init(x: w / 12, y: h * 7 / 12, width: hc, height: h / 3)
        case "diamond", "flowChartDecision": polygon([(0, vc), (hc, 0), (w, vc), (hc, h)]); text = .init(x: w / 4, y: h / 4, width: hc, height: vc)
        case "parallelogram": let x = ss * ratio(0, max: along(w)); polygon([(0, h), (x, 0), (w, 0), (w - x, h)]); text = text.inset(by: .init(left: x / 2, right: x / 2))
        case "trapezoid": let x = ss * ratio(0, max: along(w, 50000)); polygon([(0, h), (x, 0), (w - x, 0), (w, h)]); text = text.inset(by: .init(top: x < hc ? h * x / w / 1.5 : 0, left: x / 1.5, right: x / 1.5))
        case "hexagon":
            let x = ss * ratio(0, max: along(w, 50000)), dy = vc * value(1) / 100_000 * sin(.pi / 3)
            polygon([(0, vc), (x, vc - dy), (w - x, vc - dy), (w, vc), (w - x, vc + dy), (x, vc + dy)]); text = text.inset(by: .init(top: h / 12, left: x / 2, bottom: h / 12, right: x / 2))
        case "octagon": let a = ss * ratio(0); polygon([(0, a), (a, 0), (w - a, 0), (w, a), (w, h - a), (w - a, h), (a, h), (0, h - a)]); text = text.inset(by: .init(a / 2))
        case "pentagon", "star5":
            let offset = name == "star5" ? 1 : 0, rx = hc * value(offset) / 100_000, ry = vc * value(offset + 1) / 100_000, center = vc * value(offset + 1) / 100_000
            if name == "star5" { let a = ratio(0) * 2; star(5, .init(width: rx, height: ry), .init(width: rx * a, height: ry * a), centerY: center) }
            else { polygon((0..<5).map { let a = Double($0) * 2 * .pi / 5 - .pi / 2; return (hc + rx * cos(a), center + ry * sin(a)) }); text = .init(x: w * 0.19, y: h * 0.23, width: w * 0.62, height: h * 0.77) }
        case "heptagon":
            let rx = hc * value(0) / 100_000, ry = vc * value(1) / 100_000
            polygon((0..<7).map { let a = Double($0) * 2 * .pi / 7 - .pi / 2; return (hc + rx * cos(a), ry + ry * sin(a)) }); text = quarter(text)
        case "decagon": let ry = vc * value(0) / 100_000; polygon((0..<10).map { let a = Double($0) * .pi / 5 + .pi; return (hc + hc * cos(a), vc + ry * sin(a)) }); text = quarter(text)
        case "dodecagon":
            let a = 2894.0, b = 7906.0, c = 13694.0, d = 18706.0, e = 21600.0
            scaled(e, [(0, b), (a, a), (b, 0), (c, 0), (d, a), (e, b), (e, c), (d, d), (c, e), (b, e), (a, d), (0, c)]); text = quarter(text)
        case "homePlate": let x = w - ss * ratio(0, max: along(w)); polygon([(0, 0), (x, 0), (w, vc), (x, h), (0, h)]); text.width = (x + w) / 2
        case "chevron": let x = ss * ratio(0, max: along(w)); polygon([(0, 0), (w - x, 0), (w, vc), (w - x, h), (0, h), (x, vc)]); if w > 2 * x { text = text.inset(by: .init(left: x, right: x)) }
        case "plus": let a = ss * ratio(0); polygon([(0, a), (a, a), (a, 0), (w - a, 0), (w - a, a), (w, a), (w, h - a), (w - a, h - a), (w - a, h), (a, h), (a, h - a), (0, h - a)]); if w > h { text = text.inset(by: .init(top: a, bottom: a)) } else { text = text.inset(by: .init(left: a, right: a)) }
        case "corner":
            let x = ss * ratio(1, max: along(w)), y = h - ss * ratio(0, max: along(h)); polygon([(0, 0), (x, 0), (x, y), (w, y), (w, h), (0, h)]); text = .init(x: 0, y: y, width: w, height: h - y)
        case "frame":
            let a = ss * ratio(0); draw { $0.polygon([(0, 0), (w, 0), (w, h), (0, h)]); $0.polygon([(a, a), (a, h - a), (w - a, h - a), (w - a, a)]) }; text = text.inset(by: .init(a))
        case "donut": let r = ss * ratio(0); draw { ellipse(&$0); ellipse(&$0, inset: r, reversed: true) }; text = quarter(text)
        case "rightArrow", "leftArrow", "upArrow", "downArrow", "notchedRightArrow":
            let vertical = name == "upArrow" || name == "downArrow", length = vertical ? h : w, breadth = vertical ? w : h
            let head = ss * ratio(1, max: along(length)), half = breadth * ratio(0, max: 100_000) / 2, middle = breadth / 2, x = length - head
            var points = [(0, middle - half), (x, middle - half), (x, 0), (length, middle), (x, breadth), (x, middle + half), (0, middle + half)]
            if name == "notchedRightArrow", middle > 0 { points.append((half * head / middle, middle)) }
            arrow(points, vertical: vertical, reversed: name == "leftArrow" || name == "upArrow")
            text = vertical ? .init(x: middle - half, y: 0, width: half * 2, height: h) : .init(x: 0, y: middle - half, width: w, height: half * 2)
        case "leftRightArrow", "upDownArrow":
            let vertical = name == "upDownArrow", length = vertical ? h : w, breadth = vertical ? w : h
            let head = ss * ratio(1, max: along(length, 50000)), half = breadth * ratio(0, max: 100_000) / 2, middle = breadth / 2, x = length - head
            arrow([(0, middle), (head, 0), (head, middle - half), (x, middle - half), (x, 0), (length, middle), (x, breadth), (x, middle + half), (head, middle + half), (head, breadth)], vertical: vertical, reversed: false)
            text = vertical ? .init(x: middle - half, y: 0, width: half * 2, height: h) : .init(x: 0, y: middle - half, width: w, height: half * 2)
        case "star4", "star6", "star8", "star10", "star12", "star16", "star24", "star32":
            let rx = hc * (defaults.count > 1 ? value(1) / 100_000 : 1), a = ratio(0) * 2
            star(Int(name.dropFirst(4))!, .init(width: rx, height: vc), .init(width: rx * a, height: vc * a), centerY: vc)
        case "heart":
            draw { pen in
                pen.move(hc, h / 4)
                pen.cubic(.init(x: hc + w * 10 / 48, y: -h / 3), .init(x: hc + w * 49 / 48, y: h / 4), .init(x: hc, y: h))
                pen.cubic(.init(x: hc - w * 49 / 48, y: h / 4), .init(x: hc - w * 10 / 48, y: -h / 3), .init(x: hc, y: h / 4)); pen.close()
            }
            text = .init(x: w / 6, y: h / 4, width: w * 2 / 3, height: h * 5 / 12)
        case "pie", "chord", "arc":
            let start = max(0, min(21_599_999, value(0))) / 60_000, end = max(0, min(21_599_999, value(1))) / 60_000, sweep = end > start ? end - start : end - start + 360
            let t = atan2(hc * sin(start * .pi / 180), vc * cos(start * .pi / 180)), x = hc + hc * cos(t), y = vc + vc * sin(t)
            if name == "arc" {
                draw(stroked: false) { $0.move(x, y); $0.arc(hc, vc, start, sweep); $0.line(hc, vc); $0.close() }
                draw(filled: false) { $0.move(x, y); $0.arc(hc, vc, start, sweep) }
            } else { draw { $0.move(x, y); $0.arc(hc, vc, start, sweep); if name == "pie" { $0.line(hc, vc) }; $0.close() } }
            text = quarter(text)
        case "can":
            let r = ss * ratio(0, max: along(h, 50000)) / 2
            draw(stroked: false) { $0.move(0, r); $0.arc(hc, r, 180, -180); $0.line(w, h - r); $0.arc(hc, r, 0, 180); $0.close() }
            draw(filled: false) { $0.move(w, r); $0.arc(hc, r, 0, 180); $0.arc(hc, r, 180, 180); $0.line(w, h - r); $0.arc(hc, r, 0, 180); $0.line(0, r) }
            text = text.inset(by: .init(top: 2 * r, bottom: r))
        case "cube":
            let a = ss * ratio(0, max: 100_000)
            draw(stroked: false) { $0.polygon([(0, a), (a, 0), (w, 0), (w, h - a), (w - a, h), (0, h)]) }
            draw(filled: false) { $0.polygon([(0, a), (a, 0), (w, 0), (w, h - a), (w - a, h), (0, h)]); $0.move(0, a); $0.line(w - a, a); $0.line(w, 0); $0.move(w - a, a); $0.line(w - a, h) }
            text = .init(x: 0, y: a, width: w - a, height: h - a)
        case "wedgeRectCallout", "wedgeRoundRectCallout":
            let dx = w * value(0) / 100_000, dy = h * value(1) / 100_000, x = hc + dx, y = vc + dy, vertical = w > 0 && abs(dy) > abs(dx * h / w)
            let r = name == "wedgeRectCallout" ? 0 : ss * ratio(2), x1 = w * (dx > 0 ? 7 : 2) / 12, x2 = w * (dx > 0 ? 10 : 5) / 12, y1 = h * (dy > 0 ? 7 : 2) / 12, y2 = h * (dy > 0 ? 10 : 5) / 12
            draw { pen in
                pen.move(r, 0); if vertical, dy <= 0 { pen.line(x1, 0); pen.line(x, y); pen.line(x2, 0) }
                pen.line(w - r, 0); pen.arc(r, r, 270, 90); if !vertical, dx > 0 { pen.line(w, y1); pen.line(x, y); pen.line(w, y2) }
                pen.line(w, h - r); pen.arc(r, r, 0, 90); if vertical, dy > 0 { pen.line(x2, h); pen.line(x, y); pen.line(x1, h) }
                pen.line(r, h); pen.arc(r, r, 90, 90); if !vertical, dx <= 0 { pen.line(0, y2); pen.line(x, y); pen.line(0, y1) }
                pen.line(0, r); pen.arc(r, r, 180, 90); pen.close()
            }
        case "wedgeEllipseCallout":
            let dx = w * value(0) / 100_000, dy = h * value(1) / 100_000, a = atan2(dy * w, dx * h), gap = 11 * Double.pi / 180
            draw { pen in
                pen.move(hc + dx, vc + dy); pen.line(hc + hc * cos(a + gap), vc + vc * sin(a + gap))
                func visual(_ t: Double) -> Double { atan2(vc * sin(t), hc * cos(t)) * 180 / .pi }
                let start = visual(a + gap); var sweep = visual(a - gap) - start; while sweep <= 0 { sweep += 360 }
                pen.arc(hc, vc, start, sweep); pen.close()
            }
            text = quarter(text)
        case "leftBracket", "rightBracket":
            let y = ss * ratio(0, max: along(h, 50000))
            bracket(flipped: name == "rightBracket") { $0.move(w, h); $0.arc(w, y, 90, 90); $0.line(0, y); $0.arc(w, y, 180, 90) }
            text = text.inset(by: name == "leftBracket" ? .init(left: w * 0.29289) : .init(right: w * 0.29289))
        case "leftBrace", "rightBrace":
            let middle = h * ratio(1, max: 100_000), y = ss * ratio(0, max: along(min(middle, h - middle) , 50000))
            bracket(flipped: name == "rightBrace") { $0.move(w, h); $0.arc(hc, y, 90, 90); $0.line(hc, middle + y); $0.arc(hc, y, 0, -90); $0.arc(hc, y, 90, -90); $0.line(hc, y); $0.arc(hc, y, 180, 90) }
        case "bracketPair":
            let r = ss * ratio(0)
            draw(stroked: false) { $0.move(0, r); $0.arc(r, r, 180, 90); $0.line(w - r, 0); $0.arc(r, r, 270, 90); $0.line(w, h - r); $0.arc(r, r, 0, 90); $0.line(r, h); $0.arc(r, r, 90, 90); $0.close() }
            draw(filled: false) { $0.move(r, h); $0.arc(r, r, 90, 90); $0.line(0, r); $0.arc(r, r, 180, 90); $0.move(w - r, 0); $0.arc(r, r, 270, 90); $0.line(w, h - r); $0.arc(r, r, 0, 90) }
        case "flowChartTerminator":
            let r = w * 3475 / 21600; draw { $0.move(r, 0); $0.line(w - r, 0); $0.arc(r, vc, 270, 180); $0.line(r, h); $0.arc(r, vc, 90, 180); $0.close() }
        case "flowChartInputOutput": scaled(5, [(0, 5), (1, 0), (5, 0), (4, 5)]); text = text.inset(by: .init(left: w / 5, right: w / 5))
        case "flowChartPredefinedProcess":
            draw(stroked: false) { $0.polygon([(0, 0), (w, 0), (w, h), (0, h)]) }
            draw(filled: false) { $0.polygon([(0, 0), (w, 0), (w, h), (0, h)]); $0.move(w / 8, 0); $0.line(w / 8, h); $0.move(w * 7 / 8, 0); $0.line(w * 7 / 8, h) }
            text = text.inset(by: .init(left: w / 8, right: w / 8))
        case "flowChartManualOperation": scaled(5, [(0, 0), (5, 0), (4, 5), (1, 5)]); text = text.inset(by: .init(left: w / 5, right: w / 5))
        case "flowChartPreparation": scaled(10, [(0, 5), (2, 0), (8, 0), (10, 5), (8, 10), (2, 10)]); text = text.inset(by: .init(left: w / 5, right: w / 5))
        case "flowChartManualInput": scaled(5, [(0, 1), (5, 0), (5, 5), (0, 5)]); text = text.inset(by: .init(top: h / 5))
        case "flowChartOffpageConnector": scaled(10, [(0, 0), (10, 0), (10, 8), (5, 10), (0, 8)]); text.height = h * 0.8
        case "flowChartMerge": scaled(2, [(0, 0), (2, 0), (1, 2)]); text = .init(x: w / 4, y: 0, width: hc, height: vc)
        case "flowChartExtract": scaled(2, [(0, 2), (1, 0), (2, 2)]); text = .init(x: w / 4, y: vc, width: hc, height: vc)
        case "flowChartDocument":
            draw { $0.move(0, 0); $0.line(w, 0); $0.line(w, h * 17322 / 21600); $0.cubic(.init(x: hc, y: h * 17322 / 21600), .init(x: hc, y: h * 23922 / 21600), .init(x: 0, y: h * 20172 / 21600)); $0.close() }
            text.height = h * 17322 / 21600
        case "flowChartDelay": draw { $0.move(0, 0); $0.line(hc, 0); $0.arc(hc, vc, 270, 180); $0.line(0, h); $0.close() }
        case "line": draw(filled: false) { $0.move(0, 0); $0.line(w, h) }
        default: return nil
        }
        return .init(size: size, contours: contours, textRect: text)
    }
}
extension ShapePath.Command {
    fileprivate func mirrored(width: Double) -> Self {
        func flip(_ p: Point) -> Point { .init(x: width - p.x, y: p.y) }
        switch self {
        case .move(let p): return .move(flip(p))
        case .line(let p): return .line(flip(p))
        case .quadratic(let p, let c): return .quadratic(flip(p), control: flip(c))
        case .cubic(let p, let a, let b): return .cubic(flip(p), control1: flip(a), control2: flip(b))
        case .arc, .close: return self
        }
    }
}
