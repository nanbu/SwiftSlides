import Foundation

/// 数式の構造。計算はしない。
public indirect enum MathExpression: Sendable, Hashable, Codable {
    case identifier(String)
    case number(String)
    case symbol(String)
    case text(String)
    case row([MathExpression])
    case fraction(MathExpression, MathExpression)
    case superscript(MathExpression, MathExpression)
    case `subscript`(MathExpression, MathExpression)
    case subSuperscript(MathExpression, sub: MathExpression, sup: MathExpression)
    case root(MathExpression, degree: MathExpression?)
    /// 総和・積分など。symbolは∑や∫。
    case nary(String, lower: MathExpression?, upper: MathExpression?, body: MathExpression)
    case delimited(open: String, close: String, [MathExpression])
    case function(String, MathExpression)
    case limit(String, under: MathExpression, body: MathExpression)
    case accent(String, MathExpression)
    case matrix([[MathExpression]])
    /// 線形式へ変換せず、字句を元の順に連結する。
    fileprivate var lexicalText: String {
        switch self {
        case .identifier(let s), .number(let s), .symbol(let s), .text(let s): s
        case .row(let items): items.map(\.lexicalText).joined()
        case .fraction(let a, let b), .superscript(let a, let b), .subscript(let a, let b): a.lexicalText + b.lexicalText
        case .subSuperscript(let base, let sub, let sup): base.lexicalText + sub.lexicalText + sup.lexicalText
        case .root(let body, let degree): (degree?.lexicalText ?? "") + body.lexicalText
        case .nary(let symbol, let lower, let upper, let body): symbol + (lower?.lexicalText ?? "") + (upper?.lexicalText ?? "") + body.lexicalText
        case .delimited(let open, let close, let items): open + items.map(\.lexicalText).joined() + close
        case .function(let name, let body): name + body.lexicalText
        case .limit(let name, let under, let body): name + under.lexicalText + body.lexicalText
        case .accent(let mark, let body): body.lexicalText + mark
        case .matrix(let rows): rows.map { $0.map(\.lexicalText).joined() }.joined()
        }
    }
}
/// 文字の一部としての数式。
public struct Equation: Sendable, Hashable, Codable {
    /// 行の中に置くか、独立した行に置くか。
    public enum Display: String, Sendable, Codable { case inline, block }
    /// 読んだ数式に未対応の構造があればnil。その場合も元のまま保存できる。
    public let expression: MathExpression?
    /// 数式の置き方。
    public let display: Display
    /// 字句を元の順につないだ文字。検索や一覧に使う。
    public let lexicalText: String
    /// 元のXMLのハッシュ。字句が同じ別の数式を取り違えないために使う。
    package let sourceHash: String?
    /// 入れ子の並びはほどいて持つ。
    public init(_ expression: MathExpression, display: Display = .block) { let value = expression.canonical; self.expression = value; self.display = display; lexicalText = value.lexicalText; sourceHash = nil }
    package init(_ expression: MathExpression, display: Display, lexicalText: String, sourceHash: String) { self.expression = expression; self.display = display; self.lexicalText = lexicalText; self.sourceHash = sourceHash }
    package init(lexicalText: String, display: Display, sourceHash: String) { expression = nil; self.display = display; self.lexicalText = lexicalText; self.sourceHash = sourceHash }
}
