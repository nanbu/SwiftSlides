# 作成・編集APIの設計

状態: **段階8（0.9.0）まで実装済み**。1.0で加えたAPI（ファイルの種類・文書の設定・マスターの増減・文字の変形・ふりがな・画像の記号・図形の結合）は[実装仕様](implementation-spec.md)の「1.0で加える契約」が正典。0.1.0で読み取り専用または保存拒否になっている機能を、作成・編集できるようにするAPIの正典。ここに書いた宣言は目標の形で、一部はまだ使えないか、使うと保存が`unsafeEdit`になる。0.9.0で動く範囲と現行の契約は[実装仕様](implementation-spec.md)、対応の現状は[README](../README.md)を参照する。

[API将来設計](api-design.md)と食い違う点は本書を優先する。実装した段階で、該当する節を実装仕様へ移す。

コードブロックのうち`// 宣言`と`// 例`で始まるものは、`python3 scripts/check-authoring-api.py`が抜き出して型検査する。関数の本体は省略している。

## 1. 共通の決まり

SwiftSheetsの公開APIの規則（仕様B.53、B.56、B.62〜B.69、B.72、B.95）を、スライドに合わせて使う。

| 番号 | 決まり | 理由・SwiftSheetsでの対応 |
|---|---|---|
| R1 | 読み取りと作成で同じ型を使う。書き込み専用の型を作らない | 読んだチャートを直して保存できる。`Chart` / `Shape`（B.72、B.75） |
| R2 | 触っていない内容は元のXMLとbytesのまま保存する。変えた要素だけを書き直す | B.72の「一致すれば元のbytes、違えば作り直し」 |
| R3 | モデルの値に原本XMLを入れない。原本は`Presentation`の内部に保持し、読むときは専用メソッドを使う | 値と`rawXML`が食い違ったとき、どちらを保存するかが決まらないため（B.46） |
| R4 | `nil`は「指定なし（継承）」。明示的な「なし」は`.none`で表す | スライドはテーマとレイアウトから値を継承する |
| R5 | 種類が今後増える値は、`static`メンバーを持つ`struct`にする。仕様で閉じた選択肢だけを`enum`にする | `Chart.Kind`（B.69）。未知の値も同じ型で保持できる |
| R6 | 長さはpt、角度は時計回りの度、割合は0〜1、時間は`Duration` | 現行の単位を維持し、ミリ秒の整数だけを置き換える |
| R7 | 追加は`add…`でIDを返す。編集は`edit…`、書式は`setStyle`、削除は`remove…`。行と列だけは`insertRows` / `deleteRows` | B.53、B.63。同じ操作に同じ動詞とラベルを使う |
| R8 | 配置は`frame:`、対象は`id:`、挿入位置は0起点の`at:` | 現行の共通規約 |
| R9 | `Bool`は断定で読める名前にする（`isReversed`、`showsHeaderRow`） | B.64 |
| R10 | 表せない組合せは、できる限り型で作れなくする。残りは`validate()`と保存時にthrowする | B.66 |
| R11 | ライブラリは現在時刻・乱数の種・ネットワークを暗黙に使わない。日時と外部データは呼出側が渡す | 同じ入力から同じ意味の文書を作る |
| R12 | 作成できない種類は`isAuthorable`で事前に分かる | `Chart.Kind.isDrawable` |
| R13 | IDは、開いている一つの`Presentation`の中で要素を指すために使う。保存して読み直すと変わり得る | 元形式の番号へは保存時に置き換える。0.1.0と同じ |

型名は`SlideTransition`、`SlideAnimation`、`SlideComment`のように`Slide`を付ける。`Transition`と`Animation`はSwiftUIにあり、同じファイルで使われやすい。

## 2. 要素・スライド・文書

`Element`は、共通の属性と、種類ごとの中身`content`に分ける。画像なのに表を持つような組合せは作れない。`element.text`などの取り出しは読み取り専用にし、変更は`edit…`で行う。中身の種類が違えば`SlideError.contentMismatch`をthrowする。文字のない図形への`editText`は、空の`TextBody`から始める。

```swift
// 宣言
public struct Element: Sendable, Equatable, Codable, Identifiable {
    public enum Content: Sendable, Equatable, Codable {
        case shape(Shape)
        case connector(Connector)
        case image(Image)
        case table(Table)
        case chart(Chart)
        case diagram(Diagram)
        case media(Media)
        case model3D(Model3D)
        case group(Group)
        /// 意味を解釈していない内容。読み取りだけが作り、保存では元のまま残す。
        case opaque(OpaqueContent)
    }
    public var id: String
    public var name: String
    public var content: Content
    public var frame: Rect?
    public var rotation: Double
    public var isFlippedHorizontally: Bool
    public var isFlippedVertically: Bool
    public var isHidden: Bool
    public var fill: Fill?
    public var stroke: Stroke?
    public var effects: Effects?
    public var scene3D: Scene3D?
    public var shape3D: Shape3D?
    public var link: Link?
    /// 画像だけでなく、チャート・動画・図解にも付ける。
    public var alternativeText: String?
    public var isDecorative: Bool
    public var placeholder: Placeholder?
    public init(id: String = UUID().uuidString, name: String = "", content: Content, frame: Rect? = nil)

    public var text: TextBody? { get }
    public var image: Image? { get }
    public var table: Table? { get }
    public var chart: Chart? { get }
    public var diagram: Diagram? { get }
    public var media: Media? { get }
    public var children: [Element] { get }

    @discardableResult public mutating func editText<R>(_ body: (inout TextBody) throws -> R) throws -> R
    @discardableResult public mutating func editImage<R>(_ body: (inout Image) throws -> R) throws -> R
    @discardableResult public mutating func editTable<R>(_ body: (inout Table) throws -> R) throws -> R
    @discardableResult public mutating func editChart<R>(_ body: (inout Chart) throws -> R) throws -> R
    @discardableResult public mutating func editDiagram<R>(_ body: (inout Diagram) throws -> R) throws -> R
    @discardableResult public mutating func editMedia<R>(_ body: (inout Media) throws -> R) throws -> R
}
public struct Group: Sendable, Equatable, Codable {
    public var children: [Element]
    public var childFrame: Rect
    public init(children: [Element], childFrame: Rect)
}
public struct OpaqueContent: Sendable, Equatable, Codable {
    /// 元形式での種類（`oleObj`、`contentPart`など）。
    public let kind: String
    public let summary: String
}
public struct Point: Sendable, Equatable, Codable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double)
}
```

```swift
// 宣言
public struct Slide: Sendable, Equatable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var isHidden: Bool
    public var background: Fill?
    public var elements: [Element]
    public var notes: TextBody?
    public var transition: SlideTransition?
    /// 再生順。未解釈の項目も`.unmodeled`として順番に残る。
    public var animations: [SlideAnimation]
    public var comments: [SlideComment]
    public var showsMasterShapes: Bool?
    /// 変更は`Presentation.changeLayout(ofSlide:to:)`で行う。
    public internal(set) var layoutID: String?
    public init(id: String = UUID().uuidString, name: String = "", elements: [Element] = [], notes: TextBody? = nil, background: Fill? = nil)

    @discardableResult public mutating func addText(_ text: String, frame: Rect, style: TextStyle = .init(), alignment: TextAlignment? = nil, name: String = "") -> String
    @discardableResult public mutating func addShape(_ geometry: ShapeGeometry = .rectangle, frame: Rect, fill: Fill? = nil, stroke: Stroke? = nil, text: TextBody? = nil, name: String = "") -> String
    @discardableResult public mutating func addLine(from start: Point, to end: Point, stroke: Stroke = .init(), geometry: ShapeGeometry = .straightConnector) -> String
    @discardableResult public mutating func addConnector(from start: Connector.End, to end: Connector.End, stroke: Stroke = .init(), geometry: ShapeGeometry = .elbowConnector) throws -> String
    @discardableResult public mutating func addImage(_ image: Image, frame: Rect, contentMode: Image.ContentMode = .stretch, alternativeText: String? = nil) -> String
    @discardableResult public mutating func addTable(_ table: Table, frame: Rect) -> String
    @discardableResult public mutating func addChart(_ chart: Chart, frame: Rect, alternativeText: String? = nil) -> String
    @discardableResult public mutating func addMedia(_ media: Media, frame: Rect, alternativeText: String? = nil) -> String
    @discardableResult public mutating func addModel3D(_ model: Model3D, frame: Rect, alternativeText: String? = nil) -> String
    @discardableResult public mutating func addEquation(_ equation: Equation, frame: Rect, style: TextStyle = .init()) -> String
    @discardableResult public mutating func addShapeDiagram(_ diagram: ShapeDiagram, frame: Rect) throws -> String

    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R
    /// 要素と、それを指すアニメーション・コメント・接続を一緒に取り除く。未解釈の参照があればthrowする。
    public mutating func removeElement(id: String) throws
    /// 図形・グループ・表の文字を置き換え、件数を返す。書式は維持する。ノートは対象外。
    @discardableResult public mutating func replaceText(_ target: String, with replacement: String) -> Int
}
```

既存の`addText`、`addShape`、`addImage`、`addTable`の呼び方は変わらない。`addLine`の座標はタプルから`Point`に変える。

配列から要素を直接取り除いた場合は、保存時に残った参照を検査して拒否する（現行と同じ）。参照ごと消したいときに`removeElement(id:)`を使う。

## 3. 色・塗り・線・効果

線は「塗りを持つ線」として表す。これで、明示的な線なし、グラデーションの線、透明度が一つの形にまとまる。

```swift
// 宣言
public struct ThemeColor: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String
    public init(rawValue: String)
    public init(stringLiteral value: String)
    public static var text1: Self { get }
    public static var text2: Self { get }
    public static var background1: Self { get }
    public static var background2: Self { get }
    public static var accent1: Self { get }
    public static var accent2: Self { get }
    public static var accent3: Self { get }
    public static var accent4: Self { get }
    public static var accent5: Self { get }
    public static var accent6: Self { get }
    public static var hyperlink: Self { get }
    public static var followedHyperlink: Self { get }
}
public enum Color: Sendable, Equatable, Codable {
    case rgb(String)
    case theme(ThemeColor)
    /// 色変換を含む値。順序を維持する。
    case value(ColorValue)
    public static var black: Color { get }
    public static var white: Color { get }
    public static var blue: Color { get }
    /// 不透明度。0は透明、1は不透明。
    public func opacity(_ value: Double) -> Color
    /// 白へ近づける割合。PowerPointの「40%明るく」は0.4。
    public func lightened(by amount: Double) -> Color
    /// 黒へ近づける割合。
    public func darkened(by amount: Double) -> Color
}
public enum Fill: Sendable, Equatable, Codable {
    case none
    case solid(Color)
    case gradient(GradientFill)
    case pattern(PatternFill)
    case image(ImageFill)
    /// 親グループの塗りを使う。
    case group
}
public struct GradientFill: Sendable, Equatable, Codable {
    public struct Stop: Sendable, Equatable, Codable {
        public var position: Double
        public var color: Color
        public init(_ position: Double, _ color: Color)
    }
    public enum Path: String, Sendable, Codable { case circle, rectangle, shape }
    public enum Kind: Sendable, Equatable, Codable {
        /// 0は左から右、90は上から下。
        case linear(angle: Double, isScaled: Bool = false)
        /// focusは中心になる矩形の、各辺からの割合。全辺0.5で中央の一点。
        case path(Path, focus: Insets)
    }
    public var kind: Kind
    public var stops: [Stop]
    public var rotatesWithShape: Bool?
    public init(kind: Kind = .linear(angle: 0), stops: [Stop], rotatesWithShape: Bool? = nil)
    public init(from start: Color, to end: Color, angle: Double = 0)
    public static func radial(from center: Color, to edge: Color) -> GradientFill
}
public struct PatternFill: Sendable, Equatable, Codable {
    public struct Preset: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var percent50: Self { get }
        public static var horizontal: Self { get }
        public static var vertical: Self { get }
        public static var diagonalUp: Self { get }
        public static var diagonalDown: Self { get }
        public static var cross: Self { get }
    }
    public var preset: Preset
    public var foreground: Color
    public var background: Color
    public init(_ preset: Preset, foreground: Color, background: Color)
}
public struct ImageFill: Sendable, Equatable, Codable {
    public enum Mode: Sendable, Equatable, Codable {
        case stretch(Insets = .zero)
        case tile(scaleX: Double = 1, scaleY: Double = 1, offset: Point = Point(x: 0, y: 0))
    }
    public var image: Image
    public var mode: Mode
    public var rotatesWithShape: Bool?
    public init(_ image: Image, mode: Mode = .stretch())
}
public struct Stroke: Sendable, Equatable, Codable {
    public enum Dash: String, Sendable, Codable { case solid, dot, dash, longDash, dashDot, longDashDot, longDashDotDot, systemDash, systemDot, systemDashDot, systemDashDotDot }
    public enum Cap: String, Sendable, Codable { case flat, round, square }
    public enum Join: Sendable, Equatable, Codable { case round, bevel, miter(limit: Double?) }
    public var fill: Fill
    public var width: Double?
    public var dash: Dash
    public var cap: Cap?
    public var join: Join?
    public var startArrow: Arrowhead
    public var endArrow: Arrowhead
    public init(color: Color = .black, width: Double = 1, dash: Dash = .solid, startArrow: Arrowhead = .none, endArrow: Arrowhead = .none)
    public init(fill: Fill, width: Double? = nil, dash: Dash = .solid)
    /// 明示的な線なし。`nil`は継承。
    public static var none: Stroke { get }
}
```

効果は一覧ではなく、種類ごとの省略可能な値にする。DrawingMLの`effectLst`は各効果を一度だけ、決まった順で持つため、この形で漏れなく表せる。合成グラフ`effectDag`は原本のまま保持し、`hasUnmodeledEffects`で知らせる。

```swift
// 宣言
public struct Effects: Sendable, Equatable, Codable {
    public var shadow: Shadow?
    public var innerShadow: InnerShadow?
    public var glow: Glow?
    public var reflection: Reflection?
    public var softEdgeRadius: Double?
    public var blurRadius: Double?
    public internal(set) var hasUnmodeledEffects: Bool
    public init(shadow: Shadow? = nil, innerShadow: InnerShadow? = nil, glow: Glow? = nil, reflection: Reflection? = nil, softEdgeRadius: Double? = nil, blurRadius: Double? = nil)
    /// テーマの効果も使わない。`nil`は継承。
    public static var none: Effects { get }
}
public struct Shadow: Sendable, Equatable, Codable {
    public var color: Color
    public var blurRadius: Double
    public var distance: Double
    /// 影が落ちる向き。90は真下。
    public var angle: Double
    public var scaleX: Double
    public var scaleY: Double
    public var rotatesWithShape: Bool?
    public init(color: Color = Color.black.opacity(0.4), blurRadius: Double = 4, distance: Double = 3, angle: Double = 45)
}
public struct InnerShadow: Sendable, Equatable, Codable {
    public var color: Color
    public var blurRadius: Double
    public var distance: Double
    public var angle: Double
    public init(color: Color = Color.black.opacity(0.5), blurRadius: Double = 5, distance: Double = 4, angle: Double = 45)
}
public struct Glow: Sendable, Equatable, Codable {
    public var color: Color
    public var radius: Double
    public init(color: Color, radius: Double)
}
public struct Reflection: Sendable, Equatable, Codable {
    public var opacity: Double
    /// 映る高さの割合。
    public var length: Double
    public var distance: Double
    public var blurRadius: Double
    public init(opacity: Double = 0.5, length: Double = 0.5, distance: Double = 0, blurRadius: Double = 0.5)
}
```

```swift
// 例
func gradientAndShadow(_ slide: inout Slide) throws {
    let id = slide.addShape(.roundedRectangle(cornerRadius: 0.1), frame: Rect(x: 40, y: 40, width: 300, height: 120),
        fill: .gradient(GradientFill(from: .theme(.accent1), to: Color.theme(.accent1).lightened(by: 0.6), angle: 90)))
    try slide.editElement(id: id) { element in
        element.stroke = Stroke.none
        element.effects = Effects(shadow: Shadow(blurRadius: 8, distance: 4, angle: 90))
    }
}
```

## 4. 画像と資源

資源は`Asset`にまとめ、画像・動画・3Dモデルで共有する。画像の形式はbytesから判定する。SwiftSheetsの`SheetImage(data:)`と同じで、呼出側の申告と中身が食い違わない。

```swift
// 宣言
public struct Asset: Sendable, Equatable, Codable {
    public enum Location: Sendable, Equatable, Codable {
        case data(Data)
        /// 保存時に読む。それまでに変更・削除されていればthrowする。
        case file(URL)
        case external(URL)
        /// 読み取った文書の中の資源。
        case part(String)
    }
    public let location: Location
    public let contentType: String
    public init(data: Data, contentType: String)
    public init(contentsOf url: URL, contentType: String? = nil) throws
    /// 参照だけを保存する。ライブラリは取得しない。
    public init(link: URL, contentType: String)
}
public struct Image: Sendable, Equatable, Codable {
    public enum ContentMode: String, Sendable, Codable {
        /// 枠に合わせて変形する。
        case stretch
        /// 縦横比を保って枠の内側に収める。frameを縮める。
        case fit
        /// 縦横比を保って枠を埋める。はみ出す分をcropに入れる。
        case fill
    }
    public struct Adjustments: Sendable, Equatable, Codable {
        public var opacity: Double?
        /// -1〜1。0は元のまま。
        public var brightness: Double?
        public var contrast: Double?
        public var isGrayscale: Bool
        public var duotone: [Color]?
        public init(opacity: Double? = nil, brightness: Double? = nil, contrast: Double? = nil, isGrayscale: Bool = false, duotone: [Color]? = nil)
    }
    public let asset: Asset
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    /// 各辺から切り取る割合。負の値は余白を足す。
    public var crop: Insets
    /// 切り抜く形。
    public var mask: ShapeGeometry
    public var adjustments: Adjustments
    /// PNG・JPEG・GIF・TIFF・BMP・EMF・WMFを先頭のbytesから判定する。
    public init(data: Data) throws
    public init(contentsOf url: URL) throws
    /// SVGは、SVGを表示できないアプリのための代替画像と組にする。
    public init(svg: Data, fallback: Data) throws
}
```

```swift
// 例
func croppedPhoto(_ slide: inout Slide, jpeg: Data) throws {
    var photo = try Image(data: jpeg)
    photo.mask = .ellipse
    slide.addImage(photo, frame: Rect(x: 60, y: 60, width: 200, height: 200), contentMode: .fill, alternativeText: "店舗の外観")
}
```

`Element.stroke`は画像の枠線にも使う。元画像のbytesは切り抜いても変えない。

## 5. 図形・自由曲線・接続線

```swift
// 宣言
public struct ShapeGeometry: Sendable, Equatable, Codable, ExpressibleByStringLiteral {
    public enum Kind: Sendable, Equatable, Codable {
        case preset(String, adjustments: [String: Double])
        case path(ShapePath)
    }
    public var kind: Kind
    public init(_ preset: String, adjustments: [String: Double] = [:])
    public init(_ path: ShapePath)
    public init(stringLiteral value: String)
    public static var rectangle: Self { get }
    public static var roundedRectangle: Self { get }
    public static var ellipse: Self { get }
    public static var triangle: Self { get }
    public static var diamond: Self { get }
    public static var chevron: Self { get }
    public static var rightArrow: Self { get }
    public static var line: Self { get }
    public static var straightConnector: Self { get }
    public static var elbowConnector: Self { get }
    public static var curvedConnector: Self { get }
    /// 短い辺に対する角の半径の割合。0〜0.5。
    public static func roundedRectangle(cornerRadius: Double) -> Self
}
public struct ShapePath: Sendable, Equatable, Codable {
    /// 座標の基準になる大きさ。frameへ拡大縮小して描かれる。
    public let size: Size
    public init(size: Size)
    public mutating func move(to point: Point)
    public mutating func addLine(to point: Point)
    public mutating func addQuadCurve(to point: Point, control: Point)
    public mutating func addCurve(to point: Point, control1: Point, control2: Point)
    public mutating func addArc(radiusX: Double, radiusY: Double, startAngle: Double, sweepAngle: Double)
    public mutating func close()
}
public struct Shape: Sendable, Equatable, Codable {
    public var geometry: ShapeGeometry
    public var text: TextBody?
    public var isTextBox: Bool
    public init(_ geometry: ShapeGeometry = .rectangle, text: TextBody? = nil, isTextBox: Bool = false)
}
public struct Connector: Sendable, Equatable, Codable {
    public enum Edge: String, Sendable, Codable { case top, left, bottom, right }
    public enum End: Sendable, Equatable, Codable {
        case point(Point)
        case edge(Edge, of: String)
        /// 形状ごとの接続点番号。
        case site(Int, of: String)
    }
    public var geometry: ShapeGeometry
    public var start: End
    public var end: End
    public init(_ geometry: ShapeGeometry = .straightConnector, start: End, end: End)
}
```

`.edge`は、接続点の並びが分かっている組込図形で使える。分からない図形ではthrowし、`.site`を使う。接続先の図形を動かしたときは`frame`を自動で直さない。PowerPointが開いたときに経路を計算し直すとは限らないため、保存時に端点が離れていれば`connectorDetached`を診断する。

## 6. 文字

0.1.0の`TextAppearance`を`TextStyle`へ統合する。色と`fill`、下線の`Bool`と種類のように、同じことを表す二つの入口をなくす。

```swift
// 宣言
public struct Underline: Sendable, Hashable, Codable, RawRepresentable, ExpressibleByBooleanLiteral {
    public let rawValue: String
    public init(rawValue: String)
    /// `underline: true`は一重線、`false`は明示的な下線なし。
    public init(booleanLiteral value: Bool)
    public static var none: Self { get }
    public static var single: Self { get }
    public static var double: Self { get }
    public static var dotted: Self { get }
    public static var wavy: Self { get }
}
public struct TextStyle: Sendable, Equatable, Codable {
    public enum Strikethrough: String, Sendable, Codable { case none, single, double }
    public enum Capitalization: String, Sendable, Codable { case none, small, all }
    public var font: Font
    public var bold: Bool?
    public var italic: Bool?
    public var underline: Underline?
    public var strikethrough: Strikethrough?
    public var capitalization: Capitalization?
    /// 文字の塗り。`color`は単色のときの別表記ではなく、この値への入口。
    public var fill: Fill?
    public var color: Color? { get set }
    public var highlight: Color?
    public var outline: Stroke?
    public var effects: Effects?
    /// 文字間隔（pt）。
    public var spacing: Double?
    /// 文字サイズに対する上下の移動。上付きは0.3、下付きは-0.25。
    public var baselineOffset: Double?
    public var kerningThreshold: Double?
    public var language: String?
    public init(font: Font = .init(), bold: Bool? = nil, italic: Bool? = nil, underline: Underline? = nil, color: Color? = nil, language: String? = nil)
}
public struct TabStop: Sendable, Equatable, Codable {
    public enum Alignment: String, Sendable, Codable { case left, center, right, decimal }
    public var position: Double
    public var alignment: Alignment
    public init(_ position: Double, alignment: Alignment = .left)
}
public struct ParagraphStyle: Sendable, Equatable, Codable {
    public var alignment: TextAlignment?
    public var level: Int?
    public var leftMargin: Double?
    public var indent: Double?
    /// `.percentage(1.2)`または`.points(24)`。0.1.0の倍率用`Double`は廃止する。
    public var lineSpacing: TextSpacing?
    public var spaceBefore: TextSpacing?
    public var spaceAfter: TextSpacing?
    public var bullet: Bullet?
    public var tabStops: [TabStop]?
    public init(alignment: TextAlignment? = nil, level: Int? = nil, leftMargin: Double? = nil, indent: Double? = nil, lineSpacing: TextSpacing? = nil, spaceBefore: TextSpacing? = nil, spaceAfter: TextSpacing? = nil, bullet: Bullet? = nil)
}
public struct TextRun: Sendable, Equatable, Codable {
    public enum Content: Sendable, Equatable, Codable {
        case text(String)
        case field(TextField)
        case equation(Equation)
    }
    public var content: Content
    public var style: TextStyle
    public var link: Link?
    public init(_ text: String, style: TextStyle = .init(), link: Link? = nil)
    public init(field: TextField, style: TextStyle = .init())
    public init(equation: Equation)
    /// 文字列。フィールドは保存済みの表示、数式は字句の並び。
    public var text: String { get }
}
public struct TextField: Sendable, Equatable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var slideNumber: Self { get }
        public static var date: Self { get }
    }
    public var kind: Kind
    /// 更新前に表示する文字。日付は呼出側が渡す。
    public var cachedText: String
    public init(_ kind: Kind, cachedText: String)
}
public struct Paragraph: Sendable, Equatable, Codable {
    public var runs: [TextRun]
    public var style: ParagraphStyle
    public var defaultTextStyle: TextStyle
    public var endTextStyle: TextStyle
    public init(runs: [TextRun] = [], style: ParagraphStyle = .init())
    public init(_ text: String, style: ParagraphStyle = .init(), textStyle: TextStyle = .init())
    public var plainText: String { get }
}
public struct TextBody: Sendable, Equatable, Codable {
    public enum Autofit: Sendable, Equatable, Codable {
        case none
        /// 縮小率はPowerPointが次の編集時に計算し直す。ライブラリは文字を計測しない。
        case shrinkText(scale: Double = 1)
        case resizeShape
    }
    public enum Direction: String, Sendable, Codable { case horizontal, vertical, verticalEastAsian, rotated90, rotated270 }
    public var paragraphs: [Paragraph]
    public var insets: Insets?
    public var verticalAlignment: VerticalAlignment?
    public var wrapsText: Bool?
    public var autofit: Autofit?
    public var direction: Direction?
    public var columnCount: Int?
    public var columnSpacing: Double?
    /// 文字領域が持つ段落レベルごとの既定。添字はレベル0〜8。
    public var levelStyles: [TextLevelStyle]
    public init(paragraphs: [Paragraph] = [])
    public init(_ text: String, style: TextStyle = .init(), alignment: TextAlignment? = nil, insets: Insets? = nil, verticalAlignment: VerticalAlignment? = nil)
    public var plainText: String { get }
}
```

### 文字範囲の編集

位置は「段落の番号」と「文字（`Character`）の番号」で表す。絵文字や結合文字の途中を指す位置は作れない。UTF-16の位置を使うテキスト部品とは変換メソッドでつなぐ。

```swift
// 宣言
public struct TextPosition: Sendable, Hashable, Comparable, Codable {
    public var paragraph: Int
    public var offset: Int
    public init(paragraph: Int, offset: Int)
    public static func < (a: TextPosition, b: TextPosition) -> Bool
}
extension TextBody {
    public func ranges(of target: String) -> [Range<TextPosition>]
    public func plainText(in range: Range<TextPosition>) throws -> String
    /// 範囲の先頭の書式を引き継ぐ。範囲の外のrun・リンク・フィールドは変えない。
    public mutating func replaceText(in range: Range<TextPosition>, with replacement: String) throws
    @discardableResult public mutating func replaceText(_ target: String, with replacement: String) -> Int
    /// 必要な位置でrunを分け、範囲の文字だけ書式を変える。
    public mutating func setStyle(in range: Range<TextPosition>, _ body: (inout TextStyle) throws -> Void) throws
    public func position(paragraph: Int, utf16Offset: Int) throws -> TextPosition
    public func utf16Offset(of position: TextPosition) throws -> Int
}
```

保存時は、段落とrunを元の並びと照合する。一致したrunは元のXMLをそのまま使い、変わったrunは元の`rPr`に変更した属性だけを当てる。未対応の書式は、そのrunを消したときだけ失われる。

```swift
// 例
func fillTemplate(_ deck: inout Presentation, slideID: String, titleID: String) throws {
    try deck.editSlide(id: slideID) { slide in
        slide.replaceText("{{会社名}}", with: "架空商店")
        try slide.editElement(id: titleID) { element in
            try element.editText { text in
                for range in text.ranges(of: "重要") {
                    try text.setStyle(in: range) { $0.bold = true; $0.color = .theme(.accent2) }
                }
            }
        }
    }
}
```

## 7. 表

結合は`Table.merges`だけが持つ。0.1.0の`rowSpan`、`columnSpan`、`isMergeContinuation`は、同じ事実を複数のセルに分けて持つため廃止する。動詞はSwiftSheetsの`merge` / `unmerge` / `insertRows` / `deleteRows`に合わせる。

```swift
// 宣言
public struct TableRange: Sendable, Hashable, Codable {
    public var rows: Range<Int>
    public var columns: Range<Int>
    public init(rows: Range<Int>, columns: Range<Int>)
}
public struct TableStyle: RawRepresentable, Hashable, Sendable, Codable {
    /// PowerPointの表スタイルID。
    public let rawValue: String
    public init(rawValue: String)
    public static var noStyle: Self { get }
    public static var plainGrid: Self { get }
    public static var mediumAccent1: Self { get }
}
public struct CellBorders: Sendable, Equatable, Codable {
    public var top: Stroke?
    public var left: Stroke?
    public var bottom: Stroke?
    public var right: Stroke?
    public var diagonalDown: Stroke?
    public var diagonalUp: Stroke?
    public init(top: Stroke? = nil, left: Stroke? = nil, bottom: Stroke? = nil, right: Stroke? = nil, diagonalDown: Stroke? = nil, diagonalUp: Stroke? = nil)
    public static func all(_ stroke: Stroke) -> CellBorders
}
public struct TableCell: Sendable, Equatable, Codable {
    public var text: TextBody
    public var fill: Fill?
    public var borders: CellBorders
    public var insets: Insets?
    public var verticalAlignment: VerticalAlignment?
    public var textDirection: TextBody.Direction?
    /// ODPとKeynoteの表が持つ値と式。PPTXの表には保存できない。
    public var value: TableCellValue?
    public var formula: String?
    public init(_ text: String = "", style: TextStyle = .init(), fill: Fill? = nil, borders: CellBorders = .init(), insets: Insets? = nil)
}
public struct Table: Sendable, Equatable, Codable {
    public var columnWidths: [Double]
    public var rowHeights: [Double]
    public var rows: [[TableCell]]
    public var style: TableStyle?
    public var showsHeaderRow: Bool
    public var showsTotalRow: Bool
    public var showsFirstColumn: Bool
    public var showsLastColumn: Bool
    public var showsBandedRows: Bool
    public var showsBandedColumns: Bool
    public private(set) var merges: [TableRange]
    public init(columnWidths: [Double], rowHeights: [Double], rows: [[TableCell]], style: TableStyle? = nil)
    public subscript(row: Int, column: Int) -> TableCell { get set }

    /// 左上のセルだけを残し、ほかのセルの文字を消す。範囲外と、既存の結合との部分的な重なりはthrowする。
    public mutating func merge(_ range: TableRange) throws
    @discardableResult public mutating func unmerge(_ range: TableRange) -> Bool
    public func mergedRange(row: Int, column: Int) -> TableRange?

    /// 結合の途中へ挿入したときは結合を広げる。新しい行は直前の行の書式を引き継ぐ。
    public mutating func insertRows(at index: Int, count: Int = 1) throws
    public mutating func deleteRows(at index: Int, count: Int = 1) throws
    public mutating func insertColumns(at index: Int, count: Int = 1) throws
    public mutating func deleteColumns(at index: Int, count: Int = 1) throws
    public mutating func editCells(in range: TableRange, _ body: (inout TableCell) throws -> Void) throws
    public func validate() throws
    public var plainText: String { get }
}
```

```swift
// 例
func mergedHeader() throws -> Table {
    var table = Table(columnWidths: [160, 120, 120], rowHeights: [32, 32, 32], rows: [
        [TableCell("地域"), TableCell("売上"), TableCell()],
        [TableCell(), TableCell("上期"), TableCell("下期")],
        [TableCell("東日本"), TableCell("120"), TableCell("135")],
    ], style: .mediumAccent1)
    try table.merge(TableRange(rows: 0..<1, columns: 1..<3))
    try table.merge(TableRange(rows: 0..<2, columns: 0..<1))
    try table.editCells(in: TableRange(rows: 0..<2, columns: 0..<3)) { $0.verticalAlignment = .center }
    return table
}
```

## 8. チャート

呼び方はSwiftSheetsの`Chart(_:title:)`と`addSeries(values:…)`にそろえる。SwiftSheetsの系列はシートの範囲を指すが、スライドには指す先のシートがないため、数値そのものを渡す。

組合せグラフは、PowerPointの画面と同じく系列ごとに種類と軸を選ぶ。

```swift
// 宣言
public struct Chart: Sendable, Equatable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var column: Self { get }
        public static var bar: Self { get }
        public static var line: Self { get }
        public static var area: Self { get }
        public static var pie: Self { get }
        public static var doughnut: Self { get }
        public static var scatter: Self { get }
        public static var bubble: Self { get }
        public static var radar: Self { get }
        public static var stock: Self { get }
        public static var waterfall: Self { get }
        public static var histogram: Self { get }
        public static var treemap: Self { get }
        public static var sunburst: Self { get }
        public static var funnel: Self { get }
        /// 新しく作れる種類か。falseでも、読んだものは元のまま保存できる。
        public var isAuthorable: Bool { get }
    }
    public enum Grouping: String, Sendable, Codable { case clustered, stacked, percentStacked }
    public enum BlankDisplay: String, Sendable, Codable { case gap, zero, connect }

    public var kind: Kind
    public var grouping: Grouping
    public var title: String?
    public var titleStyle: TextStyle?
    public var categories: Categories
    public var series: [Series]
    public var categoryAxis: Axis
    public var valueAxis: Axis
    public var secondaryValueAxis: Axis
    public var legend: Legend?
    public var labels: DataLabels?
    public var plotFill: Fill?
    public var textStyle: TextStyle?
    public var blankDisplay: BlankDisplay
    /// 棒の間隔。棒の幅に対する割合で、0〜5。
    public var columnGap: Double?
    /// 同じ分類の棒の重なり。-1〜1。
    public var columnOverlap: Double?
    public var holeSize: Double?
    public var startAngle: Double?
    /// 外部ブックを参照しているか。参照中のデータ変更はthrowする。
    public var isLinkedToExternalWorkbook: Bool { get }

    public init(_ kind: Kind, grouping: Grouping = .clustered, title: String? = nil, categories: Categories = [])
    public mutating func addSeries(values: [Double?], name: String? = nil, kind: Kind? = nil, axis: AxisGroup = .primary)
    /// 散布図とバブル。
    public mutating func addSeries(points: [DataPoint], name: String? = nil)
    /// 外部参照を切り、読み取ったキャッシュを埋込データにする。
    public mutating func embedData() throws
    public func validate() throws
}
extension Chart {
    public enum AxisGroup: String, Sendable, Codable { case primary, secondary }
    public struct CalendarDate: Sendable, Hashable, Codable {
        public var year: Int
        public var month: Int
        public var day: Int
        public init(year: Int, month: Int, day: Int)
    }
    public enum Categories: Sendable, Equatable, Codable, ExpressibleByArrayLiteral {
        case labels([String])
        case dates([CalendarDate])
        /// 外側から内側への名前。`[["2026", "上期"], ["2026", "下期"]]`。
        case nested([[String]])
        public init(arrayLiteral elements: String...)
    }
    public struct DataPoint: Sendable, Equatable, Codable {
        public var x: Double
        public var y: Double?
        public var size: Double?
        public init(x: Double, y: Double?, size: Double? = nil)
    }
    public enum SeriesData: Sendable, Equatable, Codable {
        /// nilは欠けた値。0に置き換えない。
        case values([Double?])
        case points([DataPoint])
    }
    public struct Series: Sendable, Equatable, Codable {
        public var name: String?
        public var data: SeriesData
        /// nilは`Chart.kind`と同じ。
        public var kind: Kind?
        public var grouping: Grouping?
        public var axis: AxisGroup
        public var numberFormat: String?
        public var fill: Fill?
        public var stroke: Stroke?
        public var marker: Marker?
        public var isSmoothed: Bool
        public var labels: DataLabels?
        /// 点ごとの書式。キーは0起点の番号。
        public var pointStyles: [Int: PointStyle]
        public var trendlines: [Trendline]
        public var errorBars: ErrorBars?
        public init(_ data: SeriesData, name: String? = nil, kind: Kind? = nil, axis: AxisGroup = .primary)
    }
    public struct PointStyle: Sendable, Equatable, Codable {
        public var fill: Fill?
        public var stroke: Stroke?
        /// 円グラフで外へずらす割合。
        public var explosion: Double?
        public init(fill: Fill? = nil, stroke: Stroke? = nil, explosion: Double? = nil)
    }
    public struct Marker: Sendable, Equatable, Codable {
        public enum Symbol: String, Sendable, Codable { case none, circle, square, diamond, triangle, x, plus, star, dash, dot }
        public var symbol: Symbol
        public var size: Double
        public var fill: Fill?
        public var stroke: Stroke?
        public init(_ symbol: Symbol, size: Double = 5, fill: Fill? = nil, stroke: Stroke? = nil)
    }
    public struct Axis: Sendable, Equatable, Codable {
        public enum LabelPosition: String, Sendable, Codable { case nextToAxis, low, high, none }
        public var isVisible: Bool
        public var title: String?
        public var titleStyle: TextStyle?
        public var minimum: Double?
        public var maximum: Double?
        public var majorUnit: Double?
        public var minorUnit: Double?
        public var logarithmBase: Double?
        public var isReversed: Bool
        public var numberFormat: String?
        public var labelPosition: LabelPosition
        public var labelStyle: TextStyle?
        public var stroke: Stroke?
        /// nilは目盛線なし。
        public var majorGridlines: Stroke?
        public var minorGridlines: Stroke?
        public init(title: String? = nil, minimum: Double? = nil, maximum: Double? = nil, majorUnit: Double? = nil, numberFormat: String? = nil, isVisible: Bool = true)
    }
    public struct Legend: Sendable, Equatable, Codable {
        public enum Position: String, Sendable, Codable { case right, left, top, bottom, topRight }
        public var position: Position
        public var overlapsPlot: Bool
        public var textStyle: TextStyle?
        public init(_ position: Position = .right, overlapsPlot: Bool = false)
    }
    public struct DataLabels: Sendable, Equatable, Codable {
        public enum Position: String, Sendable, Codable { case center, insideEnd, insideBase, outsideEnd, above, below, left, right, bestFit }
        public var showsValue: Bool
        public var showsCategory: Bool
        public var showsSeriesName: Bool
        public var showsPercentage: Bool
        public var position: Position?
        public var numberFormat: String?
        public var textStyle: TextStyle?
        public init(showsValue: Bool = true, showsCategory: Bool = false, showsSeriesName: Bool = false, showsPercentage: Bool = false, position: Position? = nil, numberFormat: String? = nil)
    }
    public struct Trendline: Sendable, Equatable, Codable {
        public enum Kind: Sendable, Equatable, Codable { case linear, exponential, logarithmic, power, polynomial(order: Int), movingAverage(period: Int) }
        public var kind: Kind
        public var stroke: Stroke?
        public var showsEquation: Bool
        public init(_ kind: Kind, stroke: Stroke? = nil, showsEquation: Bool = false)
    }
    public struct ErrorBars: Sendable, Equatable, Codable {
        public enum Amount: Sendable, Equatable, Codable { case fixed(Double), percentage(Double), standardDeviation(Double), standardError }
        public var amount: Amount
        public var stroke: Stroke?
        public init(_ amount: Amount, stroke: Stroke? = nil)
    }
}
```

データの保存:

- 新しいチャートには、表示用のキャッシュと、同じ値を持つ最小の埋込ブック（`.xlsx`）を両方書く。PowerPointの「データの編集」で開けるようにするため。ブックは既存のZIP書き出しで作り、外部依存を増やさない。
- 既存チャートの値を変えたときは、キャッシュと、系列が参照している埋込ブックのセルを一緒に直す。セルが式だった場合、または参照を解決できない場合は、埋込ブックを作り直して`dropped`を診断する。キャッシュだけを変えて食い違わせることはしない。
- `labels`は全系列の既定、`Series.labels`はその系列の指定。`secondaryValueAxis`は、副軸の系列がないときは書かない。
- `validate()`は、系列（255まで）と分類の件数、円グラフの系列数、散布図の`points`、範囲、有限値を検査する。
- 3Dグラフは新しく作らない。読んだものは、立体の設定を残したままデータと書式を変えられる。

SwiftSheetsの表から作る変換は、別製品`SlideSheetsBridge`に`Chart.init(_:from: Workbook)`として置く計画で、まだ作っていない。SwiftSheetsへの依存が増えるため、必要になった時点で決める。`SlideCore`はSwiftSheetsに依存しない。

```swift
// 例
func salesChart(_ slide: inout Slide) {
    var chart = Chart(.column, title: "売上と利益率", categories: ["1Q", "2Q", "3Q", "4Q"])
    chart.addSeries(values: [120, 135, 150, 170], name: "売上（百万円）")
    chart.addSeries(values: [0.08, 0.09, nil, 0.12], name: "利益率", kind: .line, axis: .secondary)
    chart.secondaryValueAxis.numberFormat = "0%"
    chart.legend = Chart.Legend(.bottom)
    slide.addChart(chart, frame: Rect(x: 60, y: 120, width: 840, height: 360), alternativeText: "四半期ごとの売上と利益率")
}
func updateSales(_ deck: inout Presentation, slideID: String, chartID: String) throws {
    try deck.editSlide(id: slideID) { slide in
        try slide.editElement(id: chartID) { element in
            try element.editChart { $0.series[0].data = .values([125, 140, 158, 181]) }
        }
    }
}
```

## 9. 図解

既存のSmartArtは、文字だけを変えられる。データと、表示用に保存された図形の両方で同じ項目を直すため、どのアプリでも新しい文字が見える。項目の増減は配置の再計算が必要なので拒否する。

新しい図解は、通常の図形と接続線を並べたグループとして作る。PowerPoint・Keynote・LibreOfficeのどれでも普通の図形として直せる。SmartArtではないことが分かるよう、別の型名にする。

```swift
// 宣言
public struct Diagram: Sendable, Equatable, Codable {
    public struct Node: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public var text: TextBody
        public var children: [Node]
    }
    /// 元のレイアウト名。
    public let layoutName: String
    /// 文字は変更できる。項目の増減と並べ替えは保存時に拒否する。
    public var nodes: [Node]
}
public struct ShapeDiagram: Sendable, Equatable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        /// 左から右への手順。
        public static var process: Self { get }
        public static var cycle: Self { get }
        /// 組織図・分類。
        public static var hierarchy: Self { get }
        public static var list: Self { get }
    }
    public struct Node: Sendable, Equatable, Codable {
        public var text: String
        public var children: [Node]
        public init(_ text: String, children: [Node] = [])
    }
    public var kind: Kind
    public var nodes: [Node]
    public var geometry: ShapeGeometry
    public var fill: Fill
    public var stroke: Stroke?
    public var textStyle: TextStyle
    public var connectorStroke: Stroke
    public var spacing: Double
    public init(_ kind: Kind, nodes: [Node], fill: Fill = .solid(.theme(.accent1)), textStyle: TextStyle = .init(), spacing: Double = 24)
}
```

```swift
// 例
func workflow(_ slide: inout Slide) throws {
    let flow = ShapeDiagram(.process, nodes: [.init("受付"), .init("審査"), .init("契約")])
    let groupID = try slide.addShapeDiagram(flow, frame: Rect(x: 60, y: 180, width: 840, height: 120))
    slide.addAnimation(.entrance(.fade), to: groupID)
}
```

`addShapeDiagram`は文字を計測しない。文字が枠に収まるかは保証せず、`autofit`を`.shrinkText()`にして書く。

## 10. 数式

数式は常に文字の一部として`TextRun`に入る。`addEquation`は、数式だけを入れたテキストボックスを作る。構造は`MathExpression`で表し、LaTeXの限られた記法からも作れる。

```swift
// 宣言
public indirect enum MathExpression: Sendable, Equatable, Codable {
    case identifier(String)
    case number(String)
    case symbol(String)
    case text(String)
    case row([MathExpression])
    case fraction(MathExpression, MathExpression)
    case superscript(MathExpression, MathExpression)
    case `subscript`(MathExpression, MathExpression)
    case subSuperscript(MathExpression, sub: MathExpression, sup: MathExpression)
    case root(MathExpression, degree: MathExpression?)
    /// 総和・積分など。symbolは∑や∫。
    case nary(String, lower: MathExpression?, upper: MathExpression?, body: MathExpression)
    case delimited(open: String, close: String, [MathExpression])
    case function(String, MathExpression)
    case limit(String, under: MathExpression, body: MathExpression)
    case accent(String, MathExpression)
    case matrix([[MathExpression]])
}
public struct Equation: Sendable, Equatable, Codable {
    public enum Display: String, Sendable, Codable { case inline, block }
    /// 読んだ数式に未対応の構造があればnil。その場合も元のまま保存できる。
    public let expression: MathExpression?
    public let display: Display
    public init(_ expression: MathExpression, display: Display = .block)
    /// 対応する命令は一覧で公開する。未対応の命令は無視せず、位置を付けてthrowする。
    public init(latex: String, display: Display = .block) throws
    public static var supportedLaTeXCommands: Set<String> { get }
    public var lexicalText: String { get }
}
```

```swift
// 例
func quadraticFormula(_ slide: inout Slide) throws {
    let formula = try Equation(latex: #"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#)
    slide.addEquation(formula, frame: Rect(x: 80, y: 200, width: 400, height: 80), style: TextStyle(font: Font(size: 28)))
}
```

PPTXへはOMMLで書く。数式を表示できないアプリのための代替には`lexicalText`を入れる。ODPへ保存するときはMathMLにする。数式は計算しない。

## 11. 立体

```swift
// 宣言
public struct Bevel: Sendable, Equatable, Codable {
    public struct Preset: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var circle: Self { get }
        public static var softRound: Self { get }
        public static var angle: Self { get }
        public static var slope: Self { get }
    }
    public var preset: Preset
    public var width: Double
    public var height: Double
    public init(_ preset: Preset = .circle, width: Double = 6, height: Double = 6)
}
public struct Shape3D: Sendable, Equatable, Codable {
    public struct Material: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var matte: Self { get }
        public static var plastic: Self { get }
        public static var metal: Self { get }
        public static var clear: Self { get }
    }
    public var topBevel: Bevel?
    public var bottomBevel: Bevel?
    public var depth: Double
    public var depthColor: Color?
    public var contourWidth: Double
    public var contourColor: Color?
    public var material: Material?
    public init(topBevel: Bevel? = nil, bottomBevel: Bevel? = nil, depth: Double = 0, material: Material? = nil)
}
public struct Scene3D: Sendable, Equatable, Codable {
    public struct Camera: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var front: Self { get }
        public static var isometricTopUp: Self { get }
        public static var perspectiveFront: Self { get }
    }
    public struct LightRig: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var threePoint: Self { get }
        public static var balanced: Self { get }
        public static var soft: Self { get }
    }
    public struct Rotation: Sendable, Equatable, Codable {
        public var x: Double
        public var y: Double
        public var z: Double
        public init(x: Double = 0, y: Double = 0, z: Double = 0)
    }
    public var camera: Camera
    public var rotation: Rotation?
    public var fieldOfView: Double?
    public var lightRig: LightRig
    public init(camera: Camera = .front, rotation: Rotation? = nil, lightRig: LightRig = .threePoint)
}
public struct Model3D: Sendable, Equatable, Codable {
    /// GLB。
    public let asset: Asset
    /// 3Dモデルを表示できないアプリと、読み込み前に見せる画像。
    public var poster: Image
    public var rotation: Scene3D.Rotation
    public init(_ asset: Asset, poster: Image, rotation: Scene3D.Rotation = .init())
}
```

`shape3D`だけを指定して`scene3D`が`nil`なら、保存時に正面のカメラと標準の照明を書く。

`Model3D`は、GLBの頂点の範囲から、枠に全体が収まる縮尺と視野を計算して書く。描画はしないので、`poster`は呼出側が渡す。向きを変えても`poster`は変わらない。

## 12. 画面切り替え

```swift
// 宣言
public enum SlideEdge: String, Sendable, Codable { case left, right, top, bottom }
public struct SlideTransition: Sendable, Equatable, Codable {
    public struct Effect: Sendable, Equatable, Codable {
        /// 元形式での名前。
        public let name: String
        public enum MorphUnit: String, Sendable, Codable { case object, word, character }
        public static var cut: Self { get }
        public static var fade: Self { get }
        public static var dissolve: Self { get }
        public static func push(from edge: SlideEdge) -> Self
        public static func wipe(from edge: SlideEdge) -> Self
        public static func cover(from edge: SlideEdge) -> Self
        public static func uncover(from edge: SlideEdge) -> Self
        public static func morph(by unit: MorphUnit = .object) -> Self
        public var isAuthorable: Bool { get }
    }
    public var effect: Effect
    public var duration: Duration?
    public var advancesOnClick: Bool
    /// nilは自動で進まない。
    public var advancesAfter: Duration?
    public var sound: Asset?
    public init(_ effect: Effect, duration: Duration? = nil, advancesOnClick: Bool = true, advancesAfter: Duration? = nil, sound: Asset? = nil)
}
```

向きは効果ごとの引数にし、向きを持たない効果に向きを付けられないようにする。モーフなど新しい効果には、古いPowerPointで代わりに使うフェードを書く。モーフで対応させる図形は、PowerPointの規則どおり名前を`!!`で始める。ライブラリは名前を変えない。

```swift
// 例
func setTransitions(_ deck: inout Presentation) {
    for index in deck.slides.indices {
        deck.slides[index].transition = SlideTransition(.push(from: .right), duration: .milliseconds(500))
    }
}
```

## 13. アニメーション

PowerPointの「アニメーション ウィンドウ」と同じ、上から順に並んだ一覧で表す。入れ子の時間構造は保存時に組み立てる。

```swift
// 宣言
public struct SlideAnimation: Sendable, Equatable, Codable, Identifiable {
    /// 出現と終了に共通の動き。
    public struct Preset: Sendable, Equatable, Codable {
        public let name: String
        public static var appear: Self { get }
        public static var fade: Self { get }
        public static var zoom: Self { get }
        public static func flyIn(from edge: SlideEdge) -> Self
        public static func wipe(from edge: SlideEdge) -> Self
        public static func float(from edge: SlideEdge) -> Self
    }
    public enum Emphasis: Sendable, Equatable, Codable {
        case pulse
        case spin(degrees: Double)
        case scale(Double)
        case fillColor(Color)
        case textColor(Color)
        case opacity(Double)
    }
    public enum Effect: Sendable, Equatable, Codable {
        case entrance(Preset)
        case exit(Preset)
        case emphasis(Emphasis)
        /// 要素の現在位置を原点とする、スライド座標の経路。
        case motion(ShapePath)
        /// 未解釈の項目。順番の移動と削除だけができる。
        case unmodeled(name: String)
    }
    public enum Target: Sendable, Equatable, Codable {
        case element(String)
        case paragraphs(ClosedRange<Int>, of: String)
        case chart(ChartBuild, of: String)
    }
    public enum ChartBuild: String, Sendable, Codable { case bySeries, byCategory }
    public enum TextBuild: String, Sendable, Codable { case allAtOnce, byParagraph, byWord, byLetter }
    public enum Start: Sendable, Equatable, Codable {
        case onClick
        case withPrevious
        case afterPrevious
        /// 指定した要素をクリックしたとき。
        case onClickOf(String)
    }
    public enum Repeat: Sendable, Equatable, Codable { case count(Double), untilNextClick, untilEndOfSlide }
    public let id: String
    public var effect: Effect
    public var target: Target
    public var start: Start
    public var duration: Duration
    public var delay: Duration
    public var textBuild: TextBuild
    public var repeats: Repeat?
    public var autoreverses: Bool
    public init(_ effect: Effect, target: Target, start: Start = .onClick, duration: Duration = .milliseconds(500), delay: Duration = .zero, textBuild: TextBuild = .allAtOnce)
}
extension Slide {
    @discardableResult public mutating func addAnimation(_ effect: SlideAnimation.Effect, to elementID: String, start: SlideAnimation.Start = .onClick, duration: Duration = .milliseconds(500), delay: Duration = .zero, textBuild: SlideAnimation.TextBuild = .allAtOnce) -> String
    /// 並べ替えと細かな指定は`animations`を直接編集する。
    @discardableResult public mutating func addAnimation(_ animation: SlideAnimation) -> String
}
```

保存の規則:

- 一覧を変えていなければ、元の時間構造をそのまま書く。
- 変えたときは、`.unmodeled`の項目を元のXMLのまま、対応済みの項目を新しい構造で書く。`.unmodeled`が前後の項目と一つの入れ子を共有し、切り離せない場合は、その並べ替えと削除を拒否する。
- 対象の要素・段落がない場合は保存を拒否する。
- 音声・動画の開始は`Media.playback`が持ち、この一覧には出さない。順番が関わる「直前の動作の後」だけは、一覧に`.unmodeled(name: "media")`として位置を示す。

```swift
// 例
func revealBullets(_ slide: inout Slide, titleID: String, bodyID: String) {
    slide.addAnimation(.entrance(.fade), to: titleID, start: .afterPrevious)
    slide.addAnimation(.entrance(.wipe(from: .left)), to: bodyID, textBuild: .byParagraph)
}
```

## 14. 音声・動画

```swift
// 宣言
public struct Media: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable { case audio, video }
    public struct Bookmark: Sendable, Equatable, Codable {
        public var name: String
        public var time: Duration
        public init(_ name: String, at time: Duration)
    }
    public struct Playback: Sendable, Equatable, Codable {
        public enum Start: String, Sendable, Codable { case onClick, automatically, afterPrevious }
        public var start: Start
        /// 先頭と末尾から省く長さ。
        public var trimStart: Duration
        public var trimEnd: Duration
        public var fadeIn: Duration
        public var fadeOut: Duration
        /// 0〜1。
        public var volume: Double
        public var isMuted: Bool
        public var loops: Bool
        public var hidesWhenStopped: Bool
        public var playsFullScreen: Bool
        /// 音声を続けるスライド数。1はこのスライドだけ。
        public var slideCount: Int
        public var bookmarks: [Bookmark]
        public init(start: Start = .onClick, loops: Bool = false, volume: Double = 1)
    }
    public let kind: Kind
    public let asset: Asset
    public var poster: Image?
    public var playback: Playback
    public init(video asset: Asset, poster: Image? = nil, playback: Playback = .init())
    public init(audio asset: Asset, icon: Image? = nil, playback: Playback = .init())
}
```

ライブラリは動画をデコードしない。`poster`がなければ無地の画像を書き、`posterSubstituted`を診断する。最初のフレームを使いたいアプリは、AVFoundationなどで作った画像を渡す。`Asset(contentsOf:)`の動画は保存時に読むが、現行のZIP書き出しは出力全体をメモリに持つ。大きな動画のメモリ使用量は、ファイルへ直接書く実装ができてから保証する。

```swift
// 例
func demoVideo(_ slide: inout Slide, file: URL, poster: Data) throws {
    let video = Media(video: try Asset(contentsOf: file), poster: try Image(data: poster), playback: .init(start: .automatically))
    slide.addMedia(video, frame: Rect(x: 120, y: 90, width: 720, height: 405), alternativeText: "操作の実演")
}
```

## 15. コメント

0.1.0の`SlideComment`（従来形式）と`CommentThread`（新形式）を一つの型にする。

```swift
// 宣言
public struct SlideComment: Sendable, Equatable, Codable, Identifiable {
    public struct Author: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
        public var name: String
        public var initials: String
        /// initialsを省くと、名前の先頭の文字を使う。
        public init(_ name: String, initials: String? = nil)
        public init(stringLiteral value: String)
    }
    public struct Reply: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public var author: Author
        public var text: TextBody
        public var created: Date?
        public init(_ text: String, author: Author, created: Date)
    }
    public enum Anchor: Sendable, Equatable, Codable {
        case slide
        case element(String)
        case text(Range<TextPosition>, of: String)
    }
    public let id: String
    public var author: Author
    public var text: TextBody
    public var created: Date?
    public var anchor: Anchor
    public var position: Point?
    public var isResolved: Bool
    public var replies: [Reply]
    public init(_ text: String, author: Author, created: Date, anchor: Anchor = .slide)
}
public enum CommentStyle: String, Sendable, Codable {
    /// 返信・解決・要素への固定ができる。PowerPoint 2019以前では読めない。
    case threaded
    /// 古いPowerPointでも読める。返信と解決は保存できない。
    case classic
}
extension Slide {
    @discardableResult public mutating func addComment(_ text: String, author: SlideComment.Author, created: Date, on anchor: SlideComment.Anchor = .slide) -> String
    @discardableResult public mutating func editComment<R>(id: String, _ body: (inout SlideComment) throws -> R) throws -> R
}
```

一つの文書に二つの形式を混ぜない。既存のコメントがあればその形式に合わせ、なければ`WriteOptions.commentStyle`（既定`.threaded`）を使う。従来形式の文書へ返信を足すと、表せない内容として損失の規則に従う。

```swift
// 例
func review(_ slide: inout Slide, chartID: String, now: Date) throws {
    let id = slide.addComment("出典を足してください", author: "佐藤", created: now, on: .element(chartID))
    try slide.editComment(id: id) { comment in
        comment.replies.append(.init("追記しました", author: "田中", created: now))
        comment.isResolved = true
    }
}
```

## 16. テーマ・レイアウト・プレースホルダー

マスターとレイアウトも値として持ち、`Element`と同じ方法で編集する。0.1.0の`Theme`（新規用）と`ThemePart`（読み取り用）は一つにする。

```swift
// 宣言
public struct ThemeColors: Sendable, Equatable, Codable {
    public var dark1: Color
    public var light1: Color
    public var dark2: Color
    public var light2: Color
    public var accent1: Color
    public var accent2: Color
    public var accent3: Color
    public var accent4: Color
    public var accent5: Color
    public var accent6: Color
    public var hyperlink: Color
    public var followedHyperlink: Color
    public init()
}
public struct Theme: Sendable, Equatable, Codable {
    public var name: String
    public var titleFont: Font
    public var bodyFont: Font
    public var colors: ThemeColors
    public init(name: String = "SwiftSlides", titleFont: Font = .init(), bodyFont: Font = .init(), colors: ThemeColors = .init())
}
public struct Placeholder: Sendable, Equatable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var title: Self { get }
        public static var centeredTitle: Self { get }
        public static var subtitle: Self { get }
        public static var body: Self { get }
        public static var object: Self { get }
        public static var picture: Self { get }
        public static var chart: Self { get }
        public static var table: Self { get }
        public static var date: Self { get }
        public static var footer: Self { get }
        public static var slideNumber: Self { get }
    }
    public var kind: Kind
    public var index: Int?
    public init(_ kind: Kind, index: Int? = nil)
}
public enum PlaceholderSelector: Sendable, Equatable {
    /// titleとcenteredTitle。
    case title
    case subtitle
    /// bodyとobject。複数あるレイアウトではthrowするので、indexを使う。
    case content
    case date
    case footer
    case slideNumber
    case index(Int)
}
public struct SlideLayout: Sendable, Equatable, Codable, Identifiable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String)
        public static var title: Self { get }
        public static var titleAndContent: Self { get }
        public static var sectionHeader: Self { get }
        public static var twoContent: Self { get }
        public static var titleOnly: Self { get }
        public static var blank: Self { get }
    }
    public let id: String
    public var name: String
    public var kind: Kind?
    public var elements: [Element]
    public var background: Fill?
    public var showsMasterShapes: Bool?
    public init(name: String, kind: Kind? = nil, elements: [Element] = [])
    @discardableResult public mutating func addPlaceholder(_ placeholder: Placeholder, frame: Rect, prompt: String? = nil) -> String
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R
}
public struct TextLevelStyle: Sendable, Equatable, Codable {
    public var paragraph: ParagraphStyle
    public var text: TextStyle
    public init(paragraph: ParagraphStyle = .init(), text: TextStyle = .init())
}
public struct SlideMaster: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public var name: String
    public var theme: Theme
    public var background: Fill?
    public var elements: [Element]
    /// 添字は段落レベル0〜8。
    public var titleStyles: [TextLevelStyle]
    public var bodyStyles: [TextLevelStyle]
    public var otherStyles: [TextLevelStyle]
    public var layouts: [SlideLayout]
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R
}
public enum LayoutSelector: Sendable, Equatable {
    case kind(SlideLayout.Kind)
    case named(String)
    case id(String)
    public static var title: Self { get }
    public static var titleAndContent: Self { get }
    public static var sectionHeader: Self { get }
    public static var twoContent: Self { get }
    public static var titleOnly: Self { get }
    public static var blank: Self { get }
}
extension Slide {
    /// 該当するプレースホルダーに文字を入れ、要素のIDを返す。見つからない、または一つに決まらなければthrowする。
    @discardableResult public mutating func setText(_ text: String, in placeholder: PlaceholderSelector) throws -> String
    /// 画像・表・チャートなどを、プレースホルダーの位置と大きさで入れる。
    @discardableResult public mutating func setContent(_ content: Element.Content, in placeholder: PlaceholderSelector) throws -> String
    public func placeholderID(_ placeholder: PlaceholderSelector) throws -> String
}
```

```swift
// 宣言
public struct Presentation: Sendable {
    public enum SignatureStatus: Sendable, Equatable {
        case unsigned
        /// 有効性は検証していない。
        case signed(count: Int)
    }
    public var size: Size
    public var slides: [Slide]
    public var masters: [SlideMaster]
    /// 先頭のマスターのテーマ。
    public var theme: Theme { get set }
    public var metadata: Metadata
    public var firstSlideNumber: Int?
    /// `vbaProject.bin`。nilにするとマクロを取り除く。実行・解析・生成はしない。
    public var macroProject: Asset?
    public var signatureStatus: SignatureStatus { get }
    public internal(set) var sourceFormat: PresentationFormat?

    /// 標準の6レイアウトを持つマスターを作る。
    public init(size: Size = .widescreen, theme: Theme = .init(), slides: [Slide] = [], metadata: Metadata = .init())
    public init(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws

    /// レイアウトのプレースホルダーを持つスライドを加える。bodyがthrowしたら何も加えない。
    @discardableResult public mutating func addSlide(layout: LayoutSelector = .blank, at index: Int? = nil, _ body: (inout Slide) throws -> Void = { _ in }) throws -> String
    @discardableResult public mutating func editSlide<R>(id: String, _ body: (inout Slide) throws -> R) throws -> R
    public func layout(_ selector: LayoutSelector) throws -> SlideLayout
    @discardableResult public mutating func editLayout<R>(_ selector: LayoutSelector, _ body: (inout SlideLayout) throws -> R) throws -> R
    /// 種類と番号が合うプレースホルダーを移す。移せない要素は、いまの位置と文字を固定して残す。
    public mutating func changeLayout(ofSlide id: String, to layout: LayoutSelector) throws
    /// 署名を取り除く。以後の編集保存ができるようになる。
    public mutating func removeSignatures()

    /// 要素の元のXML。新しい要素ではnil。
    public func sourceXML(ofElement elementID: String, onSlide slideID: String) throws -> SourceXMLNode?
    public func data(for asset: Asset) throws -> Data
}
```

- `slides.append(Slide())`は引き続き使える。レイアウトを指定しないスライドは白紙のレイアウトに結び付く。
- テーマの色とフォントの変更は、値を代入するだけでよい。効果や線の組は元のテーマのものを残す。
- スライドが使っているレイアウトを配列から取り除くと、保存時に拒否する。
- 名前が同じレイアウトが複数のマスターにあれば、`.named`はthrowする。`.id`を使う。
- 既存ファイルをひな型にするときは、開いて`slides.removeAll()`し、`addSlide(layout:)`で作る。専用の入口は作らない。

```swift
// 例
func fromTemplate(_ template: URL, output: URL) throws {
    var deck = try Presentation(contentsOf: template)
    deck.slides.removeAll()
    deck.theme.colors.accent1 = .rgb("1779C4")
    try deck.addSlide(layout: .titleAndContent) { slide in
        try slide.setText("2027年度の計画", in: .title)
        try slide.setText("売上を10%伸ばす\n新店舗を2つ開く", in: .content)
        slide.transition = SlideTransition(.fade)
    }
    let result = try deck.write(to: output)
    print(result.warnings)
}
```

## 17. マクロと署名

| 操作 | API | 規則 |
|---|---|---|
| マクロ付き文書を新しく作る | `deck.macroProject = Asset(...)`、`write(as: .pptm)` | 呼出側が渡した`vbaProject.bin`をそのまま入れる。VBAのソースからは作らない |
| 別の文書のマクロを使う | `deck.macroProject = other.macroProject` | bytesは`other`から読んで渡す |
| PPTMをPPTXにする | `deck.macroProject = nil`、`write(as: .pptx)` | マクロが残ったままのPPTX保存は拒否する |
| 署名付き文書を編集する | `deck.removeSignatures()`の後で編集・保存 | 呼ばずに編集すると、現行どおり保存を拒否する |

署名し直す機能は設けない。鍵の管理は呼出側の責任が大きく、保存後の別処理として行える。

## 18. 保存・損失・形式の変換

0.1.0の`strict`は、失うもののない書き換えも警告として拒否する。そのため、このライブラリで作った文書の文字を直すだけでも、`strict`が既定の`transaction`は失敗する。「書き直した」と「失った」を分け、拒否の対象は失う場合だけにする。

```swift
// 宣言
public enum LossPolicy: Sendable, Equatable, Codable {
    /// 失う内容があれば、すべての箇所を挙げてthrowする。
    case reject
    /// 保存し、失った内容をwarningsで返す。
    case report
    /// 指定した機能の損失だけを認める。
    case allow(Set<FeatureID>)
}
public struct WriteOptions: Sendable, Equatable, Codable {
    public var losses: LossPolicy
    public var commentStyle: CommentStyle
    public var compress: Bool
    public init(losses: LossPolicy = .reject, commentStyle: CommentStyle = .threaded, compress: Bool = true)
}
public enum DiagnosticAction: String, Sendable, Codable {
    case preserved, unresolved, omitted, retainedUnreferenced, unverified
    /// 意味を変えずに書き直した。損失に数えない。
    case rewritten
    /// 出力に含まれない。
    case dropped
    /// 近い表現に置き換えた。
    case substituted
}
extension Presentation {
    public func write(as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> WriteResult
    public func write(to url: URL, as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> WriteResult
    public mutating func transaction(options: WriteOptions = .init(), _ body: (inout Presentation) throws -> Void) throws -> WriteResult
    /// 読み取りと保存の両方の警告を返す。
    public static func convert(_ source: URL, to output: URL, as format: PresentationFormat, readOptions: ReadOptions = .init(), writeOptions: WriteOptions = .init()) throws -> WriteResult
}
```

既定の`.reject`は、警告を返して保存するSwiftSheetsと異なる。既存の資料を直す用途が中心で、警告を読まずに上書きしたときの被害が大きいため。

それぞれに同名の`async`版を設け、`CodecSet`にも同じ入口を置く。`SlideError`に`lossyWrite([SlideDiagnostic])`を加え、保存前に全件を集めて返す。参照の破損・不正なモデル・未解釈の内容の変更は、`losses`の指定にかかわらず`unsafeEdit`または`invalidModel`で拒否する。

形式の扱い:

| 形式 | 読み取り | 保存 |
|---|---|---|
| PPTX・PPTM | 対応 | 作成・編集・ほかの形式からの変換 |
| ODP | 対応 | 作成・編集・変換を追加する。呼び方は`write(as: .odp)`だけで、専用APIは作らない |
| Keynote | `.key`を読む | 公開交換形式`.keyx`への書き出しだけ。`PresentationFormat`に`.keyx`、`Codec`に`.keyx`、`CapabilityProfile`に`.keynoteInterchange`があり、ほかのAPIは変えない。`.keyx`は読めない。`.key`への保存は作らない |
| 旧PPT・旧Keynote・SXI | 対応 | 作らない。ほかの形式へ変換する |

別形式への保存では、表せない機能が必ず出る。`losses`が`.reject`なら、何が失われるかの一覧がエラーで返り、`.report`なら保存して一覧を返す。機能ごとの可否は、既存の`CodecCapabilities`で事前に調べられる。

## 19. 「まだできないこと」との対応

| 0.1.0でできないこと | 使うAPI | 節 | 段階 |
|---|---|---|---|
| 文字を編集すると未対応の書式が落ちる | `TextBody.replaceText` / `setStyle(in:)`、run単位の保存 | 6、18 | 1 |
| 警告があると`strict`で保存できない | `WriteOptions.losses` | 18 | 1 |
| グラデーション・模様・画像の塗り | `Fill.gradient` / `.pattern` / `.image` | 3 | 2 |
| 影・光彩・反射・ぼかし | `Element.effects` | 3 | 2 |
| 画像の切り抜き・補正・代替文 | `Image.crop` / `mask` / `adjustments`、`Element.alternativeText` | 4 | 2 |
| 自由曲線・図形の調整値・接続 | `ShapePath`、`ShapeGeometry`、`addConnector` | 5 | 2 |
| 取り消し線・文字間隔・縦書き・段組み | `TextStyle`、`TextBody` | 6 | 2 |
| 結合セル・各辺の罫線・行列の増減 | `Table.merge`、`CellBorders`、`insertRows` | 7 | 2 |
| 署名付きファイルの編集 | `removeSignatures()` | 17 | 2 |
| マクロ付き文書の新規作成と除去 | `macroProject` | 17 | 2 |
| チャートの作成と編集 | `Chart`、`addChart`、`editChart` | 8 | 3 |
| プレースホルダーの作成、レイアウトの利用 | `addSlide(layout:)`、`setText(_:in:)` | 16 | 4 |
| 既存のテーマ・レイアウト・マスターの変更 | `theme`、`masters`、`editLayout`、`changeLayout` | 16 | 4 |
| 画面切り替え | `Slide.transition` | 12 | 5 |
| アニメーション | `Slide.animations`、`addAnimation` | 13 | 5 |
| 音声・動画 | `Media`、`addMedia` | 14 | 5 |
| コメント | `Slide.comments`、`addComment` | 15 | 6 |
| 数式 | `Equation`、`addEquation` | 10 | 6 |
| SmartArtの文字、新しい図解 | `editDiagram`、`addShapeDiagram` | 9 | 6 |
| 図形の立体・3Dモデル | `Shape3D`、`Scene3D`、`Model3D` | 11 | 6 |
| ODPの作成・編集・変換 | `write(as: .odp)`、`convert` | 18 | 7 |
| Keynoteへの書き出し | `write(as: .keyx)` | 18 | 8 |

## 20. 0.1.0からの移行

破壊的変更は段階1の0.2.0に集める。段階2以降は追加だけにし、呼出側の変更を求めない。そのため0.2.0では、後の段階で使う型と引数も宣言しておく。まだ保存できない機能を使った保存は、これまでどおり`unsafeEdit`になる。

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
| `Slide.timing` / `targetElementIDs` | `Slide.animations`。元の構造は`readSourceXML(at:)` |
| `Slide.comments` / `commentThreads` | `Slide.comments: [SlideComment]` |
| `Slide.layoutPath`、`readLayout(at:)`、`readMaster(at:)` | `Slide.layoutID`、`Presentation.masters` |
| `Presentation.sourceThemes: [ThemePart]` | `Presentation.masters[i].theme` |
| `Chart.groups` / `ChartData` / `ChartAxis` | `Chart.series` / `categories` / 各`Axis` |
| 各型の`rawXML`、`source`、`properties` | `Presentation.sourceXML(ofElement:onSlide:)` |
| `WriteOptions(strict:)` | `WriteOptions(losses:)` |

互換用の別名は残さない（SwiftSheetsの1.0前と同じ、B.53）。1.0より前なので、minorの更新で変える。`Codable`のJSONも形が変わる。0.1.0のJSONは読まない。

Keynote・ODP・旧形式だけにある詳細な読み取り値（式のtoken、独自の図形など）は、`NativeDetails`として`Presentation.nativeDetails(ofElement:onSlide:)`から返す。編集できない値を、編集できるモデルに混ぜないため。値の内容は0.1.0から減らさない。

## 21. 実装の段階と完了の条件

| 段階 | 版 | 内容 |
|---|---|---|
| 1 | 0.2.0 | 型の作り直し、run単位の保存、損失の規則 |
| 2 | 0.3.0 | 塗り・効果・画像・図形・文字・表、署名、マクロ |
| 3 | 0.4.0 | チャート |
| 4 | 0.5.0 | レイアウト・テーマ・プレースホルダー |
| 5 | 0.6.0 | 画面切り替え・アニメーション・音声と動画 |
| 6 | 0.7.0 | コメント・数式・図解・立体 |
| 7 | 0.8.0 | ODPの保存と変換 |
| 8 | 0.9.0 | Keynoteへの書き出し |

どの段階も、次の条件をすべて満たしたら完了とする。

1. 新規作成・既存の編集・未変更の保存を、別々のテストで確かめる。未変更の保存は全bytesが一致する。
2. 一つの要素だけを変えたとき、ほかのパーツとその要素の未対応の属性が残る。
3. 書いたファイルを読み直すと、IDを除いて同じモデルになる。
4. 拒否すべき入力の負例がある。検査を外すと、その負例が失敗する。
5. python-pptxで読め、LibreOfficeで再保存でき、PowerPointで修復を求められずに開く。
6. 架空のfixtureだけを使い、`docs/capabilities.json`とREADMEの対応表を同時に更新する。

段階に入る前に、実アプリで確かめる点:

| 段階 | 確かめること | 結果が悪い場合 |
|---|---|---|
| 1 | 要素の値を小さく保てるか。1,000要素の読み取り時間とメモリを0.1.0と比べる | 中身を共有storageに置く。公開APIは変えない |
| 3 | 自作の埋込ブックが、PowerPointの「データの編集」で開くか | 埋込ブックの構造を直す。APIは変えない |
| 4 | マスターを全部読む時間 | 使われたときに解析する。APIは変えない |
| 5 | 組み立てた時間構造を、PowerPointが修復せず、画面の一覧と順番が合うか | 作れる効果を絞り、`isAuthorable`に反映する |
| 6 | SmartArtの表示用図形の文字を直したとき、PowerPointが同じ結果を表示するか | 表示用図形を外す方式と比べる |
| 6 | 新形式コメントの必須属性、LibreOfficeとKeynoteでの見え方 | 既定の形式を見直す |

## 22. 対象外

次は元の内容を保持するだけで、作成・編集のAPIを設けない: OLE・ActiveX、手書き、カスタムショー、配布資料のマスター、オンライン動画の埋込、外部データの更新、フォントの埋込、再暗号化。描画・再生・文字の計測は、このライブラリの責務に含めない。
