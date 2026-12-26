import Foundation
import SlideCore

/// ODFの書式を値に戻す。書き出しの逆の対応を持つ。
extension ODPPageParser {
    typealias Stroke = SlideCore.Stroke

    /// 要素が指す書式。図形はgraphic、枠はpresentationのどちらかを使う。
    func styleReference(_ node: MarkupNode) -> (name: String, family: String)? {
        node.odf(ODF.presentation, "style-name").map { ($0, "presentation") } ?? node.odf(ODF.draw, "style-name").map { ($0, "graphic") }
    }
    /// 要素に効く書式。通常は直接の値だけ、見た目を決めるときは継承した値を重ねて返す。
    func graphic(_ node: MarkupNode) -> (values: ODPProperties, all: ODPProperties) {
        guard let (name, family) = styleReference(node) else { let base = styles.inherited(nil, family: "graphic", part: part); return (resolves ? base : .init(), base) }
        let all = styles.inherited(name, family: family, part: part)
        return (resolves ? all : styles.own(name, family: family, part: part), all)
    }

    // MARK: 値

    func color(_ value: String) throws -> Color {
        guard value.count == 7, value.first == "#", value.dropFirst().allSatisfy({ $0.isHexDigit }) else { throw SlideError.corruptedContainer(detail: "不正なODP色") }
        return .rgb(String(value.dropFirst()).uppercased())
    }

    func fraction(_ raw: String?) throws -> Double? {
        guard let raw else { return nil }
        guard raw.hasSuffix("%"), let n = Double(raw.dropLast().trimmingCharacters(in: .whitespaces)), n.isFinite else { throw SlideError.corruptedContainer(detail: "不正なODF割合: \(raw)") }
        return n / 100
    }
    func points(_ raw: String?) throws -> Double? { try raw.map(ODF.length) }
    func flag(_ raw: String?) -> Bool? { raw.flatMap { ["true": true, "1": true, "false": false, "0": false][$0] } }
    private func faded(_ color: Color, _ opacity: Double?) -> Color { opacity.map { $0 < 1 ? color.opacity(max(0, $0)) : color } ?? color }
    private func degrees(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        if let n = Double(raw.replacingOccurrences(of: "deg", with: "")), n.isFinite { return raw.hasSuffix("deg") ? n : n / 10 }
        if raw.hasSuffix("rad"), !raw.hasSuffix("grad"), let n = Double(raw.dropLast(3)) { return n * 180 / .pi }
        if raw.hasSuffix("grad"), let n = Double(raw.dropLast(4)) { return n * 0.9 }
        return nil
    }

    // MARK: 塗りと線

    /// 塗りの値を一つでも直接持つときは、足りない値を継承した書式で補う。
    func fill(_ own: ODPProperties, _ all: ODPProperties, node: MarkupNode) throws -> Fill? {
        guard ["draw:fill", "draw:fill-color", "draw:fill-gradient-name", "draw:fill-image-name", "draw:opacity"].contains(where: { own[$0] != nil }) else { return nil }
        let opacity = all["draw:opacity"].flatMap { try? fraction($0) }
        switch all["draw:fill"] ?? "none" {
        case "none": return own["draw:fill"] == nil ? nil : Fill.none
        case "solid": return .solid(faded(try all["draw:fill-color"].map(color) ?? .rgb("729FCF"), opacity))
        case "gradient":
            guard let definition = styles.definition("gradient", all["draw:fill-gradient-name"]) else { warn(node, "グラデーションの定義がありません", feature: "PNT-004"); return nil }
            return .gradient(try gradient(definition, opacity: styles.definition("opacity", all["draw:opacity-name"]), alpha: opacity))
        case "bitmap":
            guard let definition = styles.definition("fill-image", all["draw:fill-image-name"]), let href = definition["xlink:href"], !href.isEmpty else { warn(node, "塗りの画像の定義がありません", feature: "PNT-006"); return nil }
            var picture = NativeDetails.PictureFill(part: part, image: try reference(href), isTiled: all["style:repeat"] != "stretch" && all["style:repeat"] != "no-repeat")
            if let opacity, opacity < 1 { picture.adjustments = .init(opacity: opacity) }
            if picture.isTiled, let width = all["draw:fill-image-width"], let height = all["draw:fill-image-height"], let path = picture.image?.path, let size = try Self.physicalSize(archive.read(path)) {
                // 割合の大きさは枠に対する値なので、画像の倍率にできない。
                if !width.hasSuffix("%"), !height.hasSuffix("%") {
                    let w = try ODF.length(width), h = try ODF.length(height)
                    if w > 0, abs(w / size.width - 1) > 1e-4 { picture.tileScaleX = (w / size.width * 100_000).rounded() / 100_000 }; if h > 0, abs(h / size.height - 1) > 1e-4 { picture.tileScaleY = (h / size.height * 100_000).rounded() / 100_000 }
                }
            }
            return .picture(picture)
        case let kind: warn(node, "塗りの種類\(kind)は解釈しません", feature: "PNT-005"); return nil
        }
    }
    static func physicalSize(_ data: Data) -> Size? {
        guard let pixels = ImageFormat.detect(data)?.pixelSize(data), pixels.0 > 0, pixels.1 > 0 else { return nil }
        let density = ODPImageDensity.read(data) ?? (96, 96)
        return .init(width: Double(pixels.0) * 72 / density.0, height: Double(pixels.1) * 72 / density.1)
    }
    private func gradient(_ node: ODFNode, opacity: ODFNode?, alpha: Double?) throws -> NativeDetails.GradientFill {
        /// 明るさの指定は、色に掛けた値にする。
        func scaled(_ raw: String?, _ intensity: String?) throws -> Color {
            let value = try raw.map(color) ?? .black
            guard let k = try fraction(intensity), k < 1, case .rgb(let hex) = value, let n = UInt32(hex, radix: 16) else { return value }
            func part(_ shift: UInt32) -> Int { Int((Double((n >> shift) & 255) * k).rounded()) }
            return .rgb(String(format: "%02X%02X%02X", part(16), part(8), part(0)))
        }
        func offset(_ raw: String?) -> Double? { raw.flatMap { $0.hasSuffix("%") ? Double($0.dropLast()).map { $0 / 100 } : Double($0) }.flatMap { (0...1).contains($0) ? $0 : nil } }
        var stops: [(position: Double, color: Color)] = try node.children.filter { $0.name == "loext:gradient-stop" || $0.name == "svg:stop" }.compactMap { stop in
            guard let position = offset(stop["svg:offset"]), let raw = stop["loext:color-value"] ?? stop["svg:stop-color"], raw.hasPrefix("#") else { return nil }
            return (position, try color(raw))
        }
        if stops.count < 2 { stops = [(0, try scaled(node["draw:start-color"], node["draw:start-intensity"])), (1, try scaled(node["draw:end-color"], node["draw:end-intensity"]))] }
        let style = node["draw:style"] ?? "linear", border = try fraction(node["draw:border"]) ?? 0
        if border > 0, border < 1 { stops = stops.map { (style == "axial" ? $0.position * (1 - border) : border + $0.position * (1 - border), $0.color) } }
        if let opacity {
            var alphas = opacity.children.filter { $0.name == "loext:opacity-stop" }.compactMap { stop in offset(stop["svg:offset"]).flatMap { p in offset(stop["svg:stop-opacity"]).map { (p, $0) } } }
            if alphas.count < 2 { alphas = [(0, try fraction(opacity["draw:start"]) ?? 1), (1, try fraction(opacity["draw:end"]) ?? 1)] }
            func value(_ p: Double) -> Double {
                guard let next = alphas.firstIndex(where: { $0.0 >= p }) else { return alphas.last!.1 }; guard next > 0 else { return alphas[0].1 }
                let a = alphas[next - 1], b = alphas[next]; return b.0 > a.0 ? a.1 + (b.1 - a.1) * (p - a.0) / (b.0 - a.0) : b.1
            }
            stops = stops.map { ($0.position, faded($0.color, value($0.position))) }
        } else if let alpha { stops = stops.map { ($0.position, faded($0.color, alpha)) } }
        func round(_ v: Double) -> Double { (v * 100_000).rounded() / 100_000 }
        let angle = degrees(node["draw:angle"]) ?? 0
        if style == "linear" || style == "axial" {
            // 両端へ対称に広がる種類は、中央で折り返す。
            if style == "axial" { stops = stops.reversed().map { ((1 - $0.position) / 2, $0.color) } + stops.dropFirst().map { (0.5 + $0.position / 2, $0.color) } }
            var turn = (90 - angle).truncatingRemainder(dividingBy: 360); if turn < 0 { turn += 360 }
            return .init(stops: stops.map { .init(position: round($0.position), color: $0.color) }, angle: round(turn))
        }
        var result = NativeDetails.GradientFill(stops: stops.reversed().map { .init(position: round(1 - $0.position), color: $0.color) }, path: ["radial", "ellipsoid"].contains(style) ? "circle" : "rect")
        let x = try fraction(node["draw:cx"]) ?? 0.5, y = try fraction(node["draw:cy"]) ?? 0.5
        result.focus = .init(top: round(y), left: round(x), bottom: round(1 - y), right: round(1 - x))
        return result
    }
    func stroke(_ own: ODPProperties, _ all: ODPProperties) throws -> Stroke? {
        guard own.values.keys.contains(where: { $0.hasPrefix(ODF.svg + "|stroke-") || $0.hasPrefix(ODF.draw + "|stroke") || $0.hasPrefix(ODF.draw + "|marker-") }) else { return nil }
        let kind = all["draw:stroke"] ?? "solid"
        if kind == "none" { return own["draw:stroke"] == nil ? nil : Stroke.none }
        var result = Stroke(color: faded(try all["svg:stroke-color"].map(color) ?? .black, try fraction(all["svg:stroke-opacity"])), width: try points(all["svg:stroke-width"]) ?? 0)
        let width = max(result.width ?? 0, 0.01)
        if kind == "dash", let dash = styles.definition("stroke-dash", all["draw:stroke-dash"]) {
            /// 線幅を単位にした長さ。
            func length(_ raw: String?) -> Double? { raw.flatMap { $0.hasSuffix("%") ? Double($0.dropLast()).map { $0 / 100 } : (try? ODF.length($0)).map { $0 / width } } }
            var first = (count: Int(dash["draw:dots1"] ?? "0") ?? 0, length: length(dash["draw:dots1-length"]) ?? 1), second = (count: Int(dash["draw:dots2"] ?? "0") ?? 0, length: length(dash["draw:dots2-length"]) ?? 1)
            if first.count == 0 || second.count > 0 && second.length > first.length { swap(&first, &second) }
            result.dash = ODFDash.nearest(long: first.count > 1 && second.count == 0 ? first.length : max(first.length, 1), dots: second.count, gap: length(dash["draw:distance"]) ?? 1)
        }
        result.cap = all["svg:stroke-linecap"].flatMap { ["butt": .flat, "round": .round, "square": .square][$0] }
        result.join = all["draw:stroke-linejoin"].flatMap { ["round": .round, "bevel": .bevel, "miter": .miter(limit: nil)][$0] }
        func arrow(_ key: String) -> Arrowhead {
            guard let name = all["draw:marker-\(key)"], !name.isEmpty else { return .none }
            let definition = styles.definition("marker", name); return ODFMarker.arrow(name: definition?["draw:display-name"] ?? name, path: definition?["svg:d"])
        }
        result.startArrow = arrow("start"); result.endArrow = arrow("end")
        return result
    }
    func effects(_ own: ODPProperties, _ all: ODPProperties) throws -> NativeDetails.ElementEffects? {
        let keys = ["draw:shadow", "loext:glow-radius", "loext:softedge-radius"]
        guard keys.contains(where: { own[$0] != nil }) || own["draw:shadow-color"] != nil else { return nil }
        var result: [NativeDetails.VisualEffect] = []
        func effect(_ kind: NativeDetails.DrawingEffect.Kind, _ radius: Double, _ colors: [Color] = []) throws -> NativeDetails.VisualEffect { .drawing(.init(kind: kind, values: ["rad": radius], colors: colors, source: try SourceXMLNode(ODFNode("style:graphic-properties").markup))) }
        if all["draw:shadow"] == "visible" {
            let x = try points(all["draw:shadow-offset-x"]) ?? 8.504, y = try points(all["draw:shadow-offset-y"]) ?? 8.504
            var angle = atan2(y, x) * 180 / .pi; if angle < 0 { angle += 360 }
            func round(_ v: Double, _ unit: Double) -> Double { (v * unit).rounded() / unit }
            result.append(.outerShadow(.init(blurRadius: try points(all["loext:shadow-blur"]) ?? 0, distance: round((x * x + y * y).squareRoot(), 1000), direction: round(angle, 100), color: faded(try all["draw:shadow-color"].map(color) ?? .rgb("808080"), try fraction(all["draw:shadow-opacity"])))))
        }
        if let radius = try points(all["loext:glow-radius"]), radius > 0 { result.append(try effect(.glow, radius, [faded(try all["loext:glow-color"].map(color) ?? .black, try fraction(all["loext:glow-transparency"]).map { 1 - $0 })])) }
        if let radius = try points(all["loext:softedge-radius"]), radius > 0 { result.append(try effect(.softEdge, radius)) }
        return .init(direct: result)
    }

    // MARK: 文字と段落

    func textStyle(_ p: ODPProperties, node: MarkupNode) throws -> TextStyle {
        var result = TextStyle()
        func family(_ suffix: String) -> String? {
            let direct = suffix.isEmpty ? p["fo:font-family"] : p["style:font-family\(suffix)"]
            return direct.map(ODPStyleIndex.unquoted) ?? p["style:font-name\(suffix)"].flatMap { styles.font($0) ?? $0 }
        }
        result.font = .init(family: family(""), eastAsianFamily: family("-asian"), complexScriptFamily: family("-complex"))
        if let size = p["fo:font-size"] {
            if size.hasSuffix("%") { warn(node, "相対font-sizeは未解決です", code: .uninterpretedFormatting) }
            else { let points = try ODF.length(size); guard points > 0 else { throw SlideError.corruptedContainer(detail: "不正なODP文字サイズ") }; result.font.size = points }
        }
        if let value = p["fo:font-weight"] { result.bold = value == "bold" ? true : value == "normal" ? false : Int(value).map { $0 >= 600 } }
        if let value = p["fo:font-style"] { result.italic = ["italic": true, "oblique": true, "normal": false][value] }
        if let value = p["fo:color"], p["style:use-window-font-color"] != "true" { result.color = faded(try color(value), try fraction(p["loext:opacity"])) }
        func language(_ prefix: String, _ suffix: String) -> String? {
            guard let code = p["\(prefix):language\(suffix)"], !code.isEmpty, !["none", "zxx"].contains(code) else { return nil }
            return p["\(prefix):country\(suffix)"].flatMap { $0.isEmpty || $0 == "none" ? nil : "\(code)-\($0)" } ?? code
        }
        result.language = language("fo", "") ?? language("style", "-asian")
        // 細かい指定は、書き出しで使う名前へそろえる。
        var underline = p["style:text-underline-style"]
        if let style = underline { underline = p["style:text-underline-mode"] == "skip-white-space" && style != "none" ? "words" : ODFUnderline.name(style: style, type: p["style:text-underline-type"], width: p["style:text-underline-width"]) }
        var strike = p["style:text-line-through-style"]
        if strike != nil, strike != "none" { strike = p["style:text-line-through-type"] == "double" ? "dblStrike" : "sngStrike" }
        var caps = p["fo:text-transform"]
        if caps == nil || caps == "none", let variant = p["fo:font-variant"] { caps = variant == "normal" ? caps ?? "none" : variant }
        let position = p["style:text-position"]?.split(separator: " ").first.map(String.init)
        let highlight = p["fo:background-color"].flatMap { $0 == "transparent" ? nil : try? color($0) }
        let hollow = flag(p["style:text-outline"])
        let spacing = try p["fo:letter-spacing"].flatMap { $0 == "normal" ? 0 : try ODF.length($0) }
        let baseline = position.flatMap { $0.hasSuffix("%") ? Double($0.dropLast()).map { $0 / 100 } : nil }, script = position.flatMap { ["super", "sub"].contains($0) ? $0 : nil }
        let kerning = flag(p["style:letter-kerning"]).map { $0 ? 1.0 : 0 }
        if [underline, strike, caps, script].contains(where: { $0 != nil }) || highlight != nil || hollow != nil || spacing != nil || baseline != nil || kerning != nil {
            result.appearance = .init(spacing: spacing, baseline: baseline, script: script, capitalization: caps, strike: strike, underlineStyle: underline, kerning: kerning, outline: hollow == true ? Stroke() : nil, outlineIsNone: hollow == false ? true : nil, highlight: highlight)
        }
        return result
    }
    func paragraphStyle(_ p: ODPProperties) throws -> ParagraphStyle {
        var result = ParagraphStyle()
        if let align = p["fo:text-align"] { result.alignment = ["left": .left, "start": .left, "center": .center, "right": .right, "end": .right, "justify": .justified][align] }
        func spacing(_ raw: String?) throws -> TextSpacing? {
            guard let raw, raw != "normal" else { return nil }
            return raw.hasSuffix("%") ? try fraction(raw).map(TextSpacing.percentage) : .points(try ODF.length(raw))
        }
        result.lineSpacing = try spacing(p["fo:line-height"]); result.spaceBefore = try spacing(p["fo:margin-top"]); result.spaceAfter = try spacing(p["fo:margin-bottom"])
        if let raw = p["fo:margin-left"], !raw.hasSuffix("%") { result.leftMargin = try ODF.length(raw) }
        if let raw = p["fo:text-indent"], !raw.hasSuffix("%") { result.indent = try ODF.length(raw) }
        if let tabs = p.children["tab-stops"]?.children, !tabs.isEmpty {
            result.tabStops = try tabs.map { TabStop(try points($0["style:position"]) ?? 0, alignment: ["center": .center, "right": .right, "char": .decimal][$0["style:type"] ?? ""] ?? .left) }
        }
        return result
    }
    /// 箇条書きの一段の記号と余白。
    func listLevel(_ list: ODFNode?, _ index: Int, node: MarkupNode) throws -> (bullet: Bullet, margin: Double, hanging: Double)? {
        guard let level = list?.children.first(where: { $0.name.hasPrefix("text:list-level-style-") && $0["text:level"] == "\(index + 1)" }) else { return nil }
        var margin = 0.0, hanging = 0.0
        if let p = level.child("style:list-level-properties") {
            if let label = p.child("style:list-level-label-alignment") { margin = try points(label["fo:margin-left"]) ?? 0; hanging = -(try points(label["fo:text-indent"]) ?? 0) }
            else { hanging = try points(p["text:min-label-width"]) ?? 0; margin = (try points(p["text:space-before"]) ?? 0) + hanging }
        }
        let bullet: Bullet
        switch level.name {
        case "text:list-level-style-bullet": bullet = level["text:bullet-char"].flatMap(\.first).map { .character(String($0)) } ?? .none
        case "text:list-level-style-number":
            let format = level["style:num-format"] ?? ""
            if format.isEmpty { bullet = .none } else {
                let name = ODFNumbering.name(format: format, prefix: level["style:num-prefix"] ?? "", suffix: level["style:num-suffix"] ?? "")
                if name == nil { warn(node, "番号の書式を、算用数字として読みます", code: .uninterpretedFormatting, feature: "TXT-010") }
                bullet = .numbered(name ?? "arabicPeriod", start: level["text:start-value"].flatMap(Int.init) ?? 1)
            }
        case "text:list-level-style-image" where level["xlink:href"].flatMap({ try? reference($0) })?.path != nil:
            let path = try reference(level["xlink:href"]!).path!
            guard let type = ImageFormat.detect(try archive.read(path))?.contentType else { fallthrough }
            bullet = .image(.init(part: path, contentType: type))
        default: warn(node, "画像の記号を、点として読みます", code: .uninterpretedFormatting, feature: "TXT-011"); bullet = .character("•")
        }
        return (bullet, margin, hanging)
    }
    /// 文字枠の余白・位置・向き。
    func box(_ own: ODPProperties, _ all: ODPProperties, into body: inout TextBody) throws {
        let edges = ["top", "left", "bottom", "right"]
        if own["fo:padding"] != nil || edges.contains(where: { own["fo:padding-\($0)"] != nil }) {
            func edge(_ name: String) throws -> Double { try points(all["fo:padding-\(name)"] ?? all["fo:padding"]) ?? 0 }
            body.insets = .init(top: try edge("top"), left: try edge("left"), bottom: try edge("bottom"), right: try edge("right"))
        }
        body.verticalAlignment = (own["draw:textarea-vertical-align"] ?? own["style:vertical-align"]).flatMap { ["top": .top, "middle": .center, "bottom": .bottom][$0] }
        body.wrapsText = own["fo:wrap-option"].flatMap { ["wrap": true, "no-wrap": false][$0] }
        if own["draw:fit-to-size"] == "shrink-to-fit" || own["style:shrink-to-fit"] == "true" { body.autofit = .shrinkText() }
        else if let grows = flag(own["draw:auto-grow-height"]) { body.autofit = grows ? .resizeShape : SlideCore.TextBody.Autofit.none }
        if let mode = own["loext:writing-mode"] ?? own["style:writing-mode"] { body.direction = ["lr-tb": .horizontal, "lr": .horizontal, "tb-rl": .verticalEastAsian, "tb": .verticalEastAsian, "tb-rl90": .rotated90, "bt-lr": .rotated270][mode] }
        if let columns = own.children["columns"], let count = columns["fo:column-count"].flatMap(Int.init), count > 0 { body.columnCount = count; body.columnSpacing = try points(columns["fo:column-gap"]) }
    }

    // MARK: 罫線

    func border(_ raw: String) throws -> Stroke? {
        if raw == "none" || raw == "hidden" { return Stroke.none }
        var width = 0.75, line = Color.black, dash = Stroke.Dash.solid
        for token in raw.split(separator: " ") {
            if token.hasPrefix("#") { line = try color(String(token)) }
            else if let known = ["solid": Stroke.Dash.solid, "dotted": .systemDot, "dashed": .dash, "fine-dashed": .systemDash, "dash-dot": .dashDot, "dash-dot-dot": .longDashDotDot][String(token)] { dash = known }
            else if let known = ["thin": 0.75, "medium": 1.5, "thick": 2.25][String(token)] { width = known }
            else if token.first?.isNumber == true { width = try ODF.length(String(token)) }
        }
        return .init(color: line, width: width, dash: dash)
    }
}
