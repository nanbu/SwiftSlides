import Foundation

/// 大きくまれな値を、不変の箱で共有する。公開型の大きさだけを抑え、JSONの形には現れない。
package final class Box<Value: Sendable & Hashable & Codable>: Sendable, Hashable, Codable {
    package let value: Value
    package init(_ value: Value) { self.value = value }
    package init(from decoder: any Decoder) throws { value = try Value(from: decoder) }
    package func encode(to encoder: any Encoder) throws { try value.encode(to: encoder) }
    package func hash(into hasher: inout Hasher) { hasher.combine(value) }
    package static func == (a: Box, b: Box) -> Bool { a === b || a.value == b.value }
}
