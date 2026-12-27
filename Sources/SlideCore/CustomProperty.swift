import Foundation

/// 文書に付ける独自の項目。PowerPointでは「ファイル」の情報の、詳細プロパティの「ユーザー設定」に現れる。
public struct CustomProperty: Sendable, Hashable, Codable {
    /// 項目の値。
    public enum Value: Sendable, Hashable, Codable {
        case text(String)
        case integer(Int)
        /// 有限の値。
        case number(Double)
        case boolean(Bool)
        /// 日時。協定世界時で、ミリ秒まで保存する。
        case date(Date)
    }
    /// 項目の名前。大文字と小文字を区別せず、文書の中で重ならない。
    public var name: String
    /// 型の付いた値。
    public var value: Value
    /// 名前と値を指定する。
    public init(_ name: String, _ value: Value) { self.name = name; self.value = value }
}
extension CustomProperty {
    package static func validate(_ list: [CustomProperty]) throws {
        var names: Set<String> = []
        for property in list {
            try ModelValidation.string(property.name)
            guard !property.name.isEmpty, names.insert(property.name.lowercased()).inserted else { throw SlideError.invalidModel(detail: "独自のプロパティの名前が空か、重複しています: \(property.name)") }
            switch property.value {
            case .text(let text): try ModelValidation.string(text)
            case .number(let number): guard number.isFinite else { throw SlideError.invalidModel(detail: "独自のプロパティの数が有限ではありません: \(property.name)") }
            case .date(let date): _ = try DocumentDate.string(date)
            case .integer, .boolean: break
            }
        }
    }
    /// 読めた項目だけを返す。名前が重なる二つ目以降は、読めない項目として扱う。
    package static func readable<Node>(_ nodes: [Node], _ read: (Node) -> CustomProperty?) -> [(node: Node, property: CustomProperty?)] {
        var names: Set<String> = []
        return nodes.map { node in
            guard let property = read(node), !property.name.isEmpty, names.insert(property.name.lowercased()).inserted else { return (node, nil) }
            return (node, property)
        }
    }
}
extension MarkupNode {
    /// 独自のプロパティの要素を、モデルに合わせる。変わらない項目と、型で表せない項目の要素は、そのまま残す。
    package func updateCustomProperties(_ list: [CustomProperty], isItem: (MarkupNode) -> Bool, read: (MarkupNode) -> CustomProperty?, name: (MarkupNode) -> String?, make: (CustomProperty, MarkupNode?) throws -> MarkupNode) throws {
        let items = CustomProperty.readable(children.filter(isItem), read)
        let hidden = Set(items.filter { $0.property == nil }.compactMap { name($0.node)?.lowercased() })
        if let clash = list.first(where: { hidden.contains($0.name.lowercased()) }) { throw SlideError.unsafeEdit(detail: "型で表せない独自のプロパティと、名前が重なります: \(clash.name)") }
        let known = items.filter { $0.property != nil }
        let nodes = try list.map { property in
            let old = known.first { $0.property!.name.lowercased() == property.name.lowercased() }
            return if let old, old.property == property { old.node } else { try make(property, old?.node) }
        }
        let start = content.firstIndex { if case .node(let child) = $0 { known.contains { $0.node === child } } else { false } } ?? content.count
        content.removeAll { if case .node(let child) = $0 { known.contains { $0.node === child } } else { false } }
        content.insert(contentsOf: nodes.map(Content.node), at: start)
    }
}
