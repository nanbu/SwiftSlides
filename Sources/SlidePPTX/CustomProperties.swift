import Foundation
import SlideCore

/// 独自のプロパティのパーツ（`docProps/custom.xml`）。
enum CustomPropertiesXML {
    static let contentType = "application/vnd.openxmlformats-officedocument.custom-properties+xml"
    /// 関連の種類の末尾。StrictとTransitionalで名前が違う。
    static let relationships: Set<String> = ["custom-properties", "customProperties"]
    private static let transitional = "http://schemas.openxmlformats.org/officeDocument/2006/custom-properties", strict = "http://purl.oclc.org/ooxml/officeDocument/customProperties"
    private static func values(_ namespace: String) -> String { namespace == strict ? "http://purl.oclc.org/ooxml/officeDocument/docPropsVTypes" : "http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes" }
    static func relationship(strict: Bool) -> String { strict ? NS.strictR + "/customProperties" : NS.r + "/custom-properties" }

    static func empty(strict isStrict: Bool) -> Data { Data("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Properties xmlns=\"\(isStrict ? strict : transitional)\" xmlns:vt=\"\(values(isStrict ? strict : transitional))\"/>".utf8) }
    static func items(_ root: MarkupNode, part: String) throws -> [(node: MarkupNode, property: CustomProperty?)] {
        guard root.name == "Properties", [transitional, strict].contains(root.namespace) else { throw SlideError.corruptedContainer(detail: "不正な独自のプロパティ: \(part)") }
        return CustomProperty.readable(root.children.filter(isItem), read)
    }
    private static func isItem(_ node: MarkupNode) -> Bool { node.name == "property" }
    private static func read(_ node: MarkupNode) -> CustomProperty? {
        guard let name = node.attr("name"), node.children.count == 1, let child = node.children.first, child.children.isEmpty else { return nil }
        let text = child.text, trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let value: CustomProperty.Value? = switch child.name {
        case "lpwstr", "lpstr", "bstr": .text(text)
        case "i1", "i2", "i4", "i8", "int", "ui1", "ui2", "ui4", "ui8", "uint": Int(trimmed).map { .integer($0) }
        case "r4", "r8", "decimal": Double(trimmed).flatMap { $0.isFinite ? .number($0) : nil }
        case "bool": ["1", "true"].contains(trimmed) ? .bool(true) : ["0", "false"].contains(trimmed) ? .bool(false) : nil
        case "filetime", "date": DocumentDate.date(trimmed).map { .date($0) }
        default: nil
        }
        return value.map { .init(name: name, value: $0) }
    }
    static func update(_ root: MarkupNode, to list: [CustomProperty], part: String, _ warnings: WarningCollector) throws {
        var last = max(1, root.children.compactMap { $0.attr("pid").flatMap(Int.init) }.max() ?? 1)
        try root.updateCustomProperties(list, isItem: isItem, read: read, name: { $0.attr("name") }) { property, old in
            let (type, text): (String, String) = switch property.value {
            case .text(let value): ("lpwstr", value)
            case .integer(let value): (Int32(exactly: value) == nil ? "r8" : "i4", String(value))
            case .number(let value): ("r8", String(value))
            case .bool(let value): ("bool", value ? "true" : "false")
            case .date(let value): ("filetime", try DocumentDate.string(value))
            }
            // Officeは8バイトの整数を受け付けない。
            if case .integer(let value) = property.value, Int32(exactly: value) == nil { warnings.add(.substitutedContent, part: part, element: "property", message: "32ビットに収まらない整数を実数で保存します: \(property.name)", feature: "MTA-002") }
            // 番号は2から始まり、文書の中で重ならない。
            let id: String
            if let known = old?.attr("pid") { id = known } else { last += 1; id = String(last) }
            let format = old?.attr("fmtid") ?? "{D5CDD505-2E9C-101B-9397-08002B2CF9AE}"
            let xml = "<property xmlns=\"\(root.namespace)\" xmlns:vt=\"\(values(root.namespace))\" fmtid=\"\(escapeXML(format))\" pid=\"\(escapeXML(id))\" name=\"\(escapeXML(property.name))\"><vt:\(type)>\(escapeXML(text))</vt:\(type)></property>"
            return try MarkupNode.parse(Data(xml.utf8), part: "generated property", limits: .init())
        }
    }
}
extension PPTXWriter {
    func writeCustomProperties(strict: Bool) throws {
        let rels = try relationships(""), list = presentation.metadata.customProperties
        let existing = try rels.children.first { CustomPropertiesXML.relationships.contains($0.attr("Type")?.split(separator: "/").last.map(String.init) ?? "") }.flatMap { $0.attr("Target") }.map { try OPCPackage.resolve($0, from: "") }
        guard existing != nil || !list.isEmpty else { return }
        let path = existing ?? (parts["docProps/custom.xml"] == nil ? "docProps/custom.xml" : unique("docProps", "xml"))
        let root = try existing.map(parse) ?? MarkupNode.parse(CustomPropertiesXML.empty(strict: strict), part: path, limits: .init())
        try CustomPropertiesXML.update(root, to: list, part: path, warnings)
        put(path, root.xml, type: existing == nil ? CustomPropertiesXML.contentType : nil)
        if existing == nil { try addRelationship(rels, type: CustomPropertiesXML.relationship(strict: strict), target: "/" + path); try saveRelationships("", rels) }
    }
}
