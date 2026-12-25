import Foundation
import SlideCore

/// 元の自動スタイルを写し、変わった値だけを当てる。元の定義は書き換えない。
final class ODPStyleEditor {
    /// `family|name`から、元の自動スタイルを引く。
    let originals: [String: MarkupNode]
    private let names: ODFStyles
    private var known: [String: String] = [:]
    private(set) var styles: [(name: String, node: MarkupNode)] = []
    private static let prefixes = ["graphic": "gr", "presentation": "pr", "drawing-page": "dp", "paragraph": "P", "text": "T", "table-cell": "ce", "table-row": "ro", "table-column": "co", "chart": "ch"]

    init(_ container: MarkupNode?, names: ODFStyles) {
        self.names = names
        originals = Dictionary((container?.children(ODF.style, "style") ?? []).compactMap { node in node.odf(ODF.style, "name").map { ("\(node.odf(ODF.style, "family") ?? "")|\($0)", node) } }, uniquingKeysWith: { a, _ in a })
    }
    func original(_ name: String?, family: String) -> MarkupNode? { name.flatMap { originals["\(family)|\($0)"] } }
    /// 名前の指す書式を写す。名前つきの共通スタイルは、親として引き継ぐ。
    func base(_ name: String?, family: String) -> MarkupNode {
        if let node = original(name, family: family) { return node.copy }
        return ODFNode("style:style", ["style:family": family, "style:parent-style-name": name]).markup
    }
    /// `old`から`new`への違いを、`name`の指す書式に当てる。違いがなければ元の名前を返す。
    func name(_ name: String?, family: String, from old: ODFNode?, to new: ODFNode?) -> String? {
        guard old != new else { return name }
        let node = base(name, family: family); Self.apply(from: old, to: new, on: node)
        return register(node, family: family)
    }
    /// 図形の指す段落書式から、塗りの写しを外す。LibreOfficeは同じ塗りをここにも書き、図形の書式より優先して読む。
    func withoutFill(_ name: String?) -> String? {
        guard let node = original(name, family: "paragraph")?.copy else { return name }
        var hasFill = false
        for holder in node.children where holder.matches("loext:graphic-properties") {
            for key in holder.attributeNames.values where key.hasPrefix("draw:fill") || key.hasPrefix("draw:opacity") { holder.setODF(key, nil); hasFill = true }
            if holder.children.contains(where: { $0.name == "fill-complex-color" }) { holder.remove { $0.name == "fill-complex-color" }; hasFill = true }
        }
        guard hasFill else { return name }
        node.remove { Self.isProperties($0) && $0.attributes.isEmpty && $0.children.isEmpty }
        return register(node, family: "paragraph")
    }
    /// 書式を登録して名前を返す。何も持たなければnil。
    func register(_ node: MarkupNode, family: String) -> String? {
        node.setODF("style:name", nil)
        if node.children.isEmpty, node.value("style:parent-style-name") == nil, node.value("style:data-style-name") == nil { return nil }
        let key = node.xml
        if let name = known[key] { return name }
        let name = names.reserve(Self.prefixes[family] ?? "st"); known[key] = name
        node.setODF("style:name", name); styles.append((name, node)); return name
    }

    static func isProperties(_ node: MarkupNode) -> Bool { [ODF.style, ODF.loext].contains(node.namespace) && node.name.hasSuffix("-properties") }
    private static func rank(_ name: String) -> Int { ["graphic-properties", "drawing-page-properties", "table-cell-properties", "chart-properties", "paragraph-properties", "text-properties"].firstIndex(of: name) ?? 0 }
    static func apply(from old: ODFNode?, to new: ODFNode?, on node: MarkupNode) {
        func groups(_ style: ODFNode?) -> [String: ODFNode] { Dictionary((style?.children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { $0.overlaying($1) }) }
        let before = groups(old), after = groups(new)
        for name in Set(before.keys).union(after.keys).sorted() {
            let a = before[name], b = after[name]
            guard a != b else { continue }
            guard name.hasSuffix("-properties") else {
                node.remove { $0.matches(name) }; if let b { node.content.append(.node(b.markup)) }; continue
            }
            func target() -> MarkupNode {
                if let known = node.children.first(where: { $0.matches(name) }) { return known }
                let created = ODFNode(name).markup, order = rank(created.name)
                node.insert([created]) { rank($0.name) > order }; return created
            }
            for key in Set(a?.attributes.keys.map { $0 } ?? []).union(b?.attributes.keys.map { $0 } ?? []).sorted() where a?[key] != b?[key] {
                clearAliases(of: key, in: node)
                let holders = node.children.filter { isProperties($0) && $0.value(key) != nil }
                guard let value = b?[key] else { if key == "fo:color" { for holder in holders { holder.setODF("loext:opacity", nil) } }; for holder in holders { holder.setODF(key, nil) }; continue }
                if holders.isEmpty { target().setODF(key, value) } else { for holder in holders { holder.setODF(key, value) } }
            }
            let previous = Dictionary((a?.children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { x, _ in x }), next = Dictionary((b?.children ?? []).map { ($0.name, $0) }, uniquingKeysWith: { x, _ in x })
            for key in Set(previous.keys).union(next.keys).sorted() where previous[key] != next[key] {
                for holder in node.children where isProperties(holder) { holder.remove { $0.matches(key) } }
                if let child = next[key] { target().content.append(.node(child.markup)) }
            }
        }
        node.remove { isProperties($0) && $0.attributes.isEmpty && $0.children.isEmpty }
    }
    /// 同じ値を別の名前で持つ指定。残すと、新しい値より優先されることがある。
    private static func clearAliases(of key: String, in node: MarkupNode) {
        func drop(_ names: String...) { for holder in node.children where isProperties(holder) { for name in names { holder.setODF(name, nil) } } }
        func dropThemeColor(_ prefix: String) { for holder in node.children where isProperties(holder) { holder.remove { $0.namespace == ODF.loext && $0.name == prefix + "-complex-color" } } }
        for shorthand in ["fo:border", "fo:padding", "fo:margin"] where key.hasPrefix(shorthand + "-") {
            for holder in node.children where isProperties(holder) {
                guard let value = holder.value(shorthand) else { continue }
                for side in ["top", "left", "bottom", "right"] where holder.value("\(shorthand)-\(side)") == nil { holder.setODF("\(shorthand)-\(side)", value) }
                holder.setODF(shorthand, nil)
            }
        }
        switch key {
        case "fo:color": drop("style:use-window-font-color", "loext:theme-color"); dropThemeColor("char")
        case "draw:fill", "draw:fill-color", "draw:fill-gradient-name", "draw:fill-image-name": drop("fo:background-color"); dropThemeColor("fill")
        case "svg:stroke-color": dropThemeColor("stroke"); dropThemeColor("line")
        case "fo:font-family": drop("style:font-name", "style:font-style-name", "style:font-family-generic", "style:font-pitch", "loext:theme-font")
        case "style:font-family-asian": drop("style:font-name-asian", "style:font-style-name-asian", "style:font-family-generic-asian", "style:font-pitch-asian")
        case "style:font-family-complex": drop("style:font-name-complex", "style:font-style-name-complex", "style:font-family-generic-complex", "style:font-pitch-complex")
        default: break
        }
    }
}
