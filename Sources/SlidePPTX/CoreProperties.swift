import Foundation
import SlideCore

/// `core.xml`の一項目と、モデルの値の対応。
struct CoreProperty: Sendable {
    private enum Field: Sendable { case text(any WritableKeyPath<Metadata, String?> & Sendable), date(any WritableKeyPath<Metadata, Date?> & Sendable) }
    private static let terms = "http://purl.org/dc/terms/"
    static let namespaces = "xmlns:cp=\"\(NS.core)\" xmlns:dc=\"\(NS.dc)\" xmlns:dcterms=\"\(terms)\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\""
    private static let uris = ["cp": NS.core, "dc": NS.dc, "dcterms": terms]
    private let prefix: String
    let name: String
    private let field: Field
    var namespace: String { Self.uris[prefix]! }

    static let all: [CoreProperty] = [
        .init(prefix: "dc", name: "title", field: .text(\.title)), .init(prefix: "dc", name: "subject", field: .text(\.subject)),
        .init(prefix: "dc", name: "creator", field: .text(\.creator)), .init(prefix: "dc", name: "description", field: .text(\.description)),
        .init(prefix: "cp", name: "keywords", field: .text(\.keywords)), .init(prefix: "cp", name: "lastModifiedBy", field: .text(\.lastModifiedBy)),
        .init(prefix: "cp", name: "revision", field: .text(\.revision)), .init(prefix: "cp", name: "lastPrinted", field: .date(\.lastPrinted)),
        .init(prefix: "dcterms", name: "created", field: .date(\.created)), .init(prefix: "dcterms", name: "modified", field: .date(\.modified)),
        .init(prefix: "dc", name: "language", field: .text(\.language)), .init(prefix: "cp", name: "category", field: .text(\.category)),
        .init(prefix: "cp", name: "contentStatus", field: .text(\.contentStatus)), .init(prefix: "cp", name: "version", field: .text(\.version)),
        .init(prefix: "dc", name: "identifier", field: .text(\.identifier)),
    ]
    func read(_ text: String?, into metadata: inout Metadata) {
        switch field { case .text(let path): metadata[keyPath: path] = text; case .date(let path): metadata[keyPath: path] = DocumentDate.date(text) }
    }
    func value(_ metadata: Metadata) throws -> String? {
        switch field { case .text(let path): metadata[keyPath: path]; case .date(let path): try metadata[keyPath: path].map(DocumentDate.string) }
    }
    func xml(_ value: String) -> String { "<\(prefix):\(name)\(prefix == "dcterms" ? " xsi:type=\"dcterms:W3CDTF\"" : "")>\(escapeXML(value))</\(prefix):\(name)>" }
}
