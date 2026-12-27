# 移行

## 0.11.0から1.0.0

宣言の追加だけで、削除と改名はない。次に当てはまる箇所だけを直す。

| 0.11.0 | 1.0.0 |
|---|---|
| `PresentationFormat`の全caseを並べた`switch` | `.potx`と`.ppsx`を加えるか、`default`を置く |
| `Bullet`の全caseを並べた`switch` | `.image`を加える |
| テンプレートとスライドショーを「対応しない形式」として扱う | 読める。元の種類のまま保存され、`write(as: .pptx)`でふつうの資料になる |
| 使われていないマスターを消すと保存を拒否する | 保存する。使っているスライドがあれば拒否する |
| 変換でセクション・画像の記号・独自のプロパティを知らせずに落とす、または原本だけに残す | 移せるものは移し、残らないものは`DOC-005`・`TXT-011`・`MTA-002`などの損失になる |

## 0.10.0から0.11.0

破壊的変更を0.11.0に集めた。互換用の別名はない。読み書きの動作と、出力されるファイルは変わらない。

| 0.10.0 | 0.11.0 |
|---|---|
| `SlideWarning` | `SlideDiagnostic` |
| `warning.part` / `warning.element` | `warning.location.part` / `warning.location.sourceElement` |
| `warning.slideID` / `warning.elementID` | `warning.location.slideID` / `warning.location.elementID` |
| `warning.diagnostic(stage: .read)` | 不要。`warning`がそのまま`SlideDiagnostic` |
| `ReadResult`・`WriteResult`・`SlideReadResult`・`SourceXMLReadResult`・`KeynoteInventory`の`diagnostics` | `warnings` |
| `Presentation.readDiagnostics` | `Presentation.readWarnings` |
| `SlideWarning.Code` | `DiagnosticCode`。`.droppedContent`などの名前は同じ。enumではないので、`switch`には`default`が要る |
| `PreservationSummary.warningCounts`のキー`SlideWarning.Code` | `DiagnosticCode`。`warningCounts[.droppedContent]`はそのまま使える |
| `SlideError.unknownFormat` | `.unrecognizedFormat` |
| `SlideError.corruptedPackage(text)` | `.corruptedContainer(detail: text)` |
| `SlideError.invalidXML(part:detail:)` | `.malformedPart(path:detail:)` |
| `SlideError.missingPart(path)` | `.missingPart(path: path)` |
| `SlideError.unsupportedContainer(text)`・`limitExceeded(text)`・`invalidModel(text)`・`unsafeEdit(text)` | 同じ名前で、`detail:`を付ける |
| `SlideReader(fileBackedURL: url, codecs: codecs, cacheBudget: budget)` | `SlideReader(contentsOf: url, codecs: codecs, access: .fileBacked(cacheBudget: budget))` |
| `codecs.fileSlideReader(contentsOf: url)` | `codecs.slideReader(contentsOf: url, access: .fileBacked())` |
| `resolveElement(slideID: slide, elementID: element)` | `resolveElement(id: element, onSlide: slide)` |
| `Stroke.Dash.lgDash`・`lgDashDot`・`lgDashDotDot` | `.longDash`・`.longDashDot`・`.longDashDotDot` |
| `Stroke.Dash.sysDash`・`sysDot`・`sysDashDot`・`sysDashDotDot` | `.systemDash`・`.systemDot`・`.systemDashDot`・`.systemDashDotDot` |
| `FeatureCapability.evidence`、`CapabilityEvidence` | なし。根拠は`docs/capabilities.json`にある |

`catch SlideError.unsafeEdit(let text)`のように値を受け取る書き方は、ラベルなしのままで使える。保存済みのモデルのJSONは、線種の名前も含めてそのまま読める。

1.0の後に守る範囲は[安定性](api-stability.md)に示す。

## 0.9.1から0.10.0

宣言の書き換えは要らない。次の動作に頼っている箇所だけを確かめる。

| 0.9.1 | 0.10.0 |
|---|---|
| キャンセル済みのTaskで同期の`write`などが`CancellationError`を投げる | 最後まで進む。止めたいときは`async`版を使うか、呼ぶ前に`Task.checkCancellation()`を呼ぶ |
| ODPの`dc:creator`にも`creator`を書く | `lastModifiedBy`を書く。両方に同じ名前を残すなら、両方に指定する |
| PPTXの分類・状態・版・識別子をODPで知らせずに落とす | `MTA-001`の損失になる。認めるなら`losses: .allow(["MTA-001"])` |
| `deck.slides.removeAll { $0.id == id }` | そのまま使える。リンクも外すなら`try deck.removeSlide(id: id)` |

## 0.1.0から0.2.0

破壊的変更は0.2.0に集めた。互換用の別名はない。0.1.0のモデルのJSONは読まない。

| 0.1.0 | 0.2.0 |
|---|---|
| `Element(kind:geometry:text:image:table:…)` | `Element(content:frame:)` |
| `element.text?.paragraphs[0] = …` | `try element.editText { $0.paragraphs[0] = … }` |
| `element.kind == .image` | `if case .image = element.content` |
| `element.image?.alternativeText` | `element.alternativeText` |
| `Image(data:contentType:)` | `try Image(data:)` |
| `Fill.picture(PictureFill)` | `Fill.image(ImageFill)` |
| `Color.theme("accent1")` | そのまま使える。`.theme(.accent1)`も可 |
| `Stroke.color` | `Stroke.fill`。`Stroke(color:width:)`はそのまま |
| `TextStyle.appearance` | `TextStyle`の各プロパティ |
| `TextStyle.underline: Bool?` | `Underline?`。`underline: true`はそのまま |
| `lineSpacing: Double` / `lineSpacingValue` / `effectiveLineSpacing` | `lineSpacing: TextSpacing?`の一つ。段落前後も同じ |
| `TableCell.rowSpan` / `columnSpan` / `isMergeContinuation` | `Table.merges`、`merge(_:)` |
| `TableCell.border` / `borders: [TableCellBorder]?` | `borders: CellBorders` |
| `Slide.timing` / `targetElementIDs` | `Slide.animations`。元の構造は`nativeDetails(ofSlide:)`の`timing` |
| `Slide.comments` / `commentThreads` | `Slide.comments: [SlideComment]` |
| `Slide.layoutPath`、`readLayout(at:)`、`readMaster(at:)` | `Slide.layoutID`、`Presentation.masters` |
| `Presentation.sourceThemes: [ThemePart]` | `Presentation.masters[i].theme` |
| `Chart.groups` / `ChartData` / `ChartAxis` | `Chart.series` / `categories` / 各`Axis` |
| 各型の`rawXML`、`source`、`properties` | `Presentation.sourceXML(ofElement:onSlide:)` |
| `WriteOptions(strict:)` | `WriteOptions(losses:)` |
| `TextRun.equation`の構造、`Element.customGeometry`、`Element.effects`の元の値など | `nativeDetails(ofElement:onSlide:)`の同じ名前の値 |
| `Presentation.defaultTextStyle` | `nativeDetails()`の`defaultTextStyle` |
| `transaction(options:_:)`の`strict` | `losses`。既定は`write`と同じ`.reject` |

動作の違い:

- `strict: true`は意味を変えない書き直しも拒否した。`.reject`が拒否するのは、内容が消えるか近い表現に置き換わる保存だけ。以前`strict: false`で保存していた処理は、既定のままで通ることが多い。消えることを承知で保存する場合は`WriteOptions(losses: .report)`を使う。
- `text`・`image`・`table`などは読み取り専用。`editText`などは、要素の種類が違うと`contentMismatch`をthrowし、値を変えない。
- マスターとレイアウトを開くときに読む。壊れたマスター・レイアウトを持つ文書は開けない。
- チャートと保存済みの図解は`opaque`ではなく`chart`・`diagram`になる。変更の保存はまだ拒否する。
- 警告なしで返る保存が増える。書き換えただけの箇所は警告に出ない。

## API全体レビューに伴う移行（0.1.0の公開前）

API互換性は未保証。SwiftSheets 1.0の公開範囲と命名規則に揃えた変更を以下に記す。表の「現行」は0.1.0の名前で、後の版で変わったものは上の表が優先する。

| 従来 | 現行 |
|---|---|
| `ReadOptions(includeNotes:)` / `.includeNotes` | `includesNotes:` / `.includesNotes` |
| `Slide.showMasterShapes` / `SlideLayoutPart.showMasterShapes` | `showsMasterShapes` |
| `GradientFill` / `PictureFill` / `OuterShadow` の `rotateWithShape` | `rotatesWithShape` |
| `SlideTransition.advanceOnClick` | `advancesOnClick` |
| `TextBody.wrap` / `wrap:` | `wrapsText` / `wrapsText:` |
| `Element.flipHorizontal` / `flipVertical` | `isFlippedHorizontally` / `isFlippedVertically` |
| `PPTXCodec()`等の組込実装型 | `CodecSet([.pptx])`等の選択値 |
| `ODPCodec().styleIndex(data)` | `ODPStyleIndex(data: data)` |

Boolはプロパティとinitializerラベルを同時に変更した。CodableモデルのJSONキーとファイル形式の属性名は従来のまま。`false`と未指定の`nil`を区別する。

保存は`let result = try presentation.write(as: .pptx)`、計画済みなら`write(using: plan)`、URLへは`write(to: url, using: plan)`を使う。`result.warnings`を確認する。旧`encoded` / `data` / `save`は削除した。bytesのみ必要なら結果の`.data`を取り出す。

URLのread / inspect / slideReaderにも`format:`を追加した。省略時の動作は内容判定のまま。従来の呼出しはコンパイルできるが、メソッド全体を関数値として参照していた場合は追加引数に合わせる。password付き入口、file-backed reader、`readAll`も同じ指定を受ける。

`ReadOptions`のindexedCacheBytes・odfTransformAngleUnit・geometryProviderもinitializerで渡せる。`SlideReader(fileBackedURL:cacheBudget:)`と`codecs.fileSlideReader(contentsOf:cacheBudget:)`は合計予算を圧縮bytesと展開索引へ半分ずつ割り当てる。これはプロセス全体のメモリ上限ではない。

第三者codecのprotocolは公開のまま。`PresentationSlideSource`はsummary件数とdescriptor数を一致させ、descriptor.indexを0からの配列位置に揃え、空・重複IDを使わない。不正な実装はreaderを開く時点でthrowする。

## 0.1.0の公開前整理

- `data(as:options:)`は`write(as:options:).data`へ、`encoded`と`save`は`write`へ移行する。同期・非同期とも旧別名は削除した。
- `inspect(..., limits: limits)`は`inspect(..., options: .init(limits: limits))`へ。公開PresentationCodecの実装もInspectOptionsを受け取る。
- `SlideError.noCodec(format)`は`noCodec(for: format)`、`unsupportedEncryption(detail)`は`unsupportedEncryption(detail: detail)`へ。
- WriteResultのdataとwarningsはlet。加工した結果は新しいWriteResultで構築する。編集対象のPresentationは引き続き値型で変更できる。

planWriteはPowerPointの必須手順ではない。保存前にパーツ差分と警告を確認し、確認済みbytesを保存したい場合だけ使用する。
通常保存はwriteのみでよい。計画作成でエンコード・fingerprint計算が発生し、保持中は出力Dataがメモリに残る。
