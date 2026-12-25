import Foundation
import SlideCore

extension MathExpression {
    /// Presentation MathML。
    var mathML: ODFNode {
        func row(_ items: [ODFNode]) -> ODFNode { items.count == 1 ? items[0] : ODFNode("math:mrow", [:], items) }
        func mark(_ text: String, _ attributes: [String: String?] = [:]) -> ODFNode { ODFNode("math:mo", attributes, text: text) }
        switch self {
        case .identifier(let s): return ODFNode("math:mi", text: s)
        case .number(let s): return ODFNode("math:mn", text: s)
        case .symbol(let s): return mark(s)
        case .text(let s): return ODFNode("math:mtext", text: s)
        case .row(let items): return row(items.map(\.mathML))
        case .fraction(let a, let b): return ODFNode("math:mfrac", [:], [a.mathML, b.mathML])
        case .superscript(let a, let b): return ODFNode("math:msup", [:], [a.mathML, b.mathML])
        case .subscript(let a, let b): return ODFNode("math:msub", [:], [a.mathML, b.mathML])
        case .subSuperscript(let base, let sub, let sup): return ODFNode("math:msubsup", [:], [base.mathML, sub.mathML, sup.mathML])
        case .root(let body, let degree): return degree.map { ODFNode("math:mroot", [:], [body.mathML, $0.mathML]) } ?? ODFNode("math:msqrt", [:], [body.mathML])
        case .nary(let symbol, let lower, let upper, let body):
            let sign = mark(symbol, ["largeop": "true"]), head: ODFNode
            switch (lower, upper) {
            case (nil, nil): head = sign
            case (let low?, nil): head = ODFNode("math:munder", [:], [sign, low.mathML])
            case (nil, let high?): head = ODFNode("math:mover", [:], [sign, high.mathML])
            case (let low?, let high?): head = ODFNode("math:munderover", [:], [sign, low.mathML, high.mathML])
            }
            return ODFNode("math:mrow", [:], [head, body.mathML])
        case .delimited(let open, let close, let items):
            var children = [mark(open, ["fence": "true", "form": "prefix"])]
            for (index, item) in items.enumerated() { if index > 0 { children.append(mark(",", ["separator": "true"])) }; children.append(item.mathML) }
            return ODFNode("math:mrow", [:], children + [mark(close, ["fence": "true", "form": "postfix"])])
        case .function(let name, let body): return ODFNode("math:mrow", [:], [ODFNode("math:mi", ["mathvariant": "normal"], text: name), mark("\u{2061}"), body.mathML])
        case .limit(let name, let under, let body): return ODFNode("math:mrow", [:], [ODFNode("math:munder", [:], [ODFNode("math:mi", ["mathvariant": "normal"], text: name), under.mathML]), body.mathML])
        case .accent(let mark, let body): return ODFNode("math:mover", ["accent": "true"], [body.mathML, ODFNode("math:mo", ["stretchy": "false"], text: mark)])
        case .matrix(let rows): return ODFNode("math:mtable", [:], rows.map { ODFNode("math:mtr", [:], $0.map { ODFNode("math:mtd", [:], [$0.mathML]) }) })
        }
    }
}

extension MathExpression {
    /// 文字の大きさを1とした、組んだときのおよその寸法。枠の縦横比を決めるためだけに使う。
    var estimatedSize: (width: Double, above: Double, below: Double) {
        typealias Box = (width: Double, above: Double, below: Double)
        func text(_ s: String, _ width: Double = 0.52) -> Box { (s.reduce(0) { $0 + ($1.unicodeScalars.first!.value > 0x2e80 ? 1 : width) }, 0.75, 0.25) }
        func row(_ items: [Box]) -> Box { (items.reduce(0) { $0 + $1.width }, items.map(\.above).max() ?? 0.75, items.map(\.below).max() ?? 0.25) }
        func small(_ b: Box, _ k: Double = 0.65) -> Box { (b.width * k, b.above * k, b.below * k) }
        func stack(_ base: Box, under: Box?, over: Box?) -> Box { (max(base.width, under?.width ?? 0, over?.width ?? 0), base.above + (over.map { $0.above + $0.below } ?? 0), base.below + (under.map { $0.above + $0.below } ?? 0)) }
        switch self {
        case .identifier(let s), .number(let s), .text(let s): return text(s)
        case .symbol(let s): return s.count == 1 && "()[]{}|,.".contains(s) ? text(s, 0.35) : text(s, 1.1)
        case .row(let items): return row(items.map(\.estimatedSize))
        case .fraction(let a, let b): let n = a.estimatedSize, d = b.estimatedSize; return (max(n.width, d.width) + 0.2, 0.35 + n.above + n.below, -0.15 + d.above + d.below)
        case .superscript(let a, let b): let base = a.estimatedSize, up = small(b.estimatedSize); return (base.width + up.width, max(base.above, 0.4 + up.above), base.below)
        case .subscript(let a, let b): let base = a.estimatedSize, low = small(b.estimatedSize); return (base.width + low.width, base.above, max(base.below, 0.2 + low.below))
        case .subSuperscript(let a, let b, let c): let base = a.estimatedSize, low = small(b.estimatedSize), up = small(c.estimatedSize); return (base.width + max(low.width, up.width), max(base.above, 0.4 + up.above), max(base.below, 0.2 + low.below))
        case .root(let body, _): let b = body.estimatedSize; return (b.width + 0.8, b.above + 0.15, b.below)
        case .nary(_, let lower, let upper, let body): return row([stack((1, 1, 0.45), under: lower.map { small($0.estimatedSize) }, over: upper.map { small($0.estimatedSize) }), body.estimatedSize])
        case .delimited(_, _, let items): let inner = row(items.map(\.estimatedSize)); return (inner.width + 0.8 + 0.4 * Double(max(0, items.count - 1)), inner.above, inner.below)
        case .function(let name, let body): return row([text(name), (0.2, 0, 0), body.estimatedSize])
        case .limit(let name, let under, let body): return row([stack(text(name), under: small(under.estimatedSize), over: nil), (0.2, 0, 0), body.estimatedSize])
        case .accent(_, let body): let b = body.estimatedSize; return (b.width, b.above + 0.2, b.below)
        case .matrix(let rows):
            let sizes = rows.map { row($0.map(\.estimatedSize)) }, height = sizes.reduce(0) { $0 + $1.above + $1.below } + 0.2 * Double(max(0, rows.count - 1))
            return ((sizes.map(\.width).max() ?? 0) + 0.8 * Double(max(0, (rows.first?.count ?? 1) - 1)), height / 2 + 0.25, height / 2 - 0.25)
        }
    }
}
