import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 60, width: 500, height: 90)
private func x(_ name: String = "x") -> MathExpression { .identifier(name) }
private func deck(_ equations: [Equation], style: TextStyle = .init()) -> Presentation { var slide = Slide(); for equation in equations { slide.addEquation(equation, frame: frame, style: style) }; return Presentation(slides: [slide]) }
private func equation(_ p: Presentation, _ index: Int = 0) -> Equation? { p.slides[0].elements[index].text?.paragraphs[0].runs.compactMap(\.equation).first }
private func expression(_ latex: String) throws -> MathExpression? { try Equation(latex: latex).expression }

@Test func everyMathStructureRoundTrips() throws {
    let one = MathExpression.number("1"), all: [MathExpression] = [
        x(), .number("3.14"), .symbol("∞"), .text("かつ 又は "), .row([x("a"), .symbol("+"), x("b"), one, .number("2")]), .fraction(x("a"), .row([])), .superscript(x(), one), .subscript(x(), x("i")), .subSuperscript(x(), sub: x("i"), sup: one),
        .root(x(), degree: nil), .root(x(), degree: .number("3")), .nary("∑", lower: .row([x("i"), .symbol("="), one]), upper: x("n"), body: x("a")), .nary("∫", lower: nil, upper: nil, body: x("f")), .nary("∏", lower: x("i"), upper: nil, body: x("p")),
        .delimited(open: "(", close: ")", [x("a"), x("b")]), .delimited(open: "{", close: "", [x()]), .function("sin", x("θ")), .limit("lim", under: .row([x("n"), .symbol("→"), .symbol("∞")]), body: x("a")), .accent("\u{20D7}", x("v")), .accent("\u{0302}", x("v")), .matrix([[one, x()], [.row([]), x("y")]]),
        .fraction(.root(.fraction(x(), .superscript(x("y"), .number("2"))), degree: nil), .delimited(open: "[", close: "]", [.matrix([[x()]])]))
    ]
    for display in [Equation.Display.block, .inline] {
        let p = deck(all.map { Equation($0, display: display) }, style: .init(font: .init(size: 28), bold: true, color: .theme(.accent2))), result = try p.write(), q = try Presentation(data: result.data)
        #expect(result.warnings.isEmpty && q.slides[0].elements.count == all.count)
        for index in all.indices { #expect(q.slides[0].elements[index].text == p.slides[0].elements[index].text, "\(all[index])") }
        #expect(try q.write().data == result.data)
    }
    // 同じ式を、一通りの形で持つ。
    #expect(Equation(.row([.row([x("a"), .row([])]), .row([x("b")])])) == Equation(.row([x("a"), x("b")])) && Equation(.row([x()])).expression == x())
}
@Test func equationsHaveATextForOtherApps() throws {
    var p = deck([try Equation(latex: #"\frac{a}{b} + 1"#)], style: .init(font: .init(size: 30))); p.slides[0].addText("前", frame: frame)
    try p.slides[0].elements[1].editText { $0.paragraphs[0].runs.append(.init(equation: try Equation(latex: "x^2", display: .inline))); $0.paragraphs[0].runs.append(.init("後")) }
    let data = try p.write().data, root = try slideRoot(data), choices = root.descendants("AlternateContent", ns: "http://schemas.openxmlformats.org/markup-compatibility/2006")
    #expect(choices.map { $0.children.map(\.name) } == [["Choice", "Fallback"], ["Choice", "Fallback"]] && choices.allSatisfy { $0.children[0].attr("Requires") == "a14" })
    #expect(choices.map { $0.children[1].descendants("t").map(\.text) } == [["ab+1"], ["x2"]] && choices[0].children[1].descendants("rPr").first?.attr("sz") == "3000")
    let math = choices[0].children[0]
    #expect(math.descendants("rPr").allSatisfy { $0.attr("sz") == "3000" && $0.child("latin")?.attr("typeface") == "Cambria Math" } && math.descendants("ctrlPr", ns: mathNS).count == 1)
    #expect(try saved(p).slides[0].elements[1].text?.plainText == "前x2後")
    // Strictの文書では、その名前空間で書く。
    var strict = try Presentation(data: fixture("math-3d-strict.pptx")); strict.slides[0].addEquation(Equation(x("q")), frame: frame)
    let written = try strict.write().data
    #expect(try slideRoot(written).xml.contains("http://purl.oclc.org/ooxml/officeDocument/math")); #expect(try Presentation(data: written).slides[0].elements.last?.text == strict.slides[0].elements.last?.text)
}
private let mathNS = "http://schemas.openxmlformats.org/officeDocument/2006/math"
/// 一つ目の数式のOMMLを差し替えた文書。
private func math(_ xml: String) throws -> Data {
    try rewritten(deck([Equation(x())]).write().data) { parts in
        let text = String(decoding: parts["ppt/slides/slide1.xml"]!, as: UTF8.self), start = text.range(of: "<m:oMathPara")!, end = text.range(of: "</m:oMathPara>")!
        parts["ppt/slides/slide1.xml"] = Data(text.replacingCharacters(in: start.lowerBound..<end.upperBound, with: "<m:oMathPara xmlns:m=\"\(mathNS)\">\(xml)</m:oMathPara>").utf8)
    }
}
private func run(_ text: String, _ format: String = "<a:rPr i=\"1\"><a:latin typeface=\"Cambria Math\"/></a:rPr>") -> String { "<m:r>\(format)<m:t>\(text)</m:t></m:r>" }

@Test func equationsOfOtherAppsAreRead() throws {
    // まとめて書かれた字句、省略した既定値、見た目を変えない指定。
    let source = try math("<m:oMathParaPr><m:jc m:val=\"centerGroup\"/></m:oMathParaPr><m:oMath>\(run("ab+2.5"))<m:r><m:rPr><m:sty m:val=\"p\"/></m:rPr><a:rPr lang=\"ja-JP\" i=\"0\"/><m:t>=</m:t></m:r><m:d><m:dPr><m:ctrlPr/></m:dPr><m:e>\(run("x"))</m:e></m:d><m:nary><m:naryPr><m:limLoc m:val=\"subSup\"/><m:grow m:val=\"on\"/><m:subHide m:val=\"on\"/><m:supHide m:val=\"1\"/></m:naryPr><m:sub/><m:sup/><m:e>\(run("f"))</m:e></m:nary></m:oMath>")
    var p = try Presentation(data: source), value = try #require(equation(p))
    let expected = MathExpression.row([x("ab"), .symbol("+"), .number("2.5"), .symbol("="), .delimited(open: "(", close: ")", [x()]), .nary("∫", lower: nil, upper: nil, body: x("f"))])
    #expect(value == Equation(expected)); #expect(try p.write().data == source)
    // 作り直しても同じ数式は、別の場所へ写せる。
    p.slides[0].addEquation(value, frame: frame); #expect(equation(try saved(p), 1) == value)
    // 表せる構造に、表せない指定が付いた数式は、読めるが写せない。
    let kept = ["<m:oMathParaPr><m:jc m:val=\"left\"/></m:oMathParaPr><m:oMath>\(run("x"))</m:oMath>", "<m:oMath>\(run("x"))\(run("y", "<a:rPr sz=\"4000\"/>"))</m:oMath>", "<m:oMath><m:r><m:rPr><m:sty m:val=\"p\"/></m:rPr><m:t>d</m:t></m:r></m:oMath>", "<m:oMath><m:bar><m:barPr><m:pos m:val=\"top\"/></m:barPr><m:e>\(run("x"))</m:e></m:bar></m:oMath>",
        "<m:oMath><m:nary><m:naryPr><m:chr m:val=\"∑\"/><m:limLoc m:val=\"subSup\"/></m:naryPr><m:sub/><m:sup/><m:e>\(run("x"))</m:e></m:nary></m:oMath>"]
    // 型にない構造は、字句だけを読む。
    let unknown = ["<m:oMath><m:f><m:fPr><m:type m:val=\"lin\"/></m:fPr><m:num>\(run("a"))</m:num><m:den>\(run("b"))</m:den></m:f></m:oMath>", "<m:oMath><m:eqArr><m:e>\(run("a"))</m:e></m:eqArr></m:oMath>", "<m:oMath>\(run("a"))<u:new xmlns:u=\"urn:fictional\"/></m:oMath>", "<m:oMath><m:d><m:dPr><m:sepChr m:val=\";\"/></m:dPr><m:e>\(run("a"))</m:e></m:d></m:oMath>", "<m:oMath><m:groupChr><m:e>\(run("a"))</m:e></m:groupChr></m:oMath>", "<m:oMath><m:r><m:rPr><m:scr m:val=\"fraktur\"/></m:rPr><m:t>a</m:t></m:r></m:oMath>"]
    for (xml, isModeled) in kept.map({ ($0, true) }) + unknown.map({ ($0, false) }) {
        let data = try math(xml); p = try Presentation(data: data); value = try #require(equation(p))
        #expect((value.expression != nil) == isModeled && !value.lexicalText.isEmpty, "\(xml)"); #expect(try p.write().data == data)
        // 隣に文字を足しても、数式のXMLは変わらない。
        var edited = p; try edited.slides[0].elements[0].editText { $0.paragraphs[0].runs.append(.init("後")) }
        #expect(equation(try saved(edited)) == value); #expect(try slideRoot(edited.write().data).descendants("oMathPara", ns: mathNS).map(\.xml) == slideRoot(data).descendants("oMathPara", ns: mathNS).map(\.xml))
        edited = p; edited.slides[0].addEquation(value, frame: frame); #expect(throws: SlideError.self, "\(xml)") { try edited.write(options: .init(losses: .report)) }
    }
}
@Test func formattingAnEquationKeepsItsStructure() throws {
    let data = try math("<m:oMath><m:f><m:fPr><m:type m:val=\"skw\"/><m:ctrlPr><a:rPr i=\"1\"/></m:ctrlPr></m:fPr><m:num>\(run("a"))</m:num><m:den><m:r><m:t>b</m:t></m:r></m:den></m:f></m:oMath>")
    var p = try Presentation(data: data)
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].style.font.size = 40; $0.paragraphs[0].runs[0].style.fill = .solid(.rgb("AA2222")) }
    let written = try p.write().data, root = try #require(slideRoot(written).descendants("oMath", ns: mathNS).first)
    #expect(root.descendants("type", ns: mathNS).count == 1 && root.descendants("rPr").map { $0.attr("sz") } == ["4000", "4000", "4000"] && root.descendants("srgbClr").count == 3)
    #expect(root.descendants("r", ns: mathNS).allSatisfy { $0.children.last?.name == "t" }); #expect(try Presentation(data: written).slides[0].elements[0].text?.paragraphs[0].runs[0].style.font.size == 40)
    #expect(try slideRoot(written).descendants("Fallback", ns: "http://schemas.openxmlformats.org/markup-compatibility/2006").first?.descendants("rPr").first?.attr("sz") == "4000")
    // 書体を替えて戻すと、数式用の既定の書体になる。
    p = deck([Equation(x())]); try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].style.font.family = "STIX Two Math" }
    p = try saved(p); #expect(p.slides[0].elements[0].text?.paragraphs[0].runs[0].style.font.family == "STIX Two Math")
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].style.font.family = nil }; #expect(try slideRoot(p.write().data).descendants("oMath", ns: mathNS).first?.descendants("latin").first?.attr("typeface") == "Cambria Math")
    // 式そのものを取り替える。
    try p.slides[0].elements[0].editText { $0.paragraphs[0].runs[0].content = .equation(Equation(x("z"))) }; #expect(equation(try saved(p))?.expression == x("z"))
}
@Test func latexBecomesStructure() throws {
    let two = MathExpression.number("2"), minus = MathExpression.symbol("-"), equals = MathExpression.symbol("=")
    #expect(try expression(#"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#) == .row([x(), equals, .fraction(.row([minus, x("b"), .symbol("±"), .root(.row([.superscript(x("b"), two), minus, .number("4"), x("a"), x("c")]), degree: nil)]), .row([two, x("a")]))]))
    #expect(try expression(#"\sum_{i=1}^n a_i b_i + c"#) == .row([.nary("∑", lower: .row([x("i"), equals, .number("1")]), upper: x("n"), body: .row([.subscript(x("a"), x("i")), .subscript(x("b"), x("i"))])), .symbol("+"), x("c")]))
    #expect(try expression(#"\int_0^1 x\,dx"#) == .nary("∫", lower: .number("0"), upper: .number("1"), body: .row([x(), .symbol("\u{2009}"), x("d"), x()])))
    #expect(try expression(#"\lim_{x \to 0} \sin x"#) == .limit("lim", under: .row([x(), .symbol("→"), .number("0")]), body: .function("sin", x())))
    #expect(try expression(#"\cos(2x)y"#) == .row([.function("cos", .row([.symbol("("), two, x(), .symbol(")")])), x("y")]))
    #expect(try expression(#"\sin^2\theta"#) == .row([.superscript(.text("sin"), two), x("θ")]))
    #expect(try expression(#"\left[\begin{matrix}1 & 2\\ x\\\end{matrix}\right."#) == .delimited(open: "[", close: "", [.matrix([[.number("1"), two], [x(), .row([])]])]))
    #expect(try expression(#"\begin{cases}1\end{cases}"#) == .delimited(open: "{", close: "", [.matrix([[.number("1")]])]))
    #expect(try expression(#"f'(x^{23}) \vec{v} \sqrt[3]{x} \text{かつ 又は}\mathbb{R}3.5x^12"#) == .row([.superscript(x("f"), .symbol("′")), .symbol("("), .superscript(x(), .number("23")), .symbol(")"), .accent("\u{20D7}", x("v")), .root(x(), degree: .number("3")), .text("かつ 又は"), x("ℝ"), .number("3.5"), .superscript(x(), .number("1")), two]))
    #expect(try expression(#"x_i^{2} \max(a) {}^2 \operatorname{rank}A"#) == .row([.subSuperscript(x(), sub: x("i"), sup: two), .function("max", .row([.symbol("("), x("a"), .symbol(")")])), .superscript(.row([]), two), .function("rank", x("A"))]))
    // 一覧にある命令は、すべて読めて保存できる。
    let arguments = ["frac": "{a}{b}", "dfrac": "{a}{b}", "tfrac": "{a}{b}", "sqrt": "{a}", "text": "{a}", "mathrm": "{a}", "operatorname": "{a}", "mathbb": "{aR}", "mathbf": "{aR}", "left": #"(a\right)"#], commands = Equation.supportedLaTeXCommands.sorted()
    let equations = try commands.filter { !["\\right", "\\end", "\\begin", "\\\\"].contains($0) }.map { command in
        let name = String(command.dropFirst()); if name.hasPrefix("begin{") { return try Equation(latex: "\(command)a & b\\end{\(name.dropFirst(6))") }
        return try Equation(latex: command + (arguments[name] ?? "{a}"))
    }
    let p = deck(equations), q = try saved(p); #expect(equations.count > 150 && zip(p.slides[0].elements, q.slides[0].elements).allSatisfy { $0.text == $1.text })
}
@Test func unsupportedLaTeXIsRefusedWithItsPosition() {
    let cases: [(String, Int)] = [("", 1), ("  ", 3), (#"a + \foo{b}"#, 5), (#"\frac{a}"#, 9), ("x^", 3), ("x^2^3", 4), ("x_1_2", 4), ("^2", 1), ("{a", 3), ("a}", 2), ("a & b", 3), (#"a \\ b"#, 3), (#"\left( a"#, 9), (#"a \right)"#, 3), (#"\left a \right)"#, 7), (#"\begin{align}a\end{align}"#, 1), (#"\begin{matrix}a\end{pmatrix}"#, 20), (#"\begin{matrix}a"#, 16), (#"a \end{matrix}"#, 3), ("a $ b", 3), (#"\text{a\b}"#, 8), (#"\text{a"#, 8), (#"\mathbb{1}"#, 1), (#"\lim^2 x"#, 1), (#"\hat"#, 5), ("\\", 1), (String(repeating: "{", count: 100), 61)]
    let more = [#"\operatorname{}{a}"#, #"\operatorname{a1}"#, "a^b'", #"\text{}"#, #"\mathbf{}"#, String(repeating: "{", count: 80) + "a" + String(repeating: "}", count: 80)]
    for latex in more { #expect(throws: SlideError.self, "\(latex.prefix(30))") { try Equation(latex: latex) } }
    for (latex, position) in cases {
        do { _ = try Equation(latex: latex); Issue.record("受け付けた: \(latex)") }
        catch SlideError.invalidModel(let message) { #expect(message.contains("LaTeXの\(position)文字目"), "\(latex): \(message)") } catch { Issue.record("\(error)") }
    }
}
@Test func impossibleEquationsAreRefused() throws {
    var deep = x(); for _ in 0..<70 { deep = .root(deep, degree: nil) }
    let bad: [MathExpression] = [.identifier(""), .identifier("x1"), .number("1a"), .number(""), .symbol("a"), .symbol(""), .text(""), .text("\u{1}"), .function("", x()), .function("a b", x()), .limit("1", under: x(), body: x()), .nary("", lower: nil, upper: nil, body: x()), .nary("∑∑", lower: nil, upper: nil, body: x()),
        .delimited(open: "((", close: ")", [x()]), .delimited(open: "(", close: "))", [x()]), .delimited(open: "(", close: ")", []), .accent("ab", x()), .matrix([]), .matrix([[]]), .matrix([[x()], [x(), x()]]), .matrix([Array(repeating: x(), count: 256)]), .fraction(x(), .identifier("1")), .root(x(), degree: .identifier("1")), .nary("∑", lower: .identifier("1"), upper: nil, body: x()), deep]
    for item in bad { #expect(throws: SlideError.self, "\(item)") { try deck([Equation(item)]).write() } }
    var p = deck([Equation(x())])
    for change: (inout TextRun) -> Void in [{ $0.link = .external("https://example.com") }, { $0.style.italic = false }] {
        var made = p; try made.slides[0].elements[0].editText { change(&$0.paragraphs[0].runs[0]) }; #expect(throws: SlideError.self) { try made.write(options: .init(losses: .report)) }
        made = try saved(p); try made.slides[0].elements[0].editText { change(&$0.paragraphs[0].runs[0]) }; #expect(throws: SlideError.self) { try made.write(options: .init(losses: .report)) }
    }
    p.slides[0].addTable(.init(columnWidths: [200], rowHeights: [80], rows: [[.init("a")]]), frame: frame)
    try p.slides[0].elements[1].editTable { $0.rows[0][0].text.paragraphs[0].runs.append(.init(equation: Equation(x("t"), display: .inline))) }
    #expect(try saved(p).slides[0].elements[1].table?.rows[0][0].text.paragraphs[0].runs.last?.equation?.expression == x("t"))
}
