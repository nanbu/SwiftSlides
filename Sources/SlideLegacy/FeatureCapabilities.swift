// docs/capabilities.jsonから生成。直接編集せずscripts/build-capabilities.pyを使う。
import SlideCore

enum LegacyFeatureCapabilities {
    static func features(for format: PresentationFormat) -> [FeatureCapability] {
        switch format {
        case .keynoteLegacy:
            return [
                .init(feature: "PKG-012", profile: .keynoteXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "DOC-001", profile: .keynoteXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "DOC-002", profile: .keynoteXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "TXT-001", profile: .keynoteXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
            ]
        case .ppt:
            return [
                .init(feature: "PKG-013", profile: .pptBinary, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "DOC-001", profile: .pptBinary, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "DOC-002", profile: .pptBinary, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "TXT-001", profile: .pptBinary, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
            ]
        case .sxi:
            return [
                .init(feature: "PKG-014", profile: .impressXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "DOC-001", profile: .impressXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "DOC-002", profile: .impressXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
                .init(feature: "TXT-001", profile: .impressXML, operation: .read, status: .partial, notes: "読取専用の限定subset。全書式は原本に保持し診断。旧PPTはlive persistとtext record、Keynote2 XML/plain/gzip、SXI旧office XML。暗号・変換・保存なし。"),
            ]
        default: return []
        }
    }
}
