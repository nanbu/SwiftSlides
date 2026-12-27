# 作例

## ビジネス資料の作例

```sh
swift run swiftslides sample proposal.pptx
```

2枚の架空の提案資料を生成します。施策の3列レイアウト、図形、矢印、書式付きテキスト、表、ノートを含みます。
作例の正典は[`Sources/SwiftSlidesCLI/main.swift`](https://github.com/nanbu/SwiftSlides/blob/main/Sources/SwiftSlidesCLI/main.swift)です。

## 矢印付きの線

```swift
var slide = Slide()
slide.addLine(from: Point(x: 100, y: 180), to: Point(x: 360, y: 180),
    stroke: Stroke(color: .blue, width: 2, dash: .dash, endArrow: .triangle))
```

線にラベルを置くときは別のテキストボックスを追加します。

## 日本語と欧文のフォント

```swift
let style = TextStyle(
    font: Font(family: "Aptos", size: 20, eastAsianFamily: "Yu Gothic"),
    bold: true, color: .theme(.accent1))
var theme = Theme()
theme.bodyFont.supplementalFamilies["Jpan"] = "Yu Gothic"
var presentation = Presentation(theme: theme)
var slide = Slide()
slide.addText("事業戦略 / Strategy", frame: Rect(x: 40, y: 40, width: 600, height: 80), style: style)
presentation.slides.append(slide)
```

フォントは名前で指定し、閲覧環境のインストール状況で代替されます。
東アジア用の指定と、テーマのscript別指定(Jpanなど)は別です。フォントファイルは埋め込みません。

## リッチな段落

```swift
let paragraph = Paragraph(
    runs: [TextRun("推奨", style: TextStyle(bold: true)), TextRun("：90日間の実証")],
    style: ParagraphStyle(lineSpacing: .percentage(1.2), spaceAfter: .points(8)))
var body = TextBody(paragraphs: [paragraph])
body.insets = Insets(12)
body.verticalAlignment = .center
```

## 文字の一部だけ書式を変える

```swift
try element.editText { text in
    for range in text.ranges(of: "90日間") {
        try text.setStyle(in: range) { $0.bold = true; $0.color = .theme(.accent1) }
    }
    text.replaceText("実証", with: "検証")
}
```

変えたrunだけを書き換えます。同じ段落のほかのrun、変えたrunの未対応の属性、段落の書式は元のまま残ります。

## 文字を変形する・ふりがなと画像の記号を付ける

```swift
var heading = TextBody("架空の創立記念日", style: TextStyle(font: Font(size: 40), bold: true))
heading.warp = TextWarp(.archUp)
slide.addShape(.rectangle, frame: Rect(x: 60, y: 40, width: 600, height: 120), fill: Fill.none, text: heading)

let mark = try Image(contentsOf: URL(filePath: "check.png"))
var list = TextBody(paragraphs: ["申込みを確かめる", "席を用意する"].map {
    Paragraph($0, style: ParagraphStyle(leftMargin: 24, indent: -24, bullet: .image(mark.asset)))
})
list.paragraphs.append(Paragraph(runs: [TextRun("架空町", ruby: Ruby("かくうちょう"))]))
```

変形はPowerPoint形式だけ、ふりがなはODPだけに保存できます。残せない形式へ保存すると、損失として知らせます。

## 図形・画像・表の中身を編集する

```swift
switch element.content {
case .image:
    try element.editImage { $0 = try Image(contentsOf: newImage) }
case .table:
    try element.editTable { table in
        table[0, 0].text = TextBody("更新")
        table[0, 0].borders.bottom = Stroke(color: .black, width: 2)
        table.rows.append(table.columnWidths.map { _ in TableCell() })
        table.rowHeights.append(30)
    }
default:
    break
}
```

`element.text` / `image` / `table`は読み取り専用です。種類の違う編集は`contentMismatch`をthrowし、値を変えません。
結合セルのある表は、セルの内容だけを編集できます。行数・列数・結合の変更は保存時に拒否します。

## 整列と均等配置

```swift
var elements = [
    Element(content: .shape(Shape()), frame: Rect(x: 0, y: 0, width: 120, height: 60)),
    Element(content: .shape(Shape()), frame: Rect(x: 0, y: 0, width: 180, height: 60))
]
let bounds = Rect(x: 40, y: 160, width: 880, height: 160)
Layout.align(&elements, to: .verticalCenter, in: bounds)
try Layout.distribute(&elements, along: .horizontal, in: bounds)
```

Layoutは座標計算です。文字計測やページへの自動流し込みは行いません。

## グラデーション・影・切り抜き

```swift
var slide = Slide(name: "見た目")
slide.addShape(.roundedRectangle, frame: Rect(x: 40, y: 40, width: 240, height: 120),
    fill: .gradient(GradientFill(from: .theme(.accent1), to: .theme(.accent2), angle: 45)))
slide.elements[0].effects = Effects(shadow: Shadow(blurRadius: 6, distance: 3, angle: 45))

var photo = try Image(contentsOf: URL(filePath: "photo.png"))
photo.crop = Insets(top: 0.1, left: 0, bottom: 0.1, right: 0)
photo.mask = .ellipse
slide.addImage(photo, frame: Rect(x: 320, y: 40, width: 120, height: 120), alternativeText: "担当者の写真")
```

切り抜いても、ファイルには元の画像がそのまま入ります。見せたくない部分がある画像は、先に切り抜いてから渡します。

## 図形を結合・分割する

```swift
let plate = slide.addShape(.roundedRectangle, frame: Rect(x: 60, y: 60, width: 200, height: 120), fill: .solid(.theme(.accent1)))
let hole = slide.addShape(.ellipse, frame: Rect(x: 120, y: 80, width: 80, height: 80))
try slide.mergeShapes(ids: [plate, hole], .subtract)
```

`.union`は接合、`.combine`は型抜き/合成、`.intersect`は重なり抽出、`.subtract`は単純型抜き、`.fragment`は切り出しです。最初の図形の書式を引き継ぎ、結果は編集できる自由曲線になります。元の図形へは戻せません。

## 図形どうしを線で結ぶ

```swift
var slide = Slide(name: "流れ")
let plan = slide.addShape("flowChartProcess", frame: Rect(x: 40, y: 40, width: 160, height: 60), text: TextBody("計画"))
let review = slide.addShape("flowChartDecision", frame: Rect(x: 320, y: 160, width: 160, height: 90), text: TextBody("確認"))
try slide.addConnector(from: .edge(.right, of: plan), to: .edge(.top, of: review),
    stroke: Stroke(color: .black, width: 1.5, endArrow: .triangle))
```

接続点の並びを確認していない図形では、`.edge`はthrowします。`.site`で番号を指定してください。図形を動かしても線は自動で動きません。離れた線は、保存結果の警告`connectorDetached`で分かります。

## チャートを作り、値を直す

```swift
var chart = Chart(.column, title: "売上と利益率", categories: ["1Q", "2Q", "3Q", "4Q"])
chart.addSeries(values: [120, 135, 150, 170], name: "売上（百万円）")
chart.addSeries(values: [0.08, 0.09, nil, 0.12], name: "利益率", kind: .line, axis: .secondary)
chart.secondaryValueAxis.numberFormat = "0%"
chart.legend = Chart.Legend(.bottom)

var slide = Slide(name: "業績")
let id = slide.addChart(chart, frame: Rect(x: 60, y: 120, width: 840, height: 360), alternativeText: "四半期ごとの売上と利益率")

var deck = Presentation(slides: [slide])
try deck.editSlide(id: slide.id) { slide in
    try slide.editElement(id: id) { element in
        try element.editChart { $0.series[0].data = .values([125, 140, 158, 181]) }
    }
}
```

値のない点は`nil`で、0とは区別します。円と散布図のように一緒に描けない組合せは、保存のときにthrowします。保存の前に確かめるときは`validate()`と`Chart.Kind.isAuthorable`を使います。既存の資料で系列や分類の数を変えると、埋込ブックを作り直します。ブックにチャートが使わないセルや式があると、消える内容として`lossyWrite`で知らせます。

## 動きと画面切り替えを付ける

```swift
var slide = Slide()
let title = slide.addText("架空の計画", frame: .init(x: 60, y: 60, width: 600, height: 60))
let list = slide.addText("一つめ\n二つめ", frame: .init(x: 60, y: 160, width: 600, height: 160))
slide.transition = .init(.push(from: .right), duration: .milliseconds(600))
slide.addAnimation(.entrance(.fade), to: title, start: .afterPrevious)
slide.addAnimation(.entrance(.wipe(from: .left)), to: list, textBuild: .byParagraph)
```

`Slide.animations`は再生順の一覧です。並べ替え、時間の変更、削除はこの配列を編集します。作れない効果は読むと`.unmodeled`になり、移動と削除だけができます。

要素を消すときは`slide.removeElement(id:)`を使います。その要素を指すアニメーション・コメント・接続も一緒に外れます。

## 音声と動画を埋め込む

```swift
let video = Asset(data: try Data(contentsOf: URL(filePath: "demo.mp4")), contentType: "video/mp4")
var playback = Media.Playback(start: .automatically, volume: 0.6)
playback.trimStart = .seconds(2)
slide.addMedia(.init(video: video, poster: try Image(contentsOf: URL(filePath: "poster.png")), playback: playback),
               frame: .init(x: 60, y: 120, width: 640, height: 360), alternativeText: "操作の実演")
```

表紙は渡したものを使います。動画からは取り出しません。省くと無地の画像を付け、警告`posterSubstituted`で知らせます。

## コメントを付ける

```swift
let author = SlideComment.Author("架空 花子", initials: "花")
let title = slide.addText("架空の計画", frame: .init(x: 60, y: 60, width: 600, height: 60))
let comment = slide.addComment("数字を確かめる", author: author, created: Date(), on: .element(title))
try slide.editComment(id: comment) {
    $0.replies.append(.init("確かめました", author: "架空 太郎", created: Date()))
    $0.isResolved = true
}
let data = try presentation.write(options: .init(commentStyle: .threaded)).data
```

LibreOfficeで読ませるときは`commentStyle: .classic`を指定します。従来形式には返信・解決・要素への固定がないため、使っていれば損失として保存を止めます。

## 数式を入れる

```swift
let formula = try Equation(latex: #"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#)
slide.addEquation(formula, frame: .init(x: 80, y: 200, width: 500, height: 80), style: .init(font: .init(size: 28)))
```

文中に入れるときは、`TextRun(equation:)`を段落に加えます。使える命令は`Equation.supportedLaTeXCommands`にあります。

## 図解を作る・直す

```swift
let flow = ShapeDiagram(.process, nodes: [.init("受付", children: [.init("本人確認")]), .init("審査"), .init("契約")])
try slide.addShapeDiagram(flow, frame: .init(x: 60, y: 180, width: 840, height: 160))
```

ふつうの図形と接続線のグループになるので、どのアプリでも直せます。既存のSmartArtは、`element.editDiagram { $0.nodes[0].text = .init("申込") }`で文字だけを変えられます。

## 3Dモデルを置く

```swift
let model = Model3D(try Asset(contentsOf: URL(filePath: "part.glb")), poster: try Image(contentsOf: URL(filePath: "part.png")),
                    rotation: .init(x: 20, y: 30))
slide.addModel3D(model, frame: .init(x: 280, y: 90, width: 400, height: 360), alternativeText: "部品の外観")
```

`poster`は、モデルを描く前と、3Dモデルを読まないアプリで見える画像です。ライブラリは描かないので、同じ向きの画像を渡します。

## 表の結合と行・列の増減

```swift
var table = Table(rows: [["地域", "売上", ""], ["東", "120", "130"]], columnWidths: [120, 80, 80], rowHeight: 30)
try table.merge(TableRange(rows: 0..<1, columns: 1..<3))
try table.insertRows(at: 2, count: 2)
table[2, 0].text = TextBody("西")
```

加えた行は直前の行の書式を引き継ぎ、文字は空です。結合の途中に加えると、結合が広がります。

## マクロと署名を扱う

```swift
var document = try Presentation(contentsOf: URL(filePath: "report.pptm"))
document.macroProject = nil
_ = try document.write(to: URL(filePath: "report.pptx"), as: .pptx)

var signed = try Presentation(contentsOf: URL(filePath: "signed.pptx"))
if signed.signatureStatus != .unsigned {
    signed.removeSignatures()
    signed.metadata.title = "改訂版"
    _ = try signed.write(to: URL(filePath: "revised.pptx"))
}
```

マクロと署名の中身は確かめません。署名し直す機能はありません。

## 読み取りと一部編集

```swift
let input = URL(filePath: "input.pptx")
var presentation = try Presentation(contentsOf: input)
presentation.slides[0].elements[0].frame?.x = 60
let result = try presentation.write(to: URL(filePath: "output.pptx"))
print(result.warnings)
```

未対応要素は原本で保持されます。

## 損失のある保存を判断する

編集した内容と一緒に、モデルに現れない内容が出力から消えることがあります。既定では保存せず、消えるものをすべて挙げてthrowします。

```swift
do {
    _ = try presentation.write(to: output)
} catch SlideError.lossyWrite(let losses) {
    for loss in losses {
        print(loss.message, loss.location, loss.feature?.rawValue ?? "")
    }
    // 確認したうえで、警告として受け取って保存する。
    let result = try presentation.write(to: output, options: WriteOptions(losses: .report))
    print(result.warnings)
}
```

特定の機能の損失だけを認めるなら`.allow(["IMG-005"])`を使います。まだ保存できない機能を使った文書は、方針にかかわらず`unsafeEdit`で拒否します。

## async/awaitとTaskによる読み取り・保存

```swift
func updateTitle(input: URL, output: URL) async throws -> WriteResult {
    var result = try await Presentation.read(contentsOf: input)
    result.presentation.metadata.title = "更新版"
    return try await result.presentation.write(to: output)
}

let operation = Task {
    try await updateTitle(input: URL(filePath: "input.pptx"),
                          output: URL(filePath: "output.pptx"))
}
let saved = try await operation.value
print(saved.warnings)
```

UI側はoperationを保持し、不要になったら`operation.cancel()`を呼べます。キャンセルは協調的です。`async`の入口だけがキャンセルに応じ、同期の`write`などはキャンセル済みのTaskの中でも最後まで進みます。URL保存は分割書込境界とatomic確定直前に確認し、最後の確認後は成功し得ます。読み取り・エンコードの実処理は`@concurrent`でMainActorから移します。同期initializerと同期APIも利用できます。

## 上限付き一括読取と対応能力

```swift
let urls = [URL(filePath: "first.pptx"), URL(filePath: "second.pptm")]
let results = try await Presentation.readAll(contentsOf: urls,
    options: .init(includesNotes: false), maxConcurrentReads: 2)
for result in results {
    print(result.presentation.plainText, result.preservationSummary.warningCounts)
}
let capabilities = try CodecSet.all.capabilities(for: .pptx)
print(capabilities[.edit], capabilities[.render]) // partial / unsupported
```

結果順は入力順。同時数は正の整数で、ファイルごとのPackageLimitsを適用します。結果全体を保持するため巨大資料のstreaming用途には使いません。能力概要は個別文書の保存可否を保証しません。

## 機能・プロファイル別の能力と診断

```swift
let capabilities = try CodecSet.all.capabilities(for: .pptx)
let font = capabilities.capability(for: "TXT-003", operation: .read,
    profile: .ooxmlTransitional)
print(font.status, font.notes)

let result = try Presentation.read(contentsOf: URL(filePath: "input.pptx"))
for warning in result.warnings {
    print(warning.code.rawValue, warning.stage, warning.action,
          warning.feature?.rawValue as Any, warning.location, warning.count)
}
```

機能IDは機能台帳と共通です。未掲載の機能・操作・プロファイルはunverifiedとし、別の宣言から推測しません。警告は判明した位置だけを返します。種類は`warning.code == .droppedContent`のように比べます。保存結果にも`warnings`があります。

## 個別の形式だけリンクする

```swift
import Foundation
import SlideCore
import SlidePPTX

let codecs = CodecSet([.pptx])
let result = try codecs.read(contentsOf: URL(filePath: "input.pptx"))
let output = try codecs.write(result.presentation)
```


## 原本の参照と保存計画

```swift
var deck = try Presentation(contentsOf: URL(filePath: "input.pptx"))
let inventory = try deck.inspectPreservation()
for reference in inventory.references {
    print(reference.kind, reference.knowledge, reference.sourcePart, reference.location)
}
deck.slides[0].elements[0].frame?.x = 60
let plan = try deck.planWrite()
print(plan.actions, plan.diagnostics, plan.changedExpandedBytes)
if plan.canSave {
    let saved = try deck.write(to: URL(filePath: "output.pptx"), using: plan)
    print(saved.warnings)
}
```

inventoryは原本のXML/relationshipを検査します。保存計画は現在モデルを事前エンコードします。計画後にモデル・原本snapshot・optionsを変更するとstalePlanで拒否するので再計画してください。元URLの外部変更を監視する契約ではありません。canSaveは実アプリ互換性や全CRC確認の証明ではありません。

## 明示的な複製と別資料からの取り込み

```swift
var deck = try Presentation(contentsOf: URL(filePath: "template.pptx"))
let copiedID = try deck.duplicateSlide(id: deck.slides[0].id)
print(copiedID)

let source = try Presentation(contentsOf: URL(filePath: "source.pptx"))
var imported = Presentation(size: source.size)
try imported.importSlide(id: source.slides[0].id, from: source)
let saved = try imported.write(to: URL(filePath: "imported.pptx"))
print(saved.warnings)
```

元のslide値をそのままappendすると重複IDとして拒否されます。明示複製ではnotes/chartと埋込Workbookを独立partへ複製し、同原本の画像・layout/master/themeを共有します。取り込みは同寸法・同OOXMLプロファイルのPPTXに限定します。自己リンクは自動的に新しいslideへ向け、別slideリンクには`SlideImportOptions(slideLinks: [sourceID: destinationID])`を指定してください。未知参照・独自table style・異なるnotes masterの併存・マクロの別文書取り込みは拒否します。

## 形式を変えて保存する

```swift
let result = try await Presentation.convert(URL(filePath: "plan.pptx"), to: URL(filePath: "plan.odp"), as: .odp, writeOptions: .init(losses: .report))
for warning in result.warnings { print(warning.feature?.rawValue ?? "-", warning.message) }
```

既定の`.reject`では、失う内容が一つでもあると`SlideError.lossyWrite`を投げ、ファイルを作りません。認める内容が決まっているときは`.allow(["ANI-005"])`のように機能番号を渡します。

読んだ文書を直してから変えるときは、`try presentation.write(to: url, as: .odp)`を使います。

Keynoteで使うときは、交換用の形式（`.keyx`）に書き出します。Mac版ではKeynote 16以降で開けます。画面切り替え・アニメーション・コメントは残りません。音声と動画は、クリックを待たず、スライドを開くと再生が始まります。見た目は元の資料と細部まで同じではないので、書き出した後に確かめてください。

```swift
let result = try presentation.write(to: URL(filePath: "plan.keyx"), as: .keyx, options: .init(losses: .report))
for warning in result.warnings { print(warning.feature?.rawValue ?? "-", warning.message) }
```

## ODPの編集と書式索引

```swift
import SlideCore
import SlideODP

let codecs = CodecSet([.odp])
let data = try Data(contentsOf: input)
let result = try codecs.read(data)
let index = try ODPStyleIndex(data: data)
let style = try index.resolve(name: "NamedStyle", family: "graphic")
print(style.properties, style.origins, style.unresolved)
```

ODPのモデルはautomatic style自身の直接propertyを投影し、named parent/master継承は索引から別に照会します。未解決styleと未知要素は診断を確認してください。編集と保存の方法はPPTXと同じで、変えた部分だけを書き換えます。別の形式への保存は`as:`で指定したときだけ行います。

## 一枚ずつ読む

```swift
let reader = try await CodecSet.all.slideReader(contentsOf: input)
let first = try await reader.slide(id: reader.slideDescriptors[0].id)
print(first.slide.plainText)

for try await item in try reader.slides(selection: .all) {
    print(item.slide.id, item.slide.plainText, item.warnings)
}
```

PPTXは要求した本文だけ解析します。ODPは開くときに単一XMLを走査しページと書式索引を保持します。未ロードのスライドを削除扱いにしないよう、readerの結果は部分Presentationにしません。

## エンコード済Dataをatomic保存する

```swift
let encoded = try presentation.write()
try FileTarget(output).write(encoded.data)
```

通常のURL保存とSavePlan保存もFileTargetを使用します。64KiBずつ一時fileへ書き、確定前の失敗・キャンセルでは保存先を保持します。エンコード済Dataのメモリは必要で、StreamingWriterは未提供です。


## IDを指定した編集と取り消し

```swift
var deck = try Presentation(contentsOf: URL(filePath: "input.pptx"))
let slideID = deck.slides[0].id
let elementID = deck.slides[0].elements[0].id
try deck.editSlide(id: slideID) { slide in
    try slide.editElement(id: elementID) { element in
        element.frame?.x = 60
    }
}
```

グループのchildrenもIDで検索します。対象不在・重複ID・対象のID変更・クロージャーの失敗では変更を反映しません。モデルの編集だけでは元形式の保存可否は保証しません。

## スライドを探す・移す・消す

```swift
var deck = try Presentation(contentsOf: URL(filePath: "input.pptx"))
let ids = deck.slides.map(\.id)
print(deck.slide(id: ids[0])?.name ?? "")
try deck.moveSlide(id: ids[1], to: 0)
try deck.removeSlide(id: ids[0])
```

`moveSlide`の`to:`は、移した後の位置です。`removeSlide`は、ほかのスライドから消すスライドへのリンクも取り除きます。カスタムスライドショーなど、モデルに現れない参照が残る場合は、保存で拒否します。要素は`Slide.element(id:)`で探せます。グループの中も対象です。

## 文書情報を書く

```swift
var deck = try Presentation(contentsOf: URL(filePath: "input.pptx"))
deck.metadata.lastModifiedBy = "編集部"
deck.metadata.modified = Date()
try deck.write(to: URL(filePath: "output.pptx"))
```

日時や名前は自動では入りません。ODPには分類・状態・版・識別子の置き場所がなく、指定すると`MTA-001`の損失になります。

## セクション・発表・印刷・独自のプロパティ

```swift
try presentation.addSection("導入", startingAt: presentation.slides[0].id)
presentation.showSettings = SlideShowSettings(mode: .kiosk())
presentation.printSettings = PrintSettings(colorMode: .grayscale)
presentation.metadata.customProperties = [
    CustomProperty(name: "案件番号", value: .integer(1024)), CustomProperty(name: "確認済み", value: .bool(true))
]
```

スライドを移すと、セクションの所属も合わせて変わります。

## 複数の編集を検査してから確定する

```swift
let checked = try deck.transaction { candidate in
    candidate.metadata.title = "更新版"
    try candidate.editSlide(id: slideID) { slide in
        try slide.editElement(id: elementID) { $0.frame?.y = 45 }
    }
}
print(checked.warnings)
try FileTarget(URL(filePath: "output.pptx")).write(checked.data)
```

transactionは現在の元形式のwriterを使い、成功時だけdeckへ反映します。既定では損失のある書き換えも拒否します。失敗時は文書と原本を維持し、ファイル保存はしません。損失を認める場合は`options: .init(losses: .report)`を明示し、返されたwarningsを確認します。事前エンコードが必要な同期APIです。

## 形式指定・登録照会・非同期の計画エンコード

```swift
let codecs = CodecSet([.pptx, .pptm])
print(codecs.formats, codecs.contains(.odp))
let selected = try codecs.codec(for: .pptx)
print(selected.format)
let opened = try await codecs.read(bytes, format: .pptx)
let summary = try await codecs.inspect(bytes, format: .pptx)
let reader = try await codecs.slideReader(bytes, format: .pptx)
let plan = try await codecs.planWrite(opened.presentation)
let encoded = try await codecs.write(opened.presentation, using: plan)
print(summary.slideCount, reader.slideDescriptors, encoded.warnings)
```

umbrellaのread/inspectにも同じ`format:`があります。同期コードではcodecsを省略した`SlideReader(data: bytes)` / `SlideReader(contentsOf: input)`も利用できます。readは内容判定、writeは明示形式→元形式→PPTXで選び、認識できる保存先拡張子との不一致を拒否します。


## 単位付き間隔とフィールドの評価

```swift
let inherited = ParagraphStyle(lineSpacing: .points(18), spaceBefore: .percentage(0.5))
let direct = ParagraphStyle(lineSpacing: .percentage(1.2))
let spacing = inherited.overlaying(direct).lineSpacing
// percentage(1.2)。割合の測定・配置はレンダラーが行う。
let field = TextField(.slideNumber, cachedText: "1")
let context = TextFieldContext(slideNumber: 2, date: Date(timeIntervalSince1970: 0),
                              localeIdentifier: "en_US_POSIX", timeZoneIdentifier: "UTC")
let evaluated = TextFieldEvaluator.evaluate(field, context: context)
// evaluated.textとdiagnosticsを使う。モデル・原本は変更しない。
```

## 色とテーマ

```swift
let tint = Color.theme(.accent1).lightened(by: 0.4)
let shade = Color.theme(.accent1).darkened(by: 0.25)
let translucent = Color.black.opacity(0.5)
let resolution = ColorResolver.resolve(translucent, theme: presentation.theme.colors.bySchemeName)
// 解決できない変換があればcolor=nilと診断。
```

## レイアウトを使ってスライドを加える

```swift
var deck = Presentation()
deck.theme.colors.accent1 = .rgb("1779C4")
try deck.addSlide(layout: .title) { slide in
    try slide.setText("2027年度の計画", in: .title)
    try slide.setText("経営企画部", in: .subtitle)
}
try deck.addSlide(layout: .titleAndContent) { slide in
    try slide.setText("要点", in: .title)
    try slide.setText("売上を伸ばす\n費用を抑える", in: .content)
}
```

枠の位置と書式はレイアウトから決まります。`setContent(_:in:)`で画像・表・チャートも入れられます。使わなかった日付・フッター・番号の枠は残りません。

## 既存の資料をひな型にする

```swift
var deck = try Presentation(contentsOf: URL(filePath: "template.pptx"))
deck.slides.removeAll()
try deck.addSlide(layout: .named("表紙")) { try $0.setText("架空の提案", in: .title) }
try deck.editLayout(.named("本文")) { $0.background = .solid(.theme(.background2)) }
let result = try deck.write()
```

テーマ・マスター・ほかのレイアウトは元のまま残ります。取り除いたスライドのパーツは参照を外して残し、警告`orphanedParts`で知らせます。

### マスターを加える・取り除く

```swift
var theme = Theme()
theme.name = "架空の第二ブランド"
theme.colors.accent1 = .rgb("336699")
deck.addMaster(theme: theme)
let cover = deck.masters.last!.layouts[0]
try deck.addSlide(layout: .id(cover.id)) { try $0.setText("別の配色の表紙", in: .title) }
```

`removeMaster(id:)`は、使っているスライドがあると拒否します。先に`changeLayout(ofSlide:to:)`で移します。

### テンプレートとスライドショー

```swift
var proposal = try Presentation(contentsOf: URL(filePath: "template.potx"))
try proposal.write(to: URL(filePath: "proposal.pptx"), as: .pptx)
try proposal.write(to: URL(filePath: "show.ppsx"), as: .ppsx)
```

形式を省くと、読んだ種類のまま保存します。

## マスターとレイアウトを読む

```swift
for master in presentation.masters {
    print(master.name, master.theme.name, master.layouts.map(\.name))
}
let slide = presentation.slides[0]
let layout = presentation.masters.flatMap(\.layouts).first { $0.id == slide.layoutID }
print(layout?.elements.compactMap(\.placeholder) ?? [])
```

elementsはマスター・レイアウトの直接値です。スライドへ自動で追加しません。スライドの要素が継承した位置と書式は`resolveElement(id:onSlide:)`で調べます。

## 元形式だけにある詳細な値と原本のXML

```swift
let slide = presentation.slides[0], element = slide.elements[0]
if let details = try presentation.nativeDetails(ofElement: element.id, onSlide: slide.id) {
    print(details.customGeometry as Any, details.effects as Any, details.scene3D as Any)
}
if let source = try presentation.sourceXML(ofElement: element.id, onSlide: slide.id) {
    print(source.qualifiedName, source.attributes)
}
```

呼ばれたときに、原本のそのスライドだけを読み直します。モデルを変更した後も、返すのは原本の値です。新しく作った要素では`nil`です。


## 読み取り値をJSONで確認する

```sh
swift run swiftslides read-json source.pptx > reading.json
swift run swiftslides details-json source.pptx > details.json
```

スライド・要素の直接値、マスター、診断を取得します。PPTX/PPTM/ODP/Keynoteの共通モデルの確認用で、原本パッケージ全体のJSON化ではありません。元形式だけにある詳細な値は`details-json`に出ます。読み取り値を編集して保存できるとは限りません。

## Keynoteと暗号文書を読む

```swift
import SlideDecrypt // SwiftSlidesも再export。復号が不要ならimport SwiftSlides。
let result = try await Presentation.read(contentsOf: input, password: password)
print(result.presentation.slides.count, result.warnings)
let protection = Decryption.capabilities(for: .keynote)
// 復号snapshotのPPTX保存は平文。再暗号化しない。
```

Keynoteの未知objectも読む場合:

```swift
let inventory = try presentation.readKeynoteObjects()
for object in inventory.objects {
    print(object.id, object.type, object.objectReferences, object.dataReferences)
}
print(inventory.dataReferences, inventory.warnings)
```

PPTXの実効継承を限定解決する場合:

```swift
let slide = presentation.slides[0]
let resolved = try presentation.resolveElement(id: slide.elements[0].id, onSlide: slide.id)
print(resolved.element, resolved.origins, resolved.diagnostics)
```

原本の数式・3D・独自拡張等のXMLは`readSourceXML(at:)`、Keynoteの未知messageはinventoryのfields/rawDataで取得する。構造を取得できることと意味・外観を再現できることは異なる。`.key`への保存は拒否する。

PPTXのOMML数式と図形の直接3D属性を読む場合:

```swift
let slide = presentation.slides[0]
for element in slide.elements {
    for paragraph in element.text?.paragraphs ?? [] {
        for run in paragraph.runs {
            if let equation = run.equation {
                // 作り直せる数式では、括弧や記号を補った文字。
                print(equation.lexicalText)
            }
        }
    }
    print(element.scene3D?.camera as Any, element.shape3D?.depth as Any)
    let details = try presentation.nativeDetails(ofElement: element.id, onSlide: slide.id)
    print(details?.shape3D?.extrusionHeight as Any) // pt。省略はnil。
}
```

数式の構造（分数・添字・行列など）は`NativeDetails.TextRun.equation`の`root`にある。数式に触れない編集は、数式を元のまま残して保存する。位置や表幅の変更では原本を保持する。計算・描画は提供しない。実効値はresolveElementで解決する。

ODPの埋込数式・高度図形を読む場合:

```swift
let odp = try Presentation(contentsOf: URL(fileURLWithPath: "fictional.odp"))
let details = try odp.nativeDetails(ofSlide: odp.slides[0].id)
for element in details?.elements ?? [] {
    if let equation = element.equation {
        print(equation.dialect, equation.root.children, equation.lexicalText)
    }
    if let geometry = element.enhancedGeometry {
        print(geometry.viewBox as Any, geometry.modifiers as Any)
        for command in geometry.path ?? [] {
            print(command.kind, command.arguments) // 独自座標領域。guide/modifierは参照のまま。
        }
    }
}
```

段落内のMathMLは`NativeDetails.TextRun.equation`を参照する。annotationは原本に残し、字句連結には含めない。未知pathはnilと診断を返す。geometryのguideはGeometryEvaluatorで評価できる。数式の計算は提供しない。

## 読取cacheの予算と並列選択

```swift
let reader = try SlideReader(contentsOf: input, codecs: .all, access: .fileBacked(cacheBudget: .init(totalBytes: 8 << 20)))
let slides = try await reader.readSlides(selection: .all, maxConcurrentReads: 2)
print(slides.map(\.slide.id), reader.cacheStatistics as Any)
```

指定順を保ち、失敗時は残りの処理をキャンセルする。予算は圧縮bytesと展開索引の保持量であり、返却モデル・XML解析中の一時領域・プロセスRSSの上限ではない。ODPはページのXML範囲、KeynoteはIWA objectの位置を索引化する。file-backed Keynote directoryは原本の変更を検出すると拒否する。Flat ODPは通常の`Presentation(contentsOf:)`またはData入力で読める。

## Workbook参照・guide・3D資源

```swift
let workbook = try WorkbookDataReader.readXLSX(workbookBytes)
let values = try workbook.resolve("Sales", sheet: "Sheet1") // 名前付き範囲
print(values.points, values.ranges as Any)
let formula = try WorkbookFormulaResolver.translate("A1+$B$2", from: "C1", to: "C2")

let details = try presentation.nativeDetails(ofElement: element.id, onSlide: slide.id)
if let geometry = details?.customGeometry {
    let result = try GeometryEvaluator.evaluate(geometry, width: 200, height: 100)
    print(result.guides, result.paths) // 図形固有の座標・正確な楕円弧
}
if let reference = details?.model3D {
    let model = try presentation.readModel3D(reference)
    print(model.nodes, try model.materials, model.warnings)
    if !model.accessors.isEmpty { print(try model.values(forAccessor: 0)) }
}
```

Workbookは保存値を読む。名前付き範囲、union/intersection、3D sheet range、共有数式の参照移動を解釈し、式の再計算は行わない。glTF/GLBは標準scene/TRS・accessor・PBR材質・skin・animation指示を読む。未知extensionは原本と診断に保持する。外部bufferは明示providerから供給し、暗黙のネットワーク取得は行わない。描画・再生は含まない。

ODPの2D transformは既定radian、明示deg/rad/gradを優先する。古いODF仕様のdegree運用を読む場合は`ReadOptions.odfTransformAngleUnit = .degrees`を指定する。3D transformの角度はdegree。独自geometry engineは`ReadOptions.geometryProvider`から確認済みの解釈を供給し、未供給なら原本と診断を返す。

## 保存計画を使う場面

通常の保存はwriteだけで完結します。planWriteは、保存確認画面で変更・保持・削除パーツと警告を表示する場合の任意の入口です。
PowerPoint形式に必須ではなく、軽量な事前検査でもありません。計画作成時に出力をエンコードし、計画保持中はそのDataも保持します。
確認後のwrite(using:)では出力を再利用し、モデル等が変わっていればstalePlanで拒否します。ディスク容量や書込権限は保存時の検査になります。
