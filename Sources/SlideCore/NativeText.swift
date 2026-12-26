import Foundation

extension NativeDetails {
    /// 文字の直接指定書式。nilは未指定で、実効値の計算ではない。
    public struct TextStyle: Sendable, Equatable, Codable {
        public var appearance: TextAppearance?
        public var font: Font
        public var bold: Bool?
        public var italic: Bool?
        public var underline: Bool?
        public var color: Color?
        public var language: String?
        public init(font: Font = .init(), bold: Bool? = nil, italic: Bool? = nil, underline: Bool? = nil, color: Color? = nil, language: String? = nil) {
            self.font = font; self.bold = bold; self.italic = italic; self.underline = underline; self.color = color; self.language = language
        }
    }
    /// 追加文字書式。文字間隔はpt、baselineは文字サイズに対する比率。
    public final class TextAppearance: Sendable, Equatable, Codable {
        public let spacing: Double?
        public let baseline: Double?
        /// Named superscript/subscript position when the source leaves its numeric offset to layout.
        public let script: String?
        public let baselinePoints: Double?
        public let capitalization: String?
        public let strike: String?
        public let underlineStyle: String?
        public let kerning: Double?
        public let fill: Fill?
        public let outline: Stroke?
        public let outlineIsNone: Bool?
        public let effects: ElementEffects?
        public let scene3D: Scene3D?
        public let shape3D: Shape3D?
        public let flatTextDepth: Double?
        public let highlight: Color?
        public init(spacing: Double? = nil, baseline: Double? = nil, script: String? = nil, baselinePoints: Double? = nil, capitalization: String? = nil, strike: String? = nil, underlineStyle: String? = nil, kerning: Double? = nil, fill: Fill? = nil, outline: Stroke? = nil, outlineIsNone: Bool? = nil, effects: ElementEffects? = nil, scene3D: Scene3D? = nil, shape3D: Shape3D? = nil, flatTextDepth: Double? = nil, highlight: Color? = nil) {
            self.spacing = spacing; self.baseline = baseline; self.script = script; self.baselinePoints = baselinePoints; self.capitalization = capitalization; self.strike = strike; self.underlineStyle = underlineStyle; self.kerning = kerning; self.fill = fill; self.outline = outline; self.outlineIsNone = outlineIsNone; self.effects = effects; self.scene3D = scene3D; self.shape3D = shape3D; self.flatTextDepth = flatTextDepth; self.highlight = highlight
        }
        public static func == (a: TextAppearance, b: TextAppearance) -> Bool { a === b || (a.spacing == b.spacing && a.baseline == b.baseline && a.script == b.script && a.baselinePoints == b.baselinePoints && a.capitalization == b.capitalization && a.strike == b.strike && a.underlineStyle == b.underlineStyle && a.kerning == b.kerning && a.fill == b.fill && a.outline == b.outline && a.outlineIsNone == b.outlineIsNone && a.effects == b.effects && a.scene3D == b.scene3D && a.shape3D == b.shape3D && a.flatTextDepth == b.flatTextDepth && a.highlight == b.highlight) }
        public func overlaying(_ b: TextAppearance) -> TextAppearance {
            let spacing = b.spacing ?? self.spacing, baseline = b.baseline ?? self.baseline
            let capitalization = b.capitalization ?? self.capitalization, strike = b.strike ?? self.strike
            let underline = b.underlineStyle ?? self.underlineStyle, kerning = b.kerning ?? self.kerning
            let fill = b.fill ?? self.fill, outline = b.outlineIsNone == true ? nil : b.outline ?? self.outline
            let outlineIsNone = b.outline != nil ? false : b.outlineIsNone ?? self.outlineIsNone
            let effects = b.effects ?? self.effects, scene = b.scene3D ?? self.scene3D, shape = b.flatTextDepth != nil ? nil : b.shape3D ?? self.shape3D
            return .init(spacing: spacing, baseline: baseline, script: b.script ?? self.script, baselinePoints: b.baselinePoints ?? self.baselinePoints, capitalization: capitalization, strike: strike, underlineStyle: underline, kerning: kerning, fill: fill, outline: outline, outlineIsNone: outlineIsNone, effects: effects, scene3D: scene, shape3D: shape, flatTextDepth: b.shape3D != nil ? nil : b.flatTextDepth ?? self.flatTextDepth, highlight: b.highlight ?? self.highlight)
        }
    }
    /// 一つの文字書式を持つ文字列。改行・タブは文字列中に保持する。
    public struct TextRun: Sendable, Equatable, Codable {
        public var text: String
        public var style: TextStyle
        public var link: Link?
        public var field: TextField?
        /// 読取専用。textは数式の字句文字列であり、線形式・計算結果ではない。
        public var equation: Equation?
        public var ruby: Ruby?
        public init(_ text: String, style: TextStyle = .init(), link: Link? = nil, field: TextField? = nil) { self.text = text; self.style = style; self.link = link; self.field = field }
    }
    /// フィールドの原本キャッシュ。runの書式と段落内の境界はTextRunに保持する。
    public struct TextField: Sendable, Equatable, Codable {
        public var id: String
        public var type: String
        public var cachedText: String
        public var paragraphStyle: TextStyleLevel?
        public init(id: String, type: String, cachedText: String, paragraphStyle: TextStyleLevel? = nil) {
            self.id = id; self.type = type; self.cachedText = cachedText; self.paragraphStyle = paragraphStyle
        }
    }
    /// 段落。defaultTextStyleは直接指定の既定run書式。
    public struct Paragraph: Sendable, Equatable, Codable {
        public var runs: [TextRun]
        public var style: ParagraphStyle
        public var defaultTextStyle: TextStyle
        /// 空段落・段落終端の直接指定書式。
        public var endTextStyle: TextStyle
        public init(runs: [TextRun] = [], style: ParagraphStyle = .init(), defaultTextStyle: TextStyle = .init(), endTextStyle: TextStyle = .init()) { self.endTextStyle = endTextStyle; self.runs = runs; self.style = style; self.defaultTextStyle = defaultTextStyle }
        public init(_ text: String, style: ParagraphStyle = .init(), textStyle: TextStyle = .init()) { self.init(runs: [.init(text, style: textStyle)], style: style) }
        public var plainText: String { runs.map(\.text).joined() }
    }
    /// 図形内の段落・余白・折り返し。レンダリングや文字計測は行わない。
    public struct TextBody: Sendable, Equatable, Codable {
        private enum CodingKeys: String, CodingKey {
            case appearance
            case paragraphs
            case insets
            case verticalAlignment
            case wrapsText = "wrap"
            case listStyle
            case autofit
            case direction
            case warp
            case columnCount
            case columnSpacing
        }

        public var appearance: TextAppearance?
        public var paragraphs: [Paragraph]
        public var insets: Insets?
        public var verticalAlignment: VerticalAlignment?
        public var wrapsText: Bool?
        public var listStyle: TextListStyle?
        public var autofit: SlideCore.TextBody.Autofit?
        public var direction: SlideCore.TextBody.Direction?
        public var warp: TextWarp?
        public var columnCount: Int?
        public var columnSpacing: Double?
        public init(paragraphs: [Paragraph] = [], insets: Insets? = nil, verticalAlignment: VerticalAlignment? = nil, wrapsText: Bool? = nil, listStyle: TextListStyle? = nil) {
            self.paragraphs = paragraphs; self.insets = insets; self.verticalAlignment = verticalAlignment; self.wrapsText = wrapsText; self.listStyle = listStyle
        }
        public init(_ text: String, style: TextStyle = .init(), alignment: TextAlignment? = nil, insets: Insets? = nil, verticalAlignment: VerticalAlignment? = nil) {
            self.init(paragraphs: text.components(separatedBy: "\n").map { Paragraph($0, style: .init(alignment: alignment), textStyle: style) }, insets: insets, verticalAlignment: verticalAlignment)
        }
        public var plainText: String { paragraphs.map(\.plainText).joined(separator: "\n") }
    }
    /// 一段階の既定段落書式。継承前の直接値。
    public struct TextStyleLevel: Sendable, Equatable, Codable {
        public var paragraph: ParagraphStyle
        public var text: TextStyle
        public init(paragraph: ParagraphStyle = .init(), text: TextStyle = .init()) { self.paragraph = paragraph; self.text = text }
    }
    public struct TextListStyle: Sendable, Equatable, Codable {
        public var defaultStyle: TextStyleLevel?
        /// 0から8の段落レベル。
        public var levels: [Int: TextStyleLevel]
        public init(defaultStyle: TextStyleLevel? = nil, levels: [Int: TextStyleLevel] = [:]) { self.defaultStyle = defaultStyle; self.levels = levels }
    }
    /// 数式の構造。OMMLの引数wrapperとMathMLの位置による引数を原本順に保つ。
    public struct EquationNode: Sendable, Equatable, Codable {
        public enum Kind: String, Sendable, Codable {
            case math, paragraph, run, text, fraction, numerator, denominator, radical, degree, base
            case superscript, subscriptExpression, subSuperscript, preSubSuperscript, subscriptArgument, superscriptArgument
            case nary, delimiter, matrix, matrixRow, equationArray, function, functionName
            case accent, bar, groupCharacter, lowerLimit, upperLimit, limit, box, borderBox, phantom
            case properties, property, native
            case application, binding, boundVariable, qualifier, contentSymbol, contentOperator, contentConstant
            case lambda, set, list, interval, vector, piecewise, piece, otherwise, declaration, share, separator
            case identifier, number, operatorToken, stringLiteral, row, style, space, padded, enclosed
            case tableCell, under, over, underOver, multiscripts, prescripts, none, semantics, annotation, action, error
        }
        public let kind: Kind
        public let name: String
        public let namespace: String
        public let attributes: [String: String]
        /// OMMLのtextまたはMathML tokenの字句値。未知ノードの混在内容はEquation.sourceで取得する。
        public let text: String?
        /// cnの有理数/複素数/e-notationなどのsepで区切られた字句。
        public let tokenParts: [String]?
        public let children: [EquationNode]
        public init(kind: Kind, name: String, namespace: String, attributes: [String: String] = [:], text: String? = nil, tokenParts: [String]? = nil, children: [EquationNode] = []) {
            self.kind = kind; self.name = name; self.namespace = namespace; self.attributes = attributes; self.text = text; self.tokenParts = tokenParts; self.children = children
        }
        /// apply/bindの先頭にある関数または演算子。未知の内容辞書も元の記号を返す。
        public var appliedOperator: EquationNode? { [.application, .binding].contains(kind) ? children.first : nil }
        public var boundVariables: [EquationNode] { children.filter { $0.kind == .boundVariable } }
        /// 式の構造を線形式へ変換せずtokenを連結する。注釈は含めない。
        public var lexicalText: String {
            guard kind != .annotation else { return "" }
            let token = [.text, .identifier, .number, .operatorToken, .stringLiteral].contains(kind)
            return (token ? text ?? "" : "") + children.map(\.lexicalText).joined()
        }
    }
    /// 読取専用の数式。sourceはAlternateContentの未選択分岐・未知書式も保持する。
    public struct Equation: Sendable, Equatable, Codable {
        public enum Dialect: String, Sendable, Codable { case omml, mathML }
        private struct Value: Sendable, Equatable, Codable {
            let dialect: Dialect
            let root: EquationNode
            let source: SourceXMLNode
            let part: String
        }
        private final class Storage: Sendable {
            let value: Value
            let identity: String
            init(_ value: Value, identity: String? = nil) { self.value = value; self.identity = identity ?? (try? Fingerprint.encode(value.root)) ?? value.root.lexicalText }
        }
        // 原本を含む大きな値をElement/TextRunのstack frameへ展開しない。不変snapshotを共有する。
        private let storage: Storage
        public var dialect: Dialect { storage.value.dialect }
        public var root: EquationNode { storage.value.root }
        public var source: SourceXMLNode { storage.value.source }
        public var part: String { storage.value.part }
        public init(dialect: Dialect = .omml, root: EquationNode, source: SourceXMLNode, part: String) {
            storage = Storage(.init(dialect: dialect, root: root, source: source, part: part))
        }
        public init(from decoder: any Decoder) throws { storage = try Storage(Value(from: decoder)) }
        public func encode(to encoder: any Encoder) throws { try storage.value.encode(to: encoder) }
        public static func == (lhs: Self, rhs: Self) -> Bool { lhs.storage === rhs.storage || lhs.storage.value == rhs.storage.value }
        public var lexicalText: String { root.lexicalText }
        /// 字句が同じ別の数式を区別する値。
        package var identity: String { storage.identity }
    }
}
extension NativeDetails.TextStyle {
    public func overlaying(_ direct: NativeDetails.TextStyle) -> NativeDetails.TextStyle {
        var result=self
        if let appearance = direct.appearance { result.appearance = self.appearance?.overlaying(appearance) ?? appearance }
        if let underline = direct.underline, direct.appearance?.underlineStyle == nil, let inherited = result.appearance {
            result.appearance = inherited.overlaying(.init(underlineStyle:underline ? "sng" : "none"))
        }
        if let color = direct.color, direct.appearance?.fill == nil, let inherited = result.appearance, inherited.fill != nil {
            result.appearance = inherited.overlaying(.init(fill:.solid(color)))
        }
        result.font.family=direct.font.family ?? font.family;result.font.size=direct.font.size ?? font.size
        result.font.eastAsianFamily=direct.font.eastAsianFamily ?? font.eastAsianFamily;result.font.complexScriptFamily=direct.font.complexScriptFamily ?? font.complexScriptFamily
        result.font.supplementalFamilies.merge(direct.font.supplementalFamilies) { _,v in v }
        result.bold=direct.bold ?? bold;result.italic=direct.italic ?? italic;result.underline=direct.underline ?? underline;result.color=direct.color ?? color;result.language=direct.language ?? language
        return result
    }
}
