# Changelog

SemVerに従う。1.0未満ではAPI変更をminorで示し、互換性を保証しない。バージョン定数・README・この台帳を同時に更新する。

## [0.2.0] — 2026-12-22

作成・編集APIの段階1。破壊的変更をこの版に集めた。書き換え方は[移行文書](docs/api-migration.md)にある。

- `Element`を共通の属性と`content`に分けた。種類に合わない組合せは作れない。変更は`editText` / `editImage` / `editTable`などで行う。
- 文字は変えたrunだけを書き換え、未対応の属性を残す。文字の全属性、タブ位置、段組み、セルの罫線、色変換、代替文、表示/非表示を保存できる。
- `WriteOptions(strict:)`を`WriteOptions(losses:)`へ変えた。既定では、編集と一緒に消える内容の全件を`SlideError.lossyWrite`で返し、保存しない。
- マスター・レイアウト・テーマを`Presentation.masters`に置いた。変更の保存は後の段階で加える。
- 元形式だけにある詳細な値を`NativeDetails`へ、原本のXMLを`sourceXML(ofElement:onSlide:)`へ移した。
- 後の段階で保存できるようにする機能の型も宣言した。使った保存は`unsafeEdit`になる。
- 壊れたマスター・レイアウトを持つ文書は、開く時点で拒否する。0.1.0は開けた。
- 0.1.0のモデルのJSONは読まない。

## [0.1.0] — 2026-10-09

- 初回バージョン。PPTX/PPTMの原本保持・限定編集、ODP/Keynote/旧形式の読取と独立復号製品。
- 保存APIをwriteへ一本化。InspectOptions、明示format、引数ラベル、不変WriteResultをSwiftSheetsと整合。
- 同期・非同期の入口、原本診断、任意の保存計画、部分読取、予算付きキャッシュ。
- PowerPointの全機能・全実アプリ互換性を保証しない。保存計画は事前エンコードとパーツ差分確認を伴う任意機能。
