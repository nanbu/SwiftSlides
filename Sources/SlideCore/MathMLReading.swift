import Foundation

extension NativeDetails.EquationNode {
    private var token: String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    private func row(_ nodes: [NativeDetails.EquationNode]) -> MathExpression? {
        var result: [MathExpression] = [], index = 0
        while index < nodes.count {
            let node = nodes[index]
            // かっこは、対応する閉じかっこまでを一つにまとめる。
            if node.kind == .operatorToken, node.attributes["fence"] == "true", node.attributes["form"] == "prefix" {
                var depth = 0, end: Int?
                for i in index..<nodes.count where nodes[i].kind == .operatorToken && nodes[i].attributes["fence"] == "true" {
                    depth += nodes[i].attributes["form"] == "prefix" ? 1 : -1; if depth == 0 { end = i; break }
                }
                if let end {
                    var items: [MathExpression] = [], start = index + 1
                    for i in index + 1...end where i == end || nodes[i].attributes["separator"] == "true" { guard let item = row(Array(nodes[start..<i])) else { return nil }; items.append(item); start = i + 1 }
                    result.append(.delimited(open: node.token, close: nodes[end].token, items)); index = end + 1; continue
                }
            }
            let rest = Array(nodes[(index + 1)...])
            if let (symbol, lower, upper) = node.largeOperator, !rest.isEmpty {
                guard let body = row(rest) else { return nil }
                result.append(.nary(symbol, lower: lower, upper: upper, body: body)); break
            }
            if node.kind == .under, node.children.count == 2, node.children[0].kind == .operatorToken || node.children[0].kind == .identifier, node.children[0].token.count > 1, !rest.isEmpty {
                guard let under = node.children[1].mathExpression, let body = row(rest) else { return nil }
                result.append(.limit(node.children[0].token, under: under, body: body)); break
            }
            if node.kind == .identifier, node.token.count > 1, rest.first?.token == "\u{2061}", rest.count > 1 {
                guard let body = row(Array(rest.dropFirst())) else { return nil }
                result.append(.function(node.token, body)); break
            }
            guard let item = node.mathExpression else { return nil }
            result.append(item); index += 1
        }
        return result.count == 1 ? result[0] : .row(result)
    }
    private var largeOperator: (String, MathExpression?, MathExpression?)? {
        let signs = "∑∏∐∫∬∭∮⋃⋂⋁⋀"
        if kind == .operatorToken { return signs.contains(token) && !token.isEmpty ? (token, nil, nil) : nil }
        guard [.under, .over, .underOver, .subscriptExpression, .superscript, .subSuperscript].contains(kind), let first = children.first, first.kind == .operatorToken, signs.contains(first.token), !first.token.isEmpty else { return nil }
        let values = children.dropFirst().map(\.mathExpression)
        guard values.allSatisfy({ $0 != nil }) else { return nil }
        switch kind {
        case .under, .subscriptExpression: return (first.token, values[0], nil)
        case .over, .superscript: return (first.token, nil, values[0])
        default: return (first.token, values[0], values[1])
        }
    }
    /// MathMLを式の型にする。表せない構造があればnil。
    package var mathExpression: MathExpression? {
        func child(_ index: Int) -> MathExpression? { children.indices.contains(index) ? children[index].mathExpression : nil }
        func pair(_ make: (MathExpression, MathExpression) -> MathExpression) -> MathExpression? { children.count == 2 ? child(0).flatMap { a in child(1).map { make(a, $0) } } : nil }
        switch kind {
        case .identifier: return token.count > 1 || attributes["mathvariant"] == "normal" ? .text(token) : .identifier(token)
        case .number: return .number(token)
        case .operatorToken: return .symbol(token)
        case .text, .stringLiteral: return .text(text ?? "")
        case .math, .row, .style, .padded, .tableCell: return row(children)
        case .semantics: return child(0)
        case .fraction: return pair { .fraction($0, $1) }
        case .superscript: return pair { .superscript($0, $1) }
        case .subscriptExpression: return pair { .subscript($0, $1) }
        case .subSuperscript: guard let a = child(0), let b = child(1), let c = child(2) else { return nil }; return .subSuperscript(a, sub: b, sup: c)
        case .radical: return name == "mroot" ? pair { .root($0, degree: $1) } : row(children).map { .root($0, degree: nil) }
        case .over: return children.count == 2 && children[1].kind == .operatorToken ? child(0).map { .accent(children[1].token, $0) } : nil
        case .matrix: 
            let rows = children.map { row in row.children.map(\.mathExpression) }
            guard rows.allSatisfy({ $0.allSatisfy { $0 != nil } }) else { return nil }
            return .matrix(rows.map { $0.compactMap(\.self) })
        case .space: return .row([])
        default: return nil
        }
    }
}
