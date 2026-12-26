import Foundation
import SlideCore

/// 書き出すXML。値として比べられるので、変更の前後の差を取れる。
struct ODFNode: Hashable, Sendable {
    enum Content: Hashable, Sendable { case text(String), node(ODFNode) }
    var name: String
    var attributes: [String: String]
    var content: [Content]
    init(_ name: String, _ attributes: [String: String?] = [:], _ children: [ODFNode] = []) {
        self.name = name; self.attributes = attributes.compactMapValues { $0 }; content = children.map(Content.node)
    }
    init(_ name: String, _ attributes: [String: String?] = [:], text: String) { self.init(name, attributes); content = text.isEmpty ? [] : [.text(text)] }
    subscript(_ key: String) -> String? { get { attributes[key] } set { attributes[key] = newValue } }
    var children: [ODFNode] { get { content.compactMap { if case .node(let n) = $0 { n } else { nil } } } set { content = newValue.map(Content.node) } }
    var isBare: Bool { attributes.isEmpty && content.isEmpty }

    static let namespaces: [String: String] = [
        "office": ODF.office, "style": ODF.style, "text": ODF.text, "table": ODF.table, "draw": ODF.draw, "fo": ODF.fo, "xlink": ODF.xlink, "dc": NS.dc, "svg": ODF.svg,
        "presentation": ODF.presentation, "smil": ODF.smil, "anim": ODF.anim, "meta": "urn:oasis:names:tc:opendocument:xmlns:meta:1.0", "number": "urn:oasis:names:tc:opendocument:xmlns:datastyle:1.0",
        "chart": "urn:oasis:names:tc:opendocument:xmlns:chart:1.0", "script": "urn:oasis:names:tc:opendocument:xmlns:script:1.0", "math": "http://www.w3.org/1998/Math/MathML",
        "loext": ODF.loext, "chartooo": "http://openoffice.org/2010/chart", "drawooo": ODF.drawooo]
    func write(into output: inout String, declaresNamespaces: Bool = false) {
        output += "<\(name)"
        if declaresNamespaces { for (prefix, uri) in Self.namespaces.sorted(by: { $0.key < $1.key }) { output += " xmlns:\(prefix)=\"\(uri)\"" } }
        for (key, value) in attributes.sorted(by: { $0.key < $1.key }) { output += " \(key)=\"\(escapeXML(value))\"" }
        guard !content.isEmpty else { output += "/>"; return }
        output += ">"
        for item in content { switch item { case .text(let text): output += escapeXML(text); case .node(let node): node.write(into: &output) } }
        output += "</\(name)>"
    }
    /// 文書のルートとして書く。
    var document: Data { var text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"; write(into: &text, declaresNamespaces: true); return Data(text.utf8) }

    private static func split(_ name: String) -> (prefix: String, local: String) {
        let parts = name.split(separator: ":", maxSplits: 1).map(String.init); return parts.count == 2 ? (parts[0], parts[1]) : ("", name)
    }
    static func key(_ name: String) -> String {
        let (prefix, local) = split(name); return prefix == "xml" ? "http://www.w3.org/XML/1998/namespace|\(local)" : namespaces[prefix].map { "\($0)|\(local)" } ?? local
    }
    var markup: MarkupNode {
        // 中で使う接頭辞だけを宣言する。
        let (prefix, local) = Self.split(name), result = MarkupNode(name: local, namespace: Self.namespaces[prefix] ?? "", qualifiedName: name, namespaces: Self.namespaces[prefix].map { [prefix: $0] } ?? [:])
        for (key, value) in attributes { result.setODF(key, value) }
        result.content = content.map { item in
            switch item {
            case .text(let text): return .text(text)
            case .node(let node): let child = node.markup; result.namespaces.merge(child.namespaces) { own, _ in own }; return .node(child)
            }
        }
        return result
    }
}
extension ODFNode {
    private static let prefixes = Dictionary(namespaces.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
    private static func qualified(_ namespace: String, _ local: String) -> String { prefixes[namespace].map { "\($0):\(local)" } ?? (namespace.isEmpty ? local : "\(namespace)|\(local)") }
    /// 標準の接頭辞にそろえた写し。名前空間が標準でない属性は、位置を名前に含める。
    init(_ node: MarkupNode) {
        name = Self.qualified(node.namespace, node.name)
        attributes = [:]; attributes.reserveCapacity(node.attributes.count)
        for (key, value) in node.attributes {
            if let bar = key.lastIndex(of: "|") { attributes[Self.qualified(String(key[..<bar]), String(key[key.index(after: bar)...]))] = value } else { attributes[key] = value }
        }
        content = node.content.map { switch $0 { case .text(let text): .text(text); case .node(let child): .node(.init(child)) } }
    }
    static func standardName(_ node: MarkupNode) -> String { qualified(node.namespace, node.name) }
    func child(_ name: String) -> ODFNode? { children.first { $0.name == name } }
    var text: String { content.map { switch $0 { case .text(let text): text; case .node(let node): node.text } }.joined() }
}
extension MarkupNode {
    /// `draw:name`のような標準の接頭辞で属性を書く。既にある属性は元の接頭辞を保つ。
    func setODF(_ name: String, _ value: String?) {
        let key = ODFNode.key(name)
        attributes[key] = value
        if value == nil { attributeNames[key] = nil }
        else if attributeNames[key] == nil {
            attributeNames[key] = name
            let parts = name.split(separator: ":"); if parts.count == 2, let uri = ODFNode.namespaces[String(parts[0])] { namespaces[String(parts[0])] = uri }
        }
    }
    /// 標準の接頭辞を付けた名前。
    var standardName: String { ODFNode.standardName(self) }
    func value(_ name: String) -> String? { attributes[ODFNode.key(name)] }
    func matches(_ name: String) -> Bool { "\(namespace)|\(self.name)" == ODFNode.key(name) }
}

/// 書式の定義と名前の対応。同じ定義には同じ名前を返す。
final class ODFStyles {
    private var names: [ODFNode: String] = [:]
    private var counters: [String: Int] = [:]
    private(set) var definitions: [String: ODFNode] = [:]
    private var order: [String] = []
    var taken: Set<String> = []
    func name(_ definition: ODFNode, prefix: String, attribute: String = "style:name") -> String {
        if let known = names[definition] { return known }
        var name: String
        repeat { counters[prefix, default: 0] += 1; name = "\(prefix)\(counters[prefix]!)" } while taken.contains(name) || definitions[name] != nil
        var node = definition; node[attribute] = name
        names[definition] = name; definitions[name] = node; order.append(name)
        return name
    }
    /// 指定した部分が名前で参照している、塗りや線の定義。
    func definitions(usedBy node: ODFNode) -> [ODFNode] {
        var names: Set<String> = []
        func visit(_ node: ODFNode) {
            for key in ["draw:fill-gradient-name", "draw:fill-image-name", "draw:opacity-name", "draw:stroke-dash", "draw:marker-start", "draw:marker-end"] { if let name = node[key] { names.insert(name) } }
            node.children.forEach(visit)
        }
        visit(node)
        return order.filter(names.contains).compactMap { definitions[$0] }
    }
    /// 定義を持たない名前だけを取る。
    func reserve(_ prefix: String) -> String {
        var name: String
        repeat { counters[prefix, default: 0] += 1; name = "\(prefix)\(counters[prefix]!)" } while taken.contains(name) || definitions[name] != nil
        taken.insert(name); return name
    }
    var nodes: [ODFNode] { order.compactMap { definitions[$0] } }
}

/// 書き出しに使う字句。
enum ODFValue {
    static func number(_ value: Double) throws -> String {
        guard value.isFinite, abs(value) < 1e12 else { throw SlideError.invalidModel(detail: "ODPに書けない数値です") }
        let rounded = (value * 100_000).rounded() / 100_000
        if rounded == rounded.rounded() { return String(Int64(rounded)) }
        var text = String(format: "%.5f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }
    static func points(_ value: Double) throws -> String { try number(value) + "pt" }
    static func percent(_ value: Double) throws -> String { try number((value * 100_000).rounded() / 1000) + "%" }
    static func duration(_ value: Duration) throws -> String { try number(value.odfSeconds) }
}
extension Duration { var odfSeconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 } }
