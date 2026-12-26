import Foundation

extension Equation {
    /// LaTeXの限られた記法から作る。対応する命令は`supportedLaTeXCommands`にある。
    /// 未対応の命令や記法は無視せず、位置を付けて`SlideError.invalidModel`にする。
    public init(latex: String, display: Display = .block) throws {
        var parser = LaTeXParser(latex); let expression = try parser.expression()
        try expression.validate(); self.init(expression, display: display)
    }
    /// 対応する命令。環境は`\begin{matrix}`の形で入れる。
    public static var supportedLaTeXCommands: Set<String> { LaTeXParser.commands }
}

private struct LaTeXParser {
    private static let symbols: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ", "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "ϕ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "pm": "±", "mp": "∓", "times": "×", "div": "÷", "cdot": "⋅", "ast": "∗", "circ": "∘", "oplus": "⊕", "otimes": "⊗", "cap": "∩", "cup": "∪", "wedge": "∧", "vee": "∨", "setminus": "∖",
        "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠", "equiv": "≡", "approx": "≈", "sim": "∼", "simeq": "≃", "cong": "≅", "propto": "∝", "ll": "≪", "gg": "≫",
        "in": "∈", "notin": "∉", "ni": "∋", "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇", "perp": "⊥", "parallel": "∥", "mid": "∣",
        "to": "→", "rightarrow": "→", "leftarrow": "←", "leftrightarrow": "↔", "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔", "mapsto": "↦", "uparrow": "↑", "downarrow": "↓",
        "infty": "∞", "partial": "∂", "nabla": "∇", "forall": "∀", "exists": "∃", "emptyset": "∅", "neg": "¬", "angle": "∠", "triangle": "△", "therefore": "∴", "because": "∵",
        "ldots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱", "prime": "′", "hbar": "ℏ", "ell": "ℓ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ",
        "langle": "⟨", "rangle": "⟩", "lfloor": "⌊", "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉", "|": "‖",
        "{": "{", "}": "}", "%": "%", "$": "$", "#": "#", "&": "&", "_": "_", ",": "\u{2009}", ":": "\u{205F}", ";": "\u{2005}", " ": "\u{2004}", "quad": "\u{2003}", "qquad": "\u{2003}\u{2003}"
    ]
    private static let operators: [String: String] = ["sum": "∑", "prod": "∏", "coprod": "∐", "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮", "bigcup": "⋃", "bigcap": "⋂"]
    private static let functions: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "log", "ln", "exp", "det", "dim", "ker", "gcd", "arg", "deg", "hom"]
    private static let limits: Set<String> = ["lim", "max", "min", "sup", "inf", "limsup", "liminf"]
    private static let accents: [String: String] = ["hat": "\u{0302}", "widehat": "\u{0302}", "check": "\u{030C}", "tilde": "\u{0303}", "widetilde": "\u{0303}", "acute": "\u{0301}", "grave": "\u{0300}", "dot": "\u{0307}", "ddot": "\u{0308}", "breve": "\u{0306}", "bar": "\u{0304}", "overline": "\u{0305}", "vec": "\u{20D7}"]
    private static let environments: [String: (String, String)?] = ["matrix": (String, String)?.none, "pmatrix": ("(", ")"), "bmatrix": ("[", "]"), "Bmatrix": ("{", "}"), "vmatrix": ("|", "|"), "Vmatrix": ("‖", "‖"), "cases": ("{", "")]
    private static let structures: Set<String> = ["frac", "dfrac", "tfrac", "sqrt", "text", "mathrm", "operatorname", "mathbb", "mathbf", "left", "right", "begin", "end", "\\"]
    static let commands = Set((Array(symbols.keys) + operators.keys + functions + limits + accents.keys + structures).map { "\\" + $0 } + environments.keys.map { "\\begin{\($0)}" })
    /// 総和などの中身が、その前で終わる記号。
    private static let breaks: Set<Character> = Set("+-=<>,;:±∓≤≥≠≡≈∼≃≅∝≪≫∈∉∋⊂⊆⊃⊇→←↔⇒⇐⇔↦∴∵")

    private enum Token: Equatable { case character(Character), command(String), end }
    private let source: [Character]
    private var index = 0, depth = 0
    init(_ text: String) { source = Array(text) }

    // MARK: 字句

    private func failure(_ message: String, at position: Int? = nil) -> SlideError { .invalidModel(detail: "LaTeXの\((position ?? index) + 1)文字目: \(message)") }
    private mutating func skipSpace() { while index < source.count, source[index].isWhitespace { index += 1 } }
    private mutating func peek() -> Token { let start = index; defer { index = start }; return next() }
    private mutating func next() -> Token {
        skipSpace(); guard index < source.count else { return .end }
        let character = source[index]; index += 1
        guard character == "\\" else { return .character(character) }
        guard index < source.count else { return .command("") }
        var name = String(source[index]); index += 1
        if name.first!.isASCII, name.first!.isLetter { while index < source.count, source[index].isASCII, source[index].isLetter { name.append(source[index]); index += 1 } }
        else if name.first!.isWhitespace { name = " " }
        return .command(name)
    }
    private mutating func expect(_ token: Token, _ message: String) throws { skipSpace(); let start = index; guard next() == token else { throw failure(message, at: start) } }

    // MARK: 式

    mutating func expression() throws -> MathExpression {
        let items = try row { $0 == .end }; skipSpace()
        guard !items.isEmpty else { throw failure("式がありません") }
        return .row(items)
    }
    private mutating func row(until stops: (Token) -> Bool) throws -> [MathExpression] {
        var items: [MathExpression] = []
        while true {
            let token = peek(); if stops(token) { return items }
            skipSpace()
            switch token {
            case .end: throw failure("式の途中で終わっています")
            case .character("}"): throw failure("対応する{がありません")
            case .character("&"), .command("\\"): throw failure("行列の外では使えません")
            case .command("right"): throw failure(#"対応する\leftがありません"#)
            case .command("end"): throw failure(#"対応する\beginがありません"#)
            default: items += try item(until: stops)
            }
        }
    }
    /// 上付き・下付きを含む一まとまり。
    private mutating func item(until stops: (Token) -> Bool) throws -> [MathExpression] {
        depth += 1; defer { depth -= 1 }
        skipSpace(); let start = index
        guard depth <= 60 else { throw failure("入れ子が深すぎます") }
        let token = next()
        if case .command(let name) = token {
            if let symbol = Self.operators[name] {
                let (lower, upper) = try scripts(); return [.nary(symbol, lower: lower, upper: upper, body: .row(try operand(until: stops)))]
            }
            if Self.limits.contains(name) {
                let (lower, upper) = try scripts(); guard upper == nil else { throw failure("この関数に上付きは使えません", at: start) }
                guard let lower else { return [.function(name, .row(try argument(until: stops)))] }
                return [.limit(name, under: lower, body: .row(try operand(until: stops)))]
            }
            if Self.functions.contains(name) || name == "operatorname" {
                let title = name == "operatorname" ? try words() : name, (lower, upper) = try scripts()
                guard !title.isEmpty, title.allSatisfy(\.isLetter) else { throw failure("関数名は文字だけで書きます", at: start) }
                if lower == nil, upper == nil { return [.function(title, .row(try argument(until: stops)))] }
                return [Self.attach(.text(title), lower, upper)]
            }
        }
        if token == .character("^") || token == .character("_") { throw failure("上付き・下付きの土台がありません", at: start) }
        let base = try atom(token, at: start); let (lower, upper) = try scripts()
        return [Self.attach(base, lower, upper)]
    }
    private static func attach(_ base: MathExpression, _ lower: MathExpression?, _ upper: MathExpression?) -> MathExpression {
        switch (lower, upper) {
        case (nil, nil): base
        case (let lower?, nil): .subscript(base, lower)
        case (nil, let upper?): .superscript(base, upper)
        case (let lower?, let upper?): .subSuperscript(base, sub: lower, sup: upper)
        }
    }
    private mutating func scripts() throws -> (MathExpression?, MathExpression?) {
        var lower: MathExpression?, upper: [MathExpression] = [], hasUpper = false
        while true {
            let token = peek(); skipSpace(); let start = index
            switch token {
            case .character("'"): guard !hasUpper else { throw failure("上付きが重なっています", at: start) }; _ = next(); upper.append(.symbol("′"))
            case .character("^"): guard !hasUpper else { throw failure("上付きが重なっています", at: start) }; _ = next(); upper.append(try group()); hasUpper = true
            case .character("_"): guard lower == nil else { throw failure("下付きが重なっています", at: start) }; _ = next(); lower = try group()
            default: return (lower, upper.isEmpty ? nil : .row(upper))
            }
        }
    }
    /// 総和や極限の中身。次の足し算や等号の手前まで。
    private mutating func operand(until stops: (Token) -> Bool) throws -> [MathExpression] {
        var items: [MathExpression] = []
        while true {
            let token = peek(); if stops(token) || token == .end { return items }
            if !items.isEmpty {
                switch token {
                case .character(let c) where Self.breaks.contains(c) || ")]".contains(c): return items
                case .command(let name) where Self.symbols[name].map({ $0.count == 1 && Self.breaks.contains($0.first!) }) ?? false: return items
                default: break
                }
            }
            if [.character("&"), .character("}"), .command("\\"), .command("right"), .command("end")].contains(token) { return items }
            items += try item(until: stops)
        }
    }
    /// 関数の引数。丸括弧で始まれば、対応する括弧まで。
    private mutating func argument(until stops: (Token) -> Bool) throws -> [MathExpression] {
        let token = peek()
        if stops(token) || token == .end || [.character("&"), .character("}"), .character(")"), .character("]"), .command("\\"), .command("right"), .command("end")].contains(token) { return [] }
        if case .character(let c) = token, Self.breaks.contains(c) { return [] }
        if case .command(let name) = token, let symbol = Self.symbols[name], symbol.count == 1, Self.breaks.contains(symbol.first!) { return [] }
        guard token == .character("(") else { return try item(until: stops) }
        _ = next(); let inner = try row { $0 == .character(")") }; _ = next()
        let (lower, upper) = try scripts()
        return [.symbol("(")] + inner + [Self.attach(.symbol(")"), lower, upper)]
    }
    /// 波括弧の中身、または次の一つ。
    private mutating func group() throws -> MathExpression {
        depth += 1; defer { depth -= 1 }
        skipSpace(); let start = index
        guard depth <= 60 else { throw failure("入れ子が深すぎます") }
        let token = next()
        switch token {
        case .end: throw failure("引数がありません", at: start)
        case .character("^"), .character("_"), .character("}"), .character("&"): throw failure("引数がありません", at: start)
        case .character(let c) where c.isASCII && c.isNumber: return .number(String(c))
        default: return try atom(token, at: start)
        }
    }
    private mutating func atom(_ token: Token, at start: Int) throws -> MathExpression {
        switch token {
        case .end: throw failure("式の途中で終わっています", at: start)
        case .character("{"): let items = try row { $0 == .character("}") }; _ = next(); return .row(items)
        case .character(let c) where "$#%".contains(c): throw failure("\(c)は使えません", at: start)
        case .character("~"): return .symbol("\u{2004}")
        case .character("'"): return .superscript(.row([]), .symbol("′"))
        case .character(let c):
            if c.isASCII, c.isNumber {
                var text = String(c)
                while index < source.count, source[index].isASCII, source[index].isNumber || source[index] == "." && !text.contains(".") && index + 1 < source.count && source[index + 1].isASCII && source[index + 1].isNumber { text.append(source[index]); index += 1 }
                return .number(text)
            }
            return c.isLetter ? .identifier(String(c)) : .symbol(String(c))
        case .command(let name):
            if let symbol = Self.symbols[name] { return MathToken.split(symbol).first?.kind == .identifier ? .identifier(symbol) : .symbol(symbol) }
            if let mark = Self.accents[name] { return .accent(mark, try group()) }
            switch name {
            case "frac", "dfrac", "tfrac": let top = try group(); return .fraction(top, try group())
            case "sqrt":
                guard peek() == .character("[") else { return .root(try group(), degree: nil) }
                _ = next(); let degree = try row { $0 == .character("]") }; _ = next()
                return .root(try group(), degree: .row(degree))
            case "text", "mathrm": let text = try words(); guard !text.isEmpty else { throw failure("文字がありません", at: start) }; return .text(text)
            case "mathbb", "mathbf": return try alphabet(name, at: start)
            case "left":
                let open = try delimiter(), items = try row { $0 == .command("right") }; _ = next()
                return .delimited(open: open, close: try delimiter(), [.row(items)])
            case "begin": return try environment(at: start)
            default: throw failure("\\\(name)には対応していません", at: start)
            }
        }
    }
    /// 波括弧の中の、式として読まない文字。
    private mutating func words() throws -> String {
        try expect(.character("{"), "{が要ります"); let start = index
        while index < source.count, source[index] != "}" {
            guard !"\\{$".contains(source[index]) else { throw failure("文字の中では使えません") }; index += 1
        }
        guard index < source.count else { throw failure("}がありません") }
        defer { index += 1 }; return String(source[start..<index])
    }
    private func scalar(_ value: UInt32) -> String { String(Character(Unicode.Scalar(value)!)) }
    private mutating func alphabet(_ name: String, at start: Int) throws -> MathExpression {
        let special: [Character: String] = ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ"], text = try words()
        let letters = try text.map { c -> String in
            guard c.isASCII, let value = c.asciiValue.map(UInt32.init), (65...90).contains(value) || (97...122).contains(value) else { throw failure("\\\(name)には英字だけを使えます", at: start) }
            if name == "mathbb", let letter = special[c] { return letter }
            let upper: UInt32 = name == "mathbb" ? 0x1D538 : 0x1D400; return scalar(value < 97 ? upper + value - 65 : upper + 26 + value - 97)
        }
        guard !letters.isEmpty else { throw failure("文字がありません", at: start) }
        return .identifier(letters.joined())
    }
    private mutating func delimiter() throws -> String {
        skipSpace(); let start = index
        switch next() {
        case .character("."): return ""
        case .character(let c) where "()[]|/".contains(c): return String(c)
        case .command(let name) where ["{", "}", "|", "langle", "rangle", "lfloor", "rfloor", "lceil", "rceil"].contains(name): return Self.symbols[name]!
        default: throw failure("括弧が要ります", at: start)
        }
    }
    private mutating func environment(at start: Int) throws -> MathExpression {
        let name = try words(); guard let brackets = Self.environments[name] else { throw failure("\(name)環境には対応していません", at: start) }
        var rows: [[MathExpression]] = [[]]
        while true {
            let cell = try row { [.character("&"), .command("\\"), .command("end")].contains($0) }; rows[rows.count - 1].append(.row(cell))
            let token = next()
            if token == .command("\\") { rows.append([]) } else if token == .command("end") { break }
        }
        let closing = index; guard try words() == name else { throw failure("\\begin{\(name)}と組になっていません", at: closing) }
        // 最後の改行のあとの空の行は数えない。
        if rows.count > 1, rows.last == [.row([])] { rows.removeLast() }
        guard let width = rows.map(\.count).max() else { throw failure("行がありません", at: start) }
        let matrix = MathExpression.matrix(rows.map { $0 + Array(repeating: .row([]), count: width - $0.count) })
        return brackets.map { .delimited(open: $0.0, close: $0.1, [matrix]) } ?? matrix
    }
}
