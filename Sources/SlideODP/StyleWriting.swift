import Foundation
import SlideCore

/// ひとつの文書を書く間に使う資源・書式・警告。
final class ODPWritingContext {
    let presentation: Presentation
    var warnings = WarningCollector()
    /// content.xmlの自動スタイルと、styles.xmlの共通の定義。
    var automatic = ODFStyles()
    let common = ODFStyles()
    var palette: Palette
    var theme: Theme
    var parts: [String: Data] = [:]
    var types: [String: String] = [:]
    var existingParts: Set<String> = []
    var slideID: String?
    /// リンク先になるスライドの名前。
    var pageNames: [String: String] = [:]
    /// リンク先として実際に使ったスライド。
    var usedPages: Set<String> = []
    /// 接続線から参照される要素の名前。
    var shapeIDs: [String: String] = [:]
    var nextShape = 0
    /// 既存の文書の要素が、すでに持っている名前。
    var identifiers: [String: String] = [:]
    /// 新しい名前が、既存の文書で使われているか。
    var isTaken: (String) -> Bool = { _ in false }
    /// 既存の文書へ足すノートの、親の書式。
    var notesStyle: String?
    var connectionTargets: [String: Element] = [:]
    private var assets: [Data: String] = [:]
    private var objects = 0

    init(_ presentation: Presentation) { self.presentation = presentation; theme = presentation.theme; palette = .init(theme: presentation.theme) }

    func lose(_ feature: FeatureID, _ message: String, element: String = "", substituted: Bool = false) {
        warnings.add(substituted ? .substitutedContent : .droppedContent, part: "content.xml", element: element, message: message, feature: feature, slideID: slideID, elementID: element.isEmpty ? nil : element)
    }
    func note(_ message: String, feature: FeatureID, element: String = "") {
        warnings.add(.rewrittenContent, part: "content.xml", element: element, message: message, feature: feature, slideID: slideID, elementID: element.isEmpty ? nil : element)
    }

    // MARK: 資源

    /// 資源を格納し、参照に使う位置を返す。原本のパーツはそのまま参照する。
    func reference(_ asset: Asset, folder: String = "Pictures") throws -> String {
        if let path = asset.partPath {
            guard existingParts.contains(path) else { throw SlideError.missingPart(path) }
            return Self.escaped(path)
        }
        if case .external(let url) = asset.location { return url.absoluteString }
        let data = try presentation.data(for: asset)
        if let known = assets[data] { return known }
        let ext = Self.fileExtension(asset.contentType); var index = assets.count + 1, path: String
        repeat { path = "\(folder)/swiftslides\(index).\(ext)"; index += 1 } while parts[path] != nil || existingParts.contains(path)
        parts[path] = data; types[path] = asset.contentType; assets[data] = path
        return path
    }
    private static func fileExtension(_ type: String) -> String {
        ["image/jpeg": "jpg", "image/svg+xml": "svg", "image/x-emf": "emf", "image/x-wmf": "wmf", "audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/x-m4a": "m4a", "audio/wav": "wav", "audio/x-wav": "wav",
         "video/quicktime": "mov", "video/x-msvideo": "avi"][type] ?? {
            let name = type.split(separator: "/").last.map(String.init) ?? "bin"
            return !name.isEmpty && name.count <= 8 && name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? name : "bin"
        }()
    }
    static func escaped(_ path: String) -> String { path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path }
    /// 埋め込みオブジェクトを格納し、その位置を返す。
    func object(_ root: ODFNode, type: String) -> String {
        var name: String
        repeat { objects += 1; name = "Object \(objects)" } while existingParts.contains("\(name)/content.xml") || parts["\(name)/content.xml"] != nil
        // 中の文書は本体の定義を参照できないので、使う定義を写す。
        let definitions = common.definitions(usedBy: root)
        if !definitions.isEmpty {
            parts["\(name)/styles.xml"] = ODFNode("office:document-styles", ["office:version": "1.3"], [ODFNode("office:styles", [:], definitions)]).document; types["\(name)/styles.xml"] = "text/xml"
        }
        parts["\(name)/content.xml"] = root.document; types["\(name)/content.xml"] = "text/xml"; types["\(name)/"] = type
        return "./\(name)"
    }

    // MARK: 色と塗り

    func color(_ value: Color) throws -> (hex: String, alpha: Double) {
        guard let c = palette.resolve(value) else { throw SlideError.invalidModel("色を決められません") }
        if !value.isPlainRGB { warnings.add(.rewrittenContent, part: "content.xml", element: "color", message: "テーマの色と色の変換を、RGBの値にします", feature: "PNT-002", slideID: slideID) }
        func byte(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return (String(format: "#%02x%02x%02x", byte(c.red), byte(c.green), byte(c.blue)), max(0, min(1, c.alpha)))
    }
    private func stops(_ gradient: GradientFill) throws -> [(position: Double, hex: String, alpha: Double)] {
        guard gradient.stops.count >= 2, gradient.stops.allSatisfy({ (0...1).contains($0.position) }) else { throw SlideError.invalidModel("グラデーションには、0〜1の位置の色が2つ以上必要です") }
        return try gradient.stops.sorted { $0.position < $1.position }.map { let c = try color($0.color); return ($0.position, c.hex, c.alpha) }
    }
    /// 塗りの属性。ほかの場所に置く定義は`common`へ登録する。
    func fill(_ value: Fill?, element: String) throws -> [String: String] {
        switch value {
        case nil: return [:]
        case Optional.some(.none), .group: return ["draw:fill": "none"]
        case .solid(let color):
            let c = try self.color(color); var result = ["draw:fill": "solid", "draw:fill-color": c.hex]
            if c.alpha < 1 { result["draw:opacity"] = try ODFValue.percent(c.alpha) }
            return result
        case .gradient(let gradient):
            var stops = try stops(gradient), shape: [String: String]
            switch gradient.kind {
            case .linear(let angle, _):
                guard angle.isFinite else { throw SlideError.invalidModel("グラデーションの角度が不正です") }
                var turn = (90 - angle).truncatingRemainder(dividingBy: 360); if turn < 0 { turn += 360 }
                shape = ["draw:style": "linear", "draw:angle": try ODFValue.number(turn) + "deg"]
            case .path(let path, let focus):
                // 元は中心から外へ、ODFは外から中心へ並ぶ。
                stops = stops.reversed().map { (1 - $0.position, $0.hex, $0.alpha) }
                shape = ["draw:style": path == .circle ? "radial" : "rectangular", "draw:cx": try ODFValue.percent((focus.left + 1 - focus.right) / 2), "draw:cy": try ODFValue.percent((focus.top + 1 - focus.bottom) / 2), "draw:angle": "0deg"]
                if path == .shape { lose("PNT-004", "図形に沿うグラデーションを、長方形のグラデーションにします", element: element, substituted: true) }
            }
            shape["draw:border"] = "0%"
            var node = ODFNode("draw:gradient", shape.merging(["draw:start-color": stops.first!.hex, "draw:end-color": stops.last!.hex, "draw:start-intensity": "100%", "draw:end-intensity": "100%"]) { $1 })
            node.children = try stops.map { ODFNode("loext:gradient-stop", ["svg:offset": try ODFValue.number($0.position), "loext:color-type": "rgb", "loext:color-value": $0.hex]) }
            var result = ["draw:fill": "gradient", "draw:fill-gradient-name": common.name(node, prefix: "Gradient", attribute: "draw:name")]
            if Set(stops.map(\.alpha)).count > 1 {
                var opacity = ODFNode("draw:opacity", shape.merging(["draw:start": try ODFValue.percent(stops.first!.alpha), "draw:end": try ODFValue.percent(stops.last!.alpha)]) { $1 })
                opacity.children = try stops.map { ODFNode("loext:opacity-stop", ["svg:offset": try ODFValue.number($0.position), "svg:stop-opacity": try ODFValue.number($0.alpha)]) }
                result["draw:opacity-name"] = common.name(opacity, prefix: "Transparency", attribute: "draw:name")
            } else if stops[0].alpha < 1 { result["draw:opacity"] = try ODFValue.percent(stops[0].alpha) }
            return result
        case .pattern(let pattern):
            lose("PNT-005", "模様の塗りを、前景と背景を混ぜた単色にします", element: element, substituted: true)
            guard let a = palette.resolve(pattern.foreground), let b = palette.resolve(pattern.background) else { throw SlideError.invalidModel("色を決められません") }
            return ["draw:fill": "solid", "draw:fill-color": try color(.rgb(String(format: "%02X%02X%02X", Int((a.red + b.red) * 127.5), Int((a.green + b.green) * 127.5), Int((a.blue + b.blue) * 127.5)))).hex]
        case .image(let image):
            let node = ODFNode("draw:fill-image", ["xlink:href": try reference(image.image.asset), "xlink:type": "simple", "xlink:show": "embed", "xlink:actuate": "onLoad"])
            var result = ["draw:fill": "bitmap", "draw:fill-image-name": common.name(node, prefix: "FillImage", attribute: "draw:name")]
            if let opacity = image.image.adjustments.opacity { result["draw:opacity"] = try ODFValue.percent(opacity) }
            var rest = image.image.adjustments; rest.opacity = nil
            switch image.mode {
            case .stretch(let insets):
                result["style:repeat"] = "stretch"
                if insets != .zero { lose("PNT-006", "画像の塗りの、引き伸ばす範囲は残りません", element: element, substituted: true) }
            case .tile(let x, let y, let offset):
                result["style:repeat"] = "repeat"; result["draw:fill-image-ref-point"] = "top-left"
                if let size = try physicalSize(image.image) { result["draw:fill-image-width"] = try ODFValue.points(size.width * x); result["draw:fill-image-height"] = try ODFValue.points(size.height * y) }
                if offset != .init(x: 0, y: 0) { lose("PNT-006", "並べる画像の開始位置は残りません", element: element, substituted: true) }
            }
            if image.image.crop != .zero || rest != .init() { lose("PNT-006", "塗りに使う画像の切り抜きと色の調整は残りません", element: element, substituted: true) }
            return result
        }
    }
    /// 画素密度から決まる画像の大きさ。密度がなければ96dpi。
    func physicalSize(_ image: Image) throws -> Size? {
        let data = try presentation.data(for: image.asset)
        guard let pixels = ImageFormat.detect(data)?.pixelSize(data) else { return nil }
        let density = ODPImageDensity.read(data) ?? (96, 96)
        return .init(width: Double(pixels.0) * 72 / density.0, height: Double(pixels.1) * 72 / density.1)
    }
    func stroke(_ value: Stroke?, element: String) throws -> [String: String] {
        guard let value else { return [:] }
        var line: Color?
        switch value.fill {
        case .none, .group: return ["draw:stroke": "none"]
        case .solid(let color): line = color
        case .gradient(let gradient): line = gradient.stops.first?.color
        case .pattern(let pattern): line = pattern.foreground
        case .image: break
        }
        if case .solid = value.fill {} else { lose("PNT-007", "単色でない線を、単色にします", element: element, substituted: true) }
        let c = try color(line ?? .black), width = value.width ?? 0.75
        guard width >= 0 else { throw SlideError.invalidModel("線の太さが不正です") }
        var result = ["draw:stroke": "solid", "svg:stroke-color": c.hex, "svg:stroke-width": try ODFValue.points(width)]
        if c.alpha < 1 { result["svg:stroke-opacity"] = try ODFValue.percent(c.alpha) }
        if let dash = ODFDash.lengths[value.dash] {
            func percent(_ n: Double) -> String { "\(Int(n * 100))%" }
            var node = ODFNode("draw:stroke-dash", ["draw:style": value.cap == .round ? "round" : "rect", "draw:dots1": "1", "draw:dots1-length": percent(dash.long), "draw:distance": percent(dash.gap)])
            if dash.dots > 0 { node["draw:dots2"] = "\(dash.dots)"; node["draw:dots2-length"] = "100%" }
            result["draw:stroke"] = "dash"; result["draw:stroke-dash"] = common.name(node, prefix: "Dash", attribute: "draw:name")
        }
        if let cap = value.cap { result["svg:stroke-linecap"] = ["flat": "butt", "round": "round", "square": "square"][cap.rawValue] }
        switch value.join { case nil: break; case .round: result["draw:stroke-linejoin"] = "round"; case .bevel: result["draw:stroke-linejoin"] = "bevel"; case .miter: result["draw:stroke-linejoin"] = "miter" }
        for (key, arrow) in [("start", value.startArrow), ("end", value.endArrow)] {
            guard let marker = ODFMarker.definitions[arrow] else { continue }
            var node = ODFNode("draw:marker", ["svg:viewBox": marker.box, "svg:d": marker.path]); node["draw:display-name"] = "SwiftSlides \(arrow.rawValue)"
            result["draw:marker-\(key)"] = common.name(node, prefix: "Marker\(arrow.rawValue)", attribute: "draw:name")
            result["draw:marker-\(key)-width"] = try ODFValue.points(max(2, width) * 3); result["draw:marker-\(key)-center"] = arrow == .oval || arrow == .diamond ? "true" : "false"
        }
        return result
    }
    func effects(_ value: Effects?, element: String) throws -> [String: String] {
        guard let value else { return [:] }
        var result = ["draw:shadow": "hidden"]
        if let shadow = value.shadow {
            let c = try color(shadow.color), a = shadow.angle * .pi / 180
            result = ["draw:shadow": "visible", "draw:shadow-color": c.hex, "draw:shadow-opacity": try ODFValue.percent(c.alpha), "draw:shadow-offset-x": try ODFValue.points(shadow.distance * cos(a)),
                      "draw:shadow-offset-y": try ODFValue.points(shadow.distance * sin(a)), "loext:shadow-blur": try ODFValue.points(shadow.blurRadius)]
            if shadow.scaleX != 1 || shadow.scaleY != 1 { lose("PNT-009", "影の拡大は残りません", element: element, substituted: true) }
        }
        if let glow = value.glow {
            let c = try color(glow.color)
            result["loext:glow-radius"] = try ODFValue.points(glow.radius); result["loext:glow-color"] = c.hex; result["loext:glow-transparency"] = try ODFValue.percent(1 - c.alpha)
        }
        if let radius = value.softEdgeRadius { result["loext:softedge-radius"] = try ODFValue.points(radius) }
        if value.innerShadow != nil { lose("PNT-009", "内側の影は残りません", element: element) }
        if value.reflection != nil { lose("PNT-010", "反射は残りません", element: element) }
        if value.blurRadius != nil { lose("PNT-011", "ぼかしは残りません", element: element) }
        return result
    }

    // MARK: 文字

    private func family(_ name: String?) -> String? {
        guard let name else { return nil }
        guard name.hasPrefix("+") else { return name }
        let font = name.hasPrefix("+mj") ? theme.titleFont : theme.bodyFont
        return name.hasSuffix("-ea") ? font.eastAsianFamily : name.hasSuffix("-cs") ? font.complexScriptFamily : font.family
    }
    private func quoted(_ name: String) -> String { name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } ? name : "'\(name.replacingOccurrences(of: "'", with: ""))'" }
    func text(_ style: TextStyle, element: String) throws -> [String: String] {
        var result: [String: String] = [:]
        for (key, name) in [("fo:font-family", family(style.font.family)), ("style:font-family-asian", family(style.font.eastAsianFamily)), ("style:font-family-complex", family(style.font.complexScriptFamily))] { result[key] = name.map(quoted) }
        /// 欧文・和文・複雑な文字に同じ値を書く。
        func each(_ name: String, _ value: String) { result["fo:\(name)"] = value; result["style:\(name)-asian"] = value; result["style:\(name)-complex"] = value }
        if let size = style.font.size {
            guard size > 0, size.isFinite else { throw SlideError.invalidModel("文字の大きさが不正です") }
            each("font-size", try ODFValue.points(size))
        }
        if let bold = style.bold { each("font-weight", bold ? "bold" : "normal") }
        if let italic = style.italic { each("font-style", italic ? "italic" : "normal") }
        switch style.fill {
        case nil: break
        case .solid(let color): let c = try self.color(color); result["fo:color"] = c.hex; if c.alpha < 1 { result["loext:opacity"] = try ODFValue.percent(c.alpha) }
        case .some(let fill):
            let replacement: Color
            switch fill { case .gradient(let value): replacement = value.stops.first?.color ?? .black; case .pattern(let value): replacement = value.foreground; default: replacement = .black }
            result["fo:color"] = try color(replacement).hex; if fill == .none { result["loext:opacity"] = "0%" }
            if fill != .none { lose("TXT-007", "単色でない文字の塗りを、単色にします", element: element, substituted: true) }
        }
        if let underline = style.underline { for (key, value) in ODFUnderline.attributes(underline) { result[key] = value } }
        switch style.strikethrough {
        case nil: break
        case .some(.none): result["style:text-line-through-style"] = "none"
        case .single: result["style:text-line-through-style"] = "solid"; result["style:text-line-through-type"] = "single"
        case .double: result["style:text-line-through-style"] = "solid"; result["style:text-line-through-type"] = "double"
        }
        switch style.capitalization {
        case nil: break
        case .all: result["fo:text-transform"] = "uppercase"
        case .small: result["fo:font-variant"] = "small-caps"
        case .some(.none): result["fo:text-transform"] = "none"; result["fo:font-variant"] = "normal"
        }
        if let highlight = style.highlight { result["fo:background-color"] = try color(highlight).hex }
        if let spacing = style.spacing { result["fo:letter-spacing"] = try ODFValue.points(spacing) }
        if let offset = style.baselineOffset { result["style:text-position"] = "\(Int((offset * 100).rounded()))% \(offset == 0 ? 100 : 66)%" }
        if let threshold = style.kerningThreshold { result["style:letter-kerning"] = threshold > 0 ? "true" : "false" }
        if let language = style.language {
            let parts = language.split(separator: "-").map(String.init)
            if let code = parts.first {
                let suffix = ["ja", "zh", "ko"].contains(code) ? "-asian" : "", prefix = suffix.isEmpty ? "fo" : "style"
                result["\(prefix):language\(suffix)"] = code; if parts.count > 1 { result["\(prefix):country\(suffix)"] = parts.last! }
            }
        }
        if let outline = style.outline {
            result["style:text-outline"] = outline.fill == .none ? "false" : "true"
            if outline.fill != .none { lose("TXT-007", "文字の輪郭の色と太さは残りません", element: element, substituted: true) }
        }
        if let effects = style.effects, effects != .none { lose("TXT-007", "文字の効果は残りません", element: element) }
        return result
    }
    /// 段落の属性。箇条書きの余白は、箇条書きの書式の側に書く。
    func paragraph(_ style: ParagraphStyle, fontSize: Double, inList: Bool, element: String) throws -> ODFNode {
        var node = ODFNode("style:paragraph-properties")
        if let alignment = style.alignment { node["fo:text-align"] = [TextAlignment.left: "start", .center: "center", .right: "end", .justified: "justify"][alignment] }
        func margin(_ value: TextSpacing) throws -> String {
            switch value {
            case .points(let n): return try ODFValue.points(n)
            case .percentage(let n): note("割合の段落間隔を、ポイントの値にします", feature: "TXT-009", element: element); return try ODFValue.points(n * fontSize * 1.2)
            }
        }
        if let value = style.lineSpacing { switch value { case .points(let n): node["fo:line-height"] = try ODFValue.points(n); case .percentage(let n): node["fo:line-height"] = try ODFValue.percent(n) } }
        node["fo:margin-top"] = try style.spaceBefore.map(margin); node["fo:margin-bottom"] = try style.spaceAfter.map(margin)
        if !inList { node["fo:margin-left"] = try style.leftMargin.map(ODFValue.points); node["fo:text-indent"] = try style.indent.map(ODFValue.points) }
        if let tabs = style.tabStops {
            node.children = [ODFNode("style:tab-stops", [:], try tabs.map { tab in
                ODFNode("style:tab-stop", ["style:position": try ODFValue.points(tab.position), "style:type": tab.alignment == .decimal ? "char" : tab.alignment.rawValue, "style:char": tab.alignment == .decimal ? "." : nil])
            })]
        }
        return node
    }
}
extension Color { var isPlainRGB: Bool { if case .rgb = self { true } else if case .value(let v) = self, case .sRGB = v.base { v.transforms.allSatisfy { $0.name == "alpha" } } else { false } } }

/// 破線の、線幅を単位とした長さ。
enum ODFDash {
    static let lengths: [Stroke.Dash: (long: Double, dots: Int, gap: Double)] = [.dot: (1, 0, 3), .dash: (4, 0, 3), .lgDash: (8, 0, 3), .dashDot: (4, 1, 3), .lgDashDot: (8, 1, 3), .lgDashDotDot: (8, 2, 3),
        .sysDash: (3, 0, 1), .sysDot: (1, 0, 1), .sysDashDot: (3, 1, 1), .sysDashDotDot: (3, 2, 1)]
    static func nearest(long: Double, dots: Int, gap: Double) -> Stroke.Dash {
        lengths.min { a, b in
            func distance(_ v: (long: Double, dots: Int, gap: Double)) -> Double { abs(v.long - long) + abs(v.gap - gap) + Double(abs(v.dots - min(dots, 2))) * 10 }
            let x = distance(a.value), y = distance(b.value); return x == y ? a.key.rawValue < b.key.rawValue : x < y
        }!.key
    }
}
enum ODFMarker {
    static let definitions: [Arrowhead: (box: String, path: String)] = [.triangle: ("0 0 300 300", "M150 0l150 300h-300z"), .stealth: ("0 0 300 300", "M150 0l150 300-150-100-150 100z"), .diamond: ("0 0 300 300", "M150 0l150 150-150 150-150-150z"),
        .oval: ("0 0 300 300", "M300 150c0 83-67 150-150 150s-150-67-150-150 67-150 150-150 150 67 150 150z"), .arrow: ("0 0 300 300", "M150 0l150 270-60 30-90-165-90 165-60-30z")]
    static func arrow(name: String, path: String?) -> Arrowhead {
        if let path, let known = definitions.first(where: { $0.value.path == path }) { return known.key }
        let name = name.lowercased()
        for (word, value) in [("stealth", Arrowhead.stealth), ("diamond", .diamond), ("square", .diamond), ("oval", .oval), ("circle", .oval), ("open", .arrow), ("line", .arrow)] where name.contains(word) { return value }
        return .triangle
    }
}
enum ODFUnderline {
    private static let names: [String: (style: String, type: String, width: String)] = ["sng": ("solid", "single", "auto"), "dbl": ("solid", "double", "auto"), "heavy": ("solid", "single", "bold"), "dotted": ("dotted", "single", "auto"), "dottedHeavy": ("dotted", "single", "bold"),
        "dash": ("dash", "single", "auto"), "dashHeavy": ("dash", "single", "bold"), "dashLong": ("long-dash", "single", "auto"), "dashLongHeavy": ("long-dash", "single", "bold"), "dotDash": ("dot-dash", "single", "auto"), "dotDashHeavy": ("dot-dash", "single", "bold"),
        "dotDotDash": ("dot-dot-dash", "single", "auto"), "dotDotDashHeavy": ("dot-dot-dash", "single", "bold"), "wavy": ("wave", "single", "auto"), "wavyHeavy": ("wave", "single", "bold"), "wavyDbl": ("wave", "double", "auto")]
    static func attributes(_ value: Underline) -> [String: String] {
        if value == .none { return ["style:text-underline-style": "none"] }
        let v = names[value.rawValue] ?? names["sng"]!
        var result = ["style:text-underline-style": v.style, "style:text-underline-type": v.type, "style:text-underline-width": v.width, "style:text-underline-color": "font-color"]
        if value.rawValue == "words" { result["style:text-underline-mode"] = "skip-white-space" }
        return result
    }
    static func name(style: String, type: String?, width: String?) -> String {
        if style == "none" { return "none" }
        let type = type ?? "single", width = width == "bold" || width == "thick" ? "bold" : "auto"
        return names.first { $0.value == (style, type, width) }?.key ?? names.first { $0.value == (style, "single", "auto") }?.key ?? "sng"
    }
}
/// PNGのpHYsとJPEGのJFIFが持つ画素密度（1インチあたり）。
enum ODPImageDensity {
    static func read(_ data: Data) -> (Double, Double)? {
        let b = [UInt8](data.prefix(4096))
        func big(_ i: Int, _ n: Int) -> Int { b[i..<i + n].reduce(0) { $0 << 8 | Int($1) } }
        if b.starts(with: [0x89, 0x50, 0x4e, 0x47]) {
            var i = 8
            while i + 21 <= b.count {
                let length = big(i, 4); if b[i + 4..<i + 8].elementsEqual("IDAT".utf8) { return nil }
                if b[i + 4..<i + 8].elementsEqual("pHYs".utf8), length == 9 { let x = big(i + 8, 4), y = big(i + 12, 4); return b[i + 16] == 1 && x > 0 && y > 0 ? (Double(x) * 0.0254, Double(y) * 0.0254) : nil }
                guard length < b.count else { return nil }; i += 12 + length
            }
        } else if b.count > 18, b.starts(with: [0xff, 0xd8, 0xff, 0xe0]), b[6..<10].elementsEqual("JFIF".utf8) {
            let x = Double(big(14, 2)), y = Double(big(16, 2)); guard x > 0, y > 0 else { return nil }
            return b[13] == 1 ? (x, y) : b[13] == 2 ? (x * 2.54, y * 2.54) : nil
        }
        return nil
    }
}
