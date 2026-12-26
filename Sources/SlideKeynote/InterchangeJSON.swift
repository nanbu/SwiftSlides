import Foundation
import SlideCore

/// Keynote Interchange Formatの値。キーを並べ替えて書き、同じ内容から同じbytesを作る。
indirect enum KIFValue: Equatable, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral {
    case object([String: KIFValue]), array([KIFValue]), string(String), number(Double), integer(Int), bool(Bool), null
    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .integer(value) }

    /// 値がnilのキーは書かない。
    static func make(_ pairs: [String: KIFValue?]) -> KIFValue { .object(pairs.compactMapValues { $0 }) }
    static func one(_ key: String, _ value: KIFValue) -> KIFValue { .object([key: value]) }
    static func point(_ p: Point) -> KIFValue { .object(["x": .number(p.x), "y": .number(p.y)]) }
    static func size(_ s: Size) -> KIFValue { .object(["width": .number(s.width), "height": .number(s.height)]) }
    var members: [String: KIFValue] { if case .object(let value) = self { value } else { [:] } }
    func adding(_ pairs: [String: KIFValue?]) -> KIFValue { .object(members.merging(pairs.compactMapValues { $0 }) { $1 }) }

    func data() throws -> Data { var text = ""; try write(to: &text); return Data(text.utf8) }
    private func write(to text: inout String) throws {
        switch self {
        case .null: text += "null"
        case .bool(let value): text += value ? "true" : "false"
        case .integer(let value): text += "\(value)"
        case .number(let value):
            text += try Self.digits(value)
        case .string(let value): Self.quote(value, to: &text)
        case .array(let values):
            text += "["
            for (i, value) in values.enumerated() { if i > 0 { text += "," }; try value.write(to: &text) }
            text += "]"
        case .object(let members):
            text += "{"
            for (i, key) in members.keys.sorted().enumerated() { if i > 0 { text += "," }; Self.quote(key, to: &text); text += ":"; try members[key]!.write(to: &text) }
            text += "}"
        }
    }
    /// 小数点以下6桁までの、指数を使わない数字。
    static func digits(_ value: Double) throws -> String {
        guard value.isFinite, abs(value) < 1e12 else { throw SlideError.invalidModel(detail: "数値が不正です") }
        var result = String(format: "%.6f", value)
        while result.hasSuffix("0") { result.removeLast() }
        if result.hasSuffix(".") { result.removeLast() }
        return result == "-0" ? "0" : result
    }
    private static func quote(_ value: String, to text: inout String) {
        text += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": text += "\\\""
            case "\\": text += "\\\\"
            case "\u{0}"..<"\u{20}": text += String(format: "\\u%04x", scalar.value)
            default: text.unicodeScalars.append(scalar)
            }
        }
        text += "\""
    }
}
