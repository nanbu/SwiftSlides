# 安定性

1.0から守る範囲を、安定APIと詳細APIに分ける。1.0になるまでは、どちらもminor版で変わり得る。

| 区分 | 1.0の後の約束 |
|---|---|
| 安定API | 1.xの間、ソース互換を保つ |
| 詳細API | minor版で項目・型・名前が変わり得る。変更は変更履歴と[移行](api-migration.md)に書く |

## 詳細API

読んだ文書を自分で描く、元形式の値を調べる、独自の形式をつなぐ、といった用途の宣言。使ってよいが、版を上げるときに見直す。

- `NativeDetails`と、その中の型。`nativeDetails(…)`の戻り値の中身も含む。
- 図形・変換・3D・数式・外部workbookの評価と解析に使う型。
- パッケージの構造を調べる型と、Keynoteのオブジェクトの索引。
- 形式を実装するためのprotocol（`PresentationCodec` / `SlideReadingCodec` / `FileSlideReadingCodec` / `PresentationSlideSource`など）と、それが受け渡す型。

正確な一覧は`docs/detail-api.json`にある。そこに無い公開宣言は、すべて安定APIである。

## 安定APIでも変わり得るもの

- 警告とエラーの説明文、診断の件数と並び順。判定には`DiagnosticCode`と`FeatureID`を使う。
- 対応範囲が広がったことによる、警告の種類や結果の違い。
- 原本を変えずに保存した場合を除く、出力のbytes。
- `SlideError`へのcaseの追加。`switch`には`default`を置く。
