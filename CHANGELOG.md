# Changelog

SemVerに従う。1.0未満の版では、API変更をminorで示した。バージョン定数・README・この台帳を同時に更新する。

## [1.0.0] — 2026-12-27

最初の安定版。1.xの間は、[安定API](docs/api-stability.md)のソース互換を保つ。

### 追加

- PowerPointのテンプレート（`.potx`）とスライドショー（`.ppsx`）を読み書きできる。種類だけを変える保存は、ほかの内容を変えない。
- 独自のプロパティを`Metadata.customProperties`で読み書きできる。
- セクションを`Presentation.sections`で読み書きでき、`addSection(_:startingAt:)`で作れる。
- 発表の設定を`Presentation.showSettings`、印刷の設定を`Presentation.printSettings`で読み書きできる。ODPには、発表の設定の一部を保存する。
- 文字の列の変形（ワードアート風）を`TextBody.warp`で読み書きできる。PPTXだけに保存する。
- 画像の箇条書き記号を`Bullet.image`で読み書きできる。
- ふりがなを`TextRun.ruby`で読み書きできる。ODPだけに保存する。PPTXにはふりがなの仕組みがない。
- マスターを`addMaster(theme:name:)`で加え、`removeMaster(id:)`で取り除ける。並べ替えも保存できる。
- 図形を`Slide.mergeShapes(ids:_:)`で結合・分割できる。接合・型抜き/合成・重なり抽出・単純型抜き・切り出しに対応する。

### 動作の変更

- `PresentationFormat`に`.potx`と`.ppsx`が加わった。すべてのcaseを並べた`switch`には、追加か`default`が要る。
- `Bullet`に`.image`が加わった。

### 修正

- まだ保存していないレイアウトを使うスライドを複製すると、マスターの一覧に載らないレイアウトが余分にできた。

## [0.11.0] — 2026-12-26

1.0の前に、公開APIの名前と範囲をそろえた。互換性を壊す変更を含む。書き換え方は[移行](docs/api-migration.md)にある。読み書きの動作と、出力されるファイルは変えていない。

### 破壊的変更

- 警告の型を`SlideDiagnostic`だけにした。`SlideWarning`と`diagnostic(stage:)`を無くし、読み書きの結果のプロパティ名は`warnings`にそろえた。種類は`.droppedContent`のように書ける。
- `SlideError`のcaseの名前と引数ラベルをそろえた。
- 選択読取でファイルを開く入口を`contentsOf:`の一つにし、読み方を`access:`で選ぶ。
- `resolveElement(slideID:elementID:)`を`resolveElement(id:onSlide:)`にした。
- `Stroke.Dash`の略語を`longDash`・`systemDash`などに改めた。`rawValue`とJSONは変えていない。
- `CapabilityEvidence`と`FeatureCapability.evidence`を公開APIから外した。

### 追加

- 1.0の後に守る範囲を[安定性](docs/api-stability.md)に定め、対象外の宣言を`docs/detail-api.json`に挙げた。
- 安定APIのすべての宣言に説明を付けた。APIリファレンスとXcodeのクイックヘルプで、単位・範囲・nilの意味を確かめられる。

## [0.10.0] — 2026-12-26

公開済みの宣言は変えていない。動作の変更は、次の節にまとめた。

### 動作の変更

- 同期の読み書きと編集は、キャンセル済みのTaskの中でも最後まで進む。0.9.1までは`CancellationError`になり、画面を閉じるときの保存などが失われることがあった。キャンセルに応じるのは`async`の入口だけになる。`transaction`などを途中で止めるには、クロージャーの中で`Task.checkCancellation()`を呼ぶ。
- `editSlide(id:_:)`は、対象ではないスライドの中の要素IDを検査しない。文書全体の検査は、これまでどおり保存と`transaction`が行う。
- ODPの`creator`は`meta:initial-creator`だけに書く。`dc:creator`は、新しい`lastModifiedBy`に対応する。ODPから作成者の名前を消すには、両方をnilにする。
- `Metadata`の`category`・`contentStatus`・`version`・`identifier`と、整数ではない`revision`は、ODPへ変換すると`MTA-001`の損失になる。0.9.1までは、これらを知らせずに落としていた。既定の`losses: .reject`では、変換が止まる。
- 日時や最終更新者だけを持つ文書も、Keynoteの交換形式への書き出しで`MTA-001`の損失になる。
- ほかのスライドへのリンクを外してから元のスライドを消すと、PPTXで保存できる。0.9.1までは、リンクを外しても拒否していた。

### 追加

- `SlideError`が`LocalizedError`に準拠し、`localizedDescription`に説明文が出る。
- `Presentation`が`Equatable`に、`Color`・`Rect`・`Slide`などの値型が`Hashable`に、`PresentationFormat`が`CaseIterable`に準拠する。
- `Presentation.slide(id:)`・`moveSlide(id:to:)`・`removeSlide(id:)`と`Slide.element(id:)`。`removeSlide`は、ほかのスライドからのリンクも取り除く。
- 要素を加えるすべての関数が、`name:`と`alternativeText:`を受け取る。
- 同じ高さの行で表を作る`Table(rows:columnWidths:rowHeight:style:)`と、文字列リテラルの`TableCell`。
- `Metadata`に、最終更新者・作成日時・更新日時・印刷日時・改訂番号・言語・分類・状態・版・識別子を加えた。

### 改善

- IDを指定した編集を速くした。100枚×50要素の全要素を一つずつ変える時間は、Mac Studioで5,980ミリ秒から116ミリ秒になった（[測定](docs/performance.md)）。
- 文書情報の保存は、変えた項目だけを書き換える。

## [0.9.1] — 2026-12-26

APIの変更はない。

- Keynoteの`.key`を読むとき、音声と動画の始まりの位置・音量・繰り返し・始め方・スライドをまたぐ再生と、動画の表紙を取り込む。0.9.0までは既定の値になり、変換しても知らせがなかった。
- 往復する繰り返し、末尾の切り出しの有無、再生までの待ち時間など、読めない指定は`MED-003`と`MED-004`の警告で知らせる。
- 音声と動画の再生を始めるビルドは、`Slide.animations`に出さない。直前の動作に続くものだけが、PPTXと同じ位置の項目になる。
- 読み取った`.key`では、音声と動画の終わりの位置を毎回知らせる。素材の長さが記録されておらず、切り出しがあるかを判定できないため。ほかの形式へ変換すると`MED-003`の損失に数える。
- PPTXへの変換で、直前の動きを変換できない音声と動画は、スライドを開くと始まることを`MED-004`の損失として返す。次のスライドへ続く動画は、PPTXに書けないため損失として返す。

## [0.9.0] — 2026-12-26

作成・編集APIの段階8。APIは0.8.0への追加だけ。`PresentationFormat`に`.keyx`が増えたため、`default`なしの`switch`には分岐が要る。

- `write(as: .keyx)`で、Keynoteの交換用の形式（Keynote Interchange Format 1.0）へ書き出せる。文字・図形・画像・表・チャート・音声と動画・ノート・レイアウトに対応する。読み取りには対応しない。
- 公開のJSONスキーマに適合し、Appleのライブラリ`creator-studio-doc-format` 0.1.0の検証に合格することを確かめた。Keynote 16.0で、作例が開いて表示されることを確かめた。グラフは、題名・軸・凡例を含めて元の枠に収まる。音声と動画は、クリックを待たず、スライドを開くと再生が始まる。
- 画面切り替え・アニメーション・コメントなど、書式に置き場所のない内容は、機能番号付きの一覧で返す。
- PPTXのセクションとカスタムスライドショー、PPTXとODPのスライドショーの設定（繰り返し・自動実行・範囲）がほかの形式への変換で残らないことを、損失として報告する。0.8.0では何も報告していなかった。
- `Slide.addModel3D`で書いた3DモデルがPowerPoint for Macで表示され、回転がx・y・zの順になることを確かめた。
- `scripts/verify-keyx.py`で、`.keyx`のパッケージをSwiftSlidesを使わずに検査できる。

## [0.8.0] — 2026-12-26

作成・編集APIの段階7。0.7.0への追加だけで、既存のAPIは変えていない。

- `write(as: .odp)`で、ODPを新しく作れる。文字・図形・画像・表・チャート・数式・音声と動画・コメント・画面切り替え・ノートに対応する。
- 読んだODPを編集して保存できる。変えた部分だけを書き換え、ほかのパーツと、解釈していない属性・要素はそのまま残す。変えていないODPは元のbytesのまま返す。
- `Presentation.convert(_:to:as:)`と`CodecSet.convert`で、PPTX・ODP・Keynote・旧PPT・旧Keynote・SXIを、PPTX・PPTM・ODPへ変換できる。変換先で表せない内容は機能番号付きの一覧で返し、既定ではエラーにして保存しない。
- ODPの読み取りで、マスターの書式の継承、枠の種類、画像の切り抜きと調整、縦書き、要素のリンクなどを読む範囲を広げた。
- LibreOfficeが保存したODPの一部が開けない不具合を直した。
- 回転したODPの図形の向きが逆になる不具合を直した。`Element.rotation`は、ほかの形式と同じ時計回りの度で返る。
- 署名付きのODPで`signatureStatus`を返す。編集して保存する前に`removeSignatures()`が要る。
- Keynoteの、見えない線の指定を線なしとして読む。これまでは黒い線として返していた。
- `planWrite`が、ODPでも書き換えるパーツの一覧を返す。

## [0.7.0] — 2026-12-26

作成・編集APIの段階6。0.6.0への追加だけで、既存のAPIは変えていない。

- `Slide.addComment`と`Slide.editComment`で、コメント・返信・解決・固定先（スライド、要素、文字の範囲）を作成・変更・削除できる。既定は新しい形式で、`WriteOptions.commentStyle`に`.classic`を渡すと従来形式で書く。すでにコメントを持つスライドでは、元の形式を保つ。
- `Slide.addEquation`と`TextRun.equation`で、数式を`MathExpression`かLaTeXの一部から作れる。作れる命令は`Equation.supportedLaTeXCommands`で分かり、対応しない命令は位置を付けて拒否する。
- `Element.editDiagram`で、既存のSmartArtの文字を変えられる。データと、保存済みの表示用の図形を一緒に直す。
- `Slide.addShapeDiagram`で、手順・循環・階層・一覧の図解を、ふつうの図形と接続線のグループとして作れる。
- `Element.shape3D`と`scene3D`（厚み・面取り・素材・見る向き・照明）、要素のリンク、装飾の指定を保存できる。
- `Slide.addModel3D`でGLBの3Dモデルを埋め込み、枠・向き・代わりの画像を変えられる。読み取りも`.model3D`で返す。0.6.0では`.opaque`だった。
- スライドへのリンクを相対パスで書く。これまでの書き方は、LibreOfficeが外部のURLとして読んでいた。
- 読んだ数式の`lexicalText`が、作り直せる数式では括弧や記号も含むようになった。`expression`が`nil`だった数式の一部を読めるようにした。
- 表示用の図形への参照がスライド側だけにあるSmartArtでも、保存済みの図形を読む。

## [0.6.0] — 2026-12-25

作成・編集APIの段階5。0.5.0への追加だけで、既存のAPIは変えていない。

- `Slide.transition`を作成・変更・削除して保存できる。カット、フェード、ディゾルブ、プッシュ、ワイプ、カバー、アンカバー、モーフと、長さ・自動で進む時間・音（WAV）に対応する。
- `Slide.addAnimation`と`Slide.animations`の編集を保存できる。開始・終了の6種、強調6種、動きの経路、段落・単語・文字ごと、チャートの系列・分類ごと、クリック・同時・後・要素のクリックに対応する。
- 書いた効果と同じ形の効果を、読み取りでも型付きの値で返す。違いのある効果は`.unmodeled`のまま、順番の移動と削除ができる。
- `Slide.addMedia`で音声と動画を埋め込み、`Element.editMedia`で始め方・音量・繰り返し・トリミング・フェード・しおりを変えられる。表紙を省くと無地の画像を付け、警告`posterSubstituted`で知らせる。
- `Slide.removeElement(id:)`で、要素と、それを指すアニメーション・コメント・接続を一緒に取り除ける。
- 互換用の包みに入った画面切り替えを読めるようにした。LibreOfficeが書いた長さ付きの切り替えも読める。
- 動画を持つスライドを、要素の削除と複製の対象にした。
- 警告の種類を`switch`で網羅している場合は、`posterSubstituted`の追加が必要になる。

## [0.5.0] — 2026-12-25

作成・編集APIの段階4。0.4.0への追加だけで、既存のAPIは変えていない。

- 新しい文書が標準の6レイアウトを持つ。`Presentation.addSlide(layout:)`と、`Slide.setText(_:in:)`・`setContent(_:in:)`で、枠に文字・画像・表・チャートを入れられる。位置と書式はレイアウトから継承する。
- テーマの色・フォント・名前、マスターとレイアウトの名前・背景・要素・段落レベルごとの書式を保存できる。レイアウトの追加・並べ替え・削除もできる。
- `changeLayout(ofSlide:to:)`でスライドのレイアウトを切り替えられる。移せない要素は、いまの見た目のまま普通の図形になる。
- `TextBody.levelStyles`と`Slide.showsMasterShapes`を加え、保存できる。
- Strictの文書へスライドとノートを加えられる。
- 既存の資料のスライドをすべて入れ替えて、ひな型として使える。スライドを増減すると、セクションの一覧も合わせて直す。
- 代替画像のないSVGを持つ資料を開けるようにした。
- 本文以外の内容の枠（内容・字幕・画像など）の継承を、マスターの本文から計算するように`resolveElement`を直した。
- 取り込んだマスターとレイアウトの番号が、元の番号と重ならないようにした。

## [0.4.0] — 2026-12-25

作成・編集APIの段階3。0.3.0への追加だけで、既存のAPIは変えていない。

- `Slide.addChart`で、縦棒・横棒・折れ線・面・円・ドーナツ・散布図・バブル・レーダー・株価と、組合せ・副軸のチャートを作れる。表示用の値と同じ値の埋込ブックを一緒に書く。
- `Element.editChart`の変更を保存できる。値・系列名・分類だけの変更では、埋込ブックの該当するセルだけを直す。ブックを作り直して消える内容は、損失`CHT-005`として返す。
- 点別の書式・近似曲線・誤差範囲と、題名・軸・凡例・ラベルの文字書式を読み取り、保存できる。
- 外部ブックを参照するチャートは、`Chart.embedData()`で値を埋め込むとデータを変えられる。
- 系列を`c:order`の順で返す。題名の複数の段落は改行でつなぐ。
- 作れる種類は`Chart.Kind.isAuthorable`で分かる。読んだ立体のチャートは、種類を変えない編集だけを保存できる。

## [0.3.0] — 2026-12-24

作成・編集APIの段階2。0.2.0への追加だけで、既存のAPIは変えていない。

- グラデーション・模様・画像の塗りを、図形・グループ・文字・セル・背景で保存できる。線と文字の輪郭にはグラデーションと模様を使える。
- 影・光彩・反射・ぼかしを図形と文字で保存できる。型で表せない効果は残し、消える編集は損失`PNT-009`として返す。
- 画像の切り抜き・形・補正と、`Image(svg:fallback:)`を保存できる。同じbytesの新しい画像は一つのパーツにまとめる。
- 自由曲線`ShapePath`を保存できる。
- `Slide.addConnector`で図形どうしを結べる。端点が図形から離れた接続線は、警告`connectorDetached`で知らせる。
- 表の結合を保存できる。`Table`に`insertRows` / `deleteRows` / `insertColumns` / `deleteColumns`を加えた。
- `Presentation.macroProject`でマクロの追加・移動・除去ができる。PPTXとPPTMの間で形式を変えて保存できる。
- `Presentation.signatureStatus`と`removeSignatures()`を加えた。署名を取り除いた文書は編集して保存できる。
- 揃え位置だけを持つ影と、標準の向きの反射は、読み取りで`hasUnmodeledEffects`にしない。
- スライドや画像を加えたとき、既存スライドの関連を重複して書かない。グループの外へ移した要素は図形番号を保つ。
- 警告の種類を`switch`で網羅している場合は、`connectorDetached`の追加が必要になる。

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
