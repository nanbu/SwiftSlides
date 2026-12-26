import Foundation

private typealias Node = NativeDetails.EquationNode
private let mathNamespace = "http://schemas.openxmlformats.org/officeDocument/2006/math"

/// 字句の種類。識別子は文字、数は数字と小数点、記号はそれ以外だけで書く。
package enum MathToken: Equatable, Sendable {
    case identifier, number, symbol
    static func kind(_ character: Character) -> Self {
        character.isLetter ? .identifier : character.isASCII && character.isNumber ? .number : .symbol
    }
    static func split(_ text: String) -> [(kind: Self, text: String)] {
        let characters = Array(text); var result: [(kind: Self, text: String)] = []
        for (index, character) in characters.enumerated() {
            var next = kind(character)
            // 数字に挟まれた点は小数点とみなす。
            if character == ".", index > 0, index + 1 < characters.count, kind(characters[index - 1]) == .number, kind(characters[index + 1]) == .number { next = .number }
            if result.last?.kind == next { result[result.count - 1].text.append(character) } else { result.append((next, String(character))) }
        }
        return result
    }
}

extension MathExpression {
    /// 入れ子の並びをほどき、一つだけの並びを中身に置き換える。同じ式を一通りの形で表す。
    var canonical: MathExpression {
        switch self {
        case .identifier, .number, .symbol, .text: return self
        case .row(let items):
            let flat = items.map(\.canonical).flatMap { item in if case .row(let inner) = item { inner } else { [item] } }
            return flat.count == 1 ? flat[0] : .row(flat)
        case .fraction(let a, let b): return .fraction(a.canonical, b.canonical)
        case .superscript(let a, let b): return .superscript(a.canonical, b.canonical)
        case .subscript(let a, let b): return .subscript(a.canonical, b.canonical)
        case .subSuperscript(let base, let sub, let sup): return .subSuperscript(base.canonical, sub: sub.canonical, sup: sup.canonical)
        case .root(let body, let degree): return .root(body.canonical, degree: degree?.canonical)
        case .nary(let symbol, let lower, let upper, let body): return .nary(symbol, lower: lower?.canonical, upper: upper?.canonical, body: body.canonical)
        case .delimited(let open, let close, let items): return .delimited(open: open, close: close, items.map(\.canonical))
        case .function(let name, let body): return .function(name, body.canonical)
        case .limit(let name, let under, let body): return .limit(name, under: under.canonical, body: body.canonical)
        case .accent(let mark, let body): return .accent(mark, body.canonical)
        case .matrix(let rows): return .matrix(rows.map { $0.map(\.canonical) })
        }
    }
    /// 保存できる式かを確かめる。
    package func validate(depth: Int = 0) throws {
        guard depth <= 64 else { throw SlideError.invalidModel(detail: "数式の入れ子が深すぎます") }
        func token(_ text: String, _ kind: MathToken, _ message: String) throws {
            let parts = MathToken.split(text); guard parts.count == 1, parts[0].kind == kind else { throw SlideError.invalidModel(detail: message) }
        }
        func single(_ text: String, _ name: String) throws { guard text.unicodeScalars.count == 1 else { throw SlideError.invalidModel(detail: "数式の\(name)は1文字です") } }
        func check(_ items: [MathExpression?]) throws { for item in items { try item?.validate(depth: depth + 1) } }
        switch self {
        case .identifier(let text): try token(text, .identifier, "数式の識別子は文字だけで書きます")
        case .number(let text): try token(text, .number, "数式の数は数字と小数点だけで書きます")
        case .symbol(let text): try token(text, .symbol, "数式の記号に文字と数字は使えません")
        case .text(let text): guard !text.isEmpty else { throw SlideError.invalidModel(detail: "数式の中の文字が空です") }
        case .row(let items): try check(items)
        case .fraction(let a, let b), .superscript(let a, let b), .subscript(let a, let b): try check([a, b])
        case .subSuperscript(let base, let sub, let sup): try check([base, sub, sup])
        case .root(let body, let degree): try check([body, degree])
        case .nary(let symbol, let lower, let upper, let body): try single(symbol, "総和や積分の記号"); try check([lower, upper, body])
        case .delimited(let open, let close, let items):
            guard open.unicodeScalars.count <= 1, close.unicodeScalars.count <= 1, !items.isEmpty else { throw SlideError.invalidModel(detail: "数式の括弧は1文字までで、中身が要ります") }
            try check(items)
        case .function(let name, let body): try token(name, .identifier, "数式の関数名は文字だけで書きます"); try check([body])
        case .limit(let name, let under, let body): try token(name, .identifier, "数式の関数名は文字だけで書きます"); try check([under, body])
        case .accent(let mark, let body): try single(mark, "上に付ける記号"); try check([body])
        case .matrix(let rows):
            guard let width = rows.first?.count, (1...255).contains(width), rows.allSatisfy({ $0.count == width }) else { throw SlideError.invalidModel(detail: "行列は、長さのそろった行で作ります") }
            try check(rows.flatMap(\.self))
        }
    }

    // MARK: OMML

    /// 構造だけのOMML。文字の書式は保存する側で加える。
    fileprivate func nodes() -> [Node] {
        func make(_ name: String, _ children: [Node] = [], value: String? = nil, text: String? = nil) -> Node { .init(kind: .native, name: name, namespace: mathNamespace, attributes: value.map { ["val": $0] } ?? [:], text: text, children: children) }
        func run(_ text: String, _ property: Node? = nil) -> Node { make("r", (property.map { [make("rPr", [$0])] } ?? []) + [make("t", text: text)]) }
        func upright(_ text: String) -> Node { run(text, make("sty", value: "p")) }
        func argument(_ name: String, _ value: MathExpression?) -> Node { make(name, value?.nodes() ?? []) }
        func hidden(_ name: String, _ isHidden: Bool) -> [Node] { isHidden ? [make(name, value: "1")] : [] }
        switch self {
        case .identifier(let text), .number(let text), .symbol(let text): return [run(text)]
        case .text(let text): return [run(text, make("nor"))]
        case .row(let items): return items.flatMap { $0.nodes() }
        case .fraction(let a, let b): return [make("f", [make("fPr"), argument("num", a), argument("den", b)])]
        case .superscript(let a, let b): return [make("sSup", [make("sSupPr"), argument("e", a), argument("sup", b)])]
        case .subscript(let a, let b): return [make("sSub", [make("sSubPr"), argument("e", a), argument("sub", b)])]
        case .subSuperscript(let base, let sub, let sup): return [make("sSubSup", [make("sSubSupPr"), argument("e", base), argument("sub", sub), argument("sup", sup)])]
        case .root(let body, let degree): return [make("rad", [make("radPr", hidden("degHide", degree == nil)), argument("deg", degree), argument("e", body)])]
        case .nary(let symbol, let lower, let upper, let body):
            let isIntegral = ("\u{222B}"..."\u{2233}").contains(symbol)
            return [make("nary", [make("naryPr", [make("chr", value: symbol), make("limLoc", value: isIntegral ? "subSup" : "undOvr")] + hidden("subHide", lower == nil) + hidden("supHide", upper == nil)),
                                  argument("sub", lower), argument("sup", upper), argument("e", body)])]
        case .delimited(let open, let close, let items): return [make("d", [make("dPr", [make("begChr", value: open), make("endChr", value: close)])] + items.map { argument("e", $0) })]
        case .function(let name, let body): return [make("func", [make("funcPr"), make("fName", [upright(name)]), argument("e", body)])]
        case .limit(let name, let under, let body):
            return [make("func", [make("funcPr"), make("fName", [make("limLow", [make("limLowPr"), make("e", [upright(name)]), argument("lim", under)])]), argument("e", body)])]
        case .accent(let mark, let body): return [make("acc", [make("accPr", [make("chr", value: mark)]), argument("e", body)])]
        case .matrix(let rows):
            let columns = make("mcs", [make("mc", [make("mcPr", [make("count", value: String(rows.first?.count ?? 0)), make("mcJc", value: "center")])])])
            return [make("m", [make("mPr", [columns])] + rows.map { make("mr", $0.map { argument("e", $0) }) })]
        }
    }
}

extension Equation {
    /// 新しく書くOMML。元の文書にしかない構造を持つ数式はnil。
    package func markup() throws -> NativeDetails.EquationNode? {
        guard sourceHash == nil, let expression else { return nil }
        try expression.validate(); return Self.markup(expression, display)
    }
    private static func markup(_ expression: MathExpression, _ display: Display) -> NativeDetails.EquationNode {
        let math = Node(kind: .math, name: "oMath", namespace: mathNamespace, children: expression.nodes())
        return display == .inline ? math : .init(kind: .paragraph, name: "oMathPara", namespace: mathNamespace, children: [math])
    }
    /// 読み取った数式。作り直しても同じになるときだけ、原本との対応を外す。
    init(_ native: NativeDetails.Equation) {
        let root = native.root, display: Display = root.kind == .paragraph || root.attributes["display"] == "block" ? .block : .inline
        if native.dialect == .mathML, let expression = root.mathExpression?.canonical, (try? expression.validate()) != nil { self.init(expression, display: display, lexicalText: native.lexicalText, sourceHash: native.identity); return }
        guard native.dialect == .omml, let math = root.name == "oMath" ? root : root.only("oMath"), let expression = math.expression()?.canonical else {
            self.init(lexicalText: native.lexicalText, display: display, sourceHash: native.identity); return
        }
        if root.hasUniformRuns, root.normalized == Self.markup(expression, display).normalized { self.init(expression, display: display) }
        else { self.init(expression, display: display, lexicalText: native.lexicalText, sourceHash: native.identity) }
    }
}

extension NativeDetails.EquationNode {
    fileprivate var isMath: Bool { [mathNamespace, "http://purl.oclc.org/ooxml/officeDocument/math"].contains(namespace) }
    fileprivate var value: String? { attributes["val"] ?? attributes["\(namespace)|val"] }
    private var isOn: Bool { !["0", "off", "false"].contains(value ?? "1") }
    fileprivate func only(_ name: String) -> Self? { let found = children.filter { $0.isMath && $0.name == name }; return found.count == 1 ? found[0] : nil }
    private func property(_ container: String, _ name: String) -> Self? { only(container)?.only(name) }

    // MARK: 読み取り

    /// 引数の中身。分からない構造が一つでもあればnil。
    fileprivate func expression() -> MathExpression? {
        var items: [MathExpression] = []
        for child in children where !(child.isMath && ["argPr", "ctrlPr"].contains(child.name)) {
            guard let item = child.item() else { return nil }; items.append(item)
        }
        return .row(items)
    }
    private func argument(_ name: String) -> MathExpression? { only(name)?.expression() }
    /// 立体で書かれた関数名。
    private var functionName: String? {
        guard !children.isEmpty, children.allSatisfy({ $0.isMath && $0.name == "r" }) else { return nil }
        let name = children.compactMap(\.runText).joined(), parts = MathToken.split(name)
        return parts.count == 1 && parts[0].kind == .identifier ? name : nil
    }
    private var runText: String? {
        guard children.allSatisfy({ $0.isMath && ["rPr", "t"].contains($0.name) || $0.isDrawingProperties }) else { return nil }
        return children.filter { $0.isMath && $0.name == "t" }.map { $0.text ?? "" }.joined()
    }
    private func item() -> MathExpression? {
        guard isMath else { return nil }
        switch name {
        case "r":
            guard let text = runText else { return nil }
            if property("rPr", "nor")?.isOn == true { return text.isEmpty ? .row([]) : .text(text) }
            guard property("rPr", "scr") == nil else { return nil }
            let isUpright = property("rPr", "sty")?.value == "p"
            return .row(MathToken.split(text).map { part in switch part.kind { case .identifier: isUpright ? .text(part.text) : .identifier(part.text); case .number: .number(part.text); case .symbol: .symbol(part.text) } })
        case "f":
            guard ["bar", nil].contains(property("fPr", "type")?.value), let a = argument("num"), let b = argument("den") else { return nil }; return .fraction(a, b)
        case "sSup": guard let a = argument("e"), let b = argument("sup") else { return nil }; return .superscript(a, b)
        case "sSub": guard let a = argument("e"), let b = argument("sub") else { return nil }; return .subscript(a, b)
        case "sSubSup": guard let base = argument("e"), let sub = argument("sub"), let sup = argument("sup") else { return nil }; return .subSuperscript(base, sub: sub, sup: sup)
        case "rad":
            guard let body = argument("e"), let degree = argument("deg") else { return nil }
            return .root(body, degree: property("radPr", "degHide")?.isOn == true ? nil : degree)
        case "nary":
            guard let body = argument("e"), let lower = argument("sub"), let upper = argument("sup") else { return nil }
            return .nary(property("naryPr", "chr").map { $0.value ?? "" } ?? "\u{222B}", lower: property("naryPr", "subHide")?.isOn == true ? nil : lower, upper: property("naryPr", "supHide")?.isOn == true ? nil : upper, body: body)
        case "d":
            guard ["|", nil].contains(property("dPr", "sepChr")?.value) else { return nil }
            let items = children.filter { $0.isMath && $0.name == "e" }.compactMap { $0.expression() }
            guard !items.isEmpty, items.count == children.count(where: { $0.isMath && $0.name == "e" }) else { return nil }
            return .delimited(open: property("dPr", "begChr").map { $0.value ?? "" } ?? "(", close: property("dPr", "endChr").map { $0.value ?? "" } ?? ")", items)
        case "func":
            guard let name = only("fName"), let body = argument("e") else { return nil }
            if let text = name.functionName { return .function(text, body) }
            guard name.children.count(where: { $0.name != "ctrlPr" }) == 1, let limit = name.only("limLow"), let text = limit.only("e")?.functionName, let under = limit.argument("lim") else { return nil }
            return .limit(text, under: under, body: body)
        case "acc": return argument("e").map { .accent(property("accPr", "chr").map { $0.value ?? "" } ?? "\u{0302}", $0) }
        case "bar": return property("barPr", "pos")?.value == "top" ? argument("e").map { .accent("\u{0305}", $0) } : nil
        case "m":
            var rows: [[MathExpression]] = []
            for row in children where row.isMath && row.name == "mr" {
                let cells = row.children.filter { $0.isMath && $0.name == "e" }.compactMap { $0.expression() }
                guard cells.count == row.children.count(where: { $0.name == "e" }), !cells.isEmpty else { return nil }; rows.append(cells)
            }
            return rows.isEmpty ? nil : .matrix(rows)
        default: return nil
        }
    }

    // MARK: 比較

    fileprivate var isDrawingProperties: Bool { name == "rPr" && [NS.a, NS.strictA].contains(namespace) }
    /// 数式の全部の文字が同じ書式か。斜体と数式用の書体、校正の印は書式の違いに数えない。
    package var hasUniformRuns: Bool {
        var formats: Set<String> = []
        func visit(_ node: Self) {
            if node.isMath, node.name == "r" { formats.insert(node.children.first(where: \.isDrawingProperties).map(format) ?? "") }
            for child in node.children { visit(child) }
        }
        func format(_ node: Self) -> String {
            let ignored: Set<String> = ["lang", "altLang", "dirty", "err", "i", "smtClean"]
            let values = node.attributes.filter { !(node.isDrawingProperties && ignored.contains($0.key)) }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            let children = node.children.filter { !($0.name == "latin" && $0.attributes["typeface"] == "Cambria Math") }.map(format)
            let result = (values + children).joined(separator: " "); return node.isDrawingProperties && result.isEmpty ? "" : "(\(node.name) \(result))"
        }
        visit(self); return formats.count <= 1
    }
    /// 表示の変わらない書き方の違いをならした形。
    fileprivate var normalized: String {
        /// 省略したときと同じ意味の値。
        func isDefault(_ node: Self, in parent: Self) -> Bool {
            switch (parent.name, node.name) {
            case (_, "ctrlPr"): true
            case ("oMathParaPr", "jc"): node.value == "centerGroup"
            case ("fPr", "type"): node.value == "bar"
            case ("rPr", "sty"): node.value == "i"
            case ("dPr", "begChr"): node.value == "("
            case ("dPr", "endChr"): node.value == ")"
            case ("dPr", "sepChr"): node.value == "|"
            case ("dPr", "grow"), ("naryPr", "grow"): node.isOn
            case ("accPr", "chr"): node.value == "\u{0302}"
            case ("naryPr", "chr"): node.value == "\u{222B}"
            case ("mPr", "baseJc"): node.value == "center"
            case ("mPr", "plcHide"): true
            case ("rPr", "nor"), ("rPr", "lit"), ("rPr", "aln"), ("radPr", "degHide"), ("naryPr", "subHide"), ("naryPr", "supHide"), ("sSubSupPr", "alnScr"): !node.isOn
            default: false
            }
        }
        func flags(_ node: Self) -> String { ["nor", "lit", "aln", "degHide", "subHide", "supHide", "alnScr"].contains(node.name) ? "1" : node.value ?? "" }
        func write(_ node: Self) -> String {
            var parts: [String] = [], pending: (format: String, text: String)?
            func flush() { if let run = pending { parts.append("(r \(run.format) \(run.text.debugDescription))") }; pending = nil }
            for child in node.children where !child.isDrawingProperties && !isDefault(child, in: node) {
                if child.isMath, child.name == "r", let text = child.runText {
                    // 文字を含まない部分では、立体の指定は見た目を変えない。
                    let hasLetters = MathToken.split(text).contains { $0.kind == .identifier }
                    let format = child.only("rPr").map { properties in properties.children.filter { !isDefault($0, in: properties) && !($0.name == "sty" && $0.value == "p" && !hasLetters) }.map(write).joined() } ?? ""
                    if pending?.format == format { pending?.text += text } else { flush(); pending = (format, text) }
                } else {
                    flush(); let text = write(child)
                    if !(child.name.hasSuffix("Pr") && text == "(\(child.name) )") { parts.append(text) }
                }
            }
            flush(); return "(\(node.isMath ? "" : node.namespace + "|")\(node.name) \(node.children.isEmpty ? flags(node) : "")\(parts.joined()))"
        }
        return write(self)
    }
}
