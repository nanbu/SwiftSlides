import Foundation

/// フォント名とポイントサイズ。東アジア・複合文字用フォントを別指定できる。フォントファイルは埋め込まない。
public struct Font: Sendable, Hashable, Codable {
    /// 欧文フォントの名前。nilは指定なし。
    public var family: String?
    /// 文字の大きさ（pt）。nilは指定なし。
    public var size: Double?
    /// 日本語などのフォントの名前。nilは指定なし。
    public var eastAsianFamily: String?
    /// アラビア文字などのフォントの名前。nilは指定なし。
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
    /// 明示的な下線なし。
    public static let none = Self(rawValue: "none")
    /// 一重線。
    public static let single = Self(rawValue: "sng")
    /// 二重線。
    public static let double = Self(rawValue: "dbl")
    /// 点線。
    public static let dotted = Self(rawValue: "dotted")
    /// 波線。
    public static let wavy = Self(rawValue: "wavy")
}
/// 文字の直接指定書式。nilは未指定で、実効値の計算ではない。
public struct TextStyle: Sendable, Hashable, Codable {
    /// 取り消し線の種類。
    public enum Strikethrough: String, Sendable, Codable { case none, single, double }
    /// 英字の大文字での表示。
    public enum Capitalization: String, Sendable, Codable { case none, small, all }
    /// 多くのrunが使わない属性。すべてnilなら箱を持たない。
    private struct Extra: Sendable, Hashable, Codable {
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
    /// フォントと大きさ。
    public var font: Font
    /// 太字か。nilは指定なし。
    public var bold: Bool?
    /// 斜体か。nilは指定なし。
    public var italic: Bool?
    /// 文字の塗り。`color`は単色のときの別表記ではなく、この値への入口。
    public var fill: Fill?
    /// 文字の言語。`ja-JP`のような言語タグ。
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
    /// 下線。nilは指定なし。
    public var underline: Underline? { get { self[extra: \.underline] } set { self[extra: \.underline] = newValue } }
    /// 取り消し線。nilは指定なし。
    public var strikethrough: Strikethrough? { get { self[extra: \.strikethrough] } set { self[extra: \.strikethrough] = newValue } }
    /// 英字の大文字での表示。元の文字は変えない。
    public var capitalization: Capitalization? { get { self[extra: \.capitalization] } set { self[extra: \.capitalization] = newValue } }
    /// 文字の色。単色でない塗りではnil。代入すると`fill`を単色に置き換える。
    public var color: Color? {
        get { if case .solid(let color) = fill { color } else { nil } }
        set { fill = newValue.map(Fill.solid) }
    }
    /// 蛍光ペンの色。nilは指定なし。
    public var highlight: Color? { get { self[extra: \.highlight] } set { self[extra: \.highlight] = newValue } }
    /// 文字の輪郭。nilは指定なし。
    public var outline: Stroke? { get { self[extra: \.outline] } set { self[extra: \.outline] = newValue } }
    /// 文字の影や光彩。nilは指定なし。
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
public enum Link: Sendable, Hashable, Codable { case external(String), slide(String) }
/// フィールド。日付などの更新は`TextFieldEvaluator`で求め、`cachedText`へ書く。
public struct TextField: Sendable, Hashable, Codable {
    /// PowerPointのフィールド名。`datetime1`〜`datetime13`なども使える。
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// スライド番号。
        public static let slideNumber = Self(rawValue: "slidenum")
        /// 日付。
        public static let date = Self(rawValue: "datetime")
    }
    /// フィールドの種類。
    public var kind: Kind
    /// 更新前に表示する文字。日付は呼出側が渡す。
    public var cachedText: String
    /// 種類と、更新前に見せる文字を指定して作る。
    public init(_ kind: Kind, cachedText: String) { self.kind = kind; self.cachedText = cachedText }
}
/// 一つの文字書式を持つ文字列・フィールド・数式。行内の改行は`"\n"`。
public struct TextRun: Sendable, Hashable, Codable {
    /// 文字列・フィールド・数式のどれか。
    public enum Content: Sendable, Hashable, Codable {
        case text(String)
        indirect case field(TextField)
        indirect case equation(Equation)
    }
    /// 中身。
    public var content: Content
    /// 文字の書式。
    public var style: TextStyle
    /// 文字に付けたリンク。
    public var link: Link?
    /// ふりがな。改行を含まない文字列に付ける。ODPだけに保存でき、PPTXにはふりがなの仕組みがない。
    public var ruby: Ruby?
    /// 文字列から作る。
    public init(_ text: String, style: TextStyle = .init(), link: Link? = nil, ruby: Ruby? = nil) { content = .text(text); self.style = style; self.link = link; self.ruby = ruby }
    public init(field: TextField, style: TextStyle = .init()) { content = .field(field); self.style = style; link = nil }
    public init(equation: Equation) { content = .equation(equation); style = .init(); link = nil }
    /// 文字列。フィールドは保存済みの表示、数式は字句の並び。
    public var text: String { switch content { case .text(let text): text; case .field(let field): field.cachedText; case .equation(let equation): equation.lexicalText } }
    /// フィールド。フィールドでなければnil。
    public var field: TextField? { if case .field(let field) = content { field } else { nil } }
    /// 数式。数式でなければnil。
    public var equation: Equation? { if case .equation(let equation) = content { equation } else { nil } }
}
/// 行の揃え位置。
public enum TextAlignment: String, Sendable, Codable { case left = "l", center = "ctr", right = "r", justified = "just" }
/// 段落の箇条書き。
public enum Bullet: Sendable, Hashable, Codable {
    case none, character(String), numbered(String, start: Int)
    /// 画像の記号。大きさは文字に合わせる。SVGは使えない。
    case image(Asset)
}
/// タブの位置。
public struct TabStop: Sendable, Hashable, Codable {
    /// タブの位置での文字のそろえ方。
    public enum Alignment: String, Sendable, Codable { case left, center, right, decimal }
    /// 段落の領域の左端からの位置（pt）。
    public var position: Double
    /// 文字のそろえ方。
    public var alignment: Alignment
    /// 位置とそろえ方を指定して作る。
    public init(_ position: Double, alignment: Alignment = .left) { self.position = position; self.alignment = alignment }
}
/// 段落書式。余白はpt。nilと0を区別する。
public struct ParagraphStyle: Sendable, Hashable, Codable {
    /// 行のそろえ方。nilは継承。
    public var alignment: TextAlignment?
    /// 段落のレベル。0〜8で、0が最も上。
    public var level: Int?
    /// 左の余白（pt）。
    public var leftMargin: Double?
    /// `leftMargin`に対する1行目のずれ（pt）。負の値は、ぶら下げ。
    public var indent: Double?
    /// `.percentage(1.2)`または`.points(24)`。
    public var lineSpacing: TextSpacing?
    /// 段落の前の間隔。
    public var spaceBefore: TextSpacing?
    /// 段落の後の間隔。
    public var spaceAfter: TextSpacing?
    /// 箇条書きの記号。nilは継承、`.none`は記号なし。
    public var bullet: Bullet?
    /// タブの位置。nilは継承。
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
public struct Paragraph: Sendable, Hashable, Codable {
    /// 書式ごとに分かれた文字。
    public var runs: [TextRun]
    /// 段落の書式。
    public var style: ParagraphStyle
    /// この段落の文字の既定の書式。
    public var defaultTextStyle: TextStyle
    /// 空段落・段落終端の直接指定書式。
    public var endTextStyle: TextStyle
    public init(runs: [TextRun] = [], style: ParagraphStyle = .init()) { self.runs = runs; self.style = style; defaultTextStyle = .init(); endTextStyle = .init() }
    /// 一つの書式の文字から段落を作る。
    public init(_ text: String, style: ParagraphStyle = .init(), textStyle: TextStyle = .init()) { self.init(runs: [.init(text, style: textStyle)], style: style) }
    /// 段落の文字。
    public var plainText: String { runs.map(\.text).joined() }
}
/// 図形内テキストの縦位置。
public enum VerticalAlignment: String, Sendable, Codable { case top = "t", center = "ctr", bottom = "b" }
/// 図形内の段落・余白・折り返し。レンダリングや文字計測は行わない。
public struct TextBody: Sendable, Hashable, Codable {
    /// 文字が枠に収まらないときの扱い。
    public enum Autofit: Sendable, Hashable, Codable {
        case none
        /// 縮小率はPowerPointが次の編集時に計算し直す。ライブラリは文字を計測しない。
        case shrinkText(scale: Double = 1)
        case resizeShape
    }
    /// 文字の向き。
    public enum Direction: String, Sendable, Codable {
        case horizontal
        /// 文字を回さずに縦へ積む。
        case vertical
        case verticalEastAsian, rotated90, rotated270
    }
    /// 段落。
    public var paragraphs: [Paragraph]
    /// 枠と文字の間の余白（pt）。nilは継承。
    public var insets: Insets?
    /// 文字の縦の位置。nilは継承。
    public var verticalAlignment: VerticalAlignment?
    /// 枠の幅で折り返すか。nilは継承。
    public var wrapsText: Bool?
    /// 枠に収まらないときの扱い。nilは継承。
    public var autofit: Autofit?
    /// 文字の向き。nilは継承。
    public var direction: Direction?
    /// 文字の列の変形。nilは継承。
    public var warp: TextWarp?
    /// 段の数。PPTXには1〜16を保存できる。nilは継承。
    public var columnCount: Int?
    /// 段の間隔（pt）。nilは継承。
    public var columnSpacing: Double?
    /// この領域が持つ、段落レベルごとの既定。添字はレベル0〜8で、直接の指定がある最後のレベルまでを持つ。
    /// レイアウトのプレースホルダーでは、スライドのプレースホルダーへ継承される。
    public var levelStyles: [TextLevelStyle]
    public init(paragraphs: [Paragraph] = []) { self.paragraphs = paragraphs; levelStyles = [] }
    private enum CodingKeys: String, CodingKey { case paragraphs, insets, verticalAlignment, wrapsText, autofit, direction, warp, columnCount, columnSpacing, levelStyles }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paragraphs = try c.decode([Paragraph].self, forKey: .paragraphs); insets = try c.decodeIfPresent(Insets.self, forKey: .insets)
        verticalAlignment = try c.decodeIfPresent(VerticalAlignment.self, forKey: .verticalAlignment); wrapsText = try c.decodeIfPresent(Bool.self, forKey: .wrapsText)
        autofit = try c.decodeIfPresent(Autofit.self, forKey: .autofit); direction = try c.decodeIfPresent(Direction.self, forKey: .direction); warp = try c.decodeIfPresent(TextWarp.self, forKey: .warp)
        columnCount = try c.decodeIfPresent(Int.self, forKey: .columnCount); columnSpacing = try c.decodeIfPresent(Double.self, forKey: .columnSpacing)
        levelStyles = try c.decodeIfPresent([TextLevelStyle].self, forKey: .levelStyles) ?? []
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(paragraphs, forKey: .paragraphs); try c.encodeIfPresent(insets, forKey: .insets)
        try c.encodeIfPresent(verticalAlignment, forKey: .verticalAlignment); try c.encodeIfPresent(wrapsText, forKey: .wrapsText)
        try c.encodeIfPresent(autofit, forKey: .autofit); try c.encodeIfPresent(direction, forKey: .direction); try c.encodeIfPresent(warp, forKey: .warp)
        try c.encodeIfPresent(columnCount, forKey: .columnCount); try c.encodeIfPresent(columnSpacing, forKey: .columnSpacing)
        if !levelStyles.isEmpty { try c.encode(levelStyles, forKey: .levelStyles) }
    }
    /// 改行ごとに段落を分ける。
    public init(_ text: String, style: TextStyle = .init(), alignment: TextAlignment? = nil, insets: Insets? = nil, verticalAlignment: VerticalAlignment? = nil) {
        self.init(paragraphs: text.components(separatedBy: "\n").map { Paragraph($0, style: .init(alignment: alignment), textStyle: style) })
        self.insets = insets; self.verticalAlignment = verticalAlignment
    }
    /// すべての段落の文字を、改行でつないだもの。
    public var plainText: String { paragraphs.map(\.plainText).joined(separator: "\n") }
}
