// docs/capabilities.jsonから生成。直接編集せずscripts/build-capabilities.pyを使う。
import SlideCore

enum DecryptFeatureCapabilities {
    static func features(for format: PresentationFormat) -> [FeatureCapability] {
        switch format {
        case .keynote:
            return [
                .init(feature: "SEC-003", profile: .keynoteIWA, operation: .read, status: .partial, notes: "iwpv2 version2/format1、PBKDF2SHA1/AES128CBC。現行15.4の架空producerでも照合。末尾20bytes未解釈、再暗号化なし。"),
            ]
        case .odp:
            return [
                .init(feature: "SEC-002", profile: .odf13, operation: .read, status: .partial, notes: "AES-CBC/PBKDF2、SHA1/SHA256 start、SHA1/1K等のchecksum。Blowfish/再暗号化なし。"),
            ]
        case .pptx:
            return [
                .init(feature: "SEC-001", profile: .ooxmlAgile, operation: .read, status: .partial, notes: "復号専用製品。AES128/192/256。AgileはSHA1/256/512とHMAC、StandardはSHA1/ECB。証明書/IRM/RC4/再暗号化なし。"),
                .init(feature: "SEC-001", profile: .ooxmlStandard, operation: .read, status: .partial, notes: "復号専用製品。AES128/192/256。AgileはSHA1/256/512とHMAC、StandardはSHA1/ECB。証明書/IRM/RC4/再暗号化なし。"),
            ]
        default: return []
        }
    }
}
