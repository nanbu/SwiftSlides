import Foundation

extension Slide {
    /// 通常の図形と接続線を並べたグループを末尾へ加え、グループのIDを返す。throwしたら何も加えない。
    /// 文字は計測しない。収まらない文字は、アプリが次に編集したときに縮小する。
    @discardableResult public mutating func addShapeDiagram(_ diagram: ShapeDiagram, frame: Rect, name: String = "", alternativeText: String? = nil) throws -> String {
        let children = try DiagramLayout(diagram, frame: frame).elements
        return add(.init(name: name, content: .group(.init(children: children, childFrame: frame)), frame: frame), alternativeText)
    }
}

/// 図解の枠を割り付ける。寸法はすべて枠と項目の数から決める。
private struct DiagramLayout {
    private let diagram: ShapeDiagram, frame: Rect, gap: Double
    private var slide = Slide()
    var elements: [Element] { slide.elements }

    init(_ diagram: ShapeDiagram, frame: Rect) throws {
        self.diagram = diagram; self.frame = frame; gap = diagram.spacing
        guard [frame.x, frame.y, frame.width, frame.height, gap].allSatisfy(\.isFinite), gap >= 0 else { throw SlideError.invalidModel(detail: "図解の枠と間隔は有限の値で指定します") }
        guard !diagram.nodes.isEmpty else { throw SlideError.invalidModel(detail: "図解には項目が必要です") }
        var count = 0; try Self.check(diagram.nodes, depth: 0, count: &count)
        let nodes = diagram.nodes
        switch diagram.kind {
        case .process:
            let width = (frame.width - gap * Double(nodes.count - 1)) / Double(nodes.count)
            let ids = try nodes.enumerated().map { try place($1, Rect(x: frame.x + Double($0) * (width + gap), y: frame.y, width: width, height: frame.height)) }
            for (a, b) in zip(ids, ids.dropFirst()) { try slide.addConnector(from: .edge(.right, of: a), to: .edge(.left, of: b), stroke: diagram.connectorStroke, geometry: .straightConnector) }
        case .list:
            let height = (frame.height - gap * Double(nodes.count - 1)) / Double(nodes.count)
            for (index, node) in nodes.enumerated() { try place(node, Rect(x: frame.x, y: frame.y + Double(index) * (height + gap), width: frame.width, height: height)) }
        case .cycle: try cycle(nodes)
        case .hierarchy: try hierarchy(nodes)
        default: throw SlideError.invalidModel(detail: "図解の種類が不正です: \(diagram.kind.rawValue)")
        }
    }
    private static func check(_ nodes: [ShapeDiagram.Node], depth: Int, count: inout Int) throws {
        count += nodes.count
        guard depth < 32, count <= 1000 else { throw SlideError.limitExceeded(detail: "図解の項目の数または深さ") }
        for node in nodes { try check(node.children, depth: depth + 1, count: &count) }
    }

    /// 項目の図形。階層図のほかは、子の項目を同じ図形の箇条書きにする。
    @discardableResult private mutating func place(_ node: ShapeDiagram.Node, _ box: Rect) throws -> String {
        guard box.width >= 1, box.height >= 1 else { throw SlideError.invalidModel(detail: "図解の枠が、項目の数と間隔に対して小さすぎます") }
        var style = diagram.textStyle
        // 塗りがテーマのアクセント色なら、読める色を既定にする。
        if style.color == nil, case .solid(.theme(let color)) = diagram.fill, color.rawValue.hasPrefix("accent") { style.color = .theme(.background1) }
        let isHierarchy = diagram.kind == .hierarchy, isCentered = isHierarchy || diagram.kind != .list && node.children.isEmpty
        var body = TextBody(node.text, style: style, alignment: isCentered ? .center : .left, verticalAlignment: .center)
        func bullets(_ nodes: [ShapeDiagram.Node], level: Int) {
            for child in nodes {
                // 書式の段は9段まで。
                let step = min(level, 8)
                for line in child.text.components(separatedBy: "\n") { body.paragraphs.append(.init(line, style: .init(alignment: .left, level: step, leftMargin: Double(step) * 14, indent: -14, bullet: .character("•")), textStyle: style)) }
                bullets(child.children, level: level + 1)
            }
        }
        if !isHierarchy { bullets(node.children, level: 1) }
        body.autofit = .shrinkText()
        return slide.addShape(diagram.geometry, frame: box, fill: diagram.fill, stroke: diagram.stroke, text: body)
    }

    /// 上から時計回りに、楕円の上へ並べる。図形は、互いに間隔を保てる最大の大きさにする。
    private mutating func cycle(_ nodes: [ShapeDiagram.Node]) throws {
        guard nodes.count > 1 else { try place(nodes[0], frame); return }
        func boxes(_ scale: Double) -> [Rect] {
            let width = frame.width * scale, height = frame.height * scale
            return nodes.indices.map { index in
                let angle = 2 * Double.pi * Double(index) / Double(nodes.count)
                return Rect(x: frame.x + (frame.width - width) / 2 * (1 + sin(angle)), y: frame.y + (frame.height - height) / 2 * (1 - cos(angle)), width: width, height: height)
            }
        }
        func fits(_ scale: Double) -> Bool {
            let list = boxes(scale)
            return list.indices.allSatisfy { a in list[..<a].allSatisfy { max(abs($0.x - list[a].x) - list[a].width, abs($0.y - list[a].y) - list[a].height) >= gap } }
        }
        var low = 0.0, high = 0.4
        if fits(high) { low = high } else { for _ in 0..<30 { let middle = (low + high) / 2; if fits(middle) { low = middle } else { high = middle } } }
        let placed = boxes(low), ids = try zip(nodes, placed).map { try place($0, $1) }
        let edges: [(Connector.Edge, Double, Double)] = [(.top, 0.5, 0), (.right, 1, 0.5), (.bottom, 0.5, 1), (.left, 0, 0.5)]
        /// 辺の外側にある点か。内側へ向かう線は、図形に重なる。
        func isOutside(_ x: Double, _ y: Double, _ edge: Connector.Edge, _ box: Rect) -> Bool {
            switch edge { case .top: y <= box.y; case .bottom: y >= box.y + box.height; case .left: x <= box.x; case .right: x >= box.x + box.width }
        }
        // 二つだけのときは、行きと帰りを一本の線にまとめる。
        var stroke = diagram.connectorStroke; if ids.count == 2, stroke.startArrow == .none { stroke.startArrow = stroke.endArrow }
        for index in ids.indices.prefix(ids.count == 2 ? 1 : ids.count) {
            let next = (index + 1) % ids.count, a = placed[index], b = placed[next]
            var best: (distance: Double, from: Connector.Edge, to: Connector.Edge)?
            for from in edges { for to in edges {
                let start = (a.x + a.width * from.1, a.y + a.height * from.2), end = (b.x + b.width * to.1, b.y + b.height * to.2), distance = hypot(start.0 - end.0, start.1 - end.1)
                guard isOutside(end.0, end.1, from.0, a), isOutside(start.0, start.1, to.0, b), distance < (best?.distance ?? .infinity) - 1e-6 else { continue }
                best = (distance, from.0, to.0)
            } }
            // 図形は縦か横のどちらかで離れているので、向かい合う辺が必ずある。
            guard let best else { throw SlideError.invalidModel(detail: "図解の枠が、項目の数と間隔に対して小さすぎます") }
            try slide.addConnector(from: .edge(best.from, of: ids[index]), to: .edge(best.to, of: ids[next]), stroke: stroke, geometry: .straightConnector)
        }
    }

    /// 末端の項目に同じ幅を割り当て、親を子の中央へ置く。
    private mutating func hierarchy(_ nodes: [ShapeDiagram.Node]) throws {
        func leaves(_ node: ShapeDiagram.Node) -> Int { node.children.isEmpty ? 1 : node.children.reduce(0) { $0 + leaves($1) } }
        func levels(_ node: ShapeDiagram.Node) -> Int { 1 + (node.children.map(levels).max() ?? 0) }
        let columns = nodes.reduce(0) { $0 + leaves($1) }, rows = nodes.map(levels).max()!
        let width = (frame.width - gap * Double(columns - 1)) / Double(columns), height = (frame.height - gap * Double(rows - 1)) / Double(rows)
        var column = 0
        func boxes(_ node: ShapeDiagram.Node, row: Int) -> (box: Rect, children: [Placed]) {
            let children = node.children.map { child in let made = boxes(child, row: row + 1); return Placed(node: child, box: made.box, children: made.children) }
            let x: Double
            if let first = children.first, let last = children.last { x = (first.box.x + last.box.x) / 2 } else { x = frame.x + Double(column) * (width + gap); column += 1 }
            return (Rect(x: x, y: frame.y + Double(row) * (height + gap), width: width, height: height), children)
        }
        for node in nodes { let made = boxes(node, row: 0); try draw(.init(node: node, box: made.box, children: made.children)) }
    }
    private struct Placed { let node: ShapeDiagram.Node, box: Rect, children: [Placed] }
    @discardableResult private mutating func draw(_ item: Placed) throws -> String {
        let id = try place(item.node, item.box)
        for child in item.children { try slide.addConnector(from: .edge(.bottom, of: id), to: .edge(.top, of: draw(child)), stroke: diagram.connectorStroke) }
        return id
    }
}
