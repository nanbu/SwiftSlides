import Foundation

/// 文書に書く日時（ISO 8601）。
package enum DocumentDate {
    /// 時差の指定がない日時は、この環境の時刻帯を使わず協定世界時として読む。
    package static func date(_ raw: String?) -> Date? {
        guard let raw, let match = raw.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(\.\d+)?(Z|[+-]\d\d:\d\d)?/) else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: Int(match.4), minute: Int(match.5), second: Int(match.6))
        guard let date = calendar.date(from: parts) else { return nil }
        var offset = 0.0
        if let zone = match.8, zone != "Z", let hours = Double(zone.dropFirst().prefix(2)), let minutes = Double(zone.suffix(2)) { offset = (hours * 3600 + minutes * 60) * (zone.first == "-" ? -1 : 1) }
        return date.addingTimeInterval((match.7.flatMap { Double("0" + $0) } ?? 0) - offset)
    }
    /// 協定世界時で書く。秒未満はミリ秒まで残し、なければ省く。
    package static func string(_ date: Date) throws -> String {
        let seconds = date.timeIntervalSince1970
        guard seconds.isFinite, (-62_135_596_800..<253_402_300_799).contains(seconds) else { throw SlideError.invalidModel(detail: "日時は西暦1年から9999年までです") }
        let milliseconds = Int((seconds * 1000).rounded()), rest = ((milliseconds % 1000) + 1000) % 1000
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: Double((milliseconds - rest) / 1000)))
        func pad(_ value: Int?, _ width: Int) -> String { let text = String(value ?? 0); return String(repeating: "0", count: max(0, width - text.count)) + text }
        return "\(pad(parts.year, 4))-\(pad(parts.month, 2))-\(pad(parts.day, 2))T\(pad(parts.hour, 2)):\(pad(parts.minute, 2)):\(pad(parts.second, 2))\(rest == 0 ? "" : "." + pad(rest, 3))Z"
    }
}
