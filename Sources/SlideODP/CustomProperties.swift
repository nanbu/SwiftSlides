import Foundation
import SlideCore

/// 独自のプロパティ（`meta:user-defined`）。数の種類は一つで、小数点のない数を整数として読む。
enum ODPCustomProperties {
    static func items(_ meta: MarkupNode) -> [(node: MarkupNode, property: CustomProperty?)] { CustomProperty.readable(meta.children.filter(isItem), read) }
    static func name(_ node: MarkupNode) -> String? { node.odf(ODF.meta, "name") }
    static func update(_ meta: MarkupNode, to list: [CustomProperty]) throws {
        try meta.updateCustomProperties(list, isItem: isItem, read: read, name: name) { property, _ in try node(property).markup }
    }
    static func node(_ property: CustomProperty) throws -> ODFNode {
        let (type, text): (String, String) = switch property.value {
        case .text(let value): ("string", value)
        case .integer(let value): ("float", String(value))
        case .number(let value): ("float", String(value))
        case .bool(let value): ("boolean", value ? "true" : "false")
        case .date(let value): ("date", try DocumentDate.string(value))
        }
        return ODFNode("meta:user-defined", ["meta:name": property.name, "meta:value-type": type], text: text)
    }
    private static func isItem(_ node: MarkupNode) -> Bool { node.matches("meta:user-defined") }
    private static func read(_ node: MarkupNode) -> CustomProperty? {
        guard let name = name(node), node.children.isEmpty else { return nil }
        let text = node.text
        let value: CustomProperty.Value? = switch node.odf(ODF.meta, "value-type") ?? "string" {
        case "string": .text(text)
        case "float": Int(text).map { .integer($0) } ?? Double(text).flatMap { $0.isFinite ? .number($0) : nil }
        case "boolean": text == "true" ? .bool(true) : text == "false" ? .bool(false) : nil
        case "date": DocumentDate.date(text.contains("T") ? text : text + "T00:00:00").map { .date($0) }
        default: nil
        }
        return value.map { .init(name: name, value: $0) }
    }
}
