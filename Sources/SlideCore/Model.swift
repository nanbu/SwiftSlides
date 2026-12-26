import Foundation

/// ポイント単位のサイズ。1 pt = 1/72 inch = 12,700 EMU。
public struct Size: Sendable, Hashable, Codable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
    public static let widescreen = Size(width: 960, height: 540)
    public static let standard = Size(width: 720, height: 540)
}
public struct Point: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}
/// ポイント単位の矩形。グループ内では親のローカル座標。
public struct Rect: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var size: Size { .init(width: width, height: height) }
    public func inset(by i: Insets) -> Rect { .init(x: x + i.left, y: y + i.top, width: width - i.left - i.right, height: height - i.top - i.bottom) }
}
/// 各辺からの長さ（pt）または割合。
public struct Insets: Sendable, Hashable, Codable {
    public var top: Double
    public var left: Double
    public var bottom: Double
    public var right: Double
    public init(top: Double = 0, left: Double = 0, bottom: Double = 0, right: Double = 0) { self.top = top; self.left = left; self.bottom = bottom; self.right = right }
    public init(_ all: Double) { self.init(top: all, left: all, bottom: all, right: all) }
    public static let zero = Insets()
}
public struct Group: Sendable, Hashable, Codable {
    public var children: [Element]
    /// 子の座標領域。`Element.frame`へ縮尺して配置される。
    public var childFrame: Rect
    public init(children: [Element], childFrame: Rect) { self.children = children; self.childFrame = childFrame }
}
/// 意味を解釈していない内容。
public struct OpaqueContent: Sendable, Hashable, Codable {
    /// 元形式での種類（`oleObj`、`contentPart`など）。
    public let kind: String
    public let summary: String
    package init(kind: String, summary: String) { self.kind = kind; self.summary = summary }
}
/// スライド上の一つの要素。共通の属性と、種類ごとの`content`を持つ。idはスライド内で一意。
public struct Element: Sendable, Hashable, Codable, Identifiable {
    public enum Content: Sendable, Hashable, Codable {
        indirect case shape(Shape)
        indirect case connector(Connector)
        indirect case image(Image)
        indirect case table(Table)
        indirect case chart(Chart)
        indirect case diagram(Diagram)
        indirect case media(Media)
        indirect case model3D(Model3D)
        indirect case group(Group)
        /// 意味を解釈していない内容。読み取りだけが作り、保存では元のまま残す。
        indirect case opaque(OpaqueContent)
        package var name: String {
            switch self { case .shape: "shape"; case .connector: "connector"; case .image: "image"; case .table: "table"; case .chart: "chart"; case .diagram: "diagram"; case .media: "media"; case .model3D: "model3D"; case .group: "group"; case .opaque: "opaque" }
        }
    }
    /// 多くの要素が使わない属性。すべて既定値なら箱を持たない。
    private struct Extra: Sendable, Hashable, Codable {
        var effects: Effects?
        var scene3D: Scene3D?
        var shape3D: Shape3D?
        var link: Link?
        var placeholder: Placeholder?
    }
    private enum CodingKeys: String, CodingKey {
        case id, name, contentStorage = "content", frameStorage = "frame", rotationStorage = "rotation", flipHStorage = "isFlippedHorizontally", flipVStorage = "isFlippedVertically"
        case isHidden, fill, stroke, box = "extra", alternativeText, isDecorative
    }
    public var id: String
    public var name: String
    private var contentStorage: Content
    private var frameStorage: Rect?
    private var rotationStorage: Double
    private var flipHStorage: Bool
    private var flipVStorage: Bool
    public var isHidden: Bool
    public var fill: Fill?
    public var stroke: Stroke?
    private var box: Box<Extra>?
    /// 画像だけでなく、チャート・動画・図解にも付ける。
    public var alternativeText: String?
    public var isDecorative: Bool

    private subscript<T: Equatable>(extra key: WritableKeyPath<Extra, T?>) -> T? {
        get { box?.value[keyPath: key] }
        set {
            var value = box?.value ?? Extra()
            guard value[keyPath: key] != newValue else { return }
            value[keyPath: key] = newValue; box = value == Extra() ? nil : Box(value)
        }
    }
    public var effects: Effects? { get { self[extra: \.effects] } set { self[extra: \.effects] = newValue } }
    public var scene3D: Scene3D? { get { self[extra: \.scene3D] } set { self[extra: \.scene3D] = newValue } }
    public var shape3D: Shape3D? { get { self[extra: \.shape3D] } set { self[extra: \.shape3D] = newValue } }
    public var link: Link? { get { self[extra: \.link] } set { self[extra: \.link] = newValue } }
    public var placeholder: Placeholder? { get { self[extra: \.placeholder] } set { self[extra: \.placeholder] = newValue } }

    public var content: Content { get { contentStorage } set { contentStorage = newValue; adoptConnectorPoints() } }
    /// nilは継承または未指定。サイズを計算した結果ではない。
    public var frame: Rect? { get { frameStorage } set { frameStorage = newValue; updateConnectorPoints() } }
    public var rotation: Double { get { rotationStorage } set { rotationStorage = newValue; updateConnectorPoints() } }
    public var isFlippedHorizontally: Bool { get { flipHStorage } set { flipHStorage = newValue; updateConnectorPoints() } }
    public var isFlippedVertically: Bool { get { flipVStorage } set { flipVStorage = newValue; updateConnectorPoints() } }

    /// frameを省いた接続線は、両端の位置からframeを決める。
    public init(id: String = UUID().uuidString, name: String = "", content: Content, frame: Rect? = nil) {
        self.init(id: id, name: name, content: content, frame: frame, rotation: 0, flipH: false, flipV: false)
        adoptConnectorPoints()
    }
    /// 読み取り用。配置から接続線の端点を決める。
    package init(id: String, name: String, content: Content, frame: Rect?, rotation: Double, flipH: Bool, flipV: Bool) {
        self.id = id; self.name = name; contentStorage = content; frameStorage = frame; rotationStorage = rotation; flipHStorage = flipH; flipVStorage = flipV
        isHidden = false; box = nil; isDecorative = false
        updateConnectorPoints()
    }

    /// 反転と回転を適用した、線の始点と終点。
    private var connectorPoints: (Point, Point)? {
        guard let f = frameStorage else { return nil }
        let start = Point(x: flipHStorage ? f.maxX : f.minX, y: flipVStorage ? f.maxY : f.minY), end = Point(x: flipHStorage ? f.minX : f.maxX, y: flipVStorage ? f.minY : f.maxY)
        return (Self.rotate(start, around: f, by: rotationStorage), Self.rotate(end, around: f, by: rotationStorage))
    }
    private static func rotate(_ p: Point, around f: Rect, by degrees: Double) -> Point {
        guard degrees != 0 else { return p }
        let a = degrees * .pi / 180, x = p.x - f.midX, y = p.y - f.midY
        return .init(x: f.midX + x * cos(a) - y * sin(a), y: f.midY + x * sin(a) + y * cos(a))
    }
    /// 枠の中の割合で表した点へ、反転と回転を適用する。
    package func placed(_ unit: Point, in f: Rect) -> Point {
        Self.rotate(.init(x: f.x + (flipHStorage ? 1 - unit.x : unit.x) * f.width, y: f.y + (flipVStorage ? 1 - unit.y : unit.y) * f.height), around: f, by: rotationStorage)
    }
    private mutating func updateConnectorPoints() {
        guard case .connector(var connector) = contentStorage, let (start, end) = connectorPoints else { return }
        if case .point = connector.start { connector.start = .point(start) }
        if case .point = connector.end { connector.end = .point(end) }
        contentStorage = .connector(connector)
    }
    private mutating func adoptConnectorPoints() {
        guard case .connector(let connector) = contentStorage else { return }
        let current = connectorPoints
        var start = current?.0, end = current?.1
        if case .point(let p) = connector.start { start = p }
        if case .point(let p) = connector.end { end = p }
        guard let start, let end, current.map({ $0.0 != start || $0.1 != end }) ?? true else { return }
        // 回転は中点を変えない。中点を中心に戻した対角の点が、回転前の角になる。
        let middle = Rect(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2, width: 0, height: 0)
        let a = Self.rotate(start, around: middle, by: -rotationStorage), b = Self.rotate(end, around: middle, by: -rotationStorage)
        frameStorage = .init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        flipHStorage = b.x < a.x; flipVStorage = b.y < a.y
    }

    public var text: TextBody? { if case .shape(let shape) = contentStorage { shape.text } else { nil } }
    public var image: Image? { if case .image(let image) = contentStorage { image } else { nil } }
    public var table: Table? { if case .table(let table) = contentStorage { table } else { nil } }
    public var chart: Chart? { if case .chart(let chart) = contentStorage { chart } else { nil } }
    public var diagram: Diagram? { if case .diagram(let diagram) = contentStorage { diagram } else { nil } }
    public var media: Media? { if case .media(let media) = contentStorage { media } else { nil } }
    public var children: [Element] { if case .group(let group) = contentStorage { group.children } else { [] } }
    public var plainText: String {
        switch contentStorage {
        case .shape(let shape): shape.text?.plainText ?? ""
        case .table(let table): table.plainText
        case .diagram(let diagram): diagram.plainText
        case .group(let group): group.children.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n")
        default: ""
        }
    }
}
/// 一枚のスライド。idはPresentation内で一意。既存スライドのidentityを維持する。
public struct Slide: Sendable, Hashable, Codable, Identifiable {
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
    /// `Presentation.masters`のレイアウトを指すID。nilなら白紙のレイアウトに結び付く。変えるには`changeLayout(ofSlide:to:)`を使う。
    public package(set) var layoutID: String?
    public init(id: String = UUID().uuidString, name: String = "", elements: [Element] = [], notes: TextBody? = nil, background: Fill? = nil) {
        self.id = id; self.name = name; self.elements = elements; self.notes = notes; self.background = background
        isHidden = false; transition = nil; animations = []; comments = []; showsMasterShapes = nil; layoutID = nil
    }
    public var plainText: String { elements.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n") }
    /// テキストボックスを末尾へ追加し、そのIDを返す。
    @discardableResult public mutating func addText(_ text: String, frame: Rect, style: TextStyle = .init(), alignment: TextAlignment? = nil, name: String = "", alternativeText: String? = nil) -> String {
        add(.init(name: name, content: .shape(.init(text: .init(text, style: style, alignment: alignment), isTextBox: true)), frame: frame), alternativeText)
    }
    /// 数式だけを入れたテキストボックスを末尾へ追加し、そのIDを返す。大きさと色は`style`で指定する。
    @discardableResult public mutating func addEquation(_ equation: Equation, frame: Rect, style: TextStyle = .init(), name: String = "", alternativeText: String? = nil) -> String {
        var run = TextRun(equation: equation); run.style = style
        return add(.init(name: name, content: .shape(.init(text: .init(paragraphs: [.init(runs: [run])]), isTextBox: true)), frame: frame), alternativeText)
    }
    @discardableResult public mutating func addShape(_ geometry: ShapeGeometry = .rectangle, frame: Rect, fill: Fill? = nil, stroke: Stroke? = nil, text: TextBody? = nil, name: String = "", alternativeText: String? = nil) -> String {
        var element = Element(name: name, content: .shape(.init(geometry, text: text)), frame: frame)
        element.fill = fill; element.stroke = stroke; return add(element, alternativeText)
    }
    /// 始点・終点から線を配置する。矢印や破線はStrokeで指定する。
    @discardableResult public mutating func addLine(from start: Point, to end: Point, stroke: Stroke = .init(), geometry: ShapeGeometry = .straightConnector, name: String = "", alternativeText: String? = nil) -> String {
        var element = Element(name: name, content: .connector(.init(geometry, start: .point(start), end: .point(end))))
        element.stroke = stroke; return add(element, alternativeText)
    }
    /// 画素数を読めない画像では、`fit`と`fill`も`stretch`と同じ配置になる。
    @discardableResult public mutating func addImage(_ image: Image, frame: Rect, contentMode: Image.ContentMode = .stretch, name: String = "", alternativeText: String? = nil) -> String {
        var image = image, frame = frame
        if contentMode != .stretch, let w = image.pixelWidth, let h = image.pixelHeight, frame.width > 0, frame.height > 0 {
            let ratio = (Double(w) / Double(h)) / (frame.width / frame.height)
            if contentMode == .fit {
                let width = ratio >= 1 ? frame.width : frame.width * ratio, height = ratio >= 1 ? frame.height / ratio : frame.height
                frame = .init(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
            } else if ratio > 1 { image.crop.left = (1 - 1 / ratio) / 2; image.crop.right = image.crop.left }
            else if ratio < 1 { image.crop.top = (1 - ratio) / 2; image.crop.bottom = image.crop.top }
        }
        return add(.init(name: name, content: .image(image), frame: frame), alternativeText)
    }
    /// GLBの3Dモデル。形が読めない・別のファイルを参照するモデルは、保存でthrowする。
    /// `poster`は描かないので、向きを変えたら差し替える。
    @discardableResult public mutating func addModel3D(_ model: Model3D, frame: Rect, name: String = "", alternativeText: String? = nil) -> String {
        add(.init(name: name, content: .model3D(model), frame: frame), alternativeText)
    }
    @discardableResult public mutating func addChart(_ chart: Chart, frame: Rect, name: String = "", alternativeText: String? = nil) -> String {
        add(.init(name: name, content: .chart(chart), frame: frame), alternativeText)
    }
    @discardableResult public mutating func addTable(_ table: Table, frame: Rect, name: String = "", alternativeText: String? = nil) -> String {
        add(.init(name: name, content: .table(table), frame: frame), alternativeText)
    }
    mutating func add(_ element: Element, _ alternativeText: String?) -> String {
        var element = element
        if let alternativeText { element.alternativeText = alternativeText }
        elements.append(element); return element.id
    }

    /// 図形・グループ・表の文字を置き換え、件数を返す。書式は維持する。ノートは対象外。
    @discardableResult public mutating func replaceText(_ target: String, with replacement: String) -> Int {
        func replace(_ elements: inout [Element]) -> Int {
            var count = 0
            for i in elements.indices {
                switch elements[i].content {
                case .shape(var shape):
                    if let n = shape.text?.replaceText(target, with: replacement), n > 0 { elements[i].content = .shape(shape); count += n }
                case .group(var group):
                    let n = replace(&group.children); if n > 0 { elements[i].content = .group(group); count += n }
                case .table(var table):
                    var n = 0
                    for row in table.rows.indices { for column in table.rows[row].indices { n += table.rows[row][column].text.replaceText(target, with: replacement) } }
                    if n > 0 { elements[i].content = .table(table); count += n }
                default: break
                }
            }
            return count
        }
        return replace(&elements)
    }
    /// 該当するプレースホルダーのID。見つからない、または一つに決まらなければthrowする。
    public func placeholderID(_ selector: PlaceholderSelector) throws -> String {
        func all(_ elements: [Element]) -> [Element] { elements.flatMap { [$0] + all($0.children) } }
        let matches = all(elements).filter { element in
            guard let placeholder = element.placeholder else { return false }
            switch selector {
            case .title: return [.title, .centeredTitle].contains(placeholder.kind)
            case .subtitle: return placeholder.kind == .subtitle
            case .content: return [.body, .object].contains(placeholder.kind)
            case .date: return placeholder.kind == .date
            case .footer: return placeholder.kind == .footer
            case .slideNumber: return placeholder.kind == .slideNumber
            case .index(let index): return (placeholder.index ?? 0) == index
            }
        }
        guard matches.count == 1 else { throw SlideError.invalidModel(detail: matches.isEmpty ? "該当するプレースホルダーがありません" : "プレースホルダーが一つに決まりません") }
        return matches[0].id
    }
}
/// 文書プロパティ。日時・作者は指定された値だけを保存する。
public struct Metadata: Sendable, Hashable, Codable {
    public var title: String?
    public var subject: String?
    /// 最初に作った人。
    public var creator: String?
    public var description: String?
    public var keywords: String?
    /// 最後に保存した人。
    public var lastModifiedBy: String?
    public var created: Date?
    public var modified: Date?
    public var lastPrinted: Date?
    /// 保存した回数など、文書が持つ改訂の番号。ODPには0以上の整数だけを保存できる。
    public var revision: String?
    /// `ja-JP`のような言語タグ。
    public var language: String?
    /// ODPには保存できない。
    public var category: String?
    /// 「下書き」「最終版」などの状態。ODPには保存できない。
    public var contentStatus: String?
    /// ODPには保存できない。
    public var version: String?
    /// ODPには保存できない。
    public var identifier: String?
    public init(title: String? = nil, subject: String? = nil, creator: String? = nil, description: String? = nil, keywords: String? = nil, lastModifiedBy: String? = nil,
                created: Date? = nil, modified: Date? = nil, lastPrinted: Date? = nil, revision: String? = nil, language: String? = nil,
                category: String? = nil, contentStatus: String? = nil, version: String? = nil, identifier: String? = nil) {
        self.title = title; self.subject = subject; self.creator = creator; self.description = description; self.keywords = keywords; self.lastModifiedBy = lastModifiedBy
        self.created = created; self.modified = modified; self.lastPrinted = lastPrinted; self.revision = revision; self.language = language
        self.category = category; self.contentStatus = contentStatus; self.version = version; self.identifier = identifier
    }
}
/// 形式中立のスライド文書。読み取った原本は値と共に保持される。
public struct Presentation: Sendable {
    public var size: Size
    public var slides: [Slide]
    /// PPTXのマスターとレイアウト。ほかの形式では空。
    public var masters: [SlideMaster]
    /// 先頭のマスターのテーマ。マスターがなければ既定のテーマを返す。
    public var theme: Theme {
        get { masters.first?.theme ?? .init() }
        set { if masters.isEmpty { masters = [.standard(theme: newValue, size: size)] } else { masters[0].theme = newValue } }
    }
    public var metadata: Metadata
    public var firstSlideNumber: Int?
    /// マクロの`vbaProject.bin`。nilにするとマクロを取り除く。実行・解析・生成はしない。
    /// マクロを持つ文書は`write(as: .pptm)`で保存する。
    public var macroProject: Asset?
    package var removesSignatures = false
    public package(set) var sourceFormat: PresentationFormat?
    public package(set) var readWarnings: [SlideDiagnostic]
    public package(set) var packageParts: [PackagePart]
    package var storage: Preservation?
    package var slideClones: [String: SlideClone] = [:]
    package var detailSource: NativeDetailSource?
    /// 標準の6レイアウトを持つマスターを作る。レイアウトの位置は`size`から決まる。
    public init(size: Size = .widescreen, theme: Theme = .init(), slides: [Slide] = [], metadata: Metadata = .init()) {
        self.size = size; self.slides = slides; masters = [.standard(theme: theme, size: size)]; self.metadata = metadata
        firstSlideNumber = nil; macroProject = nil; sourceFormat = nil; readWarnings = []; packageParts = []; storage = nil
    }
    public var plainText: String { slides.map(\.plainText).joined(separator: "\n\n") }
    /// 文書の中のパーツを必要時に展開・CRC検査する。
    public func asset(at path: String) throws -> Data {
        try assetSync(at: path)
    }
    @concurrent public func asset(at path: String) async throws -> Data { try OperationCancellation.observing { try assetSync(at: path) } }
    private func assetSync(at path: String) throws -> Data {
        try OperationCancellation.check()
        for clone in slideClones.values {
            if let data = clone.parts[path] { return data }
        }
        guard let storage else { throw SlideError.missingPart(path: path) }
        let data = try storage.archive.read(path)
        try OperationCancellation.check(); return data
    }
    /// 資源のbytes。外部の資源は取得せずthrowする。
    public func data(for asset: Asset) throws -> Data {
        if let path = asset.partPath { return try assetSync(at: path) }
        guard let data = try asset.suppliedData() else { throw SlideError.missingPart(path: "外部の資源は取得しません") }
        return data
    }
    public enum SignatureStatus: Sendable, Hashable {
        case unsigned
        /// 有効性は検証していない。
        case signed(count: Int)
    }
    /// PPTX・PPTM・ODPの署名の状態。ほかの形式の署名は`readWarnings`で確かめる。
    public var signatureStatus: SignatureStatus {
        guard !removesSignatures else { return .unsigned }
        let parts = signatureParts
        return parts.isEmpty ? .unsigned : .signed(count: max(1, parts.filter { $0.hasSuffix(".xml") }.count))
    }
    package var signatureParts: [String] {
        guard let storage else { return [] }
        if sourceFormat == .odp { return storage.archive.paths.filter { $0.hasPrefix("META-INF/") && $0.hasSuffix("signatures.xml") } }
        guard sourceFormat == .pptx || sourceFormat == .pptm else { return [] }
        return storage.archive.paths.filter { $0.hasPrefix("_xmlsignatures/") && !$0.hasSuffix("/") }
    }
    /// 署名を取り除く。以後の編集保存ができるようになる。署名がなければ何もしない。
    public mutating func removeSignatures() { if signatureStatus != .unsigned { removesSignatures = true } }
    package mutating func addReadWarning(_ value: SlideDiagnostic) { readWarnings.append(value) }
    package mutating func preserve(_ value: Preservation, format: PresentationFormat, warnings: [SlideDiagnostic], parts: [PackagePart], details: NativeDetailSource) {
        storage = value; sourceFormat = format; readWarnings = warnings; packageParts = parts; detailSource = details
    }
}
/// パッケージパーツの検査情報。expandedSizeは宣言値でありメモリ使用量ではない。
public struct PackagePart: Sendable, Hashable, Codable {
    public var path: String
    public var contentType: String?
    public var compressedSize: Int
    public var expandedSize: Int
    public init(path: String, contentType: String?, compressedSize: Int, expandedSize: Int) { self.path = path; self.contentType = contentType; self.compressedSize = compressedSize; self.expandedSize = expandedSize }
}
extension Presentation: Equatable {
    /// 内容と、保存に使う元の情報が同じなら等しい。`readWarnings`と`packageParts`は比べない。
    public static func == (a: Presentation, b: Presentation) -> Bool {
        a.size == b.size && a.firstSlideNumber == b.firstSlideNumber && a.sourceFormat == b.sourceFormat && a.removesSignatures == b.removesSignatures
            && a.metadata == b.metadata && a.slides == b.slides && a.masters == b.masters && a.macroProject == b.macroProject
            && a.slideClones == b.slideClones && a.storage?.notesOmitted == b.storage?.notesOmitted && a.storage?.data == b.storage?.data
    }
}
package struct Preservation: Sendable {
    package let data: Data
    package let archive: PackageArchive
    package let mainPart: String
    package let limits: PackageLimits
    /// 詳細値を読み直すときも、読み取り時に渡された外部workbookの供給元を使う。
    package var workbookProvider: (@Sendable (PartReference) throws -> Data)?
    package let originalSize: Size
    package let originalSlides: [Slide]
    package let originalMetadata: Metadata
    package let originalMasters: [SlideMaster]
    package let originalFirstSlideNumber: Int?
    package let originalMacroProject: Asset?
    package let slidePaths: [String: String]
    package let notesPaths: [String: String]
    package let notesOmitted: Bool
    package init(data: Data, archive: PackageArchive, mainPart: String, limits: PackageLimits, original: Presentation, slidePaths: [String: String], notesPaths: [String: String], notesOmitted: Bool) {
        self.data = data; self.archive = archive; self.mainPart = mainPart; self.limits = limits; originalSize = original.size; originalSlides = original.slides; originalMetadata = original.metadata; originalMasters = original.masters
        originalFirstSlideNumber = original.firstSlideNumber; originalMacroProject = original.macroProject; self.slidePaths = slidePaths; self.notesPaths = notesPaths; self.notesOmitted = notesOmitted
    }
}
