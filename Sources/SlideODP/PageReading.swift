import Foundation
import SlideCore

/// ページまたはマスターページの内容を、元形式の値にする。
final class ODPPageParser {
    let archive: PackageArchive
    let styles: ODPStyleIndex
    let options: ReadOptions
    let slideID: String
    let contentTypes: [String: String]
    /// ページの名前からスライドのIDを引く。
    let pageIDs: [String: String]
    /// 自動スタイルの範囲。マスターページでは`styles.xml`。
    let part: String
    /// 直接の値だけでなく、継承した値も返すか。別の形式へ変換するときに使う。
    let resolves: Bool
    let warnings = WarningCollector(stage: .read)
    var ids: Set<String> = []
    var nextID = 0
    var reservedIDs: Set<String> = []
    var tableCells = 0
    var textBytes = 0
    /// 共通モデルにしてから補う値。元形式の型には置き場所がない。
    var finishing: [String: [(inout SlideCore.Element) -> Void]] = [:]
    var connections: [String: (start: ODPConnection?, end: ODPConnection?)] = [:]
    var resolvedComments: Set<Int> = []
    /// 編集のときだけ、値と元の要素の対応を残す。
    var trace: ODPTrace?

    init(archive: PackageArchive, styles: ODPStyleIndex, options: ReadOptions, slideID: String, contentTypes: [String: String], pageIDs: [String: String] = [:], part: String = "content.xml", resolves: Bool = false) {
        self.archive = archive; self.styles = styles; self.options = options; self.slideID = slideID; self.contentTypes = contentTypes; self.pageIDs = pageIDs; self.part = part; self.resolves = resolves
    }
    func warn(_ node: MarkupNode, _ message: String, code: DiagnosticCode = .unsupportedContent, id: String? = nil, feature: FeatureID? = nil) {
        warnings.add(code, part: part, element: node.name, message: message, feature: feature, slideID: slideID, elementID: id)
    }
    private static func identifier(_ node: MarkupNode) -> String? { node.odf("http://www.w3.org/XML/1998/namespace", "id") ?? node.odf(ODF.draw, "id") }
    func reserve(_ node: MarkupNode) { if let id = Self.identifier(node) { reservedIDs.insert(id) }; node.children.forEach(reserve) }

    func read(_ node: MarkupNode, descriptor: SlideDescriptor) throws -> (slide: Slide, warnings: [SlideDiagnostic]) {
        reserve(node)
        var elements: [Element] = [], notes: TextBody?
        for child in node.children {
            if child.matches("presentation:notes") {
                if options.includesNotes { notes = try self.notes(child) } else { warn(child, "ノート読取を省略しました。原本は保持します", code: .notesOmitted) }
            } else if child.namespace == ODF.anim || child.matches("presentation:animations") || child.matches("office:annotation") || child.matches("office:forms") && child.children.isEmpty {
                // 時間構造・コメントは描画要素へ追加しない。
            } else { elements.append(try element(child)) }
        }
        var slide = Slide(id: descriptor.id, name: descriptor.name, elements: elements, notes: notes)
        let name = node.odf(ODF.draw, "style-name"), master = node.odf(ODF.draw, "master-page-name")
        let resolved = try styles.resolve(name: name, family: "drawing-page", masterPage: master)
        for reference in resolved.unresolved { warn(node, "未解決ODP書式参照: \(reference)", code: .uninterpretedFormatting) }
        let own = styles.own(name, family: "drawing-page", part: part), all = ODPProperties(values: resolved.properties)
        slide.isHidden = all["presentation:visibility"] == "hidden"
        slide.background = try fill(resolves ? all : own, all, node: node)
        if own["presentation:background-objects-visible"] == "false" { slide.showsMasterShapes = false }
        slide.transition = try transition(own, node: node)
        try readAdvanced(node, into: &slide)
        return (slide, warnings.result)
    }
    private func notes(_ node: MarkupNode) throws -> TextBody {
        let frames = node.children(ODF.draw, "frame"), known = frames.filter { $0.odf(ODF.presentation, "class") == "notes" }
        var result = TextBody()
        for box in (known.isEmpty ? frames : known).flatMap({ $0.children(ODF.draw, "text-box") }) { result.paragraphs += try paragraphs(box, depth: 0, list: nil, isOutline: false) }
        return result
    }
    /// 共通モデルにした後の要素へ、置き場所のなかった値を補う。
    func finish(_ slide: inout SlideCore.Slide) {
        func visit(_ element: inout SlideCore.Element) {
            for change in finishing[element.id] ?? [] { change(&element) }
            if case .group(var group) = element.content { for i in group.children.indices { visit(&group.children[i]) }; element.content = .group(group) }
        }
        for i in slide.elements.indices { visit(&slide.elements[i]) }
        for i in slide.comments.indices where resolvedComments.contains(i) { slide.comments[i].isResolved = true }
        guard !connections.isEmpty else { return }
        var known: [String: SlideCore.Element] = [:]
        func collect(_ elements: [SlideCore.Element]) { for e in elements { known[e.id] = e; collect(e.children) } }
        collect(slide.elements)
        func connect(_ element: inout SlideCore.Element) {
            if case .group(var group) = element.content { for i in group.children.indices { connect(&group.children[i]) }; element.content = .group(group) }
            guard case .connector(var connector) = element.content, let ends = connections[element.id], let frame = element.frame else { return }
            func end(_ value: ODPConnection?, _ corner: Point) -> Connector.End? {
                guard let value, let target = known[value.target], let geometry = target.connectionGeometry else { return nil }
                if let site = value.site, site >= 4 { return geometry.connectionSites.map { $0.indices.contains(site - 4) } ?? true ? .site(site - 4, of: value.target) : nil }
                let edges: [Connector.Edge] = [.top, .right, .bottom, .left]
                if let site = value.site { return edges.indices.contains(site) && geometry.connectionSite(edges[site]) != nil ? .edge(edges[site], of: value.target) : nil }
                // 番号がなければ、線の端に最も近い辺を選ぶ。
                guard let box = target.frame, geometry.connectionSite(.top) != nil else { return nil }
                let tip = element.placed(corner, in: frame), places: [Connector.Edge: Point] = [.top: .init(x: 0.5, y: 0), .right: .init(x: 1, y: 0.5), .bottom: .init(x: 0.5, y: 1), .left: .init(x: 0, y: 0.5)]
                let nearest = edges.map { edge -> (Connector.Edge, Double) in let p = target.placed(places[edge]!, in: box); return (edge, hypot(p.x - tip.x, p.y - tip.y)) }.min { $0.1 < $1.1 }!
                return nearest.1 < 1 ? .edge(nearest.0, of: value.target) : nil
            }
            if let start = end(ends.start, .init(x: 0, y: 0)) { connector.start = start }; if let last = end(ends.end, .init(x: 1, y: 1)) { connector.end = last }
            element.content = .connector(connector)
        }
        for i in slide.elements.indices { connect(&slide.elements[i]) }
    }

    // MARK: 要素

    private static let placeholders = ["title": "title", "subtitle": "subTitle", "outline": "body", "page-number": "sldNum", "date-time": "dt", "footer": "ftr", "graphic": "pic", "chart": "chart", "table": "tbl", "object": "obj"]
    func element(_ node: MarkupNode) throws -> Element {
        try OperationCancellation.check(); nextID += 1
        var id: String
        if let original = Self.identifier(node) { id = original }
        else { id = "odf-element-\(nextID)"; while reservedIDs.contains(id) || ids.contains(id) { id += "-generated" } }
        guard ids.insert(id).inserted else { throw SlideError.corruptedContainer(detail: "重複ODP element ID: \(id)") }
        trace?.elements[id] = node
        var e = Element(id: id, name: node.odf(ODF.draw, "name") ?? "", kind: .opaque, geometry: nil)
        e.transform2D = try node.odf(ODF.draw, "transform").map { try ODPTransformReader.read($0, angleUnit: options.odfTransformAngleUnit, maxOperations: options.limits.maxXMLNodes) }
        e.geometryEngine = node.odf(ODF.draw, "engine")
        func finished(_ element: Element) throws -> Element {
            var e = element
            e.sourceProperties = try SourceXMLNode(node); e.nativeFeatures = [try nativeFeature(node)]; e.setRawXML(node.xml)
            if e.kind != .group { e.media = try media(node) }
            // 図形のほかは、塗りと線のないことが普通の状態。
            if e.kind != .shape, e.kind != .connector { if e.fill == Fill.none { e.fill = nil }; if e.stroke == Stroke.none { e.stroke = nil } }
            return e
        }
        func opaque(_ message: String, feature: FeatureID? = nil) throws -> Element {
            warn(node, message, id: id, feature: feature); var e = e; e.kind = .opaque; e.geometry = nil; e.text = nil
            if node.namespace == ODF.draw {
                let paragraphs = node.children.filter { $0.namespace == ODF.text && ["p", "h"].contains($0.name) }
                if !paragraphs.isEmpty { e.text = .init(paragraphs: try paragraphs.map { try paragraph($0) }) }
            }
            return try finished(e)
        }
        if let spatial = try spatialElement(node, id: id, name: e.name) { warn(node, "立体の場面は共通モデルでは表せません", id: id, feature: "GEO-012"); return spatial }
        guard node.namespace == ODF.draw else { return try opaque("未対応namespace/要素を原本に保持します") }
        e.isHidden = node.odf(ODF.drawooo, "display") == "none" ? true : nil
        e.alternativeText = node.child("desc", ns: ODF.svg)?.text
        e.link = try link(node)
        if node.name == "g" {
            e.kind = .group; e.children = try node.children.filter { !Self.isAnnotation($0) }.map { try element($0) }
            let frames = e.children.compactMap { child -> Rect? in child.frame.map { frame in var probe = SlideCore.Element(id: "", content: .shape(.init())); probe.frame = frame; probe.rotation = child.rotation; return probe.boundingFrame ?? frame } }
            e.frame = frames.union; e.childFrame = e.frame; return try finished(e)
        }
        if let (name, family) = styleReference(node) {
            let unresolved = try styles.resolve(name: name, family: family, part: part).unresolved
            if !unresolved.isEmpty { warn(node, "未解決style: \(unresolved.joined(separator: ", "))", code: .uninterpretedFormatting, id: id) }
        }
        let (own, all) = graphic(node)
        e.isDecorative = flag(own["loext:decorative"] ?? node.odf(ODF.loext, "decorative")) == true ? true : nil
        e.fill = try fill(own, all, node: node); e.stroke = try stroke(own, all); e.effects = try effects(own, all)
        if node.name == "line" || node.name == "connector" { guard try connector(node, into: &e) else { return try opaque("endpointを解決できない線を保持します", feature: "GEO-005") }; return try finished(e) }
        guard ["rect", "ellipse", "frame", "custom-shape"].contains(node.name) else { return try opaque("未対応ODP図形/geometryを保持します", feature: "GEO-004") }

        var providedGeometry: EnhancedGeometry?
        if node.name == "custom-shape", let engine = e.geometryEngine, engine != "com.sun.star.drawing.EnhancedCustomShapeEngine" {
            providedGeometry = try options.geometryProvider?(.init(engine: engine, source: SourceXMLNode(node)))
            if providedGeometry == nil { return try opaque("未登録の独自engine: \(engine)", feature: "GEO-004") }
        }
        let geometries = node.children(ODF.draw, "enhanced-geometry")
        if node.name == "custom-shape", geometries.count == 1 { e.isFlippedHorizontally = flag(geometries[0].odf(ODF.draw, "mirror-horizontal")) ?? false; e.isFlippedVertically = flag(geometries[0].odf(ODF.draw, "mirror-vertical")) ?? false }
        try place(node, id: id, into: &e)

        if node.name == "frame" { return try frame(node, own, all, into: &e) ? finished(e) : opaque("埋込object/未対応frameを保持します", feature: "OBJ-001") }
        e.kind = .shape; e.geometry = node.name == "ellipse" ? .ellipse : .rectangle
        if node.name == "custom-shape" {
            guard geometries.count == 1 || providedGeometry != nil else { return try opaque("高度geometryが不在/重複したcustom-shapeを原本に保持します", feature: "GEO-004") }
            let geometry = try providedGeometry ?? enhancedGeometry(geometries[0], elementID: id)
            e.enhancedGeometry = geometry; e.geometry = Self.preset(geometry)
            if let source = geometries.first {
                e.textPath = try textPath(source)
                if e.textPath?.enabled == true { warn(source, "文字の変形は共通モデルでは表せません", id: id, feature: "TXT-019") }
                if source.odf(ODF.draw, "extrusion") != nil { e.spatialGeometry = try spatialGeometry(source, extrusion: true); if flag(source.odf(ODF.draw, "extrusion")) == true { warn(source, "図形の立体は共通モデルでは表せません", id: id, feature: "GEO-012") } }
            }
        }
        if let radius = try points(node.odf(ODF.draw, "corner-radius")), radius > 0, node.name == "rect", let size = e.frame?.size, min(size.width, size.height) > 0 { e.geometry = .init("roundRect", adjustments: ["adj": min(50_000, (radius / min(size.width, size.height) * 100_000).rounded())]) }
        // 枠の種類は、任意の形にした枠にも付く。
        if node.name == "custom-shape" { e.placeholder = node.odf(ODF.presentation, "class").flatMap { Self.placeholders[$0] }.map { .init(kind: $0) } }
        if node.children.contains(where: { $0.namespace == ODF.text && ["p", "h", "list"].contains($0.name) }) {
            e.text = try body(node, own, all, isOutline: e.placeholder?.kind == "body", outlineStyle: styles.namedParent(node.odf(ODF.presentation, "style-name"), family: "presentation", part: part))
        }
        for child in node.children where !Self.isAnnotation(child) && !(child.matches("draw:enhanced-geometry") && node.name == "custom-shape") && (child.namespace != ODF.text || !["p", "h", "list"].contains(child.name)) { warn(child, "未対応図形内容を原本に保持します", id: id) }
        return try finished(e)
    }
    /// 描く内容ではない子。
    private static func isAnnotation(_ node: MarkupNode) -> Bool {
        node.namespace == ODF.svg && ["title", "desc"].contains(node.name) || node.matches("office:event-listeners") || node.matches("draw:glue-point")
    }
    /// 名前で分かる図形。
    static func preset(_ geometry: EnhancedGeometry) -> NativeDetails.ShapeGeometry? {
        guard let type = geometry.shapeType else { return nil }
        if type.hasPrefix("ooxml-") {
            let name = String(type.dropFirst(6)); guard name != "non-primitive" else { return nil }
            guard let defaults = SlideCore.ShapeGeometry.presetAdjustments[name] else { return (geometry.modifiers ?? []).isEmpty ? .init(name) : nil }
            let values = zip(defaults, geometry.modifiers ?? []).filter { $0.value != $1 }.map { ($0.name, $1) }
            return .init(name, adjustments: Dictionary(uniqueKeysWithValues: values))
        }
        let names = ["rectangle": "rect", "round-rectangle": "roundRect", "ellipse": "ellipse", "right-triangle": "rtTriangle", "isosceles-triangle": "triangle", "diamond": "diamond"]
        guard let name = names[type] else { return nil }
        let first = geometry.modifiers?.first
        return .init(name, adjustments: name == "roundRect" ? ["adj": ((first ?? 3600) / 21600 * 100_000).rounded()] : name == "triangle" ? ["adj": ((first ?? 10800) / 21600 * 100_000).rounded()] : [:])
    }
    /// 位置・大きさと、変形から求めた角度・反転。
    private func place(_ node: MarkupNode, id: String, into e: inout Element) throws {
        guard let width = node.odf(ODF.svg, "width"), let height = node.odf(ODF.svg, "height"), !width.hasSuffix("%"), !height.hasSuffix("%") else { warn(node, "図形位置/寸法は未解決です", code: .uninterpretedFormatting, id: id); return }
        let origin = Point(x: try points(node.odf(ODF.svg, "x")) ?? 0, y: try points(node.odf(ODF.svg, "y")) ?? 0), w = try ODF.length(width), h = try ODF.length(height)
        guard w >= 0, h >= 0 else { throw SlideError.corruptedContainer(detail: "負のODP図形寸法") }
        guard let m = e.transform2D?.matrix else { e.frame = .init(x: origin.x, y: origin.y, width: w, height: h); return }
        let sx = hypot(m.a, m.b), sy = hypot(m.c, m.d)
        guard sx > 1e-9, sy > 1e-9, abs(m.a * m.c + m.b * m.d) < 1e-3 * sx * sy else { warn(node, "傾きを含む変形は、位置と角度に分けられません", id: id, feature: "GEO-012"); return }
        func rounded(_ value: Double) -> Double { (value * 10_000).rounded() / 10_000 }
        let isMirrored = m.a * m.d - m.b * m.c < 0, center = m.applying(to: .init(x: origin.x + w / 2, y: origin.y + h / 2))
        var angle = atan2(m.b, m.a) * 180 / .pi
        // 反転が片方だけの図形は、反転のあとに回される。
        if e.isFlippedHorizontally != e.isFlippedVertically { angle = -angle }
        if isMirrored { e.isFlippedVertically.toggle() }
        angle = (angle * 1_000_000).rounded() / 1_000_000; if angle < 0 { angle += 360 }
        e.rotation = angle == 360 ? 0 : angle
        e.frame = .init(x: rounded(center.x - w * sx / 2), y: rounded(center.y - h * sy / 2), width: rounded(w * sx), height: rounded(h * sy))
    }
    private func connector(_ node: MarkupNode, into e: inout Element) throws -> Bool {
        let raw = ["x1", "y1", "x2", "y2"].compactMap { node.odf(ODF.svg, $0) }
        guard raw.count == 4 else { return false }
        let v = try raw.map(ODF.length)
        e.kind = .connector; e.frame = .init(x: min(v[0], v[2]), y: min(v[1], v[3]), width: abs(v[2] - v[0]), height: abs(v[3] - v[1]))
        e.isFlippedHorizontally = v[2] < v[0]; e.isFlippedVertically = v[3] < v[1]
        e.geometry = node.name == "line" ? .line : ["standard": .init("bentConnector3"), "curve": .init("curvedConnector3"), "line": .init("straightConnector1"), "lines": .init("straightConnector1")][node.odf(ODF.draw, "type") ?? "standard"] ?? .line
        func end(_ key: String) -> ODPConnection? { node.odf(ODF.draw, "\(key)-shape").map { .init(target: $0, site: node.odf(ODF.draw, "\(key)-glue-point").flatMap(Int.init)) } }
        if let start = end("start") { connections[e.id] = (start, end("end")) } else if let last = end("end") { connections[e.id] = (nil, last) }
        return true
    }
    private func link(_ node: MarkupNode) throws -> Link? {
        for listener in node.child("event-listeners", ns: ODF.office)?.children ?? [] {
            guard listener.matches("presentation:event-listener"), listener.odf(ODF.presentation, "action") == "show", let href = listener.odf(ODF.xlink, "href") else {
                warn(listener, "リンク以外の操作は共通モデルでは表せません", feature: "SHW-001"); continue
            }
            return link(href, node: listener)
        }
        return nil
    }
    func link(_ href: String, node: MarkupNode) -> Link {
        guard href.hasPrefix("#") else { return .external(href) }
        let name = String(href.dropFirst()), decoded = name.removingPercentEncoding ?? name
        if let id = pageIDs[name] ?? pageIDs[decoded] { return .slide(id) }
        warn(node, "リンク先のページがありません", code: .uninterpretedFormatting, feature: "SHW-001"); return .slide(name)
    }

    /// 枠の中身。読めない内容ではfalse。
    private func frame(_ node: MarkupNode, _ own: ODPProperties, _ all: ODPProperties, into e: inout Element) throws -> Bool {
        let kind = node.odf(ODF.presentation, "class").flatMap { Self.placeholders[$0] }
        e.placeholder = kind.map { .init(kind: $0) }
        if let equation = try frameEquation(node) { e.equation = equation; return true }
        let children = node.children.filter { !Self.isAnnotation($0) }
        // 図形と表のあとの画像は、描画できない読み手のための写し。
        guard let first = children.first(where: { !$0.matches("draw:image") }) ?? children.first else { return false }
        guard children.allSatisfy({ $0 === first || $0.matches("draw:image") }) else { return false }
        if first.matches("draw:image") { return try image(node, children, own, into: &e) }
        if first.matches("draw:text-box") {
            e.kind = .shape; e.geometry = kind == nil ? .rectangle : nil; e.isTextBox = kind == nil
            e.text = try body(first, own, all, isOutline: kind == "body", outlineStyle: styles.namedParent(node.odf(ODF.presentation, "style-name"), family: "presentation", part: part)); return true
        }
        if first.matches("table:table") { e.kind = .table; e.table = try table(first); return true }
        if first.matches("draw:object"), let chart = try chartObject(first) { e.chart = chart; return true }
        if first.matches("draw:plugin") {
            _ = try image(node, children.filter { $0 !== first }, own, into: &e); e.kind = .opaque
            let values = Dictionary(first.children(ODF.draw, "param").compactMap { p in p.odf(ODF.draw, "name").flatMap { name in p.odf(ODF.draw, "value").map { (name, $0) } } }, uniquingKeysWith: { a, _ in a })
            let volume = values["VolumeDB"].flatMap(Double.init).map { $0 <= -40 ? 0 : (pow(10, min(0, $0) / 20) * 100).rounded() / 100 } ?? 1
            finishing[e.id, default: []].append { element in
                guard case .media(var media) = element.content else { return }
                media.playback.loops = values["Loop"] == "true"; media.playback.isMuted = values["Mute"] == "true"; media.playback.volume = volume; element.content = .media(media)
            }
            return true
        }
        return false
    }
    private func image(_ node: MarkupNode, _ images: [MarkupNode], _ own: ODPProperties, into e: inout Element) throws -> Bool {
        var paths: [String] = []
        for image in images {
            guard let href = image.odf(ODF.xlink, "href") else { if image.child("binary-data", ns: ODF.office) != nil { return false }; throw SlideError.corruptedContainer(detail: "画像参照がありません") }
            if href.contains(":"), !href.hasPrefix("./") { return false }
            guard let path = (href.hasPrefix("./") ? String(href.dropFirst(2)) : href).removingPercentEncoding else { throw SlideError.corruptedContainer(detail: "画像URI escape不正") }
            guard !path.hasPrefix("/"), !path.split(separator: "/").contains(".."), archive.entries[path] != nil else { throw SlideError.missingPart(path: path) }
            paths.append(path)
        }
        guard let first = paths.first else { return false }
        func isVector(_ path: String) -> Bool { contentTypes[path] == "image/svg+xml" || path.lowercased().hasSuffix(".svg") }
        let path = isVector(first) ? paths.first { !isVector($0) } ?? first : first
        var image = NativeDetails.Image(path: path, contentType: contentTypes[path], alternativeText: e.alternativeText ?? "")
        if path != first { image.vectorPath = first }
        if let clip = own["fo:clip"], clip.hasPrefix("rect("), let size = try Self.physicalSize(archive.read(path)) {
            let v = try clip.dropFirst(5).dropLast().split(whereSeparator: { $0 == "," || $0.isWhitespace }).map { $0 == "auto" ? 0 : try ODF.length(String($0)) }
            guard v.count == 4 else { throw SlideError.corruptedContainer(detail: "ODP画像の切り抜き") }
            func ratio(_ value: Double, _ whole: Double) -> Double { (value / whole * 10_000).rounded() / 10_000 }
            if v.contains(where: { $0 != 0 }) { image.crop = .init(top: ratio(v[0], size.height), left: ratio(v[3], size.width), bottom: ratio(v[2], size.height), right: ratio(v[1], size.width)) }
        }
        let mode = own["draw:color-mode"]
        var adjustments = Image.Adjustments(opacity: try fraction(own["draw:image-opacity"]), brightness: try fraction(own["draw:luminance"]), contrast: try fraction(own["draw:contrast"]), isGrayscale: mode == "greyscale")
        if adjustments.opacity == 1 { adjustments.opacity = nil }; if adjustments.brightness == 0 { adjustments.brightness = nil }; if adjustments.contrast == 0 { adjustments.contrast = nil }
        if adjustments != .init() { image.adjustments = adjustments }
        if mode == "mono" || mode == "watermark" || ["draw:red", "draw:green", "draw:blue", "draw:gamma"].contains(where: { name in own[name].map { !["0%", "100%", "1"].contains($0) } ?? false }) { warn(node, "画像の色調の一部は共通モデルでは表せません", id: e.id, feature: "IMG-005") }
        if let mirror = own["style:mirror"] { if mirror.contains("horizontal") { e.isFlippedHorizontally.toggle() }; if mirror.contains("vertical") { e.isFlippedVertically.toggle() } }
        e.kind = .image; e.image = image; return true
    }

    // MARK: 文字

    /// 文字枠。直接の書式のうち、段落と文字の指定は最初の階層の書式として返す。
    func body(_ node: MarkupNode, _ own: ODPProperties, _ all: ODPProperties, isOutline: Bool, outlineStyle: String? = nil) throws -> TextBody {
        var result = TextBody()
        let reference = isOutline ? all.children["list-style"] : nil
        /// 二段目からの段落は、枠と同じ値も持つ。その値は直接の指定ではない。
        func base(_ depth: Int) -> ODPProperties {
            guard !resolves, depth > 1 || isOutline else { return .init() }
            return isOutline ? level(depth - 1) : all
        }
        /// 本文の枠の二段目からは、番号の付いた別のスタイルが持つ。
        func level(_ index: Int) -> ODPProperties {
            guard index > 0, let outlineStyle, outlineStyle.hasSuffix("1") else { return all }
            let name = String(outlineStyle.dropLast()) + "\(index + 1)"
            return styles.hasNamed(name, family: "presentation") ? styles.inherited(name, family: "presentation", part: part) : all
        }
        result.paragraphs = try paragraphs(node, depth: 0, list: nil, isOutline: isOutline, outline: reference, base: base)
        try box(own, all, into: &result)
        var levels: [Int: NativeDetails.TextStyleLevel] = [:]
        if resolves {
            for index in 0..<(isOutline ? 9 : 1) {
                let values = level(index)
                var level = NativeDetails.TextStyleLevel(paragraph: try paragraphStyle(values), text: try textStyle(values, node: node))
                if let item = try listLevel(reference, index, node: node) { level.paragraph.bullet = item.bullet; level.paragraph.leftMargin = item.margin + (level.paragraph.leftMargin ?? 0); level.paragraph.indent = -item.hanging }
                levels[index] = level
            }
        } else {
            let level = NativeDetails.TextStyleLevel(paragraph: try paragraphStyle(own), text: try textStyle(own, node: node))
            if level != .init() { levels[0] = level }
        }
        if !levels.isEmpty { result.listStyle = .init(levels: levels) }
        return result
    }
    func paragraphs(_ node: MarkupNode, depth: Int, list: ODFNode?, isOutline: Bool, outline: ODFNode? = nil, base: (Int) -> ODPProperties = { _ in .init() }) throws -> [Paragraph] {
        guard depth <= 64 else { throw SlideError.limitExceeded(detail: "ODP箇条書きの深さ") }
        let first = trace?.order.count ?? 0
        defer { if depth == 0, let trace { trace.paragraphs[ObjectIdentifier(node)] = Array(trace.order[first...]) } }
        var result: [Paragraph] = []
        for child in node.children {
            guard child.namespace == ODF.text else {
                if !Self.isAnnotation(child), !child.matches("draw:enhanced-geometry"), node.namespace != ODF.draw || node.name == "text-box" { warn(child, "未対応テキスト内容を原本に保持します") }
                continue
            }
            switch child.name {
            case "p", "h":
                var value = try paragraph(child, base: base(depth))
                if depth > 0 {
                    let level = min(depth - 1, 8); if level > 0 { value.style.level = level }
                    if isOutline, list == nil, try listLevel(outline, level, node: child).map({ $0.bullet != .none }) ?? true {
                        // 枠の箇条書きをそのまま使う。
                    } else if let item = try listLevel(list, level, node: child) {
                        if isOutline || item.bullet != .none { value.style.bullet = item.bullet }
                        let margin = item.margin + (value.style.leftMargin ?? 0), indent = -item.hanging + max(0, value.style.indent ?? 0)
                        value.style.leftMargin = margin == 0 && indent == 0 ? nil : margin; value.style.indent = margin == 0 && indent == 0 ? nil : indent
                    }
                } else if isOutline, let bullet = try listLevel(outline, 0, node: child)?.bullet, bullet != .none { value.style.bullet = Bullet.none }
                result.append(value)
            case "list":
                let style = child.odf(ODF.text, "style-name").map { styles.list($0, part: part) } ?? list
                if child.odf(ODF.text, "style-name") != nil, style == nil { warn(child, "箇条書きの書式の定義がありません", code: .uninterpretedFormatting, feature: "TXT-010") }
                for item in child.children where item.namespace == ODF.text && ["list-item", "list-header"].contains(item.name) {
                    var values = try paragraphs(item, depth: depth + 1, list: style, isOutline: isOutline, outline: outline, base: base)
                    if item.name == "list-header" { for i in values.indices { values[i].style.bullet = Bullet.none } }
                    else {
                        // 同じ項目の2つ目からの段落には、記号が付かない。
                        var isFirst = true
                        for (i, source) in item.children.filter({ $0.namespace == ODF.text && ["p", "h", "list"].contains($0.name) }).enumerated() where source.name != "list" {
                            if !isFirst, i < values.count, values[i].style.bullet != nil { values[i].style.bullet = Bullet.none }
                            isFirst = false
                        }
                        if let start = item.odf(ODF.text, "start-value").flatMap(Int.init), start > 0, case .numbered(let name, _)? = values.first?.style.bullet { values[0].style.bullet = .numbered(name, start: start) }
                    }
                    result += values
                }
            default: warn(child, "未対応テキスト内容を原本に保持します")
            }
        }
        return result
    }
    func paragraph(_ node: MarkupNode, base: ODPProperties = .init()) throws -> Paragraph {
        let own = styles.own(node.odf(ODF.text, "style-name"), family: "paragraph", part: part).removing(base), style = try textStyle(own, node: node)
        var runs: [TextRun] = [], sources: [ODPTrace.Run] = [], chain: [MarkupNode] = [], isKnown = true
        defer { if let trace { trace.order.append(node); trace.runs[ObjectIdentifier(node)] = sources; if !isKnown { trace.unknown.insert(ObjectIdentifier(node)) } } }
        /// 同じ要素の中で続く文字は、一つにまとめる。
        var canJoin = false, endsWithSpace = true
        func append(_ value: String, _ item: MarkupNode.Content, style: TextStyle, link: Link?, field: NativeDetails.TextField? = nil) throws {
            let count = value.utf8.count, budget = min(options.limits.maxPartBytes, options.limits.maxExpandedBytes)
            guard count <= budget - textBytes else { throw SlideError.limitExceeded(detail: "ODP表示文字の展開予算") }
            textBytes += count
            if field == nil, canJoin, !runs.isEmpty { runs[runs.count - 1].text += value; sources[sources.count - 1].content.append(item) }
            else { runs.append(.init(value, style: style, link: link, field: field)); sources.append(.init(chain: chain, content: [item])) }
            canJoin = field == nil
        }
        func visit(_ node: MarkupNode, style: TextStyle, link: Link?) throws {
            for item in node.content {
                switch item {
                case .text(let value):
                    // 続く空白と改行は、一つの空白になる。
                    var text = ""; text.reserveCapacity(value.utf8.count)
                    for scalar in value.unicodeScalars {
                        if [" ", "\n", "\t", "\r"].contains(scalar) { if !endsWithSpace { text.unicodeScalars.append(" ") }; endsWithSpace = true } else { text.unicodeScalars.append(scalar); endsWithSpace = false }
                    }
                    if !text.isEmpty { try append(text, item, style: style, link: link) }
                case .node(let child):
                    if child.matches("draw:frame"), let equation = try frameEquation(child) {
                        var run = TextRun(equation.lexicalText, style: style, link: link); run.equation = equation; runs.append(run); sources.append(.init(chain: chain, content: [item])); canJoin = false; endsWithSpace = false; continue
                    }
                    if child.namespace == ODF.presentation, ["date-time", "footer", "header"].contains(child.name) { isKnown = false; continue }
                    if child.matches("office:annotation") || child.matches("office:annotation-end") { isKnown = false; continue }
                    guard child.namespace == ODF.text else { isKnown = false; warn(child, "未知inlineを原本に保持します"); continue }
                    switch child.name {
                    case "s":
                        let count: Int
                        if let raw = child.odf(ODF.text, "c") { guard let n = Int(raw), n > 0, n <= options.limits.maxPartBytes else { throw SlideError.limitExceeded(detail: "ODP text:s") }; count = n } else { count = 1 }
                        guard count <= options.limits.maxPartBytes - runs.reduce(0, { $0 + $1.text.utf8.count }) else { throw SlideError.limitExceeded(detail: "ODP展開文字数") }
                        try append(String(repeating: " ", count: count), item, style: style, link: link); endsWithSpace = false
                    case "tab": try append("\t", item, style: style, link: link); endsWithSpace = false
                    case "line-break": try append("\n", item, style: style, link: link); endsWithSpace = false
                    case "span":
                        canJoin = false; chain.append(child); defer { chain.removeLast() }
                        try visit(child, style: style.overlaying(textStyle(styles.own(child.odf(ODF.text, "style-name"), family: "text", part: part), node: child)), link: link); canJoin = false
                    case "a":
                        guard let href = child.odf(ODF.xlink, "href") else { throw SlideError.corruptedContainer(detail: "ODPリンク参照がありません") }
                        canJoin = false; chain.append(child); defer { chain.removeLast() }
                        try visit(child, style: style, link: self.link(href, node: child)); canJoin = false
                    case "page-number", "date", "time":
                        if flag(child.odf(ODF.text, "fixed")) == true { try append(child.text, item, style: style, link: link) }
                        else { try append(child.text, item, style: style, link: link, field: .init(id: "", type: child.name == "page-number" ? "slidenum" : "datetime", cachedText: child.text)) }
                        endsWithSpace = false
                    case "soft-page-break": break
                    case "ruby":
                        guard let base = child.children.first(where: { $0.matches("text:ruby-base") }), let text = child.children.first(where: { $0.matches("text:ruby-text") })?.text else { isKnown = false; warn(child, "ふりがなの構造を解釈できません", feature: "TXT-016"); try visit(child, style: style, link: link); continue }
                        let first = runs.count
                        canJoin = false; try visit(base, style: style, link: link); canJoin = false
                        if runs.count == first + 1, runs[first].field == nil, runs[first].equation == nil, !runs[first].text.isEmpty, !runs[first].text.contains(where: \.isNewline), !text.isEmpty { runs[first].ruby = .init(text); sources[first].ruby = child }
                        else { isKnown = false; warn(child, "書式の分かれた文字に付いたふりがなを原本に保持します", feature: "TXT-016") }
                    case "bookmark", "bookmark-start", "bookmark-end": isKnown = false
                    default: isKnown = false; warn(child, "未対応inlineの表示文字だけを投影します", feature: "TXT-020"); try visit(child, style: style, link: link)
                    }
                }
            }
        }
        try visit(node, style: style, link: nil)
        var result = Paragraph(runs: runs, style: try paragraphStyle(own))
        if runs.isEmpty { result.endTextStyle = style }
        return result
    }

    // MARK: 切り替え

    private func transition(_ own: ODPProperties, node: MarkupNode) throws -> NativeDetails.SlideTransition? {
        let automatic = own["presentation:transition-type"] == "automatic", legacy = own["presentation:transition-style"], sound = own.children["sound"]?["xlink:href"]
        guard own["smil:type"] != nil || automatic || legacy != nil || sound != nil else { return nil }
        var effect: String?, options: [String: String] = [:]
        let subtype = own["smil:subtype"], isReversed = own["smil:direction"] == "reverse"
        let directions = ["fromRight": "l", "fromLeft": "r", "fromBottom": "u", "fromTop": "d"], reversed = ["fromLeft": "l", "fromRight": "r", "fromTop": "u", "fromBottom": "d"]
        switch own["smil:type"] {
        case nil: effect = legacy.map { $0 == "none" ? "cut" : $0 }
        case "fade" where subtype == nil || subtype == "crossfade": effect = "fade"
        case "fade" where subtype == "fadeOverColor": effect = "fade"; options["thruBlk"] = "1"
        case "dissolve": effect = "dissolve"
        case "pushWipe" where subtype.flatMap { directions[$0] } != nil && !isReversed: effect = "push"; options["dir"] = directions[subtype!]
        case "slideWipe" where subtype.flatMap { directions[$0] } != nil: effect = isReversed ? "pull" : "cover"; options["dir"] = isReversed ? reversed[subtype!] : directions[subtype!]
        case "barWipe" where ["leftToRight", "topToBottom"].contains(subtype): effect = "wipe"; options["dir"] = subtype == "leftToRight" ? isReversed ? "l" : "r" : isReversed ? "u" : "d"
        case let type?: effect = type; options["subtype"] = subtype; options["direction"] = own["smil:direction"]
        }
        // 時間は、切り替えの時間構造にある正確な値を優先する。
        let filter = node.children.filter { $0.namespace == ODF.anim }.flatMap { $0.descendants("transitionFilter", ns: ODF.anim) }.first { $0.odf(ODF.smil, "targetElement") == nil }
        let speed = own["presentation:transition-speed"]
        func milliseconds(_ seconds: Double?) -> UInt32? { seconds.flatMap { $0 >= 0 && $0 < 1_000_000 ? UInt32(($0 * 1000).rounded()) : nil } }
        let duration = filter?.odf(ODF.smil, "dur").flatMap { $0.hasSuffix("s") ? Double($0.dropLast()) : Double($0) }
        let after = automatic ? own["presentation:duration"].flatMap { raw -> Double? in
            guard let match = raw.wholeMatch(of: /PT(?:(\d+)H)?(?:(\d+)M)?(?:([\d.]+)S)?/) else { return nil }
            return (match.1.flatMap { Double($0) } ?? 0) * 3600 + (match.2.flatMap { Double($0) } ?? 0) * 60 + (match.3.flatMap { Double($0) } ?? 0)
        } ?? 0 : nil
        var result = NativeDetails.SlideTransition(effect: effect, speed: speed, advanceAfterMilliseconds: milliseconds(after), durationMilliseconds: effect == nil || effect == "cut" ? nil : milliseconds(duration ?? speed.flatMap { ["fast": 0.5, "medium": 1, "slow": 3][$0] }), rawXML: "")
        result.effectAttributes = options.isEmpty ? nil : options; result.sound = try sound.map(reference); return result
    }

    // MARK: 表
    func repeated(_ node: MarkupNode, _ name: String) throws -> Int {
        guard options.limits.maxTableCells > 0 else { throw SlideError.limitExceeded(detail: "ODP table予算") }
        guard let raw = node.odf(ODF.table,name) else { return 1 }
        guard let n = Int(raw), n > 0, n <= options.limits.maxTableCells else { throw SlideError.limitExceeded(detail: "ODP table反復") }; return n
    }
    func table(_ node: MarkupNode) throws -> Table {
        var rows: [[TableCell]] = [], heights: [Double] = [], widths: [Double] = []
        func dimension(_ node: MarkupNode, family: String, name: String) throws -> Double {
            let resolved = try styles.resolve(name:node.odf(ODF.table,"style-name"),family:family)
            if let raw = resolved.properties[ODF.key(ODF.style,name)] { let value = try ODF.length(raw); guard value >= 0 else { throw SlideError.corruptedContainer(detail: "負のODP表寸法") }; return value }
            warn(node,"表の\(name)は未解決で0として投影します",code:.uninterpretedFormatting); return 0
        }
        let columnNodes = node.children.flatMap { child -> [MarkupNode] in child.matches("table:table-column") ? [child] : ["table-columns","table-header-columns","table-column-group"].contains(child.name) && child.namespace == ODF.table ? child.descendants("table-column",ns:ODF.table) : [] }
        var columnStyles: [String?] = []
        for column in columnNodes {
            let n = try repeated(column,"number-columns-repeated"), width = try dimension(column,family:"table-column",name:"column-width")
            guard n <= options.limits.maxTableCells - widths.count else { throw SlideError.limitExceeded(detail: "ODP table列数") }
            if let trace { trace.tables[ObjectIdentifier(node), default: .init()].columns += Array(repeating: column, count: n) }
            widths += Array(repeating:width,count:n); columnStyles += Array(repeating:column.odf(ODF.table,"default-cell-style-name"),count:n)
        }
        let rowNodes = node.children.flatMap { child -> [MarkupNode] in
            if child.namespace == ODF.table, child.name == "table-row" { return [child] }
            if child.namespace == ODF.table, ["table-header-rows","table-rows","table-row-group"].contains(child.name) { return child.descendants("table-row",ns:ODF.table) }
            return []
        }
        for row in rowNodes {
            var cells: [TableCell] = [], sources: [ODPTrace.Cell] = []
            for cell in row.children where cell.namespace == ODF.table && ["table-cell","covered-table-cell"].contains(cell.name) {
                let repeatCount = try repeated(cell,"number-columns-repeated")
                guard repeatCount <= options.limits.maxTableCells - cells.count else { throw SlideError.limitExceeded(detail: "ODP tableセル数") }
                var value = TableCell(); value.isMergeContinuation = cell.name == "covered-table-cell"
                let style = cell.odf(ODF.table,"style-name") ?? row.odf(ODF.table,"default-cell-style-name") ?? (columnStyles.indices.contains(cells.count) ? columnStyles[cells.count] : nil)
                try format(&value, cell, style)
                for (key,isRow) in [("number-rows-spanned",true),("number-columns-spanned",false)] {
                    if let raw = cell.odf(ODF.table,key) { guard let n = Int(raw), n > 0, n <= options.limits.maxTableCells else { throw SlideError.corruptedContainer(detail: "ODP table span") }; if isRow { value.rowSpan = n } else { value.columnSpan = n } }
                }
                value.formula = cell.odf(ODF.table,"formula")
                if let type = cell.odf(ODF.office,"value-type") {
                    let attr = ["float":"value", "percentage":"value", "currency":"value", "boolean":"boolean-value", "date":"date-value", "time":"time-value", "string":"string-value"][type]
                    value.value = .init(type:type,lexicalValue:attr.flatMap { cell.odf(ODF.office,$0) },currency:cell.odf(ODF.office,"currency"))
                    if attr == nil { warn(cell,"未知のセル型を字句値として保持します") }
                    else if !["string","void"].contains(type), value.value?.lexicalValue == nil { warn(cell,"型付きセルのキャッシュがありません") }
                }
                if value.formula != nil { warn(cell,"式とキャッシュを読みます。式は再計算しません",code:.uninterpretedFormatting,feature:"TBL-010") }
                let projectedBytes=value.text.plainText.utf8.count,remainingText=min(options.limits.maxPartBytes,options.limits.maxExpandedBytes)-textBytes
                guard projectedBytes == 0 || repeatCount-1 <= remainingText/projectedBytes else { throw SlideError.limitExceeded(detail: "ODP反復セル文字の展開予算") }
                textBytes += projectedBytes*(repeatCount-1)
                cells += Array(repeating:value,count:repeatCount); if trace != nil { sources += Array(repeating:.init(node:cell,style:style),count:repeatCount) }
            }
            let n = try repeated(row,"number-rows-repeated")
            guard !cells.isEmpty, n <= (options.limits.maxTableCells - tableCells) / cells.count else { throw SlideError.limitExceeded(detail: "ODP table反復展開予算") }
            tableCells += n * cells.count
            let h = try dimension(row,family:"table-row",name:"row-height")
            let projectedBytes=cells.reduce(0) { $0+$1.text.plainText.utf8.count },remainingText=min(options.limits.maxPartBytes,options.limits.maxExpandedBytes)-textBytes
            guard projectedBytes == 0 || n-1 <= remainingText/projectedBytes else { throw SlideError.limitExceeded(detail: "ODP反復行文字の展開予算") }
            textBytes += projectedBytes*(n-1)
            if let trace { trace.tables[ObjectIdentifier(node), default: .init()].rows += Array(repeating: .init(node: row, cells: sources), count: n) }
            rows += Array(repeating:cells,count:n); heights += Array(repeating:h,count:n)
        }
        guard let first = rows.first, rows.allSatisfy({ $0.count == first.count }) else { throw SlideError.corruptedContainer(detail: "空または非矩形ODP table") }
        if widths.isEmpty { widths = Array(repeating:0,count:first.count); warn(node,"列幅を解決できない表を0幅として投影します",code:.uninterpretedFormatting) }
        guard widths.count == first.count else { throw SlideError.corruptedContainer(detail: "ODP table列宣言とセル数が不一致") }
        var result = Table(columnWidths:widths,rowHeights:heights,rows:rows,styleID:node.odf(ODF.table,"style-name"))
        for (name,key) in [("first-row","firstRow"),("last-row","lastRow"),("first-column","firstCol"),("last-column","lastCol"),("banding-rows","bandRow"),("banding-columns","bandCol")] where flag(node.odf(ODF.table,"use-\(name)-styles")) == true { result.styleFlags.insert(key) }
        return result
    }
    /// セルの書式。名前つきスタイルと同じ値は、直接の指定とみなさない。
    private func format(_ value: inout TableCell, _ cell: MarkupNode, _ style: String?) throws {
        let base = resolves ? ODPProperties() : styles.inherited(style, family: "table-cell", part: part, includesDefault: false, includesOwn: false)
        let all = styles.inherited(style, family: "table-cell", part: part), own = resolves ? all : styles.own(style, family: "table-cell", part: part).removing(base)
        value.text.paragraphs = try paragraphs(cell, depth: 0, list: nil, isOutline: false, base: { _ in base })
        value.fill = try fill(own, all, node: cell)
        if value.fill == nil, let raw = own["fo:background-color"] { value.fill = raw == "transparent" ? Fill.none : .solid(try color(raw)) }
        var box = TextBody(); try self.box(own, all, into: &box)
        value.insets = box.insets; value.verticalAlignment = box.verticalAlignment; value.textDirection = box.direction == .horizontal ? nil : box.direction
        let borders = try [("top",NativeDetails.TableCellBorder.Edge.top),("left",.left),("bottom",.bottom),("right",.right)].compactMap { name, edge -> NativeDetails.TableCellBorder? in
            guard let raw = own["fo:border-\(name)"] ?? own["fo:border"], let stroke = try border(raw) else { return nil }
            return .init(edge: edge, stroke: stroke == .none ? nil : stroke, isExplicitlyNone: stroke == .none)
        }
        value.borders = borders.isEmpty ? nil : borders
        if ["style:diagonal-bl-tr","style:diagonal-tl-br"].contains(where: { own[$0].map { $0 != "none" } ?? false }) { warn(cell, "セルの斜めの罫線は読みません", feature: "TBL-004") }
        let level = NativeDetails.TextStyleLevel(paragraph: try paragraphStyle(own), text: try textStyle(own, node: cell))
        if level != .init() { value.text.listStyle = .init(levels: [0: level]) }
    }
}
struct ODPConnection { let target: String; let site: Int? }

/// 値と、それを読んだ元の要素の対応。
final class ODPTrace {
    struct Run { var chain: [MarkupNode]; var content: [MarkupNode.Content]; var ruby: MarkupNode? }
    /// 要素のIDから、描画要素を引く。
    var elements: [String: MarkupNode] = [:]
    var order: [MarkupNode] = []
    /// 文字を入れる要素から、段落を引く。
    var paragraphs: [ObjectIdentifier: [MarkupNode]] = [:]
    var runs: [ObjectIdentifier: [Run]] = [:]
    /// モデルに入らない内容を持つ段落。
    var unknown: Set<ObjectIdentifier> = []
    /// 表の行と列。反復は同じ要素を指す。
    struct Table { var columns: [MarkupNode] = []; var rows: [Row] = [] }
    struct Row { var node: MarkupNode; var cells: [Cell] }
    struct Cell { var node: MarkupNode; var style: String? }
    var tables: [ObjectIdentifier: Table] = [:]
}
