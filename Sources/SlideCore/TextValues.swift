import Foundation

/// percentageは100%=1。測定後の行高へ換算するのはレンダラーの責務。
public enum TextSpacing: Sendable, Hashable, Codable {
    case points(Double)
    case percentage(Double)
}

/// フィールドの値を決めるための情報。
public struct TextFieldContext: Sendable, Hashable, Codable {
    /// スライド番号。
    public var slideNumber: Int
    /// 表示する日時。
    public var date: Date
    /// 表記の地域。`ja_JP`など。
    public var localeIdentifier: String
    /// 時刻帯。`Asia/Tokyo`など。
    public var timeZoneIdentifier: String
    public init(slideNumber: Int, date: Date, localeIdentifier: String, timeZoneIdentifier: String) {
        self.slideNumber = slideNumber; self.date = date; self.localeIdentifier = localeIdentifier; self.timeZoneIdentifier = timeZoneIdentifier
    }
}
/// フィールドの値を求めた結果。
public struct TextFieldEvaluation: Sendable, Hashable, Codable {
    /// 表示する文字。
    public let text: String
    /// 求められなかった理由。求められたときは空。
    public let diagnostics: [SlideDiagnostic]
}
/// 日付やスライド番号のフィールドの値を求める。
public enum TextFieldEvaluator {
    package static let supportedTypes: Set<String> = Set(["slidenum", "datetime", "datetimeFigureOut"] + (1...13).map { "datetime\($0)" })
    /// 評価は原本・モデルを変更しない。保存する更新は呼出側で明示する。
    public static func evaluate(_ field: TextField, context: TextFieldContext) -> TextFieldEvaluation {
        func fallback(_ reason: String) -> TextFieldEvaluation {
            .init(text: field.cachedText, diagnostics: [.init(code: "fieldNotEvaluated", feature: "TXT-020", stage: .read, action: .unresolved,
                location: .init(part: "", sourceElement: "fld"), message: reason)])
        }
        guard !field.kind.rawValue.isEmpty else { return fallback("不正なフィールドのキャッシュを使用します") }
        if field.kind.rawValue == "slidenum" { return .init(text: String(context.slideNumber), diagnostics: []) }
        let formats = ["datetime1":"MM/dd/yyyy", "datetime2":"EEEE, MMMM dd, yyyy", "datetime3":"dd MMMM yyyy",
            "datetime4":"MMMM dd, yyyy", "datetime5":"dd-MMM-yy", "datetime6":"MMMM yy", "datetime7":"MMM-yy",
            "datetime8":"MM/dd/yyyy h:mm a", "datetime9":"MM/dd/yyyy h:mm:ss a", "datetime10":"HH:mm",
            "datetime11":"HH:mm:ss", "datetime12":"h:mm a", "datetime13":"h:mm:ss a", "datetimeFigureOut":"MM/dd/yyyy"]
        guard field.kind.rawValue == "datetime" || formats[field.kind.rawValue] != nil else { return fallback("未知のフィールド種別のキャッシュを使用します: \(field.kind.rawValue)") }
        let locale = Locale(identifier: context.localeIdentifier)
        guard !context.localeIdentifier.isEmpty, locale.calendar.identifier == .gregorian,
              context.date.timeIntervalSince1970.isFinite, let zone = TimeZone(identifier: context.timeZoneIdentifier) else { return fallback("日時・言語・暦・タイムゾーンを評価できません") }
        let formatter = DateFormatter(); formatter.locale = locale; formatter.calendar = Calendar(identifier: .gregorian); formatter.timeZone = zone
        if let format = formats[field.kind.rawValue] { formatter.dateFormat = format }
        else { formatter.dateStyle = .short; formatter.timeStyle = .short }
        return .init(text: formatter.string(from: context.date), diagnostics: [])
    }
}
extension Presentation {
    /// 非表示も含む現在の文書順。重複IDや整数overflowを拒否する。
    public func slideNumber(for id: String) throws -> Int {
        let indices = slides.indices.filter { slides[$0].id == id }
        guard indices.count == 1, let index = indices.first else { throw SlideError.invalidModel(detail: "番号対象のスライドIDが不在または重複しています") }
        let (number, overflow) = (firstSlideNumber ?? 1).addingReportingOverflow(index)
        guard !overflow else { throw SlideError.invalidModel(detail: "スライド番号の範囲外") }; return number
    }
}
