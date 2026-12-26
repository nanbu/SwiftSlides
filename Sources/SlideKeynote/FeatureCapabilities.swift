// docs/capabilities.jsonから生成。直接編集せずscripts/build-capabilities.pyを使う。
import SlideCore

enum KeynoteFeatureCapabilities {
    static func features(for format: PresentationFormat) -> [FeatureCapability] {
        switch format {
        case .keynote:
            return [
                .init(feature: "DOC-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認済みtype/fieldの投影と全wire索引。式/結合/chart軸の確認済みsubsetを追加。未知object・高度属性・固有buildは原本と診断。保存なし。"),
                .init(feature: "DOC-002", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認済みtype/fieldの投影と全wire索引。式/結合/chart軸の確認済みsubsetを追加。未知object・高度属性・固有buildは原本と診断。保存なし。"),
                .init(feature: "DOC-009", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認済みtype/fieldの投影と全wire索引。式/結合/chart軸の確認済みsubsetを追加。未知object・高度属性・固有buildは原本と診断。保存なし。"),
                .init(feature: "GEO-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認済みtype/fieldの投影と全wire索引。式/結合/chart軸の確認済みsubsetを追加。未知object・高度属性・固有buildは原本と診断。保存なし。"),
                .init(feature: "TXT-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認済みtype/fieldの投影と全wire索引。式/結合/chart軸の確認済みsubsetを追加。未知object・高度属性・固有buildは原本と診断。保存なし。"),
                .init(feature: "PKG-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "文書索引とheader参照graphを検査。同テスト内の合成wireでUID/入れ子/未知fieldとschema予算を検査。 未知extension/版は原本と診断。描画・保存・再計算は追加しない。"),
                .init(feature: "TBL-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "TBL-002", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "CHT-004", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "ANI-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "ANI-002", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "ANI-004", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "STY-007", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "TXT-002", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した文字run/style、v5セル値、chart grid、build/transitionだけ。未知型・高度属性はwire索引に保持し、描画・再生・式再計算は未対応。"),
                .init(feature: "GEO-004", profile: .keynoteIWA, operation: .read, status: .partial, notes: "確認した数値Bezier命令を原座標領域のまま投影。未知/parameterized/editable pathはwire索引と診断に保持する。"),
                .init(feature: "TBL-003", profile: .keynoteIWA, operation: .read, status: .partial, notes: "BNC v5 formula ID・TSCE tokenとcache、merge map/tract、UFF/PreUFF chart軸属性とstyle親参照。未知token/書式はwire索引。式再計算・描画なし。"),
                .init(feature: "TBL-010", profile: .keynoteIWA, operation: .read, status: .partial, notes: "文書索引とheader参照graphを検査。同テスト内の合成wireでUID/入れ子/未知fieldとschema予算を検査。 未知extension/版は原本と診断。描画・保存・再計算は追加しない。"),
                .init(feature: "CHT-006", profile: .keynoteIWA, operation: .read, status: .partial, notes: "BNC v5 formula ID・TSCE tokenとcache、merge map/tract、UFF/PreUFF chart軸属性とstyle親参照。未知token/書式はwire索引。式再計算・描画なし。"),
                .init(feature: "CHT-007", profile: .keynoteIWA, operation: .read, status: .partial, notes: "BNC v5 formula ID・TSCE tokenとcache、merge map/tract、UFF/PreUFF chart軸属性とstyle親参照。未知token/書式はwire索引。式再計算・描画なし。"),
                .init(feature: "IO-003", profile: .keynoteIWA, operation: .read, status: .partial, notes: "ZIP/Keynote directoryの不変入力、ODP XML/Keynote IWA位置索引、圧縮+展開cacheの合計予算と文書内並行読取。途中変更は拒否。モデル/一時領域/RSSは別。"),
                .init(feature: "IO-011", profile: .keynoteIWA, operation: .read, status: .partial, notes: "ZIP/Keynote directoryの不変入力、ODP XML/Keynote IWA位置索引、圧縮+展開cacheの合計予算と文書内並行読取。途中変更は拒否。モデル/一時領域/RSSは別。"),
                .init(feature: "MED-001", profile: .keynoteIWA, operation: .read, status: .partial, notes: "埋込とremote URLの参照。再生なし。"),
                .init(feature: "MED-002", profile: .keynoteIWA, operation: .read, status: .partial, notes: "動画の表紙の画像。"),
                .init(feature: "MED-003", profile: .keynoteIWA, operation: .read, status: .partial, notes: "始まりの位置・音量・繰り返し・スライド間の再生。往復と末尾の切り出しは警告。"),
                .init(feature: "MED-004", profile: .keynoteIWA, operation: .read, status: .partial, notes: "クリック・自動・直前の動作の後。同時に始まる指定は区別しない。"),
            ]
        case .keyx:
            return [
                .init(feature: "DOC-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "DOC-007", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "DOC-009", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "STY-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "STY-002", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "GEO-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "GEO-002", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "GEO-003", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "GEO-004", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "GEO-005", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "PNT-003", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "PNT-004", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "PNT-006", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "PNT-007", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "PNT-009", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-003", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-004", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-008", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-009", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-010", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-014", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TXT-017", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "SHW-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TBL-002", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TBL-003", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "TBL-004", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "IMG-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "IMG-003", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "IMG-004", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "MED-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "CHT-001", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "CHT-002", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "CHT-004", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "CHT-006", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "CHT-007", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "Keynote 16.0で確かめた範囲は検証記録にある。書式に置き場所のない値は、機能番号付きの損失として返す。"),
                .init(feature: "PKG-009", profile: .keynoteInterchange, operation: .create, status: .partial, notes: "ZIPのパッケージに`main.json`・`manifest.json`・`presets.json`・`Data`を書く。Keynote 16.0で確かめた範囲は検証記録にある。"),
                .init(feature: "CNV-009", profile: .keynoteInterchange, operation: .convert, status: .partial, notes: "PPTX・ODP・Keynote・旧形式からの変換。表せない内容を一覧で返す。外観の一致は保証しない。Keynote 16.0で確かめた範囲は検証記録にある。"),
                .init(feature: "DOC-005", profile: .keynoteInterchange, operation: .convert, status: .unsupported, notes: "変換先に残らない。損失として返す。"),
            ]
        default: return []
        }
    }
}
