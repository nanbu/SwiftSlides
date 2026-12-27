# SwiftSlides 実装仕様

この仕様はAPIと対応境界の正典。初期開発版、API互換性は未保証。

## 0.11.0の契約: 名前の統一と安定APIの範囲

1.0の前に、互換性を壊す変更をこの版へ集める。前の版の節と食い違う点は本節を優先する。書き換え方は[移行](api-migration.md)に示す。

### 警告の型

- 警告は`SlideDiagnostic`だけで表す。`SlideWarning`と`diagnostic(stage:)`は無くす。
- 読み書きの結果のプロパティ名は`warnings`とする。対象は`ReadResult` / `WriteResult` / `SlideReadResult` / `SourceXMLReadResult` / `KeynoteInventory`。同じ内容の`diagnostics`と`Presentation.readDiagnostics`は無くす。
- `Presentation.readWarnings`は`[SlideDiagnostic]`になる。
- `SavePlan`と、書式・文字・図の解決結果は`diagnostics`のままとする。保存を止める理由や未解決の項目を含み、読み書きの警告ではないため。
- 種類は`DiagnosticCode`の`static`メンバーで照合する。値の文字列は変えない。
- `PreservationSummary.warningCounts`のキーは`DiagnosticCode`になる。JSONの形は変えない。

### エラー

| 0.10.0 | 0.11.0 |
|---|---|
| `unknownFormat` | `unrecognizedFormat` |
| `corruptedPackage(String)` | `corruptedContainer(detail:)` |
| `invalidXML(part:detail:)` | `malformedPart(path:detail:)` |
| `missingPart(String)` | `missingPart(path:)` |
| `unsupportedContainer(String)` | `unsupportedContainer(detail:)` |
| `limitExceeded(String)` | `limitExceeded(detail:)` |
| `invalidModel(String)` | `invalidModel(detail:)` |
| `unsafeEdit(String)` | `unsafeEdit(detail:)` |

説明文は変えない。`missingPart`の値はパーツのパスだけなので、`malformedPart`と同じ`path:`とする。

### 選択読取

- `SlideReader(contentsOf:codecs:format:options:access:)`と`CodecSet.slideReader(contentsOf:format:options:access:)`へまとめる。`fileBackedURL:`と`fileSlideReader`は無くす。
- `SlideReader.Access`は`.inMemory`（既定）と`.fileBacked(cacheBudget:)`。`.fileBacked()`と書くと、`ReaderCacheBudget`は既定の16 MiBになる。
- `ReaderCacheBudget`は合計を圧縮bytesと展開済みパーツへ半分ずつ割り当てる。既定の16 MiBは、0.10.0の既定（8 MiBずつ）と同じになる。`.fileBacked`では`ReadOptions.indexedCacheBytes`を使わない。

### 引数ラベルと線種

- `resolveElement(slideID:elementID:)`は`resolveElement(id:onSlide:)`とする。
- `Stroke.Dash`は、`lgDash` / `lgDashDot` / `lgDashDotDot`を`longDash` / `longDashDot` / `longDashDotDot`に、`sysDash` / `sysDot` / `sysDashDot` / `sysDashDotDot`を`systemDash` / `systemDot` / `systemDashDot` / `systemDashDotDot`にする。`rawValue`とJSONは元形式の語のまま変えない。

### 安定APIと詳細API

- 範囲は[安定性](api-stability.md)に定める。詳細APIは、1.0の後もminor版で変わり得る。
- `CapabilityEvidence`と`FeatureCapability.evidence`は公開しない。根拠は`capabilities.json`に残す。旧JSONの`evidence`キーは読み飛ばす。
- 安定APIの公開宣言には、説明コメントを付ける。例外は、enumのcase、protocolへの準拠で決まる宣言、引数がすべて同じ名前のプロパティに対応するinitializerだけとする。コンパイラーが出す公開宣言の一覧を使い、欠けを`scripts/build-docs.sh`で検査する。

## 0.10.0の契約: 日常の編集と標準プロトコル

公開済みの宣言は変えない。動作が変わるのは、同期APIのキャンセルと、文書情報の扱いである。前の版の節と食い違う点は本節を優先する。

### キャンセル

- Taskのキャンセルに応じるのは`async`の入口だけとする。`read` / `inspect` / `write` / `planWrite` / `convert` / `asset` / `SlideReader`などの`async`版は、開始前と処理の境界で確認し、`CancellationError`を投げる。
- 同期の入口は、キャンセル済みのTaskの中でも最後まで進む。画面を閉じる処理などから呼んだ同期の保存が、途中で失われない。
- `editSlide` / `editElement` / `transaction` / `duplicateSlide` / `importSlide`と`FileTarget`の同期`write`には、`async`版がないか、同期の入口として呼ばれるため、キャンセルでは止まらない。止めたい処理は、クロージャーの中で`Task.checkCancellation()`を呼ぶ。throwした編集は反映しない。
- 内部の確認はTask localで切り替える。第三者codecの中で呼ぶ`Task.checkCancellation()`は変わらない。

### IDを指定した編集の検査範囲

- `editSlide(id:_:)`は、全スライドのIDと、対象スライドの中の要素IDを検査する。ほかのスライドの中の要素IDは検査しない。文書全体の検査は`write` / `planWrite` / `transaction`が行う。
- `editElement(id:_:)`は、スライドの中の要素IDをクロージャーの前に検査する。後の検査は、子の要素が変わったときだけ行う。
- 空・重複・欠落・IDの変更をクロージャーの前後で拒否することと、throwで何も変えないことは維持する。

### 標準プロトコル

- `SlideError`は`LocalizedError`に準拠する。`errorDescription`は`description`と同じ。
- `PresentationFormat`は`CaseIterable`に準拠する。`allCases`は形式名の一覧で、codecの登録や読み書きの可否を表さない。
- 作成・編集に使う値型は`Hashable`に準拠する。元形式の詳細値・評価用の型は対象外。
- `Presentation`は`Equatable`に準拠する。内容（寸法・スライド・マスター・文書情報・最初の番号・マクロ・署名の除去）と、保存に使う元の情報（元形式・原本のbytes・ノートの読み取り省略・複製と取り込みの原本）がすべて同じなら等しい。`readWarnings`と`packageParts`は比べない。等しい文書は`SavePlan`の照合でも同じになる。

### スライドの操作と検索

- `Presentation.slide(id:)`と`Slide.element(id:)`は、なければnilを返す。要素はグループの中も探す。
- `Presentation.moveSlide(id:to:)`は、移した後の位置を受け取る。範囲外は`invalidModel`、対象がなければ`slideNotFound`。
- `Presentation.removeSlide(id:)`は、スライドと、ほかのスライド・ノート・表・コメント・マスター・レイアウトから、そのスライドへのリンクを取り除く。文字と図形は残す。モデルに現れない参照（カスタムスライドショー、図形のアクションなど）が残れば、これまでどおり保存で`unsafeEdit`として拒否する。
- 配列から直接消したときの動作は変えない。残したリンクは保存で拒否する。

### 要素と表の作成

- `addText` / `addEquation` / `addShape` / `addLine` / `addConnector` / `addImage` / `addChart` / `addTable` / `addMedia` / `addModel3D` / `addShapeDiagram`は、すべて`name:`と`alternativeText:`を受け取る。既定は空の名前と、代替文なし。
- `Table(rows:columnWidths:rowHeight:style:)`は、すべての行を同じ高さで作る。既定の高さは29.2ポイント（PowerPointの新しい表と同じ）。
- `TableCell`は文字列リテラルで書ける。

### 文書情報

`Metadata`に10項目を加える。値は指定されたものだけを保存し、日時や名前を自動で入れない。

| 項目 | PPTX / PPTM（`core.xml`） | ODP（`meta.xml`） |
|---|---|---|
| `lastModifiedBy` | `cp:lastModifiedBy` | `dc:creator` |
| `created` | `dcterms:created` | `meta:creation-date` |
| `modified` | `dcterms:modified` | `dc:date` |
| `lastPrinted` | `cp:lastPrinted` | `meta:print-date` |
| `revision` | `cp:revision` | `meta:editing-cycles`（0以上の整数だけ） |
| `language` | `dc:language` | `dc:language` |
| `category` / `contentStatus` / `version` | `cp:`の同じ名前 | 置き場所なし。`MTA-001`の損失 |
| `identifier` | `dc:identifier` | 置き場所なし。`MTA-001`の損失 |

- 保存では、変えた項目だけを書き換える。読めない日時はnilになり、変えなければ原本のまま残る。
- 日時はUTCで書き、秒未満はミリ秒まで残す。時差のない日時はUTCとして読む。
- ODPの`creator`は`meta:initial-creator`に書く。0.9.1までは`dc:creator`にも書いていた。`meta:initial-creator`がない文書では、`dc:creator`を`creator`と`lastModifiedBy`の両方として読む。`creator`がnilで`lastModifiedBy`があるときは、空の`meta:initial-creator`を書いて区別する。名前を文書から消すには、両方をnilにする。
- Keynoteの交換形式には文書情報が残らない（`MTA-001`）。KeynoteとPPTからは読み取らない。

## 0.9.1の契約: Keynoteの音声と動画の再生設定

`.key`の音声と動画から、`Media.playback`と動画の表紙を読む。

- `trimStart`は始まりの位置、`volume`は音量。消音の指定はKeynoteになく、音量0になる。
- `loops`は繰り返し。往復する繰り返しも`true`にし、`MED-003`で知らせる。
- `slideCount`は、スライドをまたいで再生する指定があれば999（PowerPointで最後まで続ける値）にする。
- `start`は、再生を始めるビルドから決める。クリックを待つなら`.onClick`、ビルドがないか、スライドの最初の自動のビルドなら`.automatically`、ほかの自動のビルドは`.afterPrevious`。直前のビルドと同時か後かは区別しない。
- 再生を始めるビルドは`Slide.animations`に出さない。`.afterPrevious`だけは、始まる位置を示す項目を残す。元のビルドは`NativeDetails`で読める。
- 終わりの位置は素材の先頭からの時刻で、素材の長さは記録されない。末尾の切り出しがあるかは分からないため、`trimEnd`は0のままにし、時刻を`MED-003`で知らせる。
- 最初の自動のビルドの待ち時間と、ほかの音声・動画に続けて始める指定は、`MED-004`で知らせる。

これらの警告は、ほかの形式へ変換すると損失に数える。読めない形の値は既定値にし、`MED-003`で知らせる。PPTXへの変換で、直前の動きが残らない`.afterPrevious`の音声と動画は、スライドを開くと始まる。これは`MED-004`の損失として返す。動画の`slideCount`が1でなければ1に直し、`MED-003`の損失を返す。

## 0.9.0の契約: Keynoteの交換形式への書き出し

[作成・編集APIの設計](authoring-api.md)の段階8。0.8.0のAPIへの追加だけで、`PresentationFormat`に`.keyx`が増える。この型を`default`なしの`switch`で分けている呼出側には、分岐を足す変更が要る。前の版の節と食い違う点（Keynoteへ保存しないとする記述など）は本節を優先する。

### 範囲

- `write(as: .keyx)`・`write(to:as:)`・`convert(_:to:as:)`で、[Keynote Interchange Format](https://developer.apple.com/documentation/keynoteinterchangeformat) 1.0のパッケージを書く。新しい文書と、読める全形式からの変換に対応する。
- 読み取りと要約はできず、`unsupportedContainer`を投げる。`.key`への保存は作らない。
- 書き出しは決定的で、同じ文書からは同じbytesを作る。
- Keynote 16.0で、新規作成と変換の作例を開いて表示を確かめた（範囲は[検証記録](verification.md)）。公開のJSONスキーマへの適合と、参照や識別子の決まりを`scripts/verify-keyx.py`で確かめる。Appleのライブラリ`creator-studio-doc-format` 0.1.0の検証にも合格した。

### 書き方

- 使っているレイアウトを、Keynoteのレイアウトとして書く。マスターとレイアウトの図形と背景はレイアウトに入れる。テーマのほかの設定は、Keynoteの標準のWhiteに従う。
- 枠として書くのは題名とスライド番号だけで、本文などの枠は継承した位置と書式を持つ普通の要素にする。
- 図形はパスにする。塗りと線の範囲が違う図形は、重ねた図形のグループになる。
- 線は、図形の中心に向けて輪郭の上につながる。途中で向きの変わる線は直線にする。
- 文字の書式は、継承した値を求めてから書く。欧文と和文でフォントが違うと、文字の種類ごとに分ける。段落の中の改行は、記号のない段落に分ける。
- フォントは書体の名前で書く。KeynoteはPostScript名で探すため、代わりのフォントになることがある。
- 表のスタイルはセルの塗りと罫線にする。`float`の値は、表示中の文字と同じときに数値として書く。
- 組み合わせと第2軸のグラフは、縦棒・折れ線・面だけを組み合わせる。円とドーナツは最初の系列だけを残す。
- Keynoteのグラフの枠は目盛の内側だけを指し、題名・凡例・軸の文字は外に描かれる。元の枠に全体が収まるように、文字の大きさから見積もった分だけ内側へ縮める。凡例は位置も書く。
- 株価のグラフは、系列ごとに色の違う折れ線にする。
- 複数のコマを持つGIFとPNGは、繰り返す動画として書く。
- 音声と動画は、スライドを開くと再生が始まる。書式に始め方を書く場所がないため、「クリックで始める」は`MED-004`の`rewrittenContent`で知らせ、「直前の動作の後」は損失に数える。

### 残らないもの

次の内容は、機能番号付きの損失として返す。

- 画面切り替え`ANI-001`、アニメーション`ANI-005`、コメント`REV-001`、文書情報`MTA-001`、非表示の要素`GEO-008`と非表示の指定`DOC-002`。
- 要素のクリックで開くリンク`SHW-001`。文字のリンクは残る。
- 立体`GEO-012`、光彩・内側の影・ぼかした縁`PNT-009`、ぼかし`PNT-011`、画像の色調`IMG-005`、装飾用の指定`REV-004`。
- 表の式`TBL-010`と数値以外の値の型`TBL-009`、斜めの罫線`TBL-004`。
- グラフのラベルの分類名と系列名、置き場所のない数値の書式`CHT-007`、近似線と誤差範囲`CHT-008`、棒の間隔や点ごとの書式`CHT-009`、軸の反転と、両端の決まらない目盛の間隔`CHT-006`。

書式の上限を超える線の太さ（100ポイント）・影の距離（50ポイント）とぼかし（100ポイント）・段組み（10段）は、上限に直して損失に数える。

### ほかの形式への変換

PPTXのセクション`DOC-005`とカスタムスライドショー`DOC-006`、PPTXとODPのスライドショーの繰り返しと自動実行`SHW-003`・範囲`SHW-004`は、別の形式へ変換すると残らない。0.8.0では報告が漏れていたため、損失の一覧に加えた。1.0では、ODPへ移せる発表の設定を移す。

## 0.8.0の契約: ODPの保存と形式間の変換

[作成・編集APIの設計](authoring-api.md)の段階7。0.7.0のAPIへの追加だけで、呼出側の変更は要らない。前の版の節と食い違う点（ODPを読取専用とする記述など）は本節を優先する。

### 保存の三つの経路

- 変えていない文書を同じ形式で保存すると、元のbytesを返す。
- 読んだODPを変えて保存すると、変えた要素・段落・セルだけを書き換える。ほかのパーツ、解釈していない属性と要素、属性の順序は残す。
- 新しい文書と、ほかの形式から読んだ文書は、すべてのパーツをODF 1.3として作る。LibreOfficeの拡張（`loext`・`drawooo`）は、標準の属性だけでは表せない値に添える。

### 既存のODPで変えられないもの

次の変更は`unsafeEdit`とする。

- マスター・テーマ・レイアウトの変更。ODPを読むと、`Presentation.masters`は空で`Slide.layoutID`は`nil`になる。
- 表のスタイル、表とチャートの枠の塗り。塗りと線はセルに指定する。グループの塗りと線。
- 既存のアニメーションの一部の変更と、動きの付いた要素の削除。すべて消すことはできる。
- 解釈していない行内要素を含む段落の文字、解釈していない要素の中身、`includesNotes: false`で開いた文書のノート。
- Flat ODP（`.fodp`）の編集。変えていなければ原本を返す。
- 署名付きの文書。`removeSignatures()`を先に呼ぶ。

使わなくなったパーツは消さず、診断`orphanedParts`を返す。中身が古くなる代わりの画像は外す。

### 形式を変える保存

- `write(as:)`・`write(to:as:)`・`convert(_:to:as:)`は同じ処理を使う。`convert`は、読み取りの警告も返す。読み取りの警告は失う内容に数えない。
- 失う内容には必ず機能番号が付く。解釈できない内容は`OBJ-011`とする。`LossPolicy.allow`に番号を渡すと、その損失だけを認めて保存する。
- 書式は、継承した値を求めてから変換先のレイアウトと要素に書く。テーマの色は、ODPでは実際の色になる。
- ODPのマスターページは、PPTXではレイアウトになる。
- 図解は通常の図形、3Dモデルは代わりの画像、文中の数式は文字にする。表の式と値の型はPPTXに残らない。
- Keynoteの棒・折れ線・面・円・ドーナツ・レーダーのグラフは、同じ種類で作り直す。散布図・バブル・複合グラフは失う内容として返す。
- 旧形式では要素の位置を読めない。読んだ順に上から並べ、`GEO-001`として知らせる。
- 文字の計測をしない。変換先のアプリと書体によって、改行と枠の収まりは変わる。

## 0.7.0の契約: コメント・数式・図解・立体

[作成・編集APIの設計](authoring-api.md)の段階6。0.6.0のAPIへの追加だけで、呼出側の変更は要らない。前の版の節と食い違う点は本節を優先する。

### コメント

- `WriteOptions.commentStyle`の既定は`.threaded`。すでにコメントを持つスライドには、その形式で加える。Strictの文書へ加えられるのは`.classic`だけ。
- LibreOffice 25.2は、新しい形式のコメントを読まない。LibreOfficeや、返信のない時代のPowerPointで読ませるときは`.classic`を指定する。
- 従来形式で表せない固定先・返信・解決・文字の書式は、損失`REV-001`として返す。
- 新しい形式のコメントと返信には日時が要る。ライブラリは現在時刻を補わない。
- 指していた文字が編集で消えたコメントは、その図形へ固定し直し、診断`rewrittenContent`を返す。コメントは消えない。
- 最後のコメントを消すと、コメントのパーツも消す。

### 数式

- `Equation.expression`は、型だけで同じ構造を作り直せる数式で値を持つ。`nil`の数式も、元の場所にある限りそのまま保存できる。別の場所へ移す保存は`unsafeEdit`とする。
- 数式の色と文字の大きさはrunの書式で指定する。リンクと斜体は付けられない。
- 新しい数式は、読めないアプリのための文字（`lexicalText`）と一緒に書く。
- LaTeXの解釈は`supportedLaTeXCommands`の範囲だけ。ほかの命令・閉じていない括弧などは、何文字目かを付けて`invalidModel`とする。数式は計算も組版もしない。

### SmartArtの文字

- 変えられるのは項目の文字だけ。段落の数と改行は変えてよい。項目の増減・並べ替え、文字の書式、リンク、要素の大きさの変更は`unsafeEdit`とする。
- 変えた項目について、データと保存済みの図形の文字が食い違っていれば、どちらが正しいか決められないため拒否する。触らない項目の食い違いは残す。
- 二つの要素が同じ図解を指すときは、変更を拒否する。
- 表示用の図形を持たない図解は、データだけを直す。

### 図形で作る図解

- `Slide.addShapeDiagram`は、割り付けた図形のグループを加える。手順・循環・階層では接続線で結ぶ。階層のほかでは、子の項目を箇条書きにする。項目は1000、階層は32まで。枠に収まらない間隔は`invalidModel`とする。
- 文字を計測しない。`autofit`は`.shrinkText()`なので、PowerPointでは次に文字を編集したときに縮む。
- できた図解はSmartArtではない。読むとふつうのグループになる。

### 立体・リンク・装飾

- 立体を持てるのは、図形・接続線・画像・音声と動画の表紙。グループは見る向きだけを持つ。表・チャート・図解では`unsafeEdit`とする。
- `Element.link`は要素全体のクリックを表し、文字のリンクとは別に保存する。音声と動画のクリックは再生に使うため、リンクを付けられない。
- スライドへのリンクは、同じ場所のスライドを相対パスで指す。

### 3Dモデル

- `Model3D`は、一つのファイルにまとまったGLBと、代わりに見せる画像を持つ。ほかのファイルを参照するGLBと、形のないGLBは`invalidModel`とする。動きと、GLBの中の材質は解釈しない。
- 最も長い辺を1メートルとみなし、向きを変えたモデルの全体が枠に収まるように視野を書く。カメラは正面、視野角は45度。光はOpen XML SDKの見本と同じ組み合わせ。
- 3Dモデルを含むスライドは、GLBと代わりの画像ごと複製・取り込みできる。アニメーションの対象にもできる。コメントは固定できず、`unsafeEdit`とする。
- 長さの換算と回転の順は公開仕様にない。長さは、第三者が公開しているPowerPointの保存値に合わせた。回転は、固定した軸のまわりに、x軸・y軸・z軸の順で右ねじの向きに回す。これはPowerPoint for Macの表示と一致した。
- 既存のモデルでは、枠・向き・代わりの画像・名前・代替文を変えられる。見える大きさは枠と向きに合わせて比例で変え、カメラ・光・動きの設定は残す。資源は入れ替えられない。
- 3Dモデルを読まないアプリには、同じ位置と名前の画像が見える。画像に切り抜きや調整は指定できない。
- 要素の回転・反転・塗り・線・効果は使えない。

## 0.6.0の契約: 画面切り替え・アニメーション・音声と動画

[作成・編集APIの設計](authoring-api.md)の段階5。0.5.0のAPIへの追加だけで、呼出側の変更は要らない。前の版の節と食い違う点は本節を優先する。

### 画面切り替え

- 新しく作れる効果は`SlideTransition.Effect.isAuthorable`で分かる。カット、フェード、ディゾルブ、上下左右のプッシュ・ワイプ・カバー・アンカバー、モーフ。ほかの効果は、読んだものを残したまま、長さと進み方だけを変えられる。
- 長さを指定した切り替えとモーフは、互換用の包みに入れて書く。古いアプリには同じ効果（モーフではフェード）を見せる。一つのスライドに二つ目の切り替えを足すことはない。
- 音はWAVだけを受け付ける。ほかは`invalidModel`とする。

### アニメーション

- 一覧の順番は、スライドのクリックで進む順番、要素のクリックで始まる順番の順。`.onClickOf`の項目に続く`.withPrevious`と`.afterPrevious`は、その要素の順番に入る。
- 読み取りは、値を取り出して同じ形を作り直し、原本と一致したときだけ型付きの効果を返す。省略と同じ意味の値の有無は、違いとみなさない。少しでも違えば`.unmodeled`とし、内容の変更を`unsafeEdit`とする。順番の移動、始め方の変更、削除はできる。
- 保存は、変えた項目と、その項目を含むクリックの時刻だけを書き直す。ほかの効果のXMLは元のまま残る。
- 段落ごとの動かし方は、文字のある段落だけを対象にする。`.byParagraph`では、レベル0の段落ごとに一回のクリックになり、下のレベルは親と一緒に動く。段落の増減に合わせて書き直す。`.paragraphs`の範囲が段落の数を超えたときは`invalidModel`とする。
- `appear`と`opacity`は長さを持たない。長さ0で読み、ほかの効果では長さ0を`invalidModel`とする。`float`の向きは上下だけ。
- 経路の座標は、`ShapePath.size`をスライド全体とみなした割合で書く。始点は要素の元の位置。円弧は使えない。
- グループの中の要素は対象にできない。
- 骨組みがPowerPointの形と違う時間構造は、全項目を`.unmodeled`で返し、変更を`unsafeEdit`とする。

### 音声と動画

- `Media`は、埋め込んだ`Asset`と表紙の画像を持つ。受け付ける種類は、動画がMP4・M4V・MOV・WMV・AVI・MPEG、音声がMP3・M4A・WAV・AIFF・WMAで、content typeで決まる。中身は調べず、変換もしない。
- 表紙を省くと、無地の画像を付け、診断`posterSubstituted`を返す。内容は失わないので、損失とはしない。
- 「直前の動作の後」に始まる音声・動画は、`.unmodeled(name: "media")`の項目として一覧に位置が出る。`Slide.addMedia`はこの項目を末尾に加える。取り除いて保存すると、残りの項目の後に始まる。自動で始まるものとクリックで始まるものは一覧に出ない。
- `slideCount`は音声だけ、`playsFullScreen`は動画だけに使える。
- 外部の音声・動画への参照は読めるが、新しく作ることと再生設定の変更は`unsafeEdit`とする。

### 要素の削除

- `Slide.removeElement(id:)`は、要素（グループなら中身も）、それを対象かきっかけにするアニメーション、付いたコメントを取り除き、つながる接続線の端をいまの位置に固定する。`elements`から直接取り除いて参照が残ったときは、保存時に拒否する。

## 0.5.0の契約: テーマ・レイアウト・プレースホルダー

[作成・編集APIの設計](authoring-api.md)の段階4。0.4.0のAPIへの追加だけで、呼出側の変更は要らない。前の版の節と食い違う点は本節を優先する。

### 新しい文書

- `Presentation()`は、マスター1つと標準の6レイアウト（題名、題名と内容、節の見出し、2つの内容、題名だけ、白紙）を持つ。名前は順に`Title Slide`、`Title and Content`、`Section Header`、`Two Content`、`Title Only`、`Blank`。位置は`init`に渡した`size`から決め、後から`size`を変えても動かさない。
- `Slide()`で作ったスライドは白紙のレイアウトに結び付く。白紙のない既存の文書では、元の最初のスライドのレイアウト、それもなければ先頭のレイアウトを使う。

### スライドを加える

- `addSlide(layout:at:_:)`は、レイアウトの枠を空のまま並べたスライドを`body`に渡す。枠の位置と書式は書かず、レイアウトから継承する。`body`がthrowしたら何も加えない。
- 日付・フッター・スライド番号の枠は、`body`の中で文字を入れたときだけ残す。PowerPointの新しいスライドと同じく、使わない枠は置かない。
- `LayoutSelector`の`.kind`は、文書の順で最初に合うレイアウト。`.named`は、同じ名前が複数あればthrowする。見つからないときはどれもthrowする。
- `setText(_:in:)`は、改行ごとに段落を分け、元の段落とrunの書式を引き継ぐ。スライド番号の枠では、番号のフィールドを作り、文字を更新前の表示として使う。
- `setContent(_:in:)`は、画像・表・チャートを枠に入れる。題名・字幕・本文（文字だけの枠）には入れられない。画像の枠には画像、表の枠には表、チャートの枠にはチャートだけが入る。
- 位置を指定しない画像は、枠を埋めるように中央で切り抜いて保存する。縦横比は変えない。`crop`か`frame`を指定した画像はそのまま保存する。表とチャートは、形式が位置を必要とするため、レイアウトの位置を書く。どちらも読み直すと、その値を持つ。
- レイアウトに対応する枠がない新しいプレースホルダーは`invalidModel`とする。

### レイアウトの変更と切り替え

- `changeLayout(ofSlide:to:)`は、種類と番号が合う枠を移す。題名どうし、文字を持てる枠（本文・内容・字幕）どうしは同じ種類とみなす。日付・フッター・スライド番号は番号を問わない。
- 移せない要素は、いまの位置・形・塗りと、段落レベルごとの書式を要素へ書き写し、ふつうの図形として残す。文字のない枠は取り除く。移った先で余った枠は、空のまま加える。
- `editLayout`と`masters`の値の変更で、名前・種類・背景・要素・マスターの図形の表示を保存する。マスターでは段落レベルごとの書式と、レイアウトの追加・削除・並べ替えも保存する。マスターそのものの追加・削除・並べ替えは、1.0で保存できるようにした（[1.0で加える契約](#10で加える契約2026-12-27)）。
- スライドが使っているレイアウトを取り除くと、保存時に`invalidModel`とする。取り除いたレイアウトのパーツは、削除したスライドと同じく、参照を外して残す。
- `addPlaceholder(_:frame:prompt:)`の`prompt`は、編集画面に出る案内文。省くと、アプリの標準の文になる。

### 段落レベルごとの書式

- `TextBody.levelStyles`は、文字領域が持つ段落レベルごとの既定。添字はレベル0〜8で、直接の指定がある最後のレベルまでを持つ。レイアウトの枠に指定すると、そのレイアウトを使うスライドの枠へ継承される。
- `Slide.showsMasterShapes`を、新しいスライドと既存のスライドで保存する。

### テーマ

- 色・フォント・名前の変わったところだけを書く。効果・線・塗りの組は元のまま残る。テーマの配色にテーマ参照は使えない。
- 一つのテーマを複数のマスターが共有する文書では、値がそろわない変更を`unsafeEdit`とする。

### Strictの文書

- Strictの文書にも、スライドとノートを加えられる。ノートのマスターがない文書へのノートの追加は`unsafeEdit`とする。

## 0.4.0の契約: チャート

[作成・編集APIの設計](authoring-api.md)の段階3。0.3.0のAPIへの追加だけで、呼出側の変更は要らない。前の版の節と食い違う点は本節を優先する。

### 作れる種類

- `Chart.Kind.isAuthorable`がtrueなのは、縦棒・横棒・折れ線・面・円・ドーナツ・散布図・バブル・レーダー・株価。ほかの種類（ウォーターフォール、ヒストグラムなど）と立体のグラフは新しく作れず、`unsafeEdit`とする。読んだ立体のグラフは、種類を変えないかぎりデータと書式を変えられる。
- 組合せグラフは、縦棒・折れ線・面の間でだけ作れる。副軸はこの3種と横棒・散布図で使える。副軸だけで主軸の系列がないグラフは`invalidModel`とする。
- 株価は、高値・安値・終値の3系列か、始値を先頭に加えた4系列とする。
- `Chart(.doughnut)`は穴の大きさ0.5、積上げの縦棒・横棒は重なり1を初めから持つ。散布図と株価に`addSeries`で加えた系列は、系列の線を`Stroke.none`にする。点を結ぶ線が要るときは`stroke`を指定する。
- `labels.position`は、その種類で使える位置だけを通す。面・ドーナツ・レーダーでは指定できない。合わない位置をPowerPointは破損として扱うため。

### データ

- 新しいチャートは、表示用のキャッシュと、同じ値の埋込ブックを一緒に書く。分類は左の列、系列は右の列、系列名は1行目に置く。散布図とバブルは、系列ごとにX・Y・大きさの列を持つ。
- 既存のチャートの値・系列名・分類を、数を変えずに変えたときは、参照先のセルだけを書き換える。ブックのほかのセル・書式・パーツは残る。
- 数を変えたとき、参照先のセルが式のとき、参照を解決できないときは、埋込ブックを作り直す。チャートが使っていないセル・シート・式などが元のブックにあれば、損失`CHT-005`として数える。なければ`rewrittenContent`の警告だけを返す。
- 外部ブックを参照するチャートは、データを変えると`unsafeEdit`になる。`embedData()`を呼ぶと参照を切り、キャッシュの値を埋込データにする。書式だけの変更は、参照を残したまま保存する。
- 系列は255までとする（ExcelとPowerPointの上限）。
- 日付の分類は日付軸で書く。1900年より前の日付は`invalidModel`とする。

### 書式

- 元のチャートでは、変わった項目だけを書く。モデルにない要素と属性は残る。系列の種類を変えたとき、新しい種類に置けない要素は消える。モデルで表せないものが消えるときは損失`CHT-001`とする。
- 点ごとの書式・近似曲線・誤差範囲・題名と軸と凡例とラベルの文字書式・プロット領域の塗りを、読み取りでも返す。片側だけの誤差や、値を個別に指定した誤差範囲は、モデルではnilとし、元のまま残す。
- `minimum`などの範囲は値軸・日付軸・散布図の軸で使える。文字の分類軸に指定すると`invalidModel`とする。
- 同じチャートのパーツを複数の要素が参照する文書では、そのチャートの変更を`unsafeEdit`とする。
- 要素の塗り・線・効果は、チャートの要素では使えない。

## 0.3.0の契約: 見た目・接続・表の構造・マクロと署名

[作成・編集APIの設計](authoring-api.md)の段階2。0.2.0のAPIへの追加だけで、呼出側の変更は要らない。0.2.0の節と食い違う点は本節を優先する。

### 塗りと線

- `Fill.gradient` / `.pattern` / `.image`を、図形・グループ・文字・表のセル・スライド背景で保存する。線と文字の輪郭にはグラデーションと模様を使える。線の画像塗りはDrawingMLにないため`invalidModel`とする。
- グラデーションには2個以上の色と、0〜1の位置が必要。角度は0以上360未満。模様の名前はDrawingMLの一覧にあるものだけを通す。画像の塗りの`image.mask`は使えない（長方形以外は`invalidModel`）。
- 同じ種類の塗りへ変えるときは、元のノードの変わった部分だけを書く。モデルに現れない属性（グラデーションの`flip`・`tileRect`、並べ方の`algn`など）は残る。別の種類へ変えるときは、塗りごと置き換える。

### 効果

- `Element.effects`は図形・接続線・画像・動画・グループで、`TextStyle.effects`はすべての文字で保存する。表・チャート・図解の要素の効果は`unsafeEdit`とする。
- `nil`は効果の指定を取り除き（継承）、`Effects.none`は空の一覧を書く。種類ごとに、変わった属性だけを書く。影の揃え位置や傾きなど、型にない属性は残る。
- `hasUnmodeledEffects`がtrueのまま編集した値では、型で表せない効果を残す。falseの新しい値や`nil`へ置き換えると、その効果は消えるため、損失`PNT-009`として数える。合成グラフ`effectDag`を持つ要素の効果は、置き換えるか消すことだけができる。
- 反射は、図形の下に上下を反転して置く。この標準の向きは、読み取りで`hasUnmodeledEffects`にしない。

### 画像

- `crop`・`mask`・`adjustments`を新しい画像と既存の画像で保存する。元の画像のbytesは変えない。見える範囲が残らない`crop`は`invalidModel`。補正は値の変わったものだけを書き、未対応の補正と加工情報は残す。画像そのものを差し替えたときだけ、元の画像の加工情報が消える（損失`IMG-005`）。
- `Image(svg:fallback:)`は、代替画像とSVGの両方を保存する。
- 同じbytesの新しい画像は、一つの保存で一つのパーツにまとめる。
- 外部画像への参照の新規保存は、0.2.0と同じく`unsafeEdit`とする。

### 自由曲線

- `ShapePath`を図形・接続線・画像の形として保存する。最初の命令は`move`でなければならない。
- DrawingMLの座標は整数である。すべての座標が整数ならそのまま書く。小数を含むときは、`size`・座標・半径のすべてを12,700倍して整数へ丸める。描かれる形は同じで、読み直すと拡大後の値になる。
- 既存の自由曲線の変更では、接続点・文字領域などほかの定義を残す。`hasUnmodeledContent`がtrueの形は、変えずに残すか、新しい`ShapePath`か組込図形へ置き換える。

### 接続線

- `Slide.addConnector(from:to:stroke:geometry:)`は、接続点の位置から`frame`・回転・反転を決める。スライドにない要素、一つに決まらない接続点はthrowし、何も加えない。
- `.edge`は、接続点の並びを確認した図形だけで使える: 長方形・角丸・楕円・ひし形・三角形と、主なフローチャート図形。画像は`mask`の形で判断する。ほかの図形では`invalidModel`をthrowする。`.site`は番号をそのまま保存し、並びの分からない図形では、位置を相手に近い辺の中点で近似する。
- 折れ線・曲線の既定の接続線は、出る辺と入る辺が直角なら折れ1回の形に変え、上下の辺から出るときは90度回す。図形を避ける経路の計算はしない。
- 保存した接続は`.site`として読み戻る。`.point`は接続を持たない端になる。
- 接続先を動かしても線の`frame`は変えない。この保存で端点が接続点から0.5pt以上離れた接続線は、`connectorDetached`の警告を返す。損失には数えない。接続点の位置が分からない図形は調べない。
- 接続先の要素を消すには、同じ編集で接続を外すか、別の要素へつなぐ。どちらもしなければ`unsafeEdit`。

### 表

- 結合の作成・変更・解除を保存する。
- `insertRows` / `insertColumns`は、`index`の前に加える。直前の行・列（先頭なら元の先頭）の寸法と書式を引き継ぎ、文字は空にする。結合の途中なら結合を広げる。
- `deleteRows` / `deleteColumns`は、結合を縮める。結合の左上が消えるときは、その内容を残った範囲の左上へ移す。1セルになった結合は解く。すべての行・列は消せない。
- 範囲外と0以下の`count`はthrowし、表を変えない。表の`Element.frame`は変えない。

### マクロと署名

- `Presentation.macroProject`は`vbaProject.bin`。PPTMを開くと、bytesを持つ`Asset`になるので、そのまま別の文書へ代入できる。解析・実行・生成はしない。
- 代入できるのは、Content-Typeが`application/vnd.ms-office.vbaProject`で、複合ファイルの先頭bytesを持つものだけ。違えば`invalidModel`。
- 保存形式は`write(as:)`で明示する。PPTXとPPTMの間は、既存の文書でも形式を変えて保存できる。マクロが残ったままのPPTX保存は`unsafeEdit`。マクロのないPPTM保存は通す。
- `macroProject = nil`は、マクロのパーツ・関連・マクロの署名を出力から取り除く。マクロを呼ぶリンクやボタンは変えない。別のマクロへの置き換えでも、マクロの署名は取り除く。
- `signatureStatus`は、PPTX・PPTMの署名の数を返す。有効性は確かめない。`removeSignatures()`を呼ぶと、保存で署名のパーツ・関連を取り除き、編集を保存できるようになる。呼ばずに編集した保存は`unsafeEdit`。署名がなければ何もしない。
- スライドの複製は、マクロや署名の扱いを変えない。別文書からの取り込みは、0.2.0と同じくPPTX同士に限る。

### まだ保存できないもの

（0.3.0の時点）要素リンク、装飾の指定、立体、チャート・図解・動画・3D・数式の作成と変更、画面切り替え・アニメーション・コメントの変更、テーマ・マスター・レイアウトの変更、プレースホルダーの作成。元からある値は、変えなければ残る。

## 0.2.0の契約: 編集できるモデルと損失の規則（2026-12-22）

[作成・編集APIの設計](authoring-api.md)の段階1。型の宣言は同書の2〜18節を正典とし、ここには0.2.0で実際に動く範囲と、保存の規則を記す。以下の節と食い違う点は本節を優先する。0.1.0の別名は残さず、0.1.0のJSONは読まない。

### モデルと元形式の値

- `Element`は共通の属性と`content`に分ける。種類に合わない組合せは作れない。`text`・`image`・`table`などは読み取り専用の取り出し口で、変更は`editText` / `editImage` / `editTable` / `editChart` / `editDiagram` / `editMedia`で行う。種類が違えば`contentMismatch(expected:actual:)`をthrowし、値を変えない。文字のない図形への`editText`は空の`TextBody`から始める。
- モデルの値に原本XMLを入れない。要素の原本は`Presentation.sourceXML(ofElement:onSlide:)`、パーツ全体は`readSourceXML(at:)`で読む。
- 元形式だけにある詳細な値は`NativeDetails`にまとめる。`nativeDetails(ofElement:onSlide:)`と`nativeDetails(ofSlide:)`は、呼ばれたときに原本のそのスライドだけを読み直し、`NativeDetails.Element` / `NativeDetails.Slide`を返す。新しい要素・スライドと、原本のない文書ではnil。レイアウトは`nativeDetails(ofLayout:)`、マスターは`nativeDetails(ofMaster:)`、文書単位の既定文字とテーマ（theme overrideを含む）は`nativeDetails()`で読む。0.1.0で読めた値は減らさない。モデルの変更後も原本の値を返す。`SlideReader`にも同じスライド単位の入口を置く。
- 開いた文書の通常の読み取りでは、原本XMLの写しと詳細値を作って捨てることをしない。
- `ShapeGeometry.inherited`は、元のファイルに形の指定がなく、レイアウトから継承することを表す。`ShapePath.hasUnmodeledContent`は、式・複数パスなど`ShapePath`で表せない内容が原本にあることを表す。
- `ShapeGeometry`の調整値はDrawingMLの値そのもの（`50000`が0.5）。`roundedRectangle(cornerRadius:)`は割合を受けて換算する。
- 線の端点が`.point`の接続線は、`frame`と反転が端点を決める。どちらを変えても、もう一方が同じ値になる。
- `Fill.none`、`Stroke.none`、`Effects.none`、`Underline.none`は明示的な「なし」、`nil`は継承。`noFill`の線は幅を持っていても`Stroke.none`として読む。線に塗りの指定がなければ`tx1`として読む（0.1.0と同じ）。
- 行内の改行は`"\n"`だけのrunとして読む。保存では`"\n"`を含むrunを分ける。
- マスターとレイアウトは開くときにすべて読み、`Presentation.masters`に置く。PPTXの`SlideMaster.id`・`SlideLayout.id`・`Slide.layoutID`はパーツのパス。`theme`は先頭のマスターのテーマへの入口で、マスターがなければ既定のテーマを返す。ODP・Keynote・旧形式の`masters`は空とする。新しい文書は白紙レイアウトを一つ持つ。標準の6レイアウトは段階4で加える。
- 数式runの`expression`は、構造への変換を提供するまでnilとする。字句文字列と元のXMLは使える。時間構造は再生順の`.unmodeled`項目として、対象・開始条件とともに返す。3Dモデルは段階6まで`opaque`として返す。いずれも元の構造は`NativeDetails`にある。

- 画像の参照がない画像塗りは、モデルでは`nil`として読む。チャートの点別書式・近似曲線・誤差範囲・文字書式は段階3まで空とする。どちらも元の値は`NativeDetails`にある。
- 詳細値を読み直すときも、`ReadOptions.workbookProvider`が指定されていれば呼ぶ。
- 壊れたマスター・レイアウトを持つ文書は、開く時点で拒否する（0.1.0は開けた）。

### 0.2.0で保存できるもの

- 0.1.0で保存できたもの: 要素の追加・削除・並べ替え、位置・回転・反転、名前、プリセット図形、単色の塗りと線、文字、画像の差し替え、表、背景、ノート、スライドの追加・削除・並べ替え・複製・取り込み、寸法、開始番号、メタデータ。
- 加わるもの: 要素の表示/非表示と全種類の代替文、プリセットの調整値、色変換を持つ色、線の端と角、文字の全属性（取り消し線・大文字化・文字間隔・上下移動・蛍光ペン・下線の種類・単色の輪郭）、タブ位置、自動調整・文字の向き・段組み、セルの各辺の単色罫線・縦位置・文字の向き、数式や結合セルを含む文字領域・表の、数式・結合に触れない編集。
- まだ保存できないもの: グラデーション・模様・画像の塗り、効果、立体、要素リンク、装飾指定、画像の切り抜き・形・補正、自由曲線、接続先の変更、結合の変更、チャート・図解・動画・3D・数式の作成と変更、画面切り替え・アニメーション・コメントの変更、テーマ・マスター・レイアウトの変更、プレースホルダーの作成。型は宣言済みで、使った保存は`unsafeEdit`になる。元からある値は、変えなければ残る。`isAuthorable`は、作成できるようになるまでfalseを返す。
- グラデーション・模様・画像の塗りを、単色・なし・継承へ置き換えて保存できる。逆は`unsafeEdit`。`Fill.group`は要素の塗りで使え、線と背景では`invalidModel`になる。
- 新しい要素の塗り・線が`nil`のときは、XMLに何も書かない。SVGと外部画像の新規保存は`unsafeEdit`。
- 関連（relationship）のファイルは、内容が変わらなければ元のbytesを残す。
- `WriteOptions.commentStyle`は宣言だけを行う。コメントを保存できるようになるまで結果に影響しない。
- 追加だけで済むメソッドは、その機能を保存できる段階で加える: `addConnector`、`addChart`、`addMedia`、`addModel3D`、`addEquation`、`addShapeDiagram`、`removeElement`、`addAnimation`、`addComment` / `editComment`、`addSlide(layout:)`、`setText(_:in:)`、`setContent`、`layout(_:)`、`editLayout`、`changeLayout`、`addPlaceholder`、行列の挿入・削除、`Chart.embedData`、`Equation(latex:)`、`macroProject`、`removeSignatures`、`signatureStatus`、`convert`。

### 文字の保存

段落とrunを元の並びと照合する。一致した段落とrunは元のXMLのまま残す。変わったrunは元のrunを写し、文字と、値が変わった属性だけを書き換える。runを分けたときは、分かれた先のどれも元の未対応属性を引き継ぐ。書式が同じ新しいrunは、同じ段落にある元のrunの`rPr`を引き継ぐ。段落の`pPr`、終端の`endParaRPr`、領域の`bodyPr`も、変わった属性だけを書き換え、`lstStyle`は残す。run以外の未対応の子要素は、直前のrunの後ろに残す。元の数式は、そのまま残すか取り除くことだけができる。

新しいフィールドのIDは、パーツのパスと連番から決める。乱数は使わない。

### 損失の規則

`WriteOptions.strict`を`losses`に置き換える。既定は`.reject`。

- 損失は`dropped`（出力に含まれない）と`substituted`（近い表現に置き換えた）だけ。`rewritten`（意味を変えない書き直し）と`retainedUnreferenced`は損失に数えない。
- `.reject`は、損失を最後まで集めてから`lossyWrite([SlideDiagnostic])`をthrowする。`.report`は保存し、警告で返す。`.allow`は指定した機能IDの損失だけを認める。機能IDのない損失は`.allow`では認めない。
- 呼出側がモデル上で消した・置き換えた内容は損失に数えない。モデルに現れない内容が一緒に消えるときだけ損失とする。0.2.0で損失になるのは、未対応の行内要素を含む段落・文字領域の削除、行数・列数を変えた表の未対応内容、差し替えた画像の未対応の加工情報。
- 参照の破損、不正なモデル、未解釈の内容の変更、上の「まだ保存できないもの」は、`losses`にかかわらず`unsafeEdit`または`invalidModel`で拒否する。
- `planWrite`は、損失による拒否を全件の診断を持つ保存不可の計画として返す。

## 1.0で加える契約（2026-12-27）

### ファイルの種類

- `.potx`（テンプレート）と`.ppsx`（スライドショー）を、PPTXと同じ仕組みで読み書きする。違いは主となるパーツのContent-Typeだけで、判定は`PresentationFormat.powerPointMainType`の一か所に置く。
- 未変更の保存は原本bytesそのまま。種類だけを変える保存は、ほかのパーツを変えない。形式を省いた保存は元の種類を保つので、テンプレートから資料を作るときは`write(as: .pptx)`と書く。
- マクロを持つ文書は`.pptm`だけに保存できる。`.potm`と`.ppsm`は扱わない。
- 別文書からのスライドの取り込みは、PPTX・POTX・PPSXの間で行える。

### 独自のプロパティ

- `Metadata.customProperties`は、名前と型付きの値（文字・整数・実数・真偽・日時）の並び。名前は空にできず、大文字と小文字を区別せずに重ならない。
- 型で表せない項目と、名前が重なる二つ目以降は、`MTA-002`の警告で知らせて原本に残す。その名前と重なる項目の追加は拒否する。変えていない項目の要素・番号・リンク先は書き換えない。
- PPTXへは、Officeが受け付ける`lpwstr` / `i4` / `r8` / `bool` / `filetime`で書く。32ビットに収まらない整数は`r8`で書き、置き換えとして知らせる。
- ODPの数は一種類なので、小数点のない数を整数として読む。`.keyx`には残らず、損失として知らせる。

### セクション

- `Presentation.sections`は、名前とスライドのIDの並び。空のまとまりも保存する。`addSection(_:startingAt:)`は、指定したスライドから始まるまとまりを作る。まとまりのない文書の途中から始めると、前のスライドは`Default Section`に入る。標準のレイアウトと同じく、文書に入る名前は英語にする。
- 保存するときに、スライドの並びに合わせる。移したスライドと新しいスライドは直前のスライドのまとまりに入り、消したまとまりのスライドは前のまとまりに入る。
- PPTXだけに保存できる。ODPと`.keyx`では損失`DOC-005`になる。

### 発表と印刷の設定

- `Presentation.showSettings`と`printSettings`は、`presProps.xml`の`showPr`と`prnPr`。nilは要素がないことを表す。変えた値だけを書き、知らない拡張は残す。
- 発表の範囲は、`Presentation.slides`と同じ0起点の`Range<Int>`。ファイルには先頭を1と数えて書く。操作がないときに戻る時間は、`Duration`で持ち、ミリ秒で書く。文書の枚数に合わない範囲と、文書にない目的別スライドショーの番号は、設定を変えて保存するときに拒否する。
- ODPには、ウインドウでの表示・繰り返し・アニメーションの有無・時間で進むかを保存する。残りは`SHW-003` / `SHW-004` / `SHW-005` / `SHW-007`の損失。録音した説明の再生だけは、属性がないことと「再生しない」を区別できないので、損失に挙げない。

### 文字の変形

- `TextBody.warp`は、文字の列を弧や波に沿わせる変形。形の名前と調整値はOOXMLの`prstTxWarp`のまま持つ。nilは継承、`TextWarp.none`は継承した変形の取り消し。
- 知らない形は`TXT-019`の警告で知らせて原本に残す。ODPと`.keyx`には文字だけを残し、損失`TXT-019`になる。

### 画像の箇条書き記号

- `Bullet.image(Asset)`。段落・領域の段落レベル・マスターの書式のどこにでも置け、同じ画像は一つのパーツにまとめる。SVGは拒否する。
- PPTXは`buBlip`、ODPは`text:list-level-style-image`で書く。ODPの高さは文字の大きさの3/4、幅は画像の縦横比で決める。`.keyx`では点に置き換え、`TXT-011`で知らせる。
- 加工のある画像と外部の画像は、警告して原本に残す。

### ふりがな

- `TextRun.ruby`は、改行のない文字列に付ける一つのふりがな。ODPの`text:ruby`で読み書きし、変えないふりがなの書式は残す。
- 途中で文字の書式が変わるふりがなは、元の文字だけを読み、`TXT-016`で知らせる。その段落の文字の編集は拒否する。
- PPTXの公開スキーマにはふりがなの要素がない。PPTXと`.keyx`では元の文字だけを残し、損失`TXT-016`になる。

### マスターの追加と削除

- `addMaster(theme:name:)`は、標準の6レイアウトを持つマスターを末尾に加える。`removeMaster(id:)`は、スライドが使うマスターと最後の一つを拒否する。`masters`を直接変えたときも、保存時に同じ検査をする。
- `sldMasterIdLst`は`masters`の並びに合わせて書く。残る項目の番号は変えず、新しい番号はマスターとレイアウトの全体で重ならない。並びが変わらなければ触れない。
- 消したマスターのパーツは未参照のまま残し、警告する。レイアウトをほかのマスターへ移すことは拒否する。ODPのマスターは変えられない。
- 未保存のレイアウトを使うスライドを複製するときは、レイアウトを写さずモデルのIDで結び付け、保存するときに場所を決める。

### 図形の結合と分割

- `Slide.mergeShapes(ids:_:)`は、接合・型抜き/合成・重なり抽出・単純型抜き・切り出しを行う。計算はライブラリの中で行い、結果は編集できる自由曲線になる。元の図形と操作の記録は残らない。
- 最初の図形のID・書式・回転・描画順を引き継ぐ。ほかの図形は、それを指すアニメーション・コメント・接続と一緒に取り除く。切り出しは、離れた範囲ごとに図形を作り、最初のものがIDを引き継ぐ。
- 塗る範囲は、一つの自由曲線の中を偶奇で決める。直線は直線、曲線は三次曲線のまま残し、直線の列には直さない。2EMUまでのずれは同じ位置とみなす。
- グループの中・継承した位置や形・輪郭を計算できない組込図形・型で表せない自由曲線・結果に残せない文字は拒否し、失敗したら何も変えない。
- 精度は、種類・位置・回転・反転を変えた240組で調べる。元の図形から決まる内外と結果が一致し、切り出しの合計と接合の面積の差が10万分の1未満であること。円は組込図形と同じ三次曲線の近似を使う。

### 状態の比較

- 文書の項目は`ModelSnapshot`にまとめ、等価の判定・変更の有無・保存計画の照合で同じ値を比べる。`Presentation`に項目を足すときは、ここと`PortableBuilder.build`に足す。

## API全体レビューによる統一（2026-10-08）

SwiftSheetsの1.0前の整理（B.46–B.68、B.89–B.94）に合わせ、文書操作は`CodecSet`とumbrellaの同じ動詞・ラベルを使う。メモリ保存の正規入口は`Presentation.write(as:options:)`、計画済み保存は`write(using:options:)`とする。公開前の0.1.0で`data` / `encoded` / `save`の別名を削除し、警告を受け取れる`write`へ一本化する。`WriteResult.data`と`warnings`は不変とする。`inspect`は全入口・公開codecで`InspectOptions(limits:)`を受ける。エラーの引数ラベルは`noCodec(for:)`と`unsupportedEncryption(detail:)`へ揃える。URLのread / inspect / slideReaderとpassword付き入口にも`format:`を提供する。省略時は内容判定、明示時は選択codecの内容検査とし、拡張子から推測しない。

具体的な組込codecはpackage限定とし、公開する選択は`Codec.pptx`等へ一本化する。第三者用protocolは維持する。ODP書式索引は`ODPStyleIndex(data:limits:)` / `init(contentsOf:limits:)`から取得する。Boolの動詞は`includesNotes` / `showsMasterShapes` / `rotatesWithShape` / `advancesOnClick`とし、折返しは`wrapsText`、反転は`isFlippedHorizontally` / `isFlippedVertically`とする。モデルJSONのキーはプロパティ名と同じにし、ファイル形式の属性名は変えない。

`ReadOptions`の全設定はinitializerで渡せる。`ReaderCacheBudget`はumbrellaとCodecSetの同期・非同期file readerでも利用可能にする。予算は保持Dataの合計であり、辞書・索引・返却モデル・解析中の一時領域やRSS全体の上限ではない。ゼロ予算では空Dataもキャッシュせず、空エントリだけで無制限に増やさない。キャッシュヒットとLRU更新は件数に比例する配列走査を行わず、挿入時の追出しだけを追出し件数に比例させる。

選択readerはdescriptorの順序・index・summary件数を検査し、不整合を破損として拒否する。並列読取は共通の有界実行器を使い、空選択でもキャンセルを検査する。XML索引は入力Dataを借用し、全体のUInt8配列を複製しない。公開XMLの子孫検索は文書順の反復走査を使い、深い木で再帰呼出しや中間配列を積み重ねない。計画作成では同じ出力ZIPを二重に索引化しない。

レイアウトの均等配置は変更前に全対象の有限座標・非負寸法と配置可能性を検査し、失敗時は配列を変更しない。負寸法や非有限値を後段の保存まで流さない。

## 追加する読取契約（2026-10-08）

残読取の追加は保存・変換から独立させる。ODF高度図形の式はmodifier・guide・組込変数と算術/関数を評価し、循環・欠損・非有限結果をthrowする。DrawingMLの追加効果と文字外観、ODFの3Dは単位を明示した値モデルと原本を併記する。3D継承はtheme/master/layout/directの出所を返す。3Dモデルは内部資源と外部参照を区別し、資源を勝手に取得しない。

チャートのworkbookはXLSXの保存済みセル値・式を取得する。埋込はpackageから、外部は呼出側が明示的に提供したbytesから読む。式の再計算やネットワーク取得は行わない。キャッシュとworkbook値は別に保持し、不一致を診断する。Keynoteの表は式の構造・保存済み値・結合領域を区別し、軸と高度書式は確認したwire schemaを使う。未知版・未知fieldは原本索引に保持し診断する。

file-backed readerは入力fileの開いたdescriptorから範囲を読み、ZIP索引と上限付きcacheを所有する。入力の変更・置換を検出して以後の読取を拒否する。Data入口のsnapshot契約は維持する。旧PPT・旧Keynote XML・旧Impressは独立した読取codecとし、形式を現行形式へ偽装しない。読取subsetと未検証範囲は能力台帳に記す。実アプリ検証は実施結果だけを記録する。

## 将来仕様と実装計画

現行契約は本書の以下の節と`docs/support.json`に記す。次の文書は将来設計であり、記載したAPI・形式・機能は実装済みを意味しない。

- [形式調査](format-research.md): OOXML、ODF、Keynoteの根拠・形式の範囲・完全再現の評価方法。
- [機能台帳](feature-catalog.md): 読取・生成・編集・保持・変換で必要になる機能。正典データは`feature-catalog.json`、生成は`python3 scripts/build-feature-catalog.py`、整合検査は同コマンドの`--check`。
- [API将来設計](api-design.md): SwiftSheetsを参考にした値型モデル、保存計画、遅延読取、形式固有機能の契約。
- [実装計画](implementation-roadmap.md): 依存順、試作、受入条件、互換性・性能の測定計画。

新APIは実装する段階で本書の現行契約へ移し、対応台帳と回帰検査を更新する。計画だけでREADMEの対応表示を増やさない。

## 構成と共通モデル

Swift 6.4以上、Swift 6言語モード。2026-10-03時点の最新安定版6.4を最低ツールチェーンとCIに固定する。macOS 14 / iOS 17以上、Foundation/FoundationXMLとシステムzlib。外部Swift依存なし。
SlideCore: Sendableの値型Presentation/Slide/Element/TextBody/Paragraph/TextRun/Table/Image/Geometry、元形式の値`NativeDetails`とモデルへの変換、コーデック契約、ZIP/XML。
SlidePPTX: ECMA-376 / ISO 29500 PresentationML。SwiftSlides:再公開と便利な入口。
寸法はポイント(1 pt = 12,700 EMU)、角度は度。配列はファイル順・描画順。
共通モデルは形式固有のXML名を公開APIの主語にしない。テーマ色・未解決のスタイルは参照として保持し、解決済み外観と混同しない。
ODPはSlideODP、KeynoteはSlideKeynoteの読取専用codec。暗号文書は独立製品SlideDecryptで復号して通常readerへ渡す。

## Swift並行処理と能力照会

`CodecSet`と`Presentation`のread / inspect / write / URL保存に同名の`async throws` overloadを提供する。`asset(at:)`にも非同期入口を提供する。同期initializerと同期関数は維持する。async文脈では同名overloadが選ばれるため、既存呼出しに`await`が必要になる場合がある。

コーデックの同期protocolは維持し、非同期の実処理を`@concurrent`で呼出元のActorから汎用executorへ移す。UIのMainActorからawaitできる。FoundationのファイルI/O自体は同期であり、OSの非同期ディスクI/Oや処理時間短縮を保証するものではない。`Task.detached`を使わず、task priority・task local・キャンセルを引き継ぐ。全公開結果・モデル・codecは`Sendable`。可変XMLツリーとwriterは操作内だけで所有する。

`readAll(contentsOf:options:maxConcurrentReads:) async throws -> [ReadResult]`は構造化TaskGroupで同時文書数を制限する（既定4、正の整数のみ）。結果は入力URL順。失敗・親キャンセルで残りをキャンセルし、子Taskの終了を待ってthrowする。上限は同時処理数で、結果全体・プロセスRSS・全ファイル合計の予算ではない。各ファイルにはPackageLimitsを個別適用する。単一文書内の並行解析は未提供。選択readerの需要駆動AsyncSequenceは下記Hの契約を持つ。

`async`の入口のキャンセルは開始前、ZIP entry、展開・圧縮chunk、XML callback、スライド・要素処理の境界で協調的に確認する。`CancellationError`を破損・空データ・警告へ変換しない。第三者codecが確認しない区間、Foundationのファイル読書き、XML文字列生成など単一同期処理を強制中断する契約ではない。URL保存はencode後、一時fileへの64KiB書込境界、fsync前、renameによるatomic確定直前にキャンセルを確認する。最後の確認を通過した後のキャンセルでは保存が成功し得る。確定後にキャンセルエラーを返さない。同一URLの並行書込を直列化する責任は呼出側にある。

`CodecSet.capabilities(for:)`は登録codecの`CodecCapabilities`を返し、未登録形式は`noCodec`をthrowする。inspect/read/create/edit/preserve/convert/render/playの状態はsupported / partial / preserveOnly / unsupported / notApplicable / unverified。未記載はunverified。第三者codecには全項目unverifiedの既定値を提供する。

`CodecCapabilities.features`は`FeatureID`（機能台帳のID）、`CapabilityProfile`、操作ごとの`FeatureCapability`を返す。`capability(for:operation:profile:)`で照会できる。プロファイルは拡張可能な文字列型で、PPTXの`ooxmlTransitional`/`ooxmlStrict`、ODPの`odf12`/`odf13`/`odf14`を区別する。形式はCodecCapabilitiesのformatに従う。未掲載の機能・操作・プロファイル、および重複した宣言はunverifiedとし、形式全体の能力や別プロファイルの結果から補完しない。保存のプロファイル指定や文書単位の保存可否判定はまだ提供しない。

詳細能力の正典は`docs/capabilities.json`。`python3 scripts/build-capabilities.py`でPPTX/ODPの宣言を生成し、`--check`で機能ID・重複・fixtureのSHA-256・対応テスト・操作/プロファイル別の証拠・生成結果を検査する。証拠は架空fixtureと回帰テストの定義・検証範囲を示し、公開APIからは返さない。テスト実行結果や実アプリ互換性の証明ではない。fixtureの加工条件はscopeに記す。掲載した限定範囲以外は未検証のままとする。

`ReadResult.warnings`、`WriteResult.warnings`、`Presentation.readWarnings`は`SlideDiagnostic`の配列。拡張可能な`DiagnosticCode`、read/write段階、severity、action、FeatureID（判明時のみ）、part/sourceElement/slideID/elementIDの位置、件数・説明を返す。sourceElementはXMLのlocal name等とモデルIDを同一視しない。未知の機能・位置を文言やlocal nameから推測しない。collectorは機能と位置が同じ診断だけ集約する。危険編集の拒否規則は警告と独立である。警告が空でも完全互換を意味しない。参照inventoryとSavePlanは下記の契約を持つ。

`Presentation.preservationSummary`はsourceFormat、原本有無・bytes、保持パーツ数、現在モデル内のopaque要素数、読取時警告の集計を返す。パーツを展開せず、グループ内opaqueも数える。未知パーツの完全列挙、依存inventory、署名検証、マクロ解釈、変換可能性は含まない。原本のない新規文書では原本bytes/partsは0。ReadResultからも同じ概要を取得できる。

`Span` / `InlineArray` / ownership関連機能は、低層parserの測定後に採用する。OS上の利用可能性と安全性を確認せずに導入しない。actorは将来の共有cacheや状態所有者へ使い、不変の文書モデルをactorへ置き換えない。

根拠: [Swift 6.4](https://www.swift.org/blog/swift-6.4-released/)、[Concurrency](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency/)、[SE-0461](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0461-async-function-isolation.md)。

## 読み取り

### ODPのMathMLと高度図形（追加実装）

`NativeDetails.Element.equation`と`NativeDetails.TextRun.equation`はODPの埋込/inline MathMLも返す。`NativeDetails.Equation.Dialect.mathML`を使い、token、分数、根号、上下添字、上下限、行列、semanticsの構造を元の子順で保持する。MathMLの引数は元要素の位置で区別し、OMMLの引数wrapperを捏造しない。`lexicalText`は数式tokenのみを連結し、annotation/annotation-xmlは含めない。直接math:math、および内部objectのcontent.xmlにあるMathMLルートを対象とし、同じframeのpreview画像は原本構造に残す。Content MathMLのapply/bind/演算子/変数/数値成分を型付きで返す。未知ノードはnativeと診断に残す。外部objectは取得しない。既知の引数数の不整合、欠損内部参照、XML/展開予算違反は拒否する。計算・線形式化・描画・保存を追加しない。

`NativeDetails.Element.enhancedGeometry`はODP custom-shapeの直接type、viewBox、modifier、guide式、鏡像指定、text area、handle原本を返す。`EnhancedPathCommand`はODFの命令を型で区別し、`GeometryOperand`は数値・modifier index・guide名を区別する。命令と引数は原本順、座標はviewBox内の値で、ptへ早期換算しない。guide式は明示的なGeometryEvaluatorで評価する。省略pathはnil、明示空pathは空配列。未知命令/字句はpath全体を未解決（nil）とし原本と診断を返す。既知命令の引数数、不正な非有限数・負viewBox寸法、modifier/guide欠損・重複guideは拒否する。transformは順序付き行列へ投影する。独自draw:engineは原本と識別子を保持し、明示providerを使用できる。3D/extrusionはSpatialGeometryにも投影する。text-pathの配置指示はTextPathPropertiesへ投影し、glyph配置・文字計測は行わない。

このsubsetの根拠は[ODF 1.3 Part 3](https://docs.oasis-open.org/office/OpenDocument/v1.3/OpenDocument-v1.3-part3-schema.html)の10.4.6/10.6.2/19.145と[W3C MathML 3](https://www.w3.org/TR/MathML3/)で、ODF 1.3の合成fixtureで検査する。ODF 1.2/1.4のschemaとLibreOfficeで確認した限定範囲は検証記録を参照する。PPTXへのモデル持込・投影変更で追加値を黙って捨てず拒否する。ODP保存は読取専用のまま。

### 残対応の読取契約（2026-10-08、追加実装）

PPTXの数式は`TextRun.Content.equation`で段落内の順序を保って返し、構造は`NativeDetails.TextRun.equation`にある。OMMLの分数、根号、上下添字、総和、行列、関数等を`EquationNode`の型と引数ノードへ投影し、未知ノード・書式・原本の名前空間は`Equation.source`に保持する。`lexicalText`は数式のtextノードを文書順に連結した字句文字列であり、演算子を補った線形式や計算結果ではない。`a14:m`とOMMLの直接数式、対応名前空間だけを要求するAlternateContentのChoiceを対象とし、Fallbackと未知Choiceは同じ原本構造に保持する。未知Choiceを数式として選ばない。数式の新規保存と変更を拒否する。数式を残した周囲の編集、数式runの削除、位置変更、未変更保存はできる。表セル・notes・layout/masterでも同じ読取を適用する。未対応ノードは診断し、計算・LaTeX変換・描画を提供しない。

PPTXの`NativeDetails.Element.scene3D`は直接指定のcamera preset/FOV/zoomとcamera/lightの回転、light rig/directionを、`NativeDetails.Element.shape3D`は深さ・押出し・輪郭幅・材質・上下bevel・色を返す。寸法はpt、角度は度、zoomは100%=1。省略値はnilとし、既定値や実効継承を補わない。backdropと未知属性は各`source`に保持する。数値・必須camera/light要素の破損を拒否し、投影の変更・新規生成を拒否する。model3D資源参照と文字3Dは追加読取契約を参照。chartの3D、透視変換、描画はこのsubsetに含めない。Transitionalと名前空間置換Strictの合成fixtureで検査し、実アプリ互換性は別途unverifiedとする。

構造の参照元はMicrosoft公開[DrawingML Math](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-odrawxml/853b19c7-68a9-4f9a-a2ae-5e6cb0d02e62)、[Scene3D](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.drawing.scene3dtype)、[Shape3D](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.drawing.shape3dtype)。型識別と直接値の投影に限定する。

全機能の意味解釈と、全内容への原本アクセスを区別する。`Presentation.readSourceXML(at:)`は任意の保持XMLを、名前空間・属性・混在文字列・子要素の順序を保持した不変`SourceXMLNode`として返す。qualifiedNameとattributeNamesで元のQNameを保持し、namespaceBindingsにはその要素で有効な接頭辞→URI（既定名前空間は空文字列、xmlは標準URI）を含む。QNameを持つ属性値やMC Requiresの接頭辞はこの束縛から解決でき、子要素による接頭辞の再定義も区別する。型付きモデルにまだない拡張、数式、3D、ink、view/settings、table style、notes/handoutもこの入口から取得できる。意味の未解釈を能力台帳のsupportedへ変更する根拠にはしない。XML深さ・ノード数・partサイズ・キャンセル・CRC検査は通常の読取と共通。

新コメントは作者・rich text・reply・status・作成時刻・task属性・anchor構造を読み、従来コメントとは別の`NativeDetails.CommentThread`を返す。両形式とも`Slide.comments`へ変換する。位置は新コメントのEMUをptへ換算する。未知anchor/task拡張は名前空間つき木と原本XMLを保持する。チャートはscatter/bubbleのx/y/size、多段カテゴリ、全既存ChartML群の系列・軸・書式構造を取得する。描画・式再計算は行わない。

PPTXの継承読取は明示的な`resolveElement(id:onSlide:)`で行い、layout/masterのplaceholder照合、位置・塗り・段落/文字既定を解決し、属性ごとの出典と未解決診断を返す。直接モデルや原本を変更しない。フォント計測・SmartArt配置・固有効果の評価は範囲外。あいまいなplaceholderを選ばず診断する。

ODPのanimation木、メディア、annotation、custom shape/enhanced geometry、埋込object・MathML・3Dは原本の構造と参照を投影する。既存の共通モデルへ無理に平坦化せず、未知内容と外部参照を診断する。時間値は原単位と字句値を保持する。ODPのモデルは読取専用を維持する。

KeynoteはSnappy/IWA/Protobufの上限つき不変索引とobject/data参照を追加する。型・fieldの根拠をregistryに記録し、文書順・slide・文字など確認できた意味だけを共通モデルへ投影する。未知wire fieldと型は取得可能なまま診断する。公開codecの状態は実装とfixture検査の結果に合わせて更新し、未知文書を空スライドの成功に変えない。書込みは提供しない。

暗号化文書の復号は独立製品`SlideDecrypt`で提供する。`decrypt(_:password:limits:)`とpasswordを受けるPresentation/CodecSet/SlideReaderの同期・非同期入口は、OOXML AgileのAES-CBC（128/192/256、SHA-1/256/512）とODFのAES-CBC/PBKDF2を対象とする。SwiftSheetsのMIT実装を参照し、CFB鎖・宣言サイズ・XML名前空間・KDF回数・復号展開量を検査する。パスワード不一致は`wrongPassword`、方式未対応は`unsupportedEncryption`として区別する。OOXMLは存在するHMACを検証する。証明書・IRM・RC4・Blowfish・未知保護は方式を明示して拒否する。Keynoteのiwpv2保護は下記契約で扱う。復号した原本は平文snapshotとして保持するため、通常の保存は平文となる。再暗号化は提供しない。password便利入口のReadResultにはこの事実を診断として返す。入力ファイルを変更せず、復号データのディスク一時保存はしない。

### 表示用の直接値の投影

追加の読取契約（2026-10-08）:

- `NativeDetails.Fill.gradient` / `.pattern` / `.picture`はstop順・位置、線形角度、path、前景/背景色、内部/外部画像参照、crop・tile/stretchと原本XMLを保持する。stop listや画像参照の省略は継承で補わず、空stop/nil imageと診断で明示する。画像参照は所在partを基準に解決し、外部取得はしない。`NativeDetails.Image.crop`は上下左右の倍率（100%=1、負値も保持）で、省略された辺を区別する。`Image.crop`では省略を0とする。追加の塗りとcropの生成・変更保存は拒否し、未変更値と無関係な編集は原本を保持する。
- `NativeDetails.TableCell.borders`は上下左右と対角線の直接罫線を区別し、明示noFillを保持する。`TableCell.value`はODPのvalue-typeと字句値・通貨、`formula`は名前空間接頭辞を含む原本式を保持する。数値や日時を表示文字から推測せず、再計算しない。値と式は読取専用で、PPTX生成・変更保存で黙って落とさない。PPTX表にも`maxTableCells`を文書全体と選択スライド単位で適用する。
- `NativeDetails.Slide.transition`は効果名/名前空間、speed、クリック進行、進行時刻(ms)、拡張duration(ms)とXMLを保持する。`NativeDetails.Slide.timing`は名前空間つきノード木・全属性・対象shape ID・XMLを読む。indefinite等の時間値を0に置換せず字句値として扱い、再生・トリガー評価は提供しない。
- `NativeDetails.Element.media`はaudio/videoとOffice拡張mediaの内部/外部参照・content typeを返す。`NativeDetails.Slide.comments`は従来コメントの作者ID/名前/イニシャル、原本日時、位置(pt)、本文、原本XMLを返す。新形式コメントや未解釈拡張は`NativeFeatureDescriptor`に原本XML・所在part・名前空間・参照を残し、意味を解釈できたと表示しない。投影変更・新規保存は拒否する。

根拠: [Microsoft Transition](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.presentation.transition)、[Microsoft Video](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.presentation.video)、[MS-PPTX新コメントpart](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-pptx/b85a9293-bdca-4c6b-a554-8f3918db9791)、[OASIS ODF 1.3 Part 3](https://docs.oasis-open.org/office/OpenDocument/v1.3/OpenDocument-v1.3-part3-schema.html)。実アプリ検証結果は`verification.md`に操作別で記録する。この直接投影契約とは別にSlideKeynoteの読取codecを提供する。全機能の意味解釈は保証しない。

描画用の情報取得をライブラリの責務とし、OS固有の描画・文字計測・ぼかし、Excel数式評価、SmartArt自動配置は提供しない。以下は原本の直接値であり、実効外観・完全互換を保証しない。

- `TextSpacing.points` / `.percentage`はポイントと倍率（100%=1）を区別する。`ParagraphStyle`の`lineSpacing` / `spaceBefore` / `spaceAfter`はこの一つの型で表す。nilと0を区別し、`overlaying(_:)`で指定属性だけを単位ごと上書きする。`NativeDetails.TextBody.listStyle`、文書の既定文字、masterのtitle/body/otherスタイルは直接値として保持し、継承の自動適用はしない。
- `TextField`は種類と原本キャッシュを持ち、`NativeDetails.TextField`はID・field内の段落書式も持つ。`TextFieldEvaluator`は明示された番号・日時・locale・timeZoneでslidenumとGregorianのdatetime / datetime1〜13 / datetimeFigureOutを評価し、未知・不正・特殊暦はキャッシュと診断を返す。datetimeはlocaleのshort date/timeとする。読取と評価はモデル・原本を変更しない。保存する更新は`TextField.cachedText`を書き換える。`Presentation.firstSlideNumber`は未指定と整数を区別し、番号は非表示スライドも含む現在の文書順で求める。
- `Color.value(ColorValue)`はsRGB/scheme/system/scRGB/HSL/presetの基本値とXML順の変換を保持する。変換なしのsRGB/schemeは既存ケースを使う。`ColorResolver`は明示されたtheme/colorMap/phClrとalpha/alphaMod/alphaOffのみを初期解決対象とし、その他は値と診断を返す。未解決値を成功したRGBへ変えない。DrawingMLの色変換は順序どおり保存する。DrawingML以外の名前空間の変換は保存を拒否する。
- `Presentation.nativeDetails(ofLayout:)` / `nativeDetails(ofMaster:)`は原本または取り込みパーツから要素/画像/表を読み、パーツ参照・背景・色map・showMasterSp・文字既定・themeOverrideと診断を返す。IDはパーツ内で一意で、パーツpathと組にして扱う。slideへ継承要素やサンプル文字を自動追加しない。外部取得はしない。
- `NativeDetails.Element.customGeometry`はパス固有座標、move/line/quadratic/cubic/arc/close、guide/adjustment式を保持する。数値パスは利用可能。式・円弧はGeometryEvaluatorで標準演算・楕円の幾何として評価する。`NativeDetails.Element.effects`は直接効果リスト、外側の影の寸法・角度・色とeffectRefを保持する。未知効果・DAGはXMLと診断を保持する。テーマeffect styleも投影する。自由曲線・効果の新規生成や属性変更保存は拒否する。
- `NativeDetails.Element.chart`は2D bar/line/pieを中心に元part、種類、grouping、系列順・タイトル・カテゴリ・値のcache/literal・数式・軸・凡例・書式XMLを読む。欠落indexを0で補わず疎な点列として保持する。外部・埋込データは参照だけを返し更新しない。unsupported種類・高度な書式は診断する。モデルでは`Element.Content.chart`へ変換し、点の欠落をnilとする。新規生成・変更保存は拒否する。
- `NativeDetails.Element.diagram`はdata/layout/quickStyle/colors/drawingの参照、データの文字と保存済みdrawingのElementを読む。描画がない場合は診断し、自動配置しない。DrawingML diagramの名前空間を確認し、循環や不正なパーツを空データに変えない。モデルでは項目の木を`Element.Content.diagram`へ変換する。編集保存は拒否する。

PPTX Transitional/Strictの合成fixtureで投影・原本保持・危険編集拒否を検証する。ODPについて新しい機能の対応を推測しない。read/preserveとcreate/edit/renderの能力は分けて台帳へ記す。

フィールド形式の根拠: [Microsoft fld仕様](https://learn.microsoft.com/en-us/openspecs/office_standards/ms-oi29500/209a8afb-4ce6-4ad9-ad6b-f18da263502e)。色変換の根拠: [DrawingML Primer](https://download.microsoft.com/download/e/1/4/e14fb96f-83b8-4a2a-84db-7fa8acbe061a/Office%20Open%20XML%20Part%203%20-%20Primer.pdf)。

### 共通APIの整合性と値型編集

`Codec.format`、`CodecSet.formats`、`contains(_:)`、`codec(for:)`で登録を照会する。formatsは最初の登録順で重複を含まず、同じ形式を再登録すると実装だけを最後のものへ置き換える。公開Codecは選択を表し、実装の呼出しはCodecSetを通す。第三者の`PresentationCodec`拡張点は維持する。

Data入口の`Presentation(data:format:options:)`、`Presentation.read(_:format:options:)`、`inspect(_:format:limits:)`はCodecSetと同じ形式指定を受ける。省略時は内容で判定し、指定時はそのcodecが内容を検査する。URLの読取形式を拡張子から推測しない。

`Presentation.editSlide(id:_:)`、`Slide.editElement(id:_:)`、`Element.editText(_:)`はクロージャーの戻り値を返し、正常終了時だけ変更を反映する。対象不在は`slideNotFound(id:)` / `elementNotFound(id:)`、重複・空ID・対象のID変更は`invalidModel`、中身の種類違いは`contentMismatch`で拒否する。elementの検索はgroupのchildrenも含む。slide IDは文書内、element IDはgroupも含めスライド内で一意。同名slideと別slide間の同じelement IDは許容する。editTextは図形だけに使え、opaque・画像・表・connectorへ文字を追加しない。失敗時は値と原本保持情報を維持する。

これらの編集はIDの整合性を検査するモデル操作であり、全書式・元形式の保存可否はwrite/planWriteで検査する。`CodecSet.transaction(_:options:_:)`とumbrellaの`Presentation.transaction(options:_:)`は複数の編集を仮の値へ適用し、現在の元形式（新規ならPPTX、編集後にマクロがあればPPTM）でエンコード検査が成功した場合だけ文書へ反映する。戻り値は検査で生成した`WriteResult(data,warnings)`。`losses`の既定は`write`と同じ`.reject`。クロージャー失敗・不正モデル・危険編集・損失による拒否では文書を変更しない。ファイルへは保存しない。エンコード時間と出力Dataのメモリが必要で、COW編集の高速性は未測定。第三者codecの検査内容はそのwrite契約に従う。

Presentation(data:)/contentsOf、read、inspect。CodecSetで個別リンクも同じ操作。
OPCのroot relationshipからmainPart、スライドrelationshipから順序を解決。固定パスを仮定しない。
PPTX/PPTM/POTX/PPSX、Transitional/Strict、stored/deflated ZIPとZIP64の読み取り。
スライド寸法、名前、表示フラグ、図形/コネクタ/グループ/画像/表、直接指定の文字と段落書式、内部・外部リンク、ノート、メタデータをモデル化。
グループ内座標は親ローカル座標。グループのchildFrameも保持。レイアウト・マスター・テーマは`masters`へ読み、外観計算はしない。
画像は内部参照とサイズ・代替文。画像バイトはasset(at:)または`data(for:)`で必要時にCRC検証・展開。
Chart/SmartArtは原本に加え、上記の限定投影を提供する。動画・アニメーション・遷移・コメントは参照/構造/直接値を上記範囲で提供する。OLE・数式・未解釈拡張は原本に保持し、警告する。
未知の図形はopaque要素、元XMLとパーツは保全。
ノート省略指定時は警告、保存時は原本ノートを維持。
非PPTのOLEコンテナ、暗号ZIP、壊れたXML、欠落relationship、重複ID、制限超過はthrow。
ODP ZIPはSlideODPの読取専用codecを提供する。KeynoteはSlideKeynoteの限定read/inspectを提供し、ZIP markerだけで推測せずDocument/Showのwire構造を確認する。
Keynoteのcodecは検証時点の最新版だけを実アプリ確認の対象とする。実際に確認したアプリ版・OS・文書registryを記録し、旧版確認を公開の必須条件にしない。未検証の文書世代を最新版の確認から対応済みと推測せず、安全性を判断できない入力は拒否する。

## 保存

### 参照inventory（B）

`Presentation.inspectPreservation()`と個別リンクの`CodecSet.inspectPreservation(_:)`は、PPTX/PPTM原本の`PackageGraph`を返す。全relationshipとXML内のrelationship属性、timingのshape target、connector endpointを、part・namespace付きXML経路・属性・所属slide/elementの位置とともに列挙する。論理slide/element IDと元part/IDの対応も返す。原本IDがないopaque要素では生成したモデルIDを原本IDと推測せずsourceIDをnilにする。外部参照は取得しない。モデル変更後も原本のinventoryであり、保存後のgraphではない。

公開仕様で確認したscalar metadata（creation/modification ID・画像保存設定）以外の未知namespace/拡張の参照は既知と推測せず、未知の属性と未解決scopeを残す。XMLを展開・CRC確認するため通常readより重い。非XML内容の内部参照は解釈せず`uninspectedParts`へ記録し、完全な依存解釈を保証しない。新規文書は原本graphが空。第三者codecは追加protocolに対応しない限りinventoryを拒否する。

要素・スライド削除はこのgraphで既知参照を検査し、影響範囲の未知scopeが残る場合も拒否する。削除される要素同士の参照は許容するが、残る要素からのtiming/connector参照は拒否する。未変更保存と無関係の局所編集は従来どおり原本を保持する。

### 保存計画（C）

PowerPoint形式に必須の手順ではない。通常保存は`write`だけでよい。用途は、保存確認画面で変更・保持・削除パーツと警告を確認し、その確認済みbytesを再エンコードせずに保存すること。計画保持中は出力Dataもメモリに残る。単なる保存可否チェックにはエンコードとfingerprint計算の負担があり、全診断やディスク空き容量・権限の保証には使わない。

`planWrite(as:options:)`は現行writerで出力を事前生成し、不変の`SavePlan`にformat、判明した出力profile、copy/create/patch/removeのpart actions、diagnostics、canSave、変更part数・展開bytes、source/model/optionsのSHA-256 fingerprintを持たせる。初期版は遅延計画ではなく、エンコード時間と出力Dataのメモリが必要。新規・編集・未変更経路を区別する。モデル不正、危険編集、損失の拒否、未登録codecはcanSave=falseの診断となる。破損・制限超過・キャンセル・予期しないエラーはthrowし、拒否を空データの成功へ変えない。損失による拒否は全件、それ以外の拒否計画の診断は最初の停止理由であり全理由の網羅を保証しない。

`write(using:)`と`write(to:using:)`は計画の原本・モデル・options一致を再検査し、違えば`SlideError.stalePlan`で拒否する。options省略時は計画時の値を使う。公開varによる直接変更と同じIDの別原本への置換も検知する。計画は読み取ったData snapshotに結び付き、元URLの後日の変更は追跡しない。保存先が原本URLと同じでも読み込みsnapshotを保存する契約であり、元URLを監視する契約ではない。file-backed選択readerは別APIとして変更・置換を検出する。

計画の出力Dataをatomic保存し、確定直前を最後のキャンセル確認とする。失敗・stale・キャンセルで出力先を置換しない。第三者codecも現行write契約から計画を作れるが、part actionsはPPTX/PPTMでのみ提供する。計画が保存可能でも実アプリ互換性や全CRC確認の証明にはならない。

計画は作成時の`Codec`選択にも結び付く。同じ形式でも別のCodecを再登録した集合ではstalePlanを返す。CodecSetの値コピー、同じCodec値から作った別集合、`codec(for:)`で取り出した選択の再登録は同じ計画を使える。形式名や実装の型名だけでは同じ設定のcodecと推測しない。第三者codecのwrite設定が変わる場合は新しいCodec値を登録する。同じ選択内の共有可変状態の変化は追跡しない。

### 明示的な複製・取り込み（D）

`duplicateSlide(id:at:)`、`importSlide(id:from:at:options:)`と個別リンクのCodecSet入口は、新しいslide identityを返す。挿入位置省略時は末尾。範囲・対象・参照が不正ならthrowし、文書を変更しない。既存の値をそのままappendする操作は引き続き重複IDとして拒否する。

PPTX/PPTM複製は原本XML、notes、chartと埋込Workbook、内部/外部リンク、画像・媒体を保持する。shape IDはslide内のローカルIDとして維持し、timing/connector対象も維持する。複製partのcreation/modification IDとfield UUIDは新規発行する。notes/chartは独立したpartへ複製し、同じ原本のlayout/master/theme/assetsは共有する。自己リンクは複製先、他のslideへのリンクは元の対象へ向ける。取り込みは同じ寸法・OOXMLプロファイルのPPTXに限定し、layout/master/themeも衝突しないpartへコピーする。別slideリンクには`SlideImportOptions.slideLinks`でsource slide ID→destination slide IDを明示する。自己リンクは自動処理する。内部Targetのfragmentは保持し、空白等を含むpartパスはURI escapeして保存する。

未知参照・未知scope、異なるnotes masterの併存、独自table style、マクロ/署名の別文書取り込み、異寸法・異プロファイルは拒否する。notes masterは仕様上最大一つなので、既存masterと整合を証明できない場合に黙って差し替えない。Strict新規生成は未提供だが、同じStrict原本内の複製は既存XMLから行える。chartの表示cacheや式を再計算しない。新規文書の複製も一度PPTXに正規化するため、返す要素IDは元のUUIDから変わり得る。

初期版はsourceの現行モデルをエンコードして安定したsnapshotを作り、依存graphをコピーし、targetの保存検査を通してから反映する。大容量cloneの遅延I/O・性能は未測定。staged partsはasset(at:)から取得でき、計画fingerprintにも含める。取り込み後のモデル変更は通常の部分編集規則で検査する。元のURLやsourceの後日の変更は取り込みsnapshotへ影響しない。

新規PPTX:theme/master/layoutとその参照、presentation、slide、notes、media、content types、metadataを出力。
保存APIはwrite(as:options:) / write(to:as:options:) とWriteResult(data,warnings)。URL書き込みはatomic。
保存形式は明示指定→元形式→PPTXの順で決め、拡張子によって変換しない。`PresentationFormat(fileExtension:)`はpptx/pptm/potx/ppsx/odp/key/keyxなどを大文字小文字を区別せず認識し、`fileExtension`で標準拡張子を返す。writeとSavePlanのsaveは、認識できる保存先拡張子が出力形式と違う場合に`outputFormatMismatch(format:fileExtension:)`をthrowし、保存先を変更しない。拡張子なし・未知拡張子は形式を変えない。
write/transactionのWriteResultはdiscardableにしない。警告を確認するか、`_ =`で明示的に破棄する。保存はwriteのみとし、警告を結果から確認する。
既存PPTX/PPTM/POTX/PPSX:元ZIPをバックアップとして所有。未変更保存は原本Dataを返す。
編集保存:不変パーツの展開内容をそのまま保持し、変更ノードをパッチ。既存図形ID・参照・未対応プロパティを維持。
文字編集はrun単位で差分だけを書き換える（0.2.0の契約を参照）。
スライド追加・削除・並べ替え、要素追加・削除・並べ替えを提供。既存スライドの単純appendは二重のidentityとして拒否。複製はduplicateSlide、別文書はimportSlideを使う。
削除したスライドの未参照パーツは残す。リンク等で削除対象を参照する既存XMLは検出して危険な編集を拒否。
図形種類変更、既存グループ構造など安全にパッチできない変更はthrow。失敗を警告だけに変えない。
PPTMのマクロは保持し警告、実行しない。PPTM→PPTXの暗黙変換は拒否。署名済みパッケージは未変更保存のみ許可。
新規modelの不正値(非有限寸法、負のサイズ、重複ID、空画像形式、不正色、非矩形表など)は保存前にthrow。
圧縮保存はDEFLATE、ZIP32のサイズ上限を検査。読める範囲と書ける範囲の違いは明示する。

## 安全性と検証

既定:10,000 ZIP entries、合計512MiB展開、1 part128MiB、XML深さ128、2,000,000 nodes。
上限は宣言サイズ/解析量の制約でありプロセスメモリ保証ではない。DTD/ENTITYを拒否、外部参照は取得しない。
inspectはmain XML/metadataを読むが、全アセットCRC検証を保証しない。読む・編集するパーツとassetは展開時にCRC検証し、未変更パーツの圧縮済payload転写では展開しない。
独立したpython-pptxによる読み取り・書き込み照合、LibreOfficeで再保存、XML/ZIP破損negative tests、Strictと変則パスfixture、原本パーツ比較、並行読取、個別リンクテスト。
PowerPoint実アプリとiOS実行は実際に検証するまで未検証と明記。

## 一次資料

- [Microsoft: PresentationML structure](https://learn.microsoft.com/en-us/office/open-xml/presentation/structure-of-a-presentationml-document)
- [ECMA-376](https://ecma-international.org/publications-and-standards/standards/ecma-376/)
- [ODF 1.4](https://docs.oasis-open.org/office/OpenDocument/v1.4/)

## PowerPoint互換性の回帰条件

- 新規ノートはスライド画像・本文・スライド番号のプレースホルダーを持ち、ノートmasterを一つ共有する。optional notesMasterIdLstは新規生成しない。既存のリストは保持する。
- DrawingMLのa:tにはxml:spaceを付けない。前後の空白は文字内容として保持する。Paragraph.endTextStyleでendParaRPrを読み書きする。
- 図形書式を変更してもspPrのスキーマ順を維持する。アニメーション・コネクタの参照先要素を削除する編集は拒否する。新規結合表は拒否する。

既存ノートmasterを使ったノート追加は、原本のbody/sldImg/sldNumのplaceholder idxを参照する。bodyが一意でなければ保存を拒否する。

新規・変更geometryはDrawingML ST_ShapeTypeの187プリセットに限る。未知の既存geometryは原本のまま保持できるが、新規生成には使わない。

## ODP読取と書式索引（E・F）

`SlideODP`製品と`Codec.odp`を提供し、umbrellaの`CodecSet.all`へ登録する。ODF 1.2/1.3/1.4のZIP presentationだけを対象とし、mimetype、manifest、content/stylesのnamespace/version・必須参照を検査する。暗号、未知version、Flat XMLは拒否する。ODPのcreate/edit/convert/render/playはunsupportedで、writeは常に拒否する。原本は読取結果内に保持しasset(at:)で取得できるが、未変更ODP保存もこの段階では提供しない。PPTXへ黙って変換しない。

基本のrect/ellipse/line、text frame、group、内部画像、表、notes、metadataを投影する。transform/custom geometry/埋込object等はopaqueまたは保持診断にし、opaque custom-shapeの直接段落は表示文字だけ投影し、未知内容を空の成功に変えない。外部画像は取得せずopaqueとして保持する。automatic style自身のpropertyを直接指定としてモデルへ投影し、named parent/masterの継承値で埋めない。異なるスライド寸法は単一sizeで正確に表せないため拒否する。表の反復展開はPackageLimits.maxTableCells（既定1,000,000）で制限する。式・型の未解釈部分、結合や列幅の未解決を診断し原本に保持する。

`ODPStyleIndex(data:limits:)`の`ODPStyleIndex.resolve`はdefault、named parent chain、automatic、drawing-pageのmaster、直接propertyを解決しproperty単位の出典を返す。キーはnamespace URIとlocal nameを`|`で結んだ文字列。familyとcontent/stylesのautomatic scopeを分離し、parentはnamed styleだけから引く。none、未指定、未解決を区別し、循環は失敗、継承深さはmaxXMLDepthで制限し、未知style/masterはunresolvedで返す。文字計測やmaster上の図形・placeholderの外観計算はしない。

## 選択readerとatomic file target（H）

`CodecSet.slideReader(_:format:options:)` / `slideReader(contentsOf:format:options:)`は同期・async双方で選択readerを開く。umbrellaはcodecsを省略できる`SlideReader(data:format:options:)` / `SlideReader(contentsOf:format:options:)`も提供する。Dataの明示format・PackageLimits・includesNotesを全入口で引き継ぐ。`SlideReader.asset(at:)`と計画の`write(using:)`にもasync overloadを提供し、実処理を`@concurrent`で呼出元Actorから移す。

`SlideReader(data:/contentsOf:codecs:options:)`は不変snapshotと形式別索引を保持する。`summary`、`slideDescriptors`、`slide(id:)`、`asset(at:)`、需要駆動の`slides(selection:)`を提供する。結果は`SlideReadResult(slide,warnings)`で、部分Presentationを生成しない。PPTXはheader/ZIP索引を共有し、本文は要求した1枚だけ解析する。ODPは単一content.xmlを開く時に走査しpage XMLとstyle索引を保持するのでindexは文書サイズに比例する。全CRC検査・file監視・bounded asset cacheは提供しない。URL入口はファイルをmemoryへ読み取るsnapshotで、元URLの後日の変更には影響されない。

`FileTarget`は出力Dataを同じディレクトリの専用一時fileへ分割書込みし、`async`版のキャンセル・write/fsync/rename失敗では元の保存先を保持する。確定直前にキャンセル確認し、rename後にキャンセル失敗を返さない。既存URL保存とSavePlan保存も同じ経路を使う。これはエンコード済Dataのsinkで、StreamingWriter・メモリ一定のエンコードではない。失敗検査はENOSPCの注入と専用16MiB HFS+ volumeでの実容量不足を別々に確認する。既存fileのpermissionは維持するがACL/xattr転送、directory fsyncによる停電耐性は保証しない。

## Keynoteの原本索引と読取（G・追加実装）

`scripts/probe-keynote.py`の限定試作を基に、SlideKeynoteのCodec.keynoteをCodecSet.allへ登録する。Snappy/IWAを不変のKeynoteInventoryとして索引化し、全object/field/参照/原本bytesを取得可能にする。型registryの由来・hash・fixture/app/OSを記録する。試作スクリプトの再包装・同長文字fieldの局所変更と、公開codecの読取専用契約は分ける。公開codecは全Keynote保存を拒否する。アプリからの型抽出や再署名はしない。未検証の型と世代を対応済みとしない。

### Standard暗号の追加契約

SlideDecryptはOOXML Standard（2/3/4.2、AES-ECB 128/192/256bit、SHA-1、固定50,000回KDF）も読み取る。EncryptionHeader/Verifierの長さ・方式・鍵サイズを検査し、検証値の不一致はwrongPasswordにする。Standard方式に暗号package全体のHMACはないため、復号後のZIP/CRCを読取時に検査する。RC4・外部provider・IRMはunsupportedEncryption。参照: [MS-OFFCRYPTO鍵導出](https://learn.microsoft.com/en-us/openspecs/office_file_formats/ms-offcrypto/84f1cce1-1e82-4e05-bc8e-91456ad44823)、[EncryptionHeader](https://learn.microsoft.com/en-us/openspecs/office_file_formats/ms-offcrypto/dca653b5-b93b-48df-8e1e-0fb9e1c83b0f)。

### 現行Keynote暗号の追加契約

SlideDecryptは`.iwpv2`（version 2/format 1、104bytes）を検出する。UTF-8 passwordとsaltからPBKDF2-HMAC-SHA1でAES128鍵を導出し、CBC復号した検証値のSHA256を確認する。Index/*.iwa・Data/*・BuildVersionHistory.plist（およびIndex.zip）の暗号streamは、先頭IV・AES-CBC・PKCS7・復号先頭16bytesのprefixを扱う。末尾20bytesは公開解析の未解釈領域であり、整合性を保証しない。方式・padding・上限違反を拒否し、外部取得はしない。復号snapshotから.iwpv2/.iwphを除き、全通常入口へ渡す。現行Keynote 15.4で作成した架空文書で導出とIWA復号を独立照合する。参照: [iWorkFileFormatの一次解析](https://github.com/obriensp/iWorkFileFormat/blob/master/iWorkFileInspector/iWorkFileInspector/Crypto/NSData%2BIWCrypto.m)。再暗号化は提供しない。

### 継承styleの補足

resolveElementはmaster/layoutのplaceholder照合（layoutはidx、masterはtitle/ctrTitleを正規化したtype）と段落level別既定を重ねる。themeのfill/line/effect matrixの1-based index、backgroundの1001-based index、fontRefと+mj/+mnフォント参照を解決し、phClrの色変換順序を保持する。theme overrideは指定済み値だけを重ねる。未知参照はdiagnosticsを返し、未解決値を実効値として補完しない。色のOS依存/未対応変換、renderer/再生は別の能力である。

効果はmaster→layout→直接指定の順に重ね、明示的な空effectLst/index 0を「効果なし」として継承を止める。preset geometryとcustom geometryは同時に実効値へ残さず、最後の指定で置き換える。
上位のfill/line/effect参照が範囲外または未解決なら、その属性の実効値と出典を未解決にし、下位の継承値を成功した解決として返さない。直接指定の値が併存する場合は直接値で上書きできる。

暗号OfficeのCFBでもPackageLimits.maxEntriesを空きdirectory slotではなく有効なroot/storage/stream entryの総数へ適用し、読取前に上限超過を拒否する。

Keynoteの確認済み型はDocument 1、Show 2、SlideNode 4、Slide 5、Placeholder 7/12、Note 15、TextStorage 2001、ShapeInfo 2011、Image 3005、Group 3008、PackageMetadata 11006。slide treeとdrawableの循環・重複・参照不在を拒否する。directory packageをsnapshotへ正規化しsymlinkを拒否する。Index.zipはnested archive viewで索引し、outer assetsを一括展開しない。KeynoteInventory.dataReferencesはID・所在path・remoteURL・metadata fieldsを返し、remoteURLは取得しない。field.message(maxFields:)はschemaでmessageと確認したfieldを明示解析する入口で、任意bytesを子messageと自動推測しない。確認済み書式・式/結合・chart軸・path/build属性をモデルへ投影する。未知型/属性/版差は原本索引と警告に残る。確認済みの追加投影は次節を参照する。


### 読取の追加境界

PPTX実効styleはplaceholderのtransformをまとまりとして継承し、直接`noFill`の線と各階層の背景参照を省略から区別する。新コメントは作者・返信・task/anchorの原本構造を保持する。Keynoteは確認したTSD/TSWPのstyle参照、文字run境界、TST表のBNC v5セル、TSCH chart grid、KN build/chunkとtransitionを追加投影する。固有属性と未知型の原本wire索引は残し、式の再計算・固有効果の再生・書戻しには転用しない。セル解釈に未対応の版は空の表にせずopaqueと診断する。展開予算・参照循環・欠損参照を検査する。


### ODP埋込chart

内部draw:objectが参照するODF chartのcontent.xmlとlocal-tableを読み、seriesのlabel/category/value rangeを単純なA1範囲について解決する。ポイントの欠落は0で埋めず、rangeを解決できない場合は式/原本と診断を返す。埋込XMLの全書式、axis、plot、seriesをSourceXMLへ保持する。外部データは取得しない。local-tableの反復セルと文字は通常のODP展開予算に含む。

### Keynoteの数値Bezierパス

Shape 3004とConnectionLine 3009もshape/connectorとして読む。確認したTSP.Pathのmove/line/quadratic/cubic/closeとnaturalSizeをCustomGeometryへ投影する。PathSourceのBezier/connection-line内のBezierを対象とし、未知命令は数値パスへ誤変換せず原本wire索引へ残す。点数不整合・非有限座標・負のnaturalSizeは破損として拒否する。parameterized/editable pathや接続UUIDの評価は提供しない。nativeObjectIDから元の接続参照と全fieldを取得する。


## 残読取APIの境界

- `GeometryEvaluator.evaluate`はODF guideの算術、abs/sqrt/sin/cos/tan/atan/atan2/min/max/ifを評価。ifの非選択branchは評価しない。三角関数はradian、独自変数は呼出側から渡す。maxOperations/maxDepthで制限し、欠損・循環・非有限値を拒否する。draw:handleの旧複合位置とODF 1.4の分割位置属性を同じvaluesへ評価する。自動shape配置や座標変換は行わない。
- `TextAppearance`の長さはpt、baselineは比率、scriptは元のsuper/sub等、baselinePointsはKeynoteの元値。DrawingEffectは順序付きtreeと原本を保持する。未知属性や省略を既定値で補わない。
- `WorkbookDataReader.readXLSX`はTransitional/Strict workbookのshared/inline strings・型/字句・formula属性とセルSourceXML。A1範囲・名前付き範囲・union/intersection/3D参照を解決し、欠損セル/cacheは点列へ追加しない。ChartData.workbookPointsをchart cacheと分離し、不一致を診断する。XLSや未知参照式は原本に保持、再計算しない。
- `TableCell.nativeFormula`はKeynote TSCE postfix token、元のnode bytes、独立した保存済みcache。式の文字列化・再計算なし。merge map/merge owner tractは検証後spanへ投影する。軸はUFF/PreUFFの確認済み番号とstyle親参照を解決し、複合値のwireを保持する。
- `.fileBacked`の選択readerはZIPとKeynote directoryを対象に、読み込み中のサイズ/mtime/ctime/inode変更・path置換を拒否する。cacheBudgetは圧縮bytesと展開済みパーツのcacheの上限で、index/XML/modelのメモリは別。DataとcontentsOfの既存snapshot APIの意味を変えない。
- `.ppt`はCFBのCurrentUser/UserEdit/PersistDirectoryから現行slide順と本文を読む。全shape・notes・styleの意味解釈は未提供。`.keynoteLegacy`はKeynote2 XMLのsize/slide/text、`.sxi`は旧office XMLの基本page/text。全原本を保持し、未知内容はopaqueと警告。全て書込を拒否する。


## 読取残件の拡張契約（2026-10-08）

保護方式、旧PPT/旧Keynote XML/SXI、Workbookの旧XLSは追加対象外。変換・保存・再計算・描画/再生の追加も行わない。以下の読取APIは原本を変更せず、結果に元の意味・単位・未解決理由を残す。

- DrawingML geometryは全標準guide演算と組込み座標を評価する。調整値の上書き、循環/欠損/非有限値/計算予算を検査し、円弧は楕円中心・半径・角度・終点として返す。描画用の近似曲線へ丸めない。
- Workbookは大文字小文字を区別しない名前付き範囲とsheet scope、union/intersection/3D sheet range、行/列範囲を解決する。保存値だけを返し、参照を返さない式は再計算せず拒否する。共有数式は相対参照だけを平行移動し、文字列・絶対参照・原本式を保持する。
- Content MathMLはapply/bind/変数/数値/演算子/qualifier/集合/区分関数を式木として区別する。内容辞書の記号と束縛変数を保持し、任意の関数を評価しない。
- ODPの2D変形は元の順序を持つ変換列と行列へ投影する。独自engineは識別子・入力原本を保持し、呼出側が登録した解釈器に明示的に委譲できる。text-pathとchart書式/軸は構造と型付き直接値を返す。
- 追加文字外観の継承は属性単位に解決し、省略と明示解除を区別する。chartの3D view/壁/床と3D model資源は参照・構造・値を保持する。glTF/GLBは場面graph/mesh/accessorを原本とともに読む。外部資源は明示providerからだけ取得する。
- Keynoteは既知schemaの複合式参照・軸/文字/図形/build属性を構造化する。未対応型/版のbytesを既知型と推測しない。意味解釈器を拡張できる入口と原本wire保持を維持する。
- readerは文書内の上限付き並行読取、共有のbyte予算を持つcache、directory packageのfile-backed読取を追加する。索引・結果の占有量とcache量を区別し、入出力の途中変更を検出する。未知参照の診断と原本索引を明示取得できる。
- 対応範囲と完了判定は回帰検査・独立期待値・実行済みの実アプリ/OS検証へ紐付ける。未実行のOSや未知の文書世代を完了に数えない。

Flat ODPは`office:document`とpresentation MIMEを確認して`.odp`の読取経路へ渡す。埋込binary-dataだけを予算内で内部パーツとして扱い、外部URLを開かない。異なるページ寸法は`Slide.sizeOverride`に保持し、文書の既定寸法を第1ページとする。PPTXへの保存ではこの読取専用値を黙って捨てない。

### 読取専用モデルと予算の具体的な境界

`SlideReader.readSlides`は同時数を制限し選択順で返す。`ReaderCacheBudget.totalBytes`を指定したfile-backed readerでは圧縮cacheと展開索引cacheへ半分ずつ割り当てる。`cacheStatistics.retainedBytes`は現在の保持Data量、`peakRetainedBytes`は各cache peakの和（同時peakの上界）。modelはcacheへ再保持せず、assetは返却するだけ。XML/IWA位置索引・操作中のDOM/展開領域・返却結果はPackageLimitsと並列数で制限し、RSSの厳密な上限とはしない。索引のための一巡は必要だが、全ページDOMや全IWA fieldモデルは保持しない。

`SpatialGeometry.evaluated`はcube頂点・ellipsoidの中心/軸と、extrude/rotateのSVG断面・深さ/角度を返す。座標は原本の領域。draw:transformはODF 1.4/主要producerのradianを既定とし、旧規定のdegreeを明示選択できる。dr3d:transformはODF 1.2–1.4のdegree規定を使う。独自engineのプログラム実行、glyph計測、曲面の三角形化は行わない。

`Model3DReader`はglTF 2.0/GLB 2のscene/node/TRS/mesh/accessor、正規化整数・matrix padding・sparse、PBR material・skin・animation参照を解釈する。必須extensionと未供給bufferはwarningsへ出し、未知JSONもsourceに残す。外部取得は明示providerだけ。`KeynoteSchemaReader`は登録されたschemaの型を検査してNativeValueへ投影し、未知fieldを原wireのまま返す。未知版へ既知schemaの意味を自動推定しない。Keynoteの参照inventoryはIWA headerのobject/data参照を列挙し、本文の任意整数を参照と見なさない。
