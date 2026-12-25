import Foundation

/// テーマ色の一覧と読み替え。別の形式へ書くときに、色を値へ確定する。
package struct Palette: Sendable, Equatable {
    /// `dk1`・`accent1`などの名前から引く色。
    package var colors: [String: Color]
    /// `tx1`・`bg1`などの別名から、`colors`の名前を引く。
    package var map: [String: String]
    package static let standardMap = ["tx1": "dk1", "bg1": "lt1", "tx2": "dk2", "bg2": "lt2"]
    package init(theme: Theme, map: [String: String] = [:]) { colors = theme.colors.bySchemeName; self.map = Self.standardMap.merging(map) { _, new in new } }

    /// 色と不透明度を0〜1で返す。未知の名前や変換があるときはnil。
    package func resolve(_ color: Color) -> ResolvedColor? { resolve(color, seen: []) }
    private func resolve(_ color: Color, seen: Set<String>) -> ResolvedColor? {
        let value = color.colorValue
        var result: ResolvedColor
        switch value.base {
        case .sRGB(let hex): guard let color = Self.hex(hex) else { return nil }; result = color
        case .scheme(let name):
            let key = map[name] ?? name
            guard !seen.contains(key), let next = colors[key], let color = resolve(next, seen: seen.union([key])) else { return nil }
            result = color
        case .system(let name, let fallback):
            guard let color = Self.hex(fallback ?? ["windowText": "000000", "window": "FFFFFF"][name] ?? "") else { return nil }; result = color
        case .scRGB(let red, let green, let blue): result = .init(red: Self.encoded(red), green: Self.encoded(green), blue: Self.encoded(blue))
        case .hsl(let hue, let saturation, let luminance): result = Self.rgb(hue / 360, saturation, luminance)
        case .preset(let name): guard let color = Self.preset(name) else { return nil }; result = color
        }
        for transform in value.transforms { guard Self.apply(transform, to: &result) else { return nil } }
        return result
    }
    private static func hex(_ value: String) -> ResolvedColor? {
        guard value.count == 6, let n = UInt32(value, radix: 16) else { return nil }
        return .init(red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
    private static func clamp(_ value: Double) -> Double { max(0, min(1, value)) }
    private static func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    private static func encoded(_ value: Double) -> Double { let v = clamp(value); return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055 }
    private static func hsl(_ c: ResolvedColor) -> (h: Double, s: Double, l: Double) {
        let high = max(c.red, c.green, c.blue), low = min(c.red, c.green, c.blue), l = (high + low) / 2, d = high - low
        guard d > 0 else { return (0, 0, l) }
        let h = high == c.red ? (c.green - c.blue) / d + (c.green < c.blue ? 6 : 0) : high == c.green ? (c.blue - c.red) / d + 2 : (c.red - c.green) / d + 4
        return (h / 6, l > 0.5 ? d / (2 - high - low) : d / (high + low), l)
    }
    private static func rgb(_ h: Double, _ s: Double, _ l: Double, alpha: Double = 1) -> ResolvedColor {
        let s = clamp(s), l = clamp(l), q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func channel(_ t: Double) -> Double {
            let t = t - t.rounded(.down)
            return t < 1 / 6 ? p + (q - p) * 6 * t : t < 1 / 2 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p
        }
        return .init(red: channel(h + 1 / 3), green: channel(h), blue: channel(h - 1 / 3), alpha: alpha)
    }
    /// DrawingMLの色変換を、書かれた順に当てる。
    private static func apply(_ transform: ColorTransform, to color: inout ResolvedColor) -> Bool {
        guard transform.namespace.contains("drawingml") else { return false }
        func each(_ body: (Double) -> Double) { color.red = body(color.red); color.green = body(color.green); color.blue = body(color.blue) }
        switch transform.name {
        case "gamma": each(encoded); return true
        case "invGamma": each(linear); return true
        case "inv": each { encoded(1 - linear($0)) }; return true
        case "gray": let y = 0.2126 * color.red + 0.7152 * color.green + 0.0722 * color.blue; each { _ in y }; return true
        case "comp": let c = hsl(color); color = rgb(c.h + 0.5, c.s, c.l, alpha: color.alpha); return true
        default: break
        }
        guard let raw = transform.value, let amount = raw.hasSuffix("%") ? Double(raw.dropLast()).map({ $0 / 100 }) : Double(raw).map({ $0 / 100_000 }), amount.isFinite else { return false }
        /// 角度は60000分の1度。
        let turn = (Double(raw) ?? 0) / 21_600_000
        func adjust(_ body: (inout (h: Double, s: Double, l: Double)) -> Void) { var c = hsl(color); body(&c); color = rgb(c.h, c.s, c.l, alpha: color.alpha) }
        switch transform.name {
        case "alpha": color.alpha = clamp(amount)
        case "alphaMod": color.alpha = clamp(color.alpha * amount)
        case "alphaOff": color.alpha = clamp(color.alpha + amount)
        case "tint": each { encoded(linear($0) * amount + 1 - amount) }
        case "shade": each { encoded(linear($0) * amount) }
        case "lum": adjust { $0.l = amount }
        case "lumMod": adjust { $0.l *= amount }
        case "lumOff": adjust { $0.l += amount }
        case "sat": adjust { $0.s = amount }
        case "satMod": adjust { $0.s *= amount }
        case "satOff": adjust { $0.s += amount }
        case "hue": adjust { $0.h = turn }
        case "hueMod": adjust { $0.h *= amount }
        case "hueOff": adjust { $0.h += turn }
        case "red": color.red = encoded(amount)
        case "redMod": color.red = encoded(linear(color.red) * amount)
        case "redOff": color.red = encoded(linear(color.red) + amount)
        case "green": color.green = encoded(amount)
        case "greenMod": color.green = encoded(linear(color.green) * amount)
        case "greenOff": color.green = encoded(linear(color.green) + amount)
        case "blue": color.blue = encoded(amount)
        case "blueMod": color.blue = encoded(linear(color.blue) * amount)
        case "blueOff": color.blue = encoded(linear(color.blue) + amount)
        default: return false
        }
        return true
    }
    /// 名前つきの色。DrawingMLの省略形（`dk`・`lt`・`med`）はCSSの名前へ直して引く。
    private static func preset(_ name: String) -> ResolvedColor? {
        var key = name.lowercased()
        for (short, long) in [("dk", "dark"), ("lt", "light"), ("med", "medium")] where key.hasPrefix(short) && !key.hasPrefix(long) { key = long + key.dropFirst(short.count); break }
        return named[key].flatMap(hex)
    }
    private static let named: [String: String] = Dictionary(uniqueKeysWithValues: """
    aliceblue F0F8FF antiquewhite FAEBD7 aqua 00FFFF aquamarine 7FFFD4 azure F0FFFF beige F5F5DC bisque FFE4C4 black 000000 blanchedalmond FFEBCD blue 0000FF blueviolet 8A2BE2 brown A52A2A burlywood DEB887 \
    cadetblue 5F9EA0 chartreuse 7FFF00 chocolate D2691E coral FF7F50 cornflowerblue 6495ED cornsilk FFF8DC crimson DC143C cyan 00FFFF darkblue 00008B darkcyan 008B8B darkgoldenrod B8860B darkgray A9A9A9 \
    darkgrey A9A9A9 darkgreen 006400 darkkhaki BDB76B darkmagenta 8B008B darkolivegreen 556B2F darkorange FF8C00 darkorchid 9932CC darkred 8B0000 darksalmon E9967A darkseagreen 8FBC8F darkslateblue 483D8B \
    darkslategray 2F4F4F darkslategrey 2F4F4F darkturquoise 00CED1 darkviolet 9400D3 deeppink FF1493 deepskyblue 00BFFF dimgray 696969 dimgrey 696969 dodgerblue 1E90FF firebrick B22222 floralwhite FFFAF0 \
    forestgreen 228B22 fuchsia FF00FF gainsboro DCDCDC ghostwhite F8F8FF gold FFD700 goldenrod DAA520 gray 808080 grey 808080 green 008000 greenyellow ADFF2F honeydew F0FFF0 hotpink FF69B4 indianred CD5C5C \
    indigo 4B0082 ivory FFFFF0 khaki F0E68C lavender E6E6FA lavenderblush FFF0F5 lawngreen 7CFC00 lemonchiffon FFFACD lightblue ADD8E6 lightcoral F08080 lightcyan E0FFFF lightgoldenrodyellow FAFAD2 \
    lightgray D3D3D3 lightgrey D3D3D3 lightgreen 90EE90 lightpink FFB6C1 lightsalmon FFA07A lightseagreen 20B2AA lightskyblue 87CEFA lightslategray 778899 lightslategrey 778899 lightsteelblue B0C4DE \
    lightyellow FFFFE0 lime 00FF00 limegreen 32CD32 linen FAF0E6 magenta FF00FF maroon 800000 mediumaquamarine 66CDAA mediumblue 0000CD mediumorchid BA55D3 mediumpurple 9370DB mediumseagreen 3CB371 \
    mediumslateblue 7B68EE mediumspringgreen 00FA9A mediumturquoise 48D1CC mediumvioletred C71585 midnightblue 191970 mintcream F5FFFA mistyrose FFE4E1 moccasin FFE4B5 navajowhite FFDEAD navy 000080 \
    oldlace FDF5E6 olive 808000 olivedrab 6B8E23 orange FFA500 orangered FF4500 orchid DA70D6 palegoldenrod EEE8AA palegreen 98FB98 paleturquoise AFEEEE palevioletred DB7093 papayawhip FFEFD5 peachpuff FFDAB9 \
    peru CD853F pink FFC0CB plum DDA0DD powderblue B0E0E6 purple 800080 red FF0000 rosybrown BC8F8F royalblue 4169E1 saddlebrown 8B4513 salmon FA8072 sandybrown F4A460 seagreen 2E8B57 seashell FFF5EE \
    sienna A0522D silver C0C0C0 skyblue 87CEEB slateblue 6A5ACD slategray 708090 slategrey 708090 snow FFFAFA springgreen 00FF7F steelblue 4682B4 tan D2B48C teal 008080 thistle D8BFD8 tomato FF6347 \
    turquoise 40E0D0 violet EE82EE wheat F5DEB3 white FFFFFF whitesmoke F5F5F5 yellow FFFF00 yellowgreen 9ACD32
    """.split(whereSeparator: \.isWhitespace).chunked)
}
extension Array where Element == Substring {
    /// 名前と値の組。
    fileprivate var chunked: [(String, String)] { stride(from: 0, to: count - 1, by: 2).map { (String(self[$0]), String(self[$0 + 1])) } }
}

extension Color {
    /// RGBの値と不透明度だけで表した色か。
    package var isPlainRGB: Bool { if case .rgb = self { true } else if case .value(let v) = self, case .sRGB = v.base { v.transforms.allSatisfy { $0.name == "alpha" } } else { false } }
}
