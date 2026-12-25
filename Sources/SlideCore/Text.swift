import Foundation

/// フォント名とポイントサイズ。東アジア・複合文字用フォントを別指定できる。フォントファイルは埋め込まない。
public struct Font: Sendable, Equatable, Codable {
    public var family: String?
    public var size: Double?
    public var eastAsianFamily: String?
    public var complexScriptFamily: String?
    /// テーマ内のscript別フォント。JpanとEast Asianは別の指定。
    public var supplementalFamilies: [String: String]
    public init(family: String? = nil, size: Double? = nil, eastAsianFamily: String? = nil, complexScriptFamily: String? = nil, supplementalFamilies: [String: String] = [:]) {
        self.family = family; self.size = size; self.eastAsianFamily = eastAsianFamily; self.complexScriptFamily = complexScriptFamily; self.supplementalFamilies = supplementalFamilies
    }
}
/// 下線の種類。未知の名前もそのまま保持する。
public struct Underline: Sendable, Hashable, Codable, RawRepresentable, ExpressibleByBooleanLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    /// `underline: true`は一重線、`false`は明示的な下線なし。
    public init(booleanLiteral value: Bool) { rawValue = value ? "sng" : "none" }
    public static let none = Self(rawValue: "none")
    public static let single = Self(rawValue: "sng")
    public static let double = Self(rawValue: "dbl")
    public static let dotted = Self(rawValue: "dotted")
    public static let wavy = Self(rawValue: "wavy")
}
/// 文字の直接指定書式。nilは未指定で、実効値の計算ではない。
public struct TextStyle: Sendable, Equatable, Codable {
    public enum Strikethrough: String, Sendable, Codable { case none, single, double }
    public enum Capitalization: String, Sendable, Codable { case none, small, all }
    /// 多くのrunが使わない属性。すべてnilなら箱を持たない。
    private struct Extra: Sendable, Equatable, Codable {
        var underline: Underline?
        var strikethrough: Strikethrough?
        var capitalization: Capitalization?
        var highlight: Color?
        var outline: Stroke?
        var effects: Effects?
        var spacing: Double?
        var baselineOffset: Double?
        var kerningThreshold: Double?
    }
    public var font: Font
    public var bold: Bool?
    public var italic: Bool?
    /// 文字の塗り。`color`は単色のときの別表記ではなく、この値への入口。
    public var fill: Fill?
    public var language: String?
    private var box: Box<Extra>?
    private subscript<T: Equatable>(extra key: WritableKeyPath<Extra, T?>) -> T? {
        get { box?.value[keyPath: key] }
        set {
            var value = box?.value ?? Extra()
            guard value[keyPath: key] != newValue else { return }
            value[keyPath: key] = newValue; box = value == Extra() ? nil : Box(value)
        }
    }
    public var underline: Underline? { get { self[extra: \.underline] } set { self[extra: \.underline] = newValue } }
    public var strikethrough: Strikethrough? { get { self[extra: \.strikethrough] } set { self[extra: \.strikethrough] = newValue } }
    public var capitalization: Capitalization? { get { self[extra: \.capitalization] } set { self[extra: \.capitalization] = newValue } }
    public var color: Color? {
        get { if case .solid(let color) = fill { color } else { nil } }
        set { fill = newValue.map(Fill.solid) }
    }
    public var highlight: Color? { get { self[extra: \.highlight] } set { self[extra: \.highlight] = newValue } }
    public var outline: Stroke? { get { self[extra: \.outline] } set { self[extra: \.outline] = newValue } }
    public var effects: Effects? { get { self[extra: \.effects] } set { self[extra: \.effects] = newValue } }
    /// 文字間隔（pt）。
    public var spacing: Double? { get { self[extra: \.spacing] } set { self[extra: \.spacing] = newValue } }
    /// 文字サイズに対する上下の移動。上付きは0.3、下付きは-0.25。
    public var baselineOffset: Double? { get { self[extra: \.baselineOffset] } set { self[extra: \.baselineOffset] = newValue } }
    /// この大きさ（pt）以上の文字で、字形に合わせて間隔を詰める。
    public var kerningThreshold: Double? { get { self[extra: \.kerningThreshold] } set { self[extra: \.kerningThreshold] = newValue } }
    public init(font: Font = .init(), bold: Bool? = nil, italic: Bool? = nil, underline: Underline? = nil, color: Color? = nil, language: String? = nil) {
        self.font = font; self.bold = bold; self.italic = italic; fill = color.map(Fill.solid); self.language = language; box = nil
        if let underline { self.underline = underline }
    }
    private enum CodingKeys: String, CodingKey { case font, bold, italic, underline, strikethrough, capitalization, fill, highlight, outline, effects, spacing, baselineOffset, kerningThreshold, language }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(font: c.decode(Font.self, forKey: .font), bold: c.decodeIfPresent(Bool.self, forKey: .bold), italic: c.decodeIfPresent(Bool.self, forKey: .italic), language: c.decodeIfPresent(String.self, forKey: .language))
        fill = try c.decodeIfPresent(Fill.self, forKey: .fill)
        let extra = try Extra(from: decoder); box = extra == Extra() ? nil : Box(extra)
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(font, forKey: .font); try c.encodeIfPresent(bold, forKey: .bold); try c.encodeIfPresent(italic, forKey: .italic)
        try c.encodeIfPresent(fill, forKey: .fill); try c.encodeIfPresent(language, forKey: .language)
        try box?.value.encode(to: encoder)
    }
    /// 指定された属性だけで上書きする。明示的な0・false・noneも維持する。
    public func overlaying(_ direct: TextStyle) -> TextStyle {
        var result = self
        result.font.family = direct.font.family ?? font.family; result.font.size = direct.font.size ?? font.size
        result.font.eastAsianFamily = direct.font.eastAsianFamily ?? font.eastAsianFamily; result.font.complexScriptFamily = direct.font.complexScriptFamily ?? font.complexScriptFamily
        result.font.supplementalFamilies.merge(direct.font.supplementalFamilies) { _, new in new }
        result.bold = direct.bold ?? bold; result.italic = direct.italic ?? italic; result.fill = direct.fill ?? fill; result.language = direct.language ?? language
        if let extra = direct.box?.value {
            if let value = extra.underline { result.underline = value }; if let value = extra.strikethrough { result.strikethrough = value }
            if let value = extra.capitalization { result.capitalization = value }; if let value = extra.highlight { result.highlight = value }
            if let value = extra.outline { result.outline = value }; if let value = extra.effects { result.effects = value }
            if let value = extra.spacing { result.spacing = value }; if let value = extra.baselineOffset { result.baselineOffset = value }
            if let value = extra.kerningThreshold { result.kerningThreshold = value }
        }
        return result
    }
}
/// リンク先。既存文書の内部スライド参照はパーツパスで保持する。
public enum Link: Sendable, Equatable, Codable { case external(String), slide(String) }
/// フィールド。日付などの更新は`TextFieldEvaluator`で求め、`cachedText`へ書く。
public struct TextField: Sendable, Equatable, Codable {
    /// PowerPointのフィールド名。`datetime1`〜`datetime13`なども使える。
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let slideNumber = Self(rawValue: "slidenum")
        public static let date = Self(rawValue: "datetime")
    }
    public var kind: Kind
    /// 更新前に表示する文字。日付は呼出側が渡す。
    public var cachedText: String
    public init(_ kind: Kind, cachedText: String) { self.kind = kind; self.cachedText = cachedText }
}
/// 一つの文字書式を持つ文字列・フィールド・数式。行内の改行は`"\n"`。
public struct TextRun: Sendable, Equatable, Codable {
    public enum Content: Sendable, Equatable, Codable {
        case text(String)
        indirect case field(TextField)
        indirect case equation(Equation)
    }
    public var content: Content
    public var style: TextStyle
    public var link: Link?
    public init(_ text: String, style: TextStyle = .init(), link: Link? = nil) { content = .text(text); self.style = style; self.link = link }
    public init(field: TextField, style: TextStyle = .init()) { content = .field(field); self.style = style; link = nil }
    public init(equation: Equation) { content = .equation(equation); style = .init(); link = nil }
    /// 文字列。フィールドは保存済みの表示、数式は字句の並び。
    public var text: String { switch content { case .text(let text): text; case .field(let field): field.cachedText; case .equation(let equation): equation.lexicalText } }
    public var field: TextField? { if case .field(let field) = content { field } else { nil } }
    public var equation: Equation? { if case .equation(let equation) = content { equation } else { nil } }
}
/// 行の揃え位置。
public enum TextAlignment: String, Sendable, Codable { case left = "l", center = "ctr", right = "r", justified = "just" }
/// 段落の箇条書き。
public enum Bullet: Sendable, Equatable, Codable { case none, character(String), numbered(String, start: Int) }
public struct TabStop: Sendable, Equatable, Codable {
    public enum Alignment: String, Sendable, Codable { case left, center, right, decimal }
    public var position: Double
    public var alignment: Alignment
    public init(_ position: Double, alignment: Alignment = .left) { self.position = position; self.alignment = alignment }
}
/// 段落書式。余白はpt。nilと0を区別する。
public struct ParagraphStyle: Sendable, Equatable, Codable {
    public var alignment: TextAlignment?
    public var level: Int?
    public var leftMargin: Double?
    public var indent: Double?
    /// `.percentage(1.2)`または`.points(24)`。
    public var lineSpacing: TextSpacing?
    public var spaceBefore: TextSpacing?
    public var spaceAfter: TextSpacing?
    public var bullet: Bullet?
    public var tabStops: [TabStop]?
    public init(alignment: TextAlignment? = nil, level: Int? = nil, leftMargin: Double? = nil, indent: Double? = nil, lineSpacing: TextSpacing? = nil, spaceBefore: TextSpacing? = nil, spaceAfter: TextSpacing? = nil, bullet: Bullet? = nil) {
        self.alignment = alignment; self.level = level; self.leftMargin = leftMargin; self.indent = indent; self.lineSpacing = lineSpacing; self.spaceBefore = spaceBefore; self.spaceAfter = spaceAfter; self.bullet = bullet; tabStops = nil
    }
    /// 指定された属性だけで上書きする。明示的な0・noneも維持する。
    public func overlaying(_ direct: ParagraphStyle) -> ParagraphStyle {
        var result = self
        result.alignment = direct.alignment ?? alignment; result.level = direct.level ?? level
        result.leftMargin = direct.leftMargin ?? leftMargin; result.indent = direct.indent ?? indent
        result.lineSpacing = direct.lineSpacing ?? lineSpacing; result.spaceBefore = direct.spaceBefore ?? spaceBefore; result.spaceAfter = direct.spaceAfter ?? spaceAfter
        result.bullet = direct.bullet ?? bullet; result.tabStops = direct.tabStops ?? tabStops
        return result
    }
}
/// 段落。defaultTextStyleは直接指定の既定run書式。
public struct Paragraph: Sendable, Equatable, Codable {
    public var runs: [TextRun]
    public var style: ParagraphStyle
    public var defaultTextStyle: TextStyle
    /// 空段落・段落終端の直接指定書式。
    public var endTextStyle: TextStyle
    public init(runs: [TextRun] = [], style: ParagraphStyle = .init()) { self.runs = runs; self.style = style; defaultTextStyle = .init(); endTextStyle = .init() }
    public init(_ text: String, style: ParagraphStyle = .init(), textStyle: TextStyle = .init()) { self.init(runs: [.init(text, style: textStyle)], style: style) }
    public var plainText: String { runs.map(\.text).joined() }
}
/// 図形内テキストの縦位置。
public enum VerticalAlignment: String, Sendable, Codable { case top = "t", center = "ctr", bottom = "b" }
/// 図形内の段落・余白・折り返し。レンダリングや文字計測は行わない。
public struct TextBody: Sendable, Equatable, Codable {
    public enum Autofit: Sendable, Equatable, Codable {
        case none
        /// 縮小率はPowerPointが次の編集時に計算し直す。ライブラリは文字を計測しない。
        case shrinkText(scale: Double = 1)
        case resizeShape
    }
    public enum Direction: String, Sendable, Codable {
        case horizontal
        /// 文字を回さずに縦へ積む。
        case vertical
        case verticalEastAsian, rotated90, rotated270
    }
    public var paragraphs: [Paragraph]
    public var insets: Insets?
    public var verticalAlignment: VerticalAlignment?
    public var wrapsText: Bool?
    public var autofit: Autofit?
    public var direction: Direction?
    public var columnCount: Int?
    public var columnSpacing: Double?
    /// この領域が持つ、段落レベルごとの既定。添字はレベル0〜8で、直接の指定がある最後のレベルまでを持つ。
    /// レイアウトのプレースホルダーでは、スライドのプレースホルダーへ継承される。
    public var levelStyles: [TextLevelStyle]
    public init(paragraphs: [Paragraph] = []) { self.paragraphs = paragraphs; levelStyles = [] }
    private enum CodingKeys: String, CodingKey { case paragraphs, insets, verticalAlignment, wrapsText, autofit, direction, columnCount, columnSpacing, levelStyles }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paragraphs = try c.decode([Paragraph].self, forKey: .paragraphs); insets = try c.decodeIfPresent(Insets.self, forKey: .insets)
        verticalAlignment = try c.decodeIfPresent(VerticalAlignment.self, forKey: .verticalAlignment); wrapsText = try c.decodeIfPresent(Bool.self, forKey: .wrapsText)
        autofit = try c.decodeIfPresent(Autofit.self, forKey: .autofit); direction = try c.decodeIfPresent(Direction.self, forKey: .direction)
        columnCount = try c.decodeIfPresent(Int.self, forKey: .columnCount); columnSpacing = try c.decodeIfPresent(Double.self, forKey: .columnSpacing)
        levelStyles = try c.decodeIfPresent([TextLevelStyle].self, forKey: .levelStyles) ?? []
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(paragraphs, forKey: .paragraphs); try c.encodeIfPresent(insets, forKey: .insets)
        try c.encodeIfPresent(verticalAlignment, forKey: .verticalAlignment); try c.encodeIfPresent(wrapsText, forKey: .wrapsText)
        try c.encodeIfPresent(autofit, forKey: .autofit); try c.encodeIfPresent(direction, forKey: .direction)
        try c.encodeIfPresent(columnCount, forKey: .columnCount); try c.encodeIfPresent(columnSpacing, forKey: .columnSpacing)
        if !levelStyles.isEmpty { try c.encode(levelStyles, forKey: .levelStyles) }
    }
    /// 改行ごとに段落を分ける。
    public init(_ text: String, style: TextStyle = .init(), alignment: TextAlignment? = nil, insets: Insets? = nil, verticalAlignment: VerticalAlignment? = nil) {
        self.init(paragraphs: text.components(separatedBy: "\n").map { Paragraph($0, style: .init(alignment: alignment), textStyle: style) })
        self.insets = insets; self.verticalAlignment = verticalAlignment
    }
    public var plainText: String { paragraphs.map(\.plainText).joined(separator: "\n") }
}
