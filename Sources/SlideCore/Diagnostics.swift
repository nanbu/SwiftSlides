/// 表示文言によらず判定できる診断コード。種類は今後も増える。未知コードも保持する。
public struct DiagnosticCode: RawRepresentable, Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var value = encoder.singleValueContainer(); try value.encode(rawValue) }

    /// 対応していない内容を、原本に保持した。
    public static let unsupportedContent: Self = "unsupportedContent"
    /// 書式の意味を読み切れなかった。
    public static let uninterpretedFormatting: Self = "uninterpretedFormatting"
    /// 対応していないパーツを、原本に保持した。
    public static let unsupportedPart: Self = "unsupportedPart"
    /// 指定により、ノートを読まなかった。
    public static let notesOmitted: Self = "notesOmitted"
    /// マクロを実行せず、原本に保持した。
    public static let macrosPreserved: Self = "macrosPreserved"
    /// 意味を変えずに書き直した。
    public static let rewrittenContent: Self = "rewrittenContent"
    /// 参照されなくなったパーツを、出力に残した。
    public static let orphanedParts: Self = "orphanedParts"
    /// 内容が出力に含まれない。
    public static let droppedContent: Self = "droppedContent"
    /// 内容を近い表現に置き換えた。
    public static let substitutedContent: Self = "substitutedContent"
    /// 接続線の接続先が決まらず、位置だけを保った。
    public static let connectorDetached: Self = "connectorDetached"
    /// 再生できない内容を、代わりの画像で表した。
    public static let posterSubstituted: Self = "posterSubstituted"
}

/// 読み取りと書き込みのどちらで生じたか。
public enum DiagnosticStage: String, Sendable, Codable { case read, write }
/// 診断の重さ。`error`は保存を止める理由。
public enum DiagnosticSeverity: String, Sendable, Codable { case information, warning, error }
/// 未解釈の原本保持と意味の解決・書換えを区別する。
public enum DiagnosticAction: String, Sendable, Codable {
    case preserved, unresolved, omitted, retainedUnreferenced, unverified
    /// 意味を変えずに書き直した。損失に数えない。
    case rewritten
    /// 出力に含まれない。
    case dropped
    /// 近い表現に置き換えた。
    case substituted
}

/// 判明した位置だけを記録する。sourceElementはXML名等でありモデルIDではない。
public struct DiagnosticLocation: Sendable, Hashable, Codable {
    /// 文書の中のパーツのパス。
    public var part: String
    /// 元形式での要素の名前。
    public var sourceElement: String
    /// スライドのID。分からなければnil。
    public var slideID: String?
    /// 要素のID。分からなければnil。
    public var elementID: String?
    public init(part: String, sourceElement: String, slideID: String? = nil, elementID: String? = nil) {
        self.part = part; self.sourceElement = sourceElement; self.slideID = slideID; self.elementID = elementID
    }
}

/// 読み書きの警告を機能・位置・処理内容とともに示す。
public struct SlideDiagnostic: Sendable, Hashable, Codable {
    /// 診断の種類。判定にはこの値を使う。
    public var code: DiagnosticCode
    /// 関係する機能のID。分からなければnil。
    public var feature: FeatureID?
    /// 診断の重さ。
    public var severity: DiagnosticSeverity
    /// 読み取りと書き込みのどちらで生じたか。
    public var stage: DiagnosticStage
    /// その内容をどう扱ったか。
    public var action: DiagnosticAction
    /// 生じた場所。
    public var location: DiagnosticLocation
    /// 同じ場所で生じた回数。
    public var count: Int
    /// 人が読む説明。版によって変わるので、判定には使わない。
    public var message: String
    public init(code: DiagnosticCode, feature: FeatureID? = nil, severity: DiagnosticSeverity = .warning,
                stage: DiagnosticStage, action: DiagnosticAction, location: DiagnosticLocation, count: Int = 1, message: String) {
        self.code = code; self.feature = feature; self.severity = severity; self.stage = stage; self.action = action
        self.location = location; self.count = count; self.message = message
    }
}

extension SlideDiagnostic {
    /// 警告の種類から処理内容を決める。文言やsourceElementからは推測しない。
    package init(code: DiagnosticCode, part: String, element: String, message: String, count: Int = 1,
                 feature: FeatureID? = nil, slideID: String? = nil, elementID: String? = nil, stage: DiagnosticStage = .read) {
        let action: DiagnosticAction
        switch code {
        case .unsupportedPart where feature == "SEC-006": action = .unverified
        case .uninterpretedFormatting, .connectorDetached: action = .unresolved
        case .notesOmitted: action = .omitted
        case .rewrittenContent: action = .rewritten
        case .orphanedParts: action = .retainedUnreferenced
        case .droppedContent: action = .dropped
        case .substitutedContent, .posterSubstituted: action = .substituted
        default: action = .preserved
        }
        self.init(code: code, feature: feature, stage: stage, action: action,
                  location: .init(part: part, sourceElement: element, slideID: slideID, elementID: elementID), count: count, message: message)
    }
}

/// 同じ箇所の警告を、件数へまとめて集める。
package final class WarningCollector {
    private struct Key: Hashable { let code: DiagnosticCode, location: DiagnosticLocation, feature: FeatureID? }
    private let stage: DiagnosticStage
    private var indices: [Key: Int] = [:]
    package private(set) var result: [SlideDiagnostic] = []
    package init(stage: DiagnosticStage) { self.stage = stage }
    package func add(_ code: DiagnosticCode, part: String, element: String, message: String,
                     feature: FeatureID? = nil, slideID: String? = nil, elementID: String? = nil) {
        add(.init(code: code, part: part, element: element, message: message, feature: feature, slideID: slideID, elementID: elementID))
    }
    package func add(_ warning: SlideDiagnostic) {
        let key = Key(code: warning.code, location: warning.location, feature: warning.feature)
        if let index = indices[key] { result[index].count += warning.count; return }
        indices[key] = result.count
        var warning = warning; warning.stage = stage; result.append(warning)
    }
}
