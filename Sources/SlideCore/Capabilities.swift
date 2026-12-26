/// 形式全体の操作別能力。個別文書の保存可否は保存処理で検査する。
public enum CapabilityOperation: String, Sendable, Codable, CaseIterable {
    case inspect, read, create, edit, preserve, convert, render, play
}

/// 未検証を対応済みとして扱わないための状態。
public enum CapabilityStatus: String, Sendable, Codable {
    case supported, partial, preserveOnly, unsupported, notApplicable, unverified
}

/// codecが宣言する能力概要。未記載の操作はunverified。
public struct CodecCapabilities: Sendable, Equatable, Codable {
    /// 対象の形式。
    public var format: PresentationFormat
    /// 操作ごとの状態。
    public var operations: [CapabilityOperation: CapabilityStatus]
    /// 補足。
    public var notes: String
    /// 機能ごとの詳しい宣言。
    public var features: [FeatureCapability]
    public init(format: PresentationFormat, operations: [CapabilityOperation: CapabilityStatus] = [:], notes: String = "", features: [FeatureCapability] = []) {
        self.format = format; self.operations = operations; self.notes = notes; self.features = features
    }
    /// 操作の状態。宣言がなければ`.unverified`。
    public subscript(_ operation: CapabilityOperation) -> CapabilityStatus { operations[operation] ?? .unverified }
    /// 完全に一致する宣言だけを返す。未掲載・重複した宣言は未検証。
    public func capability(for feature: FeatureID, operation: CapabilityOperation, profile: CapabilityProfile) -> FeatureCapability {
        let matches = features.filter { $0.feature == feature && $0.operation == operation && $0.profile == profile }
        guard matches.count == 1, let result = matches.first else {
            return .init(feature: feature, profile: profile, operation: operation, status: .unverified)
        }
        return result
    }

    private enum CodingKeys: String, CodingKey { case format, operations, notes, features }
    /// 詳細能力のない旧JSONも読める。
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(PresentationFormat.self, forKey: .format)
        operations = try values.decode([CapabilityOperation: CapabilityStatus].self, forKey: .operations)
        notes = try values.decode(String.self, forKey: .notes)
        features = try values.decodeIfPresent([FeatureCapability].self, forKey: .features) ?? []
    }
}

/// 機能台帳と診断で共通に使う拡張可能なID。未知IDを削除しない。
public struct FeatureID: RawRepresentable, Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var value = encoder.singleValueContainer(); try value.encode(rawValue) }
}

/// 詳細能力の対象。文書自体のプロファイル判定・保存指定とは独立した照会用の値。
public struct CapabilityProfile: RawRepresentable, Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: any Encoder) throws { var value = encoder.singleValueContainer(); try value.encode(rawValue) }
    /// PPTXのTransitional。PowerPointの既定。
    public static let ooxmlTransitional: Self = "ooxmlTransitional"
    /// PPTXのStrict。
    public static let ooxmlStrict: Self = "ooxmlStrict"
    /// ODF 1.2。
    public static let odf12: Self = "odf12"
    /// ODF 1.3。
    public static let odf13: Self = "odf13"
    /// ODF 1.4。
    public static let odf14: Self = "odf14"
    /// 現在のKeynoteの形式。
    public static let keynoteIWA: Self = "keynoteIWA"
    /// Keynote Interchange Format 1.0。
    public static let keynoteInterchange: Self = "keynoteInterchange"
    /// XMLを使う、古いKeynoteの形式。
    public static let keynoteXML: Self = "keynoteXML"
    /// PowerPoint 97〜2003のPPT。
    public static let pptBinary: Self = "pptBinary"
    /// OpenOffice.org 1.xのSXI。
    public static let impressXML: Self = "impressXML"
    /// OOXMLのAgile暗号化。
    public static let ooxmlAgile: Self = "ooxmlAgile"
    /// OOXMLのStandard暗号化。
    public static let ooxmlStandard: Self = "ooxmlStandard"
}

/// 一つの機能・プロファイル・操作に限った能力宣言。根拠にした検査は`docs/capabilities.json`にある。
public struct FeatureCapability: Sendable, Equatable, Codable {
    /// 機能のID。
    public let feature: FeatureID
    /// 対象の版や変種。
    public let profile: CapabilityProfile
    /// 対象の操作。
    public let operation: CapabilityOperation
    /// 対応の状態。
    public let status: CapabilityStatus
    /// 対応する範囲の補足。
    public let notes: String
    public init(feature: FeatureID, profile: CapabilityProfile, operation: CapabilityOperation, status: CapabilityStatus,
                notes: String = "") {
        self.feature = feature; self.profile = profile; self.operation = operation; self.status = status
        self.notes = notes
    }
}

/// 原本を展開せず取得する概要。未知依存の完全な列挙ではない。
public struct PreservationSummary: Sendable, Equatable, Codable {
    /// 読み取ったときの形式。新しく作った文書ではnil。
    public let sourceFormat: PresentationFormat?
    /// 原本を保持しているか。
    public let hasOriginal: Bool
    /// 原本の大きさ（bytes）。
    public let originalBytes: Int
    /// 原本の中のパーツの数。
    public let retainedPartCount: Int
    /// 現在のモデル内にある、種類を解釈していない要素。グループ内も含む。
    public let opaqueElementCount: Int
    /// 読取時の診断。現在の編集内容の診断ではない。
    public let warningCounts: [DiagnosticCode: Int]
}

extension Presentation {
    /// 原本をどれだけ保持しているかの概要。
    public var preservationSummary: PreservationSummary {
        var opaque = 0
        var pending = slides.flatMap(\.elements)
        while let element = pending.popLast() {
            if case .opaque = element.content { opaque += 1 }
            pending.append(contentsOf: element.children)
        }
        var counts: [DiagnosticCode: Int] = [:]
        for warning in readWarnings { counts[warning.code, default: 0] += warning.count }
        return .init(sourceFormat: sourceFormat, hasOriginal: storage != nil,
                     originalBytes: storage?.data.count ?? 0, retainedPartCount: storage?.archive.paths.count ?? 0,
                     opaqueElementCount: opaque, warningCounts: counts)
    }
}
