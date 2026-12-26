import Foundation

extension ShapeGeometry {
    /// 上・左・下・右の順に4点を持つ図形。値は枠に対する割合。
    private static let fourSites: [String: [Point]] = {
        func sites(top: Double = 0, left: Double = 0, bottom: Double = 1, right: Double = 1) -> [Point] { [.init(x: 0.5, y: top), .init(x: left, y: 0.5), .init(x: 0.5, y: bottom), .init(x: right, y: 0.5)] }
        var result: [String: [Point]] = [:]
        for name in ["rect", "roundRect", "diamond", "flowChartProcess", "flowChartAlternateProcess", "flowChartDecision", "flowChartPredefinedProcess", "flowChartInternalStorage",
                     "flowChartTerminator", "flowChartPreparation", "flowChartOffpageConnector", "flowChartDelay", "flowChartDisplay", "flowChartSort", "flowChartPunchedCard"] { result[name] = sites() }
        result["flowChartExtract"] = sites(left: 0.25, right: 0.75); result["flowChartMerge"] = sites(left: 0.25, right: 0.75)
        result["flowChartManualInput"] = sites(top: 0.1); result["flowChartManualOperation"] = sites(left: 0.1, right: 0.9); result["flowChartPunchedTape"] = sites(top: 0.1, bottom: 0.9)
        return result
    }()
    private static let ellipses: Set<String> = ["ellipse", "flowChartConnector", "flowChartOr", "flowChartSummingJunction"]
    /// 番号順の接続点。枠に対する割合。並びを確認していない図形ではnil。
    package var connectionSites: [Point]? {
        guard case .preset(let name, let adjustments) = kind else { return nil }
        if let sites = Self.fourSites[name] { return sites }
        if Self.ellipses.contains(name) {
            let near = (1 - 0.5.squareRoot()) / 2, far = 1 - near
            return [.init(x: 0.5, y: 0), .init(x: near, y: near), .init(x: 0, y: 0.5), .init(x: near, y: far), .init(x: 0.5, y: 1), .init(x: far, y: far), .init(x: 1, y: 0.5), .init(x: far, y: near)]
        }
        if name == "triangle" {
            let top = min(max(adjustments["adj"] ?? 50_000, 0), 100_000) / 100_000
            return [.init(x: top, y: 0), .init(x: top / 2, y: 0.5), .init(x: 0, y: 1), .init(x: top, y: 1), .init(x: 1, y: 1), .init(x: (top + 1) / 2, y: 0.5)]
        }
        return nil
    }
    package func connectionSite(_ edge: Connector.Edge) -> Int? {
        guard let count = connectionSites?.count else { return nil }
        let order: [Connector.Edge: Int] = switch count { case 4: [.top: 0, .left: 1, .bottom: 2, .right: 3]; case 8: [.top: 0, .left: 2, .bottom: 4, .right: 6]; default: [.top: 0, .left: 1, .bottom: 3, .right: 5] }
        return order[edge]
    }
}

extension Element {
    /// 接続点を決める形。形を持たない要素ではnil。
    package var connectionGeometry: ShapeGeometry? {
        switch content { case .shape(let shape): shape.geometry; case .image(let image): image.mask; default: nil }
    }
    /// 辺の指定を番号にする。並びを確認していない図形ではthrowする。
    package func siteIndex(_ end: Connector.End) throws -> Int? {
        switch end {
        case .point: return nil
        case .site(let index, _):
            guard index >= 0, index < (connectionGeometry?.connectionSites?.count ?? Int(Int32.max)) else { throw SlideError.invalidModel(detail: "接続点の番号が範囲外です") }
            return index
        case .edge(let edge, _):
            guard let index = connectionGeometry?.connectionSite(edge) else { throw SlideError.invalidModel(detail: "この図形の接続点の並びは分かりません。.siteで番号を指定してください") }
            return index
        }
    }
}

/// スライド上の接続点の位置。グループの縮尺・反転・回転を含める。
package struct ConnectionMap {
    private struct Entry { let element: Element; let ancestors: [Element] }
    private var entries: [String: Entry] = [:]
    private var connectors: [String] = []
    package init(_ elements: [Element]) { visit(elements, []) }
    private mutating func visit(_ elements: [Element], _ ancestors: [Element]) {
        for element in elements {
            entries[element.id] = .init(element: element, ancestors: ancestors)
            if case .connector = element.content { connectors.append(element.id) }
            if !element.children.isEmpty { visit(element.children, ancestors + [element]) }
        }
    }
    private static func slidePoint(_ point: Point, _ ancestors: [Element]) -> Point? {
        var result = point
        for group in ancestors.reversed() {
            guard case .group(let value) = group.content, let frame = group.frame, value.childFrame.width > 0, value.childFrame.height > 0 else { return nil }
            result = group.placed(.init(x: (result.x - value.childFrame.x) / value.childFrame.width, y: (result.y - value.childFrame.y) / value.childFrame.height), in: frame)
        }
        return result
    }
    private static func point(_ unit: Point, on entry: Entry) -> Point? { entry.element.frame.flatMap { slidePoint(entry.element.placed(unit, in: $0), entry.ancestors) } }

    /// 線が出る向きと位置。`isVertical`は上下の辺でtrue、左右の辺でfalse、決まらなければnil。
    package struct Anchor { package let point: Point; package let isVertical: Bool? }
    package func anchor(_ end: Connector.End, toward other: Connector.End) throws -> Anchor {
        switch end {
        case .point(let point):
            guard point.x.isFinite, point.y.isFinite else { throw SlideError.invalidModel(detail: "接続線の位置が不正です") }
            return .init(point: point, isVertical: nil)
        case .edge(_, let id), .site(_, let id):
            guard let entry = entries[id] else { throw SlideError.elementNotFound(id: id) }
            if case .connector = entry.element.content { throw SlideError.invalidModel(detail: "接続線には接続できません") }
            let index = try entry.element.siteIndex(end)!
            guard let middle = Self.point(.init(x: 0.5, y: 0.5), on: entry) else { throw SlideError.invalidModel(detail: "接続先の要素の位置が指定されていません") }
            let geometry = entry.element.connectionGeometry
            let edges: [(Connector.Edge, Point)] = [(.top, .init(x: 0.5, y: 0)), (.left, .init(x: 0, y: 0.5)), (.bottom, .init(x: 0.5, y: 1)), (.right, .init(x: 1, y: 0.5))]
            let unit: Point, edge: Connector.Edge?
            if let sites = geometry?.connectionSites { unit = sites[index]; edge = edges.first { geometry?.connectionSite($0.0) == index }?.0 }
            else {
                let target = center(of: other) ?? middle
                func distance(_ unit: Point) -> Double { Self.point(unit, on: entry).map { hypot($0.x - target.x, $0.y - target.y) } ?? .infinity }
                let nearest = edges.min { distance($0.1) < distance($1.1) }!
                unit = nearest.1; edge = nearest.0
            }
            guard let point = Self.point(unit, on: entry) else { throw SlideError.invalidModel(detail: "接続先の要素の位置が指定されていません") }
            guard let edge, let outer = edges.first(where: { $0.0 == edge })?.1, let border = Self.point(outer, on: entry) else { return .init(point: point, isVertical: nil) }
            return .init(point: point, isVertical: abs(border.y - middle.y) > abs(border.x - middle.x))
        }
    }
    private func center(of end: Connector.End) -> Point? {
        switch end { case .point(let point): point; case .edge(_, let id), .site(_, let id): entries[id].flatMap { Self.point(.init(x: 0.5, y: 0.5), on: $0) } }
    }
    /// 端点が接続点から離れている接続線。位置が分からない端は調べない。
    package var detached: Set<String> {
        Set(connectors.filter { id in
            guard let entry = entries[id], case .connector(let connector) = entry.element.content, let frame = entry.element.frame else { return false }
            return [(connector.start, Point(x: 0, y: 0)), (connector.end, Point(x: 1, y: 1))].contains { end, corner in
                switch end {
                case .point: return false
                case .edge(_, let id), .site(_, let id):
                    guard let target = entries[id], let index = try? target.element.siteIndex(end), let unit = target.element.connectionGeometry?.connectionSites?[index],
                          let expected = Self.point(unit, on: target), let actual = Self.slidePoint(entry.element.placed(corner, in: frame), entry.ancestors) else { return false }
                    return hypot(expected.x - actual.x, expected.y - actual.y) >= 0.5
                }
            }
        })
    }
}

extension Slide {
    /// 図形どうし、または図形と点を線で結ぶ。`frame`は接続点の位置から決める。throwしたら何も加えない。
    /// 既定の折れ線・曲線は、出る辺と入る辺に合わせて向きと折れの数を選ぶ。ほかの図形を避ける計算はしない。
    @discardableResult public mutating func addConnector(from start: Connector.End, to end: Connector.End, stroke: Stroke = .init(), geometry: ShapeGeometry = .elbowConnector, name: String = "", alternativeText: String? = nil) throws -> String {
        let map = ConnectionMap(elements), a = try map.anchor(start, toward: end), b = try map.anchor(end, toward: start)
        var geometry = geometry, element: Element
        let points = { (geometry: ShapeGeometry) in Element.Content.connector(.init(geometry, start: .point(a.point), end: .point(b.point))) }
        let isRouted = [.elbowConnector, .curvedConnector].contains(geometry)
        if isRouted, let first = a.isVertical, let last = b.isVertical, first != last { geometry = geometry == .elbowConnector ? "bentConnector2" : "curvedConnector2" }
        element = Element(name: name, content: points(geometry))
        if isRouted, a.isVertical ?? b.isVertical ?? false { element.rotation = 90; element.content = points(geometry) }
        element.content = .connector(.init(geometry, start: start, end: end)); element.stroke = stroke
        return add(element, alternativeText)
    }
}
