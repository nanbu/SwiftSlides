import Foundation
import SlideCore

/// Keynoteが決まった役目として扱う枠。
enum KIFRole: String, CaseIterable {
    case title, slideNumber = "slide_number"
    /// 題名の枠と、番号だけを入れたスライド番号の枠。
    init?(_ element: Element) {
        guard case .shape(let shape) = element.content, let kind = element.placeholder?.kind else { return nil }
        switch kind {
        case .title, .centeredTitle: self = .title
        case .slideNumber:
            guard let runs = shape.text?.paragraphs.flatMap(\.runs).filter({ !$0.text.isEmpty }), runs.count == 1, runs[0].field?.kind == .slideNumber else { return nil }
            self = .slideNumber
        default: return nil
        }
    }
    func information(isVisible: Bool) -> KIFValue { .one("defined", .object(["kind": .string(rawValue), "is_visible": .bool(isVisible)])) }
}

extension KIFContext {
    private static let noLabel = KIFValue.object(["is_visible": false])

    /// 継承した位置と書式を、直接の値にする。
    static func resolved(_ element: Element, in inheritance: SlideInheritance?) throws -> Element {
        guard let inheritance, let placeholder = element.placeholder else { return element }
        var result: Element
        if case .shape = element.content { result = try element.detached(from: inheritance) } else {
            result = try element.placed(in: inheritance)
            if result.frame == nil, let base = inheritance.inherited(by: placeholder) { result.frame = base.frame; result.rotation = base.rotation }
        }
        result.placeholder = nil; return result
    }
    /// 要素に識別子を割り当てる。接続線は、同じ並びにある要素だけを指せる。
    func identify(_ elements: [Element]) {
        for element in elements { identifiers[element.id] = nextIdentifier(); identify(element.children) }
    }
    /// 書けない要素ではnil。
    func object(_ original: Element, siblings: [Element], inheritance: SlideInheritance?) throws -> KIFValue? {
        try OperationCancellation.check()
        let id = original.id
        if original.isHidden { lose("GEO-008", "非表示の要素は残りません", element: id); return nil }
        let element = try Self.resolved(original, in: inheritance)
        if element.scene3D != nil || element.shape3D != nil { lose("GEO-012", "立体の書式は残りません", element: id) }
        if element.link != nil { lose("SHW-001", "要素のクリックで開くリンクは残りません。文字のリンクは残ります", element: id) }
        if element.isDecorative { lose("REV-004", "装飾用の指定は残りません", element: id) }
        if !element.name.isEmpty { note("要素の名前は残りません", feature: "GEO-008") }
        switch element.content {
        case .shape(let shape): return try self.shape(shape, of: element)
        case .connector(let connector): return try self.connector(connector, of: element, siblings: siblings, inheritance: inheritance)
        case .image(let image): return try self.image(image, of: element)
        case .media(let media): return try self.media(media, of: element)
        case .table(let table): return .one("table", try self.table(table, of: element))
        case .chart(let chart): return try KIFChartWriter(context: self, element: element).write(chart)
        case .model3D(let model):
            lose("OBJ-007", "3Dモデルを、代わりの画像にします", element: id, substituted: true)
            return try self.image(model.poster, of: element)
        case .group:
            // 子の位置もスライドの座標で書く。グループの回転と反転は、子に含める。
            let children = element.absoluteChildren, values = try children.compactMap { try object($0, siblings: children, inheritance: inheritance) }
            guard !values.isEmpty else { return nil }
            return .one("group", common(element).adding(["children": .array(values), "title": Self.noLabel, "caption": Self.noLabel]))
        case .diagram, .opaque: throw SlideError.unsafeEdit(detail: "Keynoteに書けない要素です: \(id)")
        }
    }
    func common(_ element: Element, hasLabels: Bool = false) -> KIFValue {
        let label = hasLabels ? Self.noLabel : nil
        return .make(["identifier": .string(identifiers[element.id] ?? nextIdentifier()), "description": element.alternativeText.flatMap { $0.isEmpty ? nil : .string($0) }, "title": label, "caption": label])
    }

    // MARK: 図形

    /// 枠の左上を原点とする輪郭。
    private func contours(_ geometry: ShapeGeometry, size: Size, element: String) throws -> [ShapeOutline.Contour] {
        switch geometry.kind {
        case .path(let path):
            guard !path.hasUnmodeledContent, path.size.width >= 0, path.size.height >= 0, path.size.width + path.size.height > 0 else { throw SlideError.invalidModel(detail: "図形のパスが不正です: \(element)") }
            let sx = path.size.width > 0 ? size.width / path.size.width : 1, sy = path.size.height > 0 ? size.height / path.size.height : 1
            func at(_ p: Point) -> Point { .init(x: p.x * sx, y: p.y * sy) }
            var contour = ShapeOutline.Contour()
            contour.commands = try path.curvedCommands.map { command in
                switch command {
                case .move(let p): .move(at(p))
                case .line(let p): .line(at(p))
                case .quadratic(let p, let c): .quadratic(at(p), control: at(c))
                case .cubic(let p, let a, let b): .cubic(at(p), control1: at(a), control2: at(b))
                case .close: .close
                case .arc: throw SlideError.invalidModel(detail: "図形のパスが不正です: \(element)")
                }
            }
            return [contour]
        case .preset(let name, _):
            let size = Size(width: max(size.width, 0.01), height: max(size.height, 0.01))
            if let outline = geometry.outline(size: size) { return outline.contours }
            lose("GEO-003", "図形\(name)を、長方形にします", element: element, substituted: true)
            return ShapeGeometry.rectangle.outline(size: size)?.contours ?? []
        }
    }
    /// 塗りと線の扱いが同じ輪郭をまとめる。
    private static func layers(_ contours: [ShapeOutline.Contour]) -> [ShapeOutline.Contour] {
        contours.filter { !$0.commands.isEmpty }.reduce(into: []) { result, contour in
            if let last = result.last, last.isFilled == contour.isFilled, last.isStroked == contour.isStroked { result[result.count - 1].commands += contour.commands } else { result.append(contour) }
        }
    }
    /// 両端だけの直線。
    private static func segment(_ contours: [ShapeOutline.Contour]) -> (Point, Point)? {
        guard contours.count == 1, contours[0].commands.count == 2, case .move(let a) = contours[0].commands[0], case .line(let b) = contours[0].commands[1] else { return nil }
        return (a, b)
    }
    /// 枠の中の点をスライドの座標にする。
    private static func place(_ p: Point, _ element: Element, _ f: Rect) -> Point {
        element.placed(.init(x: f.width > 0 ? p.x / f.width : 0.5, y: f.height > 0 ? p.y / f.height : 0.5), in: f)
    }
    /// 輪郭と、それがちょうど入る位置。
    private static func outline(_ commands: [ShapePath.Command], _ element: Element, _ f: Rect) throws -> (path: KIFValue, geometry: KIFValue, size: Size, isOpen: Bool) {
        let path = try KIFPath(commands), b = path.bounds
        let center = place(.init(x: b.midX, y: b.midY), element, f)
        return (path.value, try geometry(center: center, size: b.size, rotation: element.rotation, flipH: element.isFlippedHorizontally, flipV: element.isFlippedVertically), b.size, path.isSingleOpen)
    }
    private func shape(_ shape: Shape, of element: Element) throws -> KIFValue? {
        guard let f = element.frame else { throw SlideError.invalidModel(detail: "要素の位置がありません: \(element.id)") }
        var body = shape.text; if body?.paragraphs.isEmpty == true { body?.paragraphs = [.init()] }
        if case .resizeShape? = body?.autofit { note("文字に合わせて図形を広げる指定は残りません", feature: "TXT-018", element: element.id) }
        func words(width: Double) throws -> [String: KIFValue?] {
            guard let body else { return [:] }
            let levels = Self.levels(body.levelStyles)
            return ["text": try text(body, levels: levels, element: element.id), "layout_properties": try layout(body, width: width, element: element.id)]
        }
        func paint(_ size: Size, filled: Bool = true, stroked: Bool = true) throws -> [String: KIFValue?] {
            ["fill": filled ? try fill(element.fill, size: size, element: element.id) : Self.clear, "stroke": stroked ? try stroke(element.stroke, element: element.id) : "empty"]
        }
        let base = common(element, hasLabels: true)
        if shape.geometry == .inherited || shape.geometry.preset == "rect" {
            let value = try base.adding(["geometry": geometry(element)]).adding(paint(f.size)).adding(effects(element.effects, element: element.id)).adding(words(width: f.width))
            return .one(shape.isTextBox ? "textbox" : "shape", value)
        }
        let contours = try contours(shape.geometry, size: f.size, element: element.id)
        if let (a, b) = Self.segment(contours) {
            if let body, !body.plainText.isEmpty { lose("TXT-001", "直線の中の文字は残りません", element: element.id) }
            return .one("connectionLine", try line(element, tail: end(Self.place(a, element, f), element.stroke?.startArrow), head: end(Self.place(b, element, f), element.stroke?.endArrow), type: "straight"))
        }
        let layers = Self.layers(contours)
        guard !layers.isEmpty else { throw SlideError.invalidModel(detail: "図形の輪郭がありません: \(element.id)") }
        func part(_ layer: ShapeOutline.Contour, _ base: KIFValue, isFirst: Bool) throws -> KIFValue {
            let outline = try Self.outline(layer.commands, element, f)
            var value = try base.adding(["geometry": outline.geometry, "path": outline.path]).adding(paint(outline.size, filled: layer.isFilled, stroked: layer.isStroked)).adding(effects(isFirst ? element.effects : nil, element: element.id))
            if isFirst { value = try value.adding(words(width: outline.size.width)) }
            if outline.isOpen { value = value.adding(["tail": Self.lineEnd(element.stroke?.startArrow ?? .none), "head": Self.lineEnd(element.stroke?.endArrow ?? .none)]) }
            return .one("shape", value)
        }
        if layers.count == 1 { return try part(layers[0], base, isFirst: true) }
        note("塗りと線の範囲が違う図形を、重ねた図形のグループにします", feature: "GEO-003", element: element.id)
        let children = try layers.enumerated().map { try part($1, .object(["identifier": .string(nextIdentifier()), "title": Self.noLabel, "caption": Self.noLabel]), isFirst: $0 == 0) }
        return .one("group", base.adding(["children": .array(children)]))
    }

    // MARK: 接続線

    private func end(_ point: Point, _ arrow: Arrowhead?, anchor: KIFValue? = nil) -> KIFValue {
        .make(["end_point": .point(point), "line_end": Self.lineEnd(arrow ?? .none), "outset": 0, "anchor": anchor])
    }
    private func line(_ element: Element, tail: KIFValue, head: KIFValue, type: KIFValue) throws -> KIFValue {
        try common(element).adding(["tail": tail, "head": head, "line_type": type, "stroke": stroke(element.stroke, element: element.id)]).adding(effects(element.effects, element: element.id))
    }
    /// 接続先にできる要素か。グループ・音声・線・決まった役目の枠には接続できない。
    private func isConnectable(_ element: Element) -> Bool {
        guard !element.isHidden else { return false }
        switch element.content {
        case .group, .connector, .diagram, .opaque: return false
        case .media(let media): return media.kind == .video
        case .shape(let shape):
            guard let f = element.frame, let contours = try? KIFContext(presentation).contours(shape.geometry == .inherited ? .rectangle : shape.geometry, size: f.size, element: "") else { return false }
            return Self.segment(contours) == nil && Self.layers(contours).count == 1
        default: return true
        }
    }
    private func connector(_ connector: Connector, of element: Element, siblings: [Element], inheritance: SlideInheritance?) throws -> KIFValue? {
        guard let f = element.frame else { throw SlideError.invalidModel(detail: "接続線の位置がありません: \(element.id)") }
        func at(_ x: Double, _ y: Double) -> Point { element.placed(.init(x: x, y: y), in: f) }
        func end(_ value: Connector.End, _ point: Point, _ arrow: Arrowhead?) throws -> KIFValue {
            let target: String
            switch value { case .point: return self.end(point, arrow); case .edge(_, let id), .site(_, let id): target = id }
            guard let sibling = siblings.first(where: { $0.id == target }), KIFRole(sibling) == nil, let other = try? Self.resolved(sibling, in: inheritance), isConnectable(other), let frame = other.frame else {
                lose("GEO-005", "この接続先にはつなげないため、線の位置だけを残します", element: element.id, substituted: true); return self.end(point, arrow)
            }
            _ = try other.siteIndex(value)
            lose("GEO-005", "線のつながる位置は、接続先の中心に向けた輪郭の上になります", element: element.id, substituted: true)
            return self.end(.init(x: frame.midX, y: frame.midY), arrow, anchor: .object(["object_id": .string(identifiers[target]!), "magnet": "center"]))
        }
        let type: KIFValue, preset = connector.geometry.preset ?? ""
        switch preset {
        case "line", "straightConnector1", "": type = "straight"
        case "bentConnector2": type = .one("corner", .point(at(1, 0)))
        case "curvedConnector2": type = .one("curved", .point(at(0.6875, 0.3125)))
        default: type = "straight"; lose("GEO-005", "途中で向きの変わる接続線を、直線にします", element: element.id, substituted: true)
        }
        if preset.isEmpty { lose("GEO-005", "独自の形の接続線を、直線にします", element: element.id, substituted: true) }
        return .one("connectionLine", try line(element, tail: end(connector.start, at(0, 0), element.stroke?.startArrow), head: end(connector.end, at(1, 1), element.stroke?.endArrow), type: type))
    }

    // MARK: 画像とメディア

    private func image(_ image: Image, of element: Element) throws -> KIFValue? {
        guard let f = element.frame else { throw SlideError.invalidModel(detail: "要素の位置がありません: \(element.id)") }
        guard let usable = try usable(image), let resource = try resource(image.asset) else { lose("IMG-006", "この形式の画像と、文書の外にある画像は残りません", element: element.id); return nil }
        if image.vector != nil { lose("IMG-006", "SVGの画像を、代わりの画像にします", element: element.id, substituted: true) }
        if element.fill ?? Fill.none != Fill.none { lose("PNT-003", "画像の背景の塗りは残りません", element: element.id) }
        let a = image.adjustments
        if a.brightness != nil || a.contrast != nil || a.isGrayscale || a.duotone != nil { lose("IMG-005", "画像の明るさ・コントラスト・色調は残りません", element: element.id) }
        let mask = image.mask == .inherited ? ShapeGeometry.rectangle : image.mask, c = image.crop, isCropped = c != .zero || mask.preset != "rect"
        var value = try common(element, hasLabels: true).adding(["resource": resource, "stroke": stroke(element.stroke, element: element.id), "opacity": .number(max(0, min(1, a.opacity ?? 1)))]).adding(effects(element.effects, element: element.id))
        if usable.isAnimated {
            if isCropped { lose("IMG-003", "動く画像の切り抜きは残りません", element: element.id) }
            note("動く画像を、繰り返す動画として書きます", feature: "IMG-007", element: element.id)
            return .one("movie", value.adding(["geometry": try geometry(element), "playback_options": .object(["volume": 1, "loop_option": "repeating", "plays_across_slides": false])]))
        }
        guard isCropped else { return .one("image", value.adding(["geometry": try geometry(element)])) }
        // 画像全体の位置と、見える範囲を分けて書く。
        let w = 1 - c.left - c.right, h = 1 - c.top - c.bottom
        guard w > 0, h > 0, w.isFinite, h.isFinite else { throw SlideError.invalidModel(detail: "画像の切り抜きが不正です: \(element.id)") }
        let center = element.placed(.init(x: (0.5 - c.left) / w, y: (0.5 - c.top) / h), in: f)
        value = value.adding(["geometry": try Self.geometry(center: center, size: .init(width: f.width / w, height: f.height / h), rotation: element.rotation, flipH: element.isFlippedHorizontally, flipV: element.isFlippedVertically)])
        if mask.preset == "rect" { return .one("image", value.adding(["mask": .object(["geometry": try geometry(element)])])) }
        let commands = try contours(mask, size: f.size, element: element.id).filter(\.isFilled).flatMap(\.commands)
        guard !commands.isEmpty else { throw SlideError.invalidModel(detail: "画像を切り抜く図形の輪郭がありません: \(element.id)") }
        let outline = try Self.outline(commands, element, f)
        return .one("image", value.adding(["mask": .object(["geometry": outline.geometry, "path": outline.path])]))
    }
    private func media(_ media: Media, of element: Element) throws -> KIFValue? {
        guard let resource = try resource(media.asset) else { lose("MED-001", "文書の外にある音声と動画は残りません", element: element.id); return nil }
        let p = media.playback
        guard p.volume >= 0, p.volume.isFinite, p.trimStart >= .zero, p.trimEnd >= .zero else { throw SlideError.invalidModel(detail: "再生の設定が不正です: \(element.id)") }
        if p.trimEnd != .zero || p.fadeIn != .zero || p.fadeOut != .zero || p.hidesWhenStopped || p.playsFullScreen { lose("MED-003", "末尾の切り出し・フェード・全画面・停止中に隠す指定は残りません", element: element.id) }
        // 始め方を書く場所はなく、Keynoteはスライドを開くと再生を始める。
        switch p.start {
        case .automatically: break
        case .onClick: note("クリックを待たず、スライドを開くと再生が始まります", feature: "MED-004", element: element.id)
        case .afterPrevious: lose("MED-004", "直前の動きの後に始める指定は残らず、スライドを開くと再生が始まります", element: element.id)
        }
        if !p.bookmarks.isEmpty { lose("MED-005", "ブックマークは残りません", element: element.id) }
        if p.isMuted, p.volume > 0 { note("消音を、音量0にします", feature: "MED-003", element: element.id) }
        if p.slideCount > 1 { note("続けて再生するスライドの数は残らず、最後まで再生します", feature: "MED-003", element: element.id) }
        let start = Double(p.trimStart.components.seconds) + Double(p.trimStart.components.attoseconds) / 1e18
        let options = KIFValue.make(["volume": .number(p.isMuted ? 0 : min(1, p.volume)), "loop_option": p.loops ? "repeating" : "none", "plays_across_slides": .bool(p.slideCount > 1), "start_time": start > 0 ? .object(["seconds": .number(start)]) : nil])
        let base = common(element, hasLabels: media.kind == .video).adding(["resource": resource, "playback_options": options, "geometry": try geometry(element)])
        guard media.kind == .video else { note("音声は、Keynoteの決まったアイコンで表示されます", feature: "MED-002", element: element.id); return .one("audio", base) }
        var poster: KIFValue?
        if let image = media.poster, try usable(image) != nil { poster = try self.resource(image.asset) }
        if poster != nil { warnings.add(.posterSubstituted, part: "main.json", element: element.id, message: "動画の表紙は、最初のコマになります。指定した画像は、コマを取り出せないときだけ使われます", feature: "MED-002", slideID: slideID, elementID: element.id) }
        return .one("movie", base.adding(["poster_image": poster, "poster_time": .object(["seconds": .number(start)]), "stroke": "empty", "shadow": "none"]))
    }
}

/// 三次ベジエまでに直した輪郭。
struct KIFPath {
    private(set) var text = ""
    private(set) var bounds: Rect
    private(set) var isSingleOpen: Bool
    init(_ commands: [ShapePath.Command]) throws {
        var parts: [String] = [], points: [Point] = [], current = Point(x: 0, y: 0), start = current, moves = 0, isClosed = false
        func string(_ p: Point) throws -> String { "\(try KIFValue.digits(p.x)),\(try KIFValue.digits(p.y))" }
        func curve(_ a: Point, _ b: Point, _ p: Point) throws {
            parts.append("C \(try string(a)) \(try string(b)) \(try string(p))"); points.append(p)
            // 曲線の、縦横それぞれの端の点も範囲に含める。
            for axis in [\Point.x, \Point.y] {
                let p0 = current[keyPath: axis], p1 = a[keyPath: axis], p2 = b[keyPath: axis], p3 = p[keyPath: axis]
                let c0 = p1 - p0, c1 = 2 * (p2 - 2 * p1 + p0), c2 = p3 - 3 * p2 + 3 * p1 - p0
                let root = c1 * c1 - 4 * c2 * c0
                let times = abs(c2) < 1e-12 ? (c1 == 0 ? [] : [-c0 / c1]) : root < 0 ? [] : [(-c1 + root.squareRoot()) / (2 * c2), (-c1 - root.squareRoot()) / (2 * c2)]
                for t in times where t > 0 && t < 1 {
                    let u = 1 - t
                    func at(_ key: KeyPath<Point, Double>) -> Double { u * u * u * current[keyPath: key] + 3 * u * u * t * a[keyPath: key] + 3 * u * t * t * b[keyPath: key] + t * t * t * p[keyPath: key] }
                    points.append(.init(x: at(\.x), y: at(\.y)))
                }
            }
            current = p
        }
        for command in commands {
            if parts.isEmpty, case .move = command {} else if parts.isEmpty { parts.append("M \(try string(current))"); points.append(current); moves = 1 }
            switch command {
            case .move(let p): parts.append("M \(try string(p))"); points.append(p); current = p; start = p; moves += 1
            case .line(let p): parts.append("L \(try string(p))"); points.append(p); current = p
            case .quadratic(let p, let c): try curve(.init(x: current.x + 2 / 3 * (c.x - current.x), y: current.y + 2 / 3 * (c.y - current.y)), .init(x: p.x + 2 / 3 * (c.x - p.x), y: p.y + 2 / 3 * (c.y - p.y)), p)
            case .cubic(let p, let a, let b): try curve(a, b, p)
            case .close: parts.append("Z"); current = start; isClosed = true
            case .arc: throw SlideError.invalidModel(detail: "円弧を曲線に直していません")
            }
        }
        text = parts.joined(separator: " ")
        let x = points.map(\.x), y = points.map(\.y), left = x.min() ?? 0, top = y.min() ?? 0
        bounds = .init(x: left, y: top, width: (x.max() ?? 0) - left, height: (y.max() ?? 0) - top)
        isSingleOpen = moves == 1 && !isClosed && current != start
    }
    var value: KIFValue { .one("bezier", .object(["path": .string(text), "space": .object(["position": .point(.init(x: bounds.x, y: bounds.y)), "size": .size(bounds.size)])])) }
}
