import Foundation
import SlideCore

/// 段落の中の数式。表示できないアプリのために、字句を並べた代わりの文字と組にして書く。
enum EquationXML {
    private static let font = "Cambria Math"
    private static let properties: Set<String> = ["fPr", "sSupPr", "sSubPr", "sSubSupPr", "radPr", "naryPr", "dPr", "funcPr", "limLowPr", "accPr", "mPr"]

    /// 数式としての書式。斜体は字句の種類で、書体は既定で決まる。
    static func style(_ value: PPTXReader.TextStyle) -> PPTXReader.TextStyle {
        var result = value; result.italic = nil; if result.font.family == font { result.font.family = nil }
        return result
    }
    /// 数式の各文字の書式。最初の一つを数式全体の書式として読む。
    static func runProperties(in node: MarkupNode) throws -> [MarkupNode] {
        guard let root = try PPTXReader.equationRoot(node, part: "") else { return [] }
        return runs(root).compactMap { $0.child("rPr") }
    }
    private static func runs(_ node: MarkupNode) -> [MarkupNode] { (ommlNamespaces.contains(node.namespace) && node.name == "r" ? [node] : []) + node.children.flatMap(runs) }

    private static func check(_ run: TextRun) throws {
        guard run.link == nil else { throw SlideError.unsafeEdit(detail: "数式にはリンクを付けられません") }
        guard run.style.italic == nil else { throw SlideError.unsafeEdit(detail: "数式の斜体は、式の種類で決まります") }
    }
    static func make(_ equation: Equation, _ run: TextRun, xml: PPTXXML) throws -> MarkupNode {
        try check(run)
        guard let markup = try equation.markup() else { throw SlideError.unsafeEdit(detail: "この数式は元の場所にだけ保存できます") }
        let namespace = xml.strict ? "http://purl.oclc.org/ooxml/officeDocument/math" : "http://schemas.openxmlformats.org/officeDocument/2006/math"
        func format(isItalic: Bool) throws -> MarkupNode {
            let node = xml.a("rPr"); var style = run.style; style.font.family = style.font.family ?? font; style.italic = isItalic
            try xml.patchStyle(node, from: .init(), to: style); return node
        }
        func m(_ name: String, _ children: [MarkupNode]) -> MarkupNode {
            let node = MarkupNode(name: name, namespace: namespace, qualifiedName: "m:" + name, namespaces: ["m": namespace]); node.content = children.map(MarkupNode.Content.node); return node
        }
        func convert(_ source: NativeDetails.EquationNode) throws -> MarkupNode {
            try OperationCancellation.check()
            var children = try source.children.map(convert)
            if source.name == "r" { children.insert(try format(isItalic: source.children.first?.name != "rPr"), at: children.count - 1) }
            // 分数の線や根号も、文字と同じ大きさと色にする。
            if properties.contains(source.name) { children.append(m("ctrlPr", [try format(isItalic: true)])) }
            let node = m(source.name, children)
            if let value = source.attributes["val"] { node.attributes["\(namespace)|val"] = value; node.attributeNames["\(namespace)|val"] = "m:val" }
            if let text = source.text {
                try ModelValidation.string(text); node.content = [.text(text)]
                if text != text.trimmingCharacters(in: .whitespaces) { let key = "http://www.w3.org/XML/1998/namespace|space"; node.attributes[key] = "preserve"; node.attributeNames[key] = "xml:space" }
            }
            return node
        }
        let math = MarkupNode(name: "m", namespace: mathDrawingNamespace, qualifiedName: "a14:m", namespaces: ["a14": mathDrawingNamespace]); math.content = [.node(try convert(markup))]
        let text = xml.a("t"); text.content = [.text(equation.lexicalText)]
        let plain = xml.a("rPr"); try xml.patchStyle(plain, from: .init(), to: run.style)
        return TransitionXML.wrap(math, fallback: xml.a("r", [:], (plain.isBlank ? [] : [plain]) + [text]), requires: ("a14", mathDrawingNamespace))
    }
    /// 数式の構造を変えずに、文字の書式だけを直す。
    static func patch(_ node: MarkupNode, from old: TextRun, to new: TextRun, xml: PPTXXML) throws {
        try check(new)
        guard let root = try PPTXReader.equationRoot(node, part: "") else { throw SlideError.unsafeEdit(detail: "数式の原本構造がありません") }
        // 書体の指定を外したら、既定の数式用の書体へ戻す。
        func format(_ value: TextStyle) -> TextStyle { var result = value; result.font.family = value.font.family ?? font; return result }
        let before = format(old.style), after = format(new.style)
        func visit(_ node: MarkupNode) throws {
            let isRun = ommlNamespaces.contains(node.namespace) && node.name == "r"
            if isRun || ommlNamespaces.contains(node.namespace) && node.name == "ctrlPr" {
                if let existing = node.child("rPr") { try xml.patchStyle(existing, from: before, to: after) }
                else {
                    let made = xml.a("rPr"); try xml.patchStyle(made, from: .init(), to: after)
                    let index = isRun ? node.content.firstIndex { if case .node(let child) = $0 { child.name == "t" } else { false } } ?? node.content.count : 0
                    node.content.insert(.node(made), at: index)
                }
                return
            }
            for child in node.children { try visit(child) }
        }
        try visit(root)
        for fallback in node.children where fallback.namespace == markupCompatibilityNamespace && fallback.name == "Fallback" {
            for run in fallback.children where run.isA && run.name == "r" {
                let format = run.child("rPr") ?? xml.a("rPr"); try xml.patchStyle(format, from: old.style, to: new.style)
                if run.child("rPr") == nil { run.content.insert(.node(format), at: 0) }
            }
        }
    }
}
