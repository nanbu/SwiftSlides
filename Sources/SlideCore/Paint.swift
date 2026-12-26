import Foundation

/// テーマの色。未知の名前もそのまま保持する。
public struct ThemeColor: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    /// 1番目の文字の色。
    public static let text1: Self = "tx1"
    /// 2番目の文字の色。
    public static let text2: Self = "tx2"
    /// 1番目の背景の色。
    public static let background1: Self = "bg1"
    /// 2番目の背景の色。
    public static let background2: Self = "bg2"
    /// アクセント1。
    public static let accent1: Self = "accent1"
    /// アクセント2。
    public static let accent2: Self = "accent2"
    /// アクセント3。
    public static let accent3: Self = "accent3"
    /// アクセント4。
    public static let accent4: Self = "accent4"
    /// アクセント5。
    public static let accent5: Self = "accent5"
    /// アクセント6。
    public static let accent6: Self = "accent6"
    /// リンクの色。
    public static let hyperlink: Self = "hlink"
    /// 表示済みのリンクの色。
    public static let followedHyperlink: Self = "folHlink"
}
/// RGBまたはテーマ参照。テーマ参照は継承した見た目の解決結果ではない。
public enum Color: Sendable, Hashable, Codable {
    case rgb(String)
    case theme(ThemeColor)
    /// 色変換を含む値。順序を維持する。
    indirect case value(ColorValue)
    /// 黒。
    public static let black = Color.rgb("000000")
    /// 白。
    public static let white = Color.rgb("FFFFFF")
    /// `2364AA`の青。
    public static let blue = Color.rgb("2364AA")

    /// 不透明度。0は透明、1は不透明。以前の不透明度は置き換える。
    public func opacity(_ value: Double) -> Color {
        var result = colorValue
        result.transforms.removeAll { ["alpha", "alphaMod", "alphaOff"].contains($0.name) }
        if value != 1 { result.transforms.append(.init(name: "alpha", value: Self.percentage(value))) }
        return Color(result)
    }
    /// 白へ近づける割合。PowerPointの「40%明るく」は0.4。
    public func lightened(by amount: Double) -> Color {
        appending([.init(name: "lumMod", value: Self.percentage(1 - amount)), .init(name: "lumOff", value: Self.percentage(amount))])
    }
    /// 黒へ近づける割合。
    public func darkened(by amount: Double) -> Color {
        appending([.init(name: "lumMod", value: Self.percentage(1 - amount))])
    }
    private func appending(_ transforms: [ColorTransform]) -> Color {
        var result = colorValue; result.transforms += transforms; return Color(result)
    }
    /// 変換のない値は`rgb` / `theme`へそろえる。
    package init(_ value: ColorValue) {
        if value.transforms.isEmpty {
            switch value.base { case .sRGB(let s): self = .rgb(s); return; case .scheme(let s): self = .theme(.init(rawValue: s)); return; default: break }
        }
        self = .value(value)
    }
    package var colorValue: ColorValue {
        switch self { case .rgb(let s): .init(base: .sRGB(s)); case .theme(let s): .init(base: .scheme(s.rawValue)); case .value(let v): v }
    }
    /// 非有限・範囲外の値は字句に残し、保存時の検査で拒否する。
    private static func percentage(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1e6 else { return "\(value)" }
        return String(Int64((value * 100_000).rounded()))
    }
}
/// 図形・線・文字・スライド背景・表セルの塗り。
public enum Fill: Sendable, Hashable, Codable {
    case none
    case solid(Color)
    indirect case gradient(GradientFill)
    indirect case pattern(PatternFill)
    indirect case image(ImageFill)
    /// 親グループの塗りを使う。
    case group
}
/// 色が少しずつ変わる塗り。
public struct GradientFill: Sendable, Hashable, Codable {
    /// 途中の一点の色。
    public struct Stop: Sendable, Hashable, Codable {
        /// 位置。0が始まり、1が終わり。
        public var position: Double
        /// その位置の色。
        public var color: Color
        /// 位置と色から作る。
        public init(_ position: Double, _ color: Color) { self.position = position; self.color = color }
    }
    /// 中心から広がる形。
    public enum Path: String, Sendable, Codable { case circle, rectangle, shape }
    /// 色が変わる向き。
    public enum Kind: Sendable, Hashable, Codable {
        /// 0は左から右、90は上から下。
        case linear(angle: Double, isScaled: Bool = false)
        /// focusは中心になる矩形の、各辺からの割合。全辺0.5で中央の一点。
        case path(Path, focus: Insets)
    }
    /// 色が変わる向き。
    public var kind: Kind
    /// 途中の色。位置の順に並べる。
    public var stops: [Stop]
    /// 図形と一緒に回すか。nilは指定なし。
    public var rotatesWithShape: Bool?
    public init(kind: Kind = .linear(angle: 0), stops: [Stop], rotatesWithShape: Bool? = nil) { self.kind = kind; self.stops = stops; self.rotatesWithShape = rotatesWithShape }
    /// 2色の直線のグラデーション。0は左から右、90は上から下。
    public init(from start: Color, to end: Color, angle: Double = 0) { self.init(kind: .linear(angle: angle), stops: [.init(0, start), .init(1, end)]) }
    /// 中心から外へ広がる、2色の円形のグラデーション。
    public static func radial(from center: Color, to edge: Color) -> GradientFill { .init(kind: .path(.circle, focus: .init(0.5)), stops: [.init(0, center), .init(1, edge)]) }
}
/// 2色の模様の塗り。
public struct PatternFill: Sendable, Hashable, Codable {
    /// DrawingMLの模様名。
    public struct Preset: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 50%の網点。
        public static let percent50 = Self(rawValue: "pct50")
        /// 横線。
        public static let horizontal = Self(rawValue: "horz")
        /// 縦線。
        public static let vertical = Self(rawValue: "vert")
        /// 右上がりの斜線。
        public static let diagonalUp = Self(rawValue: "upDiag")
        /// 右下がりの斜線。
        public static let diagonalDown = Self(rawValue: "dnDiag")
        /// 縦横の格子。
        public static let cross = Self(rawValue: "cross")
    }
    /// 模様。
    public var preset: Preset
    /// 模様の色。
    public var foreground: Color
    /// 地の色。
    public var background: Color
    /// 模様と2色を指定して作る。
    public init(_ preset: Preset, foreground: Color, background: Color) { self.preset = preset; self.foreground = foreground; self.background = background }
}
/// 画像の塗り。
public struct ImageFill: Sendable, Hashable, Codable {
    /// 画像の広げ方。
    public enum Mode: Sendable, Hashable, Codable {
        case stretch(Insets = .zero)
        case tile(scaleX: Double = 1, scaleY: Double = 1, offset: Point = Point(x: 0, y: 0))
    }
    /// 塗りに使う画像。
    public var image: Image
    /// 画像の広げ方。
    public var mode: Mode
    /// 図形と一緒に回すか。nilは指定なし。
    public var rotatesWithShape: Bool?
    /// 画像を指定して作る。
    public init(_ image: Image, mode: Mode = .stretch()) { self.image = image; self.mode = mode }
}
/// 線端の矢印形。
public enum Arrowhead: String, Sendable, Codable { case none, triangle, stealth, diamond, oval, arrow }
/// 塗りを持つ線。幅はpt。
public struct Stroke: Sendable, Hashable, Codable {
    /// 線種。`rawValue`はOOXMLの語。`system`の付く線種は、間隔の詰まった線になる。
    public enum Dash: String, Sendable, Codable {
        case solid, dot, dash
        case longDash = "lgDash"
        case dashDot
        case longDashDot = "lgDashDot"
        case longDashDotDot = "lgDashDotDot"
        case systemDash = "sysDash"
        case systemDot = "sysDot"
        case systemDashDot = "sysDashDot"
        case systemDashDotDot = "sysDashDotDot"
    }
    /// 線の端の形。
    public enum Cap: String, Sendable, Codable { case flat, round, square }
    /// 線の角の形。
    public enum Join: Sendable, Hashable, Codable { case round, bevel, miter(limit: Double?) }
    /// 線の色や模様。`.none`は線なし。
    public var fill: Fill
    /// nilは継承。
    public var width: Double?
    /// 線種。
    public var dash: Dash
    /// 線の端の形。nilは指定なし。
    public var cap: Cap?
    /// 線の角の形。nilは指定なし。
    public var join: Join?
    /// 始点の矢印。
    public var startArrow: Arrowhead
    /// 終点の矢印。
    public var endArrow: Arrowhead
    /// 単色の線を作る。幅はpt。
    public init(color: Color = .black, width: Double = 1, dash: Dash = .solid, startArrow: Arrowhead = .none, endArrow: Arrowhead = .none) {
        self.init(fill: .solid(color), width: width, dash: dash); self.startArrow = startArrow; self.endArrow = endArrow
    }
    public init(fill: Fill, width: Double? = nil, dash: Dash = .solid) {
        self.fill = fill; self.width = width; self.dash = dash; cap = nil; join = nil; startArrow = .none; endArrow = .none
    }
    /// 明示的な線なし。`nil`は継承。
    public static let none = Stroke(fill: .none)
}

/// 種類ごとの効果。DrawingMLの効果リストは、各効果を一度だけ持つ。
public struct Effects: Sendable, Hashable, Codable {
    /// 外側の影。
    public var shadow: Shadow?
    /// 内側の影。
    public var innerShadow: InnerShadow?
    /// 光彩。
    public var glow: Glow?
    /// 反射。
    public var reflection: Reflection?
    /// 縁をぼかす幅（pt）。
    public var softEdgeRadius: Double?
    /// 全体をぼかす半径（pt）。
    public var blurRadius: Double?
    /// この型で表せない効果や属性が原本にある。
    public package(set) var hasUnmodeledEffects: Bool
    public init(shadow: Shadow? = nil, innerShadow: InnerShadow? = nil, glow: Glow? = nil, reflection: Reflection? = nil, softEdgeRadius: Double? = nil, blurRadius: Double? = nil) {
        self.shadow = shadow; self.innerShadow = innerShadow; self.glow = glow; self.reflection = reflection; self.softEdgeRadius = softEdgeRadius; self.blurRadius = blurRadius; hasUnmodeledEffects = false
    }
    /// テーマの効果も使わない。`nil`は継承。
    public static let none = Effects()
}
/// 外側に落ちる影。長さはpt、角度は時計回りの度。
public struct Shadow: Sendable, Hashable, Codable {
    /// 影の色。濃さは不透明度で指定する。
    public var color: Color
    /// ぼかす半径（pt）。
    public var blurRadius: Double
    /// 図形からの距離（pt）。
    public var distance: Double
    /// 影が落ちる向き。90は真下。
    public var angle: Double
    /// 横の拡大率。1で図形と同じ幅。
    public var scaleX: Double
    /// 縦の拡大率。1で図形と同じ高さ。
    public var scaleY: Double
    /// 図形と一緒に回すか。nilは指定なし。
    public var rotatesWithShape: Bool?
    public init(color: Color = Color.black.opacity(0.4), blurRadius: Double = 4, distance: Double = 3, angle: Double = 45) {
        self.color = color; self.blurRadius = blurRadius; self.distance = distance; self.angle = angle; scaleX = 1; scaleY = 1; rotatesWithShape = nil
    }
}
/// 内側に落ちる影。長さはpt、角度は時計回りの度。
public struct InnerShadow: Sendable, Hashable, Codable {
    /// 影の色。濃さは不透明度で指定する。
    public var color: Color
    /// ぼかす半径（pt）。
    public var blurRadius: Double
    /// 縁からの距離（pt）。
    public var distance: Double
    /// 影が落ちる向き。90は真下。
    public var angle: Double
    public init(color: Color = Color.black.opacity(0.5), blurRadius: Double = 5, distance: Double = 4, angle: Double = 45) {
        self.color = color; self.blurRadius = blurRadius; self.distance = distance; self.angle = angle
    }
}
/// 図形のまわりの光彩。
public struct Glow: Sendable, Hashable, Codable {
    /// 光の色。濃さは不透明度で指定する。
    public var color: Color
    /// 広がりの半径（pt）。
    public var radius: Double
    public init(color: Color, radius: Double) { self.color = color; self.radius = radius }
}
/// 下に映る反射。
public struct Reflection: Sendable, Hashable, Codable {
    /// 映り始めの不透明度。0〜1。
    public var opacity: Double
    /// 映る高さの割合。
    public var length: Double
    /// 図形からの距離（pt）。
    public var distance: Double
    /// ぼかす半径（pt）。
    public var blurRadius: Double
    public init(opacity: Double = 0.5, length: Double = 0.5, distance: Double = 0, blurRadius: Double = 0.5) {
        self.opacity = opacity; self.length = length; self.distance = distance; self.blurRadius = blurRadius
    }
}
