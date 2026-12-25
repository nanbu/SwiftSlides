import Foundation

/// 元形式だけにある詳細な値。共通モデルに含めず、求められたときに原本から読む。編集はできない。
///
/// 入れ子の型は、元形式の値を解釈せずに持つ。編集後のモデルとは同期しない。
public struct NativeDetails: Sendable, Equatable, Codable {
    /// 文書全体の既定文字。
    public let defaultTextStyle: TextListStyle?
    /// テーマとtheme overrideの定義。継承と色変換は解決しない。
    public let themes: [ThemePart]
    package init(defaultTextStyle: TextListStyle? = nil, themes: [ThemePart] = []) { self.defaultTextStyle = defaultTextStyle; self.themes = themes }
}

extension NativeDetails {
    /// 図形、線、画像、表、グループ、未解釈要素。idはスライド内で一意。
    public struct Element: Sendable, Equatable, Codable, Identifiable {
        private struct Values: Sendable, Equatable, Codable {
            private enum CodingKeys: String, CodingKey {
                case nativeGeometry
                case sourceProperties
                case nativeObjectID
                case media
                case nativeFeatures
                case id
                case name
                case kind
                case isTextBox
                case frame
                case rotation
                case isFlippedHorizontally = "flipHorizontal"
                case isFlippedVertically = "flipVertical"
                case geometry
                case transform2D
                case textPath
                case geometryEngine
                case customGeometry
                case enhancedGeometry
                case equation
                case effects
                case model3D
                case spatialGeometry
                case scene3D
                case shape3D
                case chart
                case diagram
                case fill
                case stroke
                case text
                case image
                case table
                case children
                case childFrame
                case placeholder
                case startConnection
                case endConnection
                case isHidden
                case isDecorative
                case alternativeText
                case link
                case sourceKind
                case rawXML
            }
            var nativeGeometry: NativeGeometry?
            var sourceProperties: SourceXMLNode?
            var nativeObjectID: UInt64?
            var media: [MediaReference]?
            var nativeFeatures: [NativeFeatureDescriptor]?
            var id: String
            var name: String
            var kind: Kind
            var isTextBox: Bool = false
            var frame: Rect?
            var rotation: Double = 0
            var isFlippedHorizontally: Bool = false
            var isFlippedVertically: Bool = false
            var geometry: ShapeGeometry?
            var transform2D: DrawingTransform?
            var textPath: TextPathProperties?
            var geometryEngine: String?
            var customGeometry: CustomGeometry?
            var enhancedGeometry: EnhancedGeometry?
            var equation: Equation?
            var effects: ElementEffects?
            var model3D: Model3DReference?
            var spatialGeometry: SpatialGeometry?
            var scene3D: Scene3D?
            var shape3D: Shape3D?
            var chart: Chart?
            var diagram: Diagram?
            var fill: Fill?
            var stroke: Stroke?
            var text: TextBody?
            var image: Image?
            var table: Table?
            var children: [Element]
            var childFrame: Rect?
            var placeholder: Placeholder?
            var startConnection: ConnectionReference?
            var endConnection: ConnectionReference?
            var isHidden: Bool?
            var isDecorative: Bool?
            var alternativeText: String?
            var link: Link?
            var sourceKind: String?
            var rawXML: String?
        }
        /// 項目が多いので、中身は共有の置き場に持ち、書き換えるときだけ写す。
        private final class Storage: @unchecked Sendable { var values: Values; init(_ values: Values) { self.values = values } }
        private var storage: Storage
        private mutating func own() { if !isKnownUniquelyReferenced(&storage) { storage = .init(storage.values) } }
        public static func == (a: Element, b: Element) -> Bool { a.storage === b.storage || a.storage.values == b.storage.values }
        public init(from decoder: any Decoder) throws { storage = .init(try Values(from: decoder)) }
        public func encode(to encoder: any Encoder) throws { try storage.values.encode(to: encoder) }

        public var nativeGeometry: NativeGeometry? { get { storage.values.nativeGeometry } set { own(); storage.values.nativeGeometry = newValue } }
        /// 直接属性・省略・未知内容を全て取得するための原本構造。編集用モデルではない。
        public var sourceProperties: SourceXMLNode? { get { storage.values.sourceProperties } set { own(); storage.values.sourceProperties = newValue } }
        /// 形式固有のバイナリobject identity。意味未解釈の内容はcodecの原本索引で取得する。
        public var nativeObjectID: UInt64? { get { storage.values.nativeObjectID } set { own(); storage.values.nativeObjectID = newValue } }
        public var media: [MediaReference]? { get { storage.values.media } set { own(); storage.values.media = newValue } }
        public var nativeFeatures: [NativeFeatureDescriptor]? { get { storage.values.nativeFeatures } set { own(); storage.values.nativeFeatures = newValue } }
        public enum Kind: String, Sendable, Codable { case shape, connector, image, table, group, opaque }
        public var id: String { get { storage.values.id } set { own(); storage.values.id = newValue } }
        public var name: String { get { storage.values.name } set { own(); storage.values.name = newValue } }
        public var kind: Kind { get { storage.values.kind } set { own(); storage.values.kind = newValue } }
        /// テキストボックスと図形中のラベルを区別する。
        public var isTextBox: Bool { get { storage.values.isTextBox } set { own(); storage.values.isTextBox = newValue } }
        /// nilは継承または未指定。サイズを計算した結果ではない。
        public var frame: Rect? { get { storage.values.frame } set { own(); storage.values.frame = newValue } }
        public var rotation: Double { get { storage.values.rotation } set { own(); storage.values.rotation = newValue } }
        public var isFlippedHorizontally: Bool { get { storage.values.isFlippedHorizontally } set { own(); storage.values.isFlippedHorizontally = newValue } }
        public var isFlippedVertically: Bool { get { storage.values.isFlippedVertically } set { own(); storage.values.isFlippedVertically = newValue } }
        public var geometry: ShapeGeometry? { get { storage.values.geometry } set { own(); storage.values.geometry = newValue } }
        public var transform2D: DrawingTransform? { get { storage.values.transform2D } set { own(); storage.values.transform2D = newValue } }
        public var textPath: TextPathProperties? { get { storage.values.textPath } set { own(); storage.values.textPath = newValue } }
        public var geometryEngine: String? { get { storage.values.geometryEngine } set { own(); storage.values.geometryEngine = newValue } }
        public var customGeometry: CustomGeometry? { get { storage.values.customGeometry } set { own(); storage.values.customGeometry = newValue } }
        public var enhancedGeometry: EnhancedGeometry? { get { storage.values.enhancedGeometry } set { own(); storage.values.enhancedGeometry = newValue } }
        /// ODP objectの数式。inline数式はTextRun.equationに保持する。
        public var equation: Equation? { get { storage.values.equation } set { own(); storage.values.equation = newValue } }
        public var effects: ElementEffects? { get { storage.values.effects } set { own(); storage.values.effects = newValue } }
        public var model3D: Model3DReference? { get { storage.values.model3D } set { own(); storage.values.model3D = newValue } }
        public var spatialGeometry: SpatialGeometry? { get { storage.values.spatialGeometry } set { own(); storage.values.spatialGeometry = newValue } }
        public var scene3D: Scene3D? { get { storage.values.scene3D } set { own(); storage.values.scene3D = newValue } }
        public var shape3D: Shape3D? { get { storage.values.shape3D } set { own(); storage.values.shape3D = newValue } }
        public var chart: Chart? { get { storage.values.chart } set { own(); storage.values.chart = newValue } }
        public var diagram: Diagram? { get { storage.values.diagram } set { own(); storage.values.diagram = newValue } }
        public var fill: Fill? { get { storage.values.fill } set { own(); storage.values.fill = newValue } }
        public var stroke: Stroke? { get { storage.values.stroke } set { own(); storage.values.stroke = newValue } }
        public var text: TextBody? { get { storage.values.text } set { own(); storage.values.text = newValue } }
        public var image: Image? { get { storage.values.image } set { own(); storage.values.image = newValue } }
        public var table: Table? { get { storage.values.table } set { own(); storage.values.table = newValue } }
        public var children: [Element] { get { storage.values.children } set { own(); storage.values.children = newValue } }
        /// グループ内座標領域。frameへ縮尺して配置される。
        public var childFrame: Rect? { get { storage.values.childFrame } set { own(); storage.values.childFrame = newValue } }
        public var placeholder: Placeholder? { get { storage.values.placeholder } set { own(); storage.values.placeholder = newValue } }
        public var startConnection: ConnectionReference? { get { storage.values.startConnection } set { own(); storage.values.startConnection = newValue } }
        public var endConnection: ConnectionReference? { get { storage.values.endConnection } set { own(); storage.values.endConnection = newValue } }
        public var isHidden: Bool? { get { storage.values.isHidden } set { own(); storage.values.isHidden = newValue } }
        public var isDecorative: Bool? { get { storage.values.isDecorative } set { own(); storage.values.isDecorative = newValue } }
        /// 図形・画像・表などの代替文。
        public var alternativeText: String? { get { storage.values.alternativeText } set { own(); storage.values.alternativeText = newValue } }
        /// 要素全体のクリック時リンク。
        public var link: Link? { get { storage.values.link } set { own(); storage.values.link = newValue } }
        /// 解釈していない内容の、元形式での種類。
        public var sourceKind: String? { get { storage.values.sourceKind } set { own(); storage.values.sourceKind = newValue } }
        /// 保存で保全される未解釈XMLの説明用コピー。編集不可。
        public package(set) var rawXML: String? { get { storage.values.rawXML } set { own(); storage.values.rawXML = newValue } }
        public init(id: String = UUID().uuidString, name: String = "", kind: Kind = .shape, frame: Rect? = nil, geometry: ShapeGeometry? = .rectangle, fill: Fill? = nil, stroke: Stroke? = nil, text: TextBody? = nil, image: Image? = nil, table: Table? = nil, children: [Element] = [], childFrame: Rect? = nil) {
            storage = .init(.init(id: id, name: name, kind: kind, frame: frame, geometry: geometry, fill: fill, stroke: stroke, text: text, image: image, table: table, children: children, childFrame: childFrame))
        }
        public var plainText: String { text?.plainText ?? equation?.lexicalText ?? table?.plainText ?? children.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n") }
        package mutating func setRawXML(_ value: String) { rawXML = value }
    }
    /// 接続線がつながる要素と、形状ごとの接続点番号。
    public struct ConnectionReference: Sendable, Equatable, Codable {
        public var elementID: String
        public var site: Int
        public init(elementID: String, site: Int) { self.elementID = elementID; self.site = site }
    }
    /// 一枚のスライド。
    public struct Slide: Sendable, Equatable, Codable, Identifiable {
        private enum CodingKeys: String, CodingKey {
            case sizeOverride
            case media
            case commentThreads
            case transition
            case timing
            case comments
            case nativeFeatures
            case id
            case name
            case isHidden
            case background
            case elements
            case notes
            case layoutPath
            case showsMasterShapes = "showMasterShapes"
            case colorMapOverride
            case usesMasterColorMapping
            case backgroundReference
            case themeOverridePath
        }

        /// 文書既定寸法と異なるページの直接寸法（pt）。
        public var sizeOverride: Size?
        public var media: [MediaReference]?
        public var commentThreads: [CommentThread]?
        public var transition: SlideTransition?
        public var timing: SlideTiming?
        public var comments: [SlideComment]?
        public var nativeFeatures: [NativeFeatureDescriptor]?
        public var id: String
        public var name: String
        public var isHidden: Bool
        public var background: Fill?
        public var elements: [Element]
        public var notes: TextBody?
        /// 読み取ったレイアウトへのパッケージ参照。
        public var layoutPath: String?
        public var showsMasterShapes: Bool?
        public var colorMapOverride: [String: String]?
        public var usesMasterColorMapping: Bool?
        public var backgroundReference: StyleReference?
        public var themeOverridePath: String?
        public init(id: String = UUID().uuidString, name: String = "", elements: [Element] = [], notes: TextBody? = nil, background: Fill? = nil) {
            self.id = id; self.name = name; self.elements = elements; self.notes = notes; self.background = background; self.isHidden = false; self.layoutPath = nil; self.showsMasterShapes = nil; self.colorMapOverride = nil; self.usesMasterColorMapping = nil; self.backgroundReference = nil; self.themeOverridePath = nil
        }
        public var plainText: String { elements.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n") }
    }
    /// 原本テーマの投影。フォント名・色参照を直接読み、見た目の解決済み値とは区別する。
    public struct ThemePart: Sendable, Equatable, Codable {
        public var path: String
        public var name: String
        public var titleFont: Font
        public var bodyFont: Font
        public var colors: [String: Color]
        public var effectStyles: [ElementEffects]?
        public var isOverride: Bool?
        public init(path: String, name: String, titleFont: Font, bodyFont: Font, colors: [String: Color], effectStyles: [ElementEffects]? = nil, isOverride: Bool? = nil) { self.isOverride = isOverride; self.effectStyles = effectStyles; self.path = path; self.name = name; self.titleFont = titleFont; self.bodyFont = bodyFont; self.colors = colors }
    }
    /// 描画継承を適用する前のlayout。element IDはpathと組で識別する。
    public struct SlideLayoutPart: Sendable, Equatable, Codable {
        private enum CodingKeys: String, CodingKey {
            case path
            case name
            case masterPath
            case themeOverridePath
            case elements
            case background
            case backgroundReference
            case colorMapOverride
            case usesMasterColorMapping
            case showsMasterShapes = "showMasterShapes"
            case layoutType
        }

        public let path: String
        public var name: String
        public var masterPath: String?
        public var themeOverridePath: String?
        public var elements: [Element]
        public var background: Fill?
        public var backgroundReference: StyleReference?
        public var colorMapOverride: [String: String]?
        public var usesMasterColorMapping: Bool?
        public var showsMasterShapes: Bool?
        public var layoutType: String?
        public init(path: String, name: String, masterPath: String?, themeOverridePath: String?, elements: [Element], background: Fill?, backgroundReference: StyleReference?, colorMapOverride: [String: String]?, usesMasterColorMapping: Bool?, showsMasterShapes: Bool?, layoutType: String?) { self.path = path; self.name = name; self.masterPath = masterPath; self.themeOverridePath = themeOverridePath; self.elements = elements; self.background = background; self.backgroundReference = backgroundReference; self.colorMapOverride = colorMapOverride; self.usesMasterColorMapping = usesMasterColorMapping; self.showsMasterShapes = showsMasterShapes; self.layoutType = layoutType }
    }
    public struct SlideMasterPart: Sendable, Equatable, Codable {
        public let path: String
        public var name: String
        public var themePath: String?
        public var elements: [Element]
        public var background: Fill?
        public var backgroundReference: StyleReference?
        public var colorMap: [String: String]?
        public var textStyles: [String: TextListStyle]
        public var layoutPaths: [String]
        public init(path: String, name: String, themePath: String?, elements: [Element], background: Fill?, backgroundReference: StyleReference?, colorMap: [String: String]?, textStyles: [String: TextListStyle], layoutPaths: [String]) { self.path = path; self.name = name; self.themePath = themePath; self.elements = elements; self.background = background; self.backgroundReference = backgroundReference; self.colorMap = colorMap; self.textStyles = textStyles; self.layoutPaths = layoutPaths }
    }
    /// 元形式の追加内容。xmlは説明用の投影であり、編集用APIではない。
    public struct NativeFeatureDescriptor: Sendable, Equatable, Codable {
        public var part: String
        public var name: String
        public var namespace: String
        public var xml: String
        public var references: [PartReference]
        public init(part: String, name: String, namespace: String, xml: String, references: [PartReference] = []) {
            self.part = part; self.name = name; self.namespace = namespace; self.xml = xml; self.references = references
        }
    }
    public struct MediaReference: Sendable, Equatable, Codable {
        public enum Kind: String, Sendable, Codable { case audio, video, media }
        public var kind: Kind
        public var reference: PartReference
        public var contentType: String?
        public var rawXML: String
        public init(kind: Kind, reference: PartReference, contentType: String? = nil, rawXML: String = "") { self.kind = kind; self.reference = reference; self.contentType = contentType; self.rawXML = rawXML }
    }
    /// 外部URLを内部資源へ置き換えずに保持する3Dモデル参照。
    public final class Model3DReference: Sendable, Equatable, Codable {
        public let model: PartReference
        public let source: SourceXMLNode
        /// モデルを描く前に見せる画像。
        public let poster: PartReference?
        public let rotation: Rotation3D?
        public init(model: PartReference, source: SourceXMLNode, poster: PartReference? = nil, rotation: Rotation3D? = nil) { self.model = model; self.source = source; self.poster = poster; self.rotation = rotation }
        public static func == (a: Model3DReference, b: Model3DReference) -> Bool { a === b || (a.model == b.model && a.source == b.source && a.poster == b.poster && a.rotation == b.rotation) }
    }
    /// 保存済みdrawingのElementは元のdiagram座標領域のまま。slide座標へ自動追加しない。
    public struct Diagram: Sendable, Equatable, Codable {
        public var data: PartReference?
        public var layout: PartReference?
        public var quickStyle: PartReference?
        public var colors: PartReference?
        public var drawing: PartReference?
        public var drawingFrame: Rect?
        public var drawingChildFrame: Rect?
        public var elements: [Element]
        public var dataTexts: [String]
        public var dataXML: String?
        public var layoutName: String?
        public var nodes: [SlideCore.Diagram.Node] = []
        public init(data: PartReference?, layout: PartReference?, quickStyle: PartReference?, colors: PartReference?, drawing: PartReference?, drawingFrame: Rect?, drawingChildFrame: Rect?, elements: [Element], dataTexts: [String], dataXML: String?) { self.data = data; self.layout = layout; self.quickStyle = quickStyle; self.colors = colors; self.drawing = drawing; self.drawingFrame = drawingFrame; self.drawingChildFrame = drawingChildFrame; self.elements = elements; self.dataTexts = dataTexts; self.dataXML = dataXML }
    }
    /// 効果の記述。未指定とfalse/0を区別する。再生や既定値の補完は行わない。
    public struct SlideTransition: Sendable, Equatable, Codable {
        private enum CodingKeys: String, CodingKey {
            case effect
            case effectNamespace
            case speed
            case advancesOnClick = "advanceOnClick"
            case advanceAfterMilliseconds
            case durationMilliseconds
            case effectAttributes
            case sound
            case rawXML
        }

        public var effect: String?
        public var effectNamespace: String?
        public var speed: String?
        public var advancesOnClick: Bool?
        public var advanceAfterMilliseconds: UInt32?
        public var durationMilliseconds: UInt32?
        /// 向きなど、効果ごとの指定の字句値。
        public var effectAttributes: [String: String]?
        public var sound: PartReference?
        public var rawXML: String
        public init(effect: String? = nil, effectNamespace: String? = nil, speed: String? = nil, advancesOnClick: Bool? = nil, advanceAfterMilliseconds: UInt32? = nil, durationMilliseconds: UInt32? = nil, rawXML: String = "") {
            self.effect = effect; self.effectNamespace = effectNamespace; self.speed = speed; self.advancesOnClick = advancesOnClick; self.advanceAfterMilliseconds = advanceAfterMilliseconds; self.durationMilliseconds = durationMilliseconds; self.rawXML = rawXML
        }
    }
    /// timingの原本構造。属性キーは名前空間つき属性ではURI|localName。
    public struct TimingNode: Sendable, Equatable, Codable {
        public var nativeProperties: [String:NativeValue]?
        public var name: String
        public var namespace: String
        public var attributes: [String: String]
        public var text: String?
        public var children: [TimingNode]
        public init(name: String, namespace: String, attributes: [String: String] = [:], text: String? = nil, children: [TimingNode] = []) {
            self.name = name; self.namespace = namespace; self.attributes = attributes; self.text = text; self.children = children
        }
    }
    public struct SlideTiming: Sendable, Equatable, Codable {
        public var root: TimingNode
        /// ファイル順のshape target。重複は異なるtargetの出現として保持する。
        public var targetElementIDs: [String]
        public var rawXML: String
        public init(root: TimingNode, targetElementIDs: [String] = [], rawXML: String = "") { self.root = root; self.targetElementIDs = targetElementIDs; self.rawXML = rawXML }
    }
    /// 従来コメントの直接値。日時は元の字句、位置はポイント。
    public struct SlideComment: Sendable, Equatable, Codable {
        public var id: String?
        public var authorID: String?
        public var authorName: String?
        public var authorInitials: String?
        public var dateTime: String?
        public var x: Double?
        public var y: Double?
        public var text: String
        public var part: String
        public var rawXML: String
        public init(id: String? = nil, authorID: String? = nil, authorName: String? = nil, authorInitials: String? = nil, dateTime: String? = nil, x: Double? = nil, y: Double? = nil, text: String, part: String, rawXML: String = "") {
            self.id = id; self.authorID = authorID; self.authorName = authorName; self.authorInitials = authorInitials; self.dateTime = dateTime; self.x = x; self.y = y; self.text = text; self.part = part; self.rawXML = rawXML
        }
    }
    /// Officeの新コメント。replyの順序・省略属性・anchor/taskの構造を維持する。
    public struct CommentThread: Sendable, Equatable, Codable {
        public let id: String
        public let authorID: String
        public let authorName: String?
        public let authorInitials: String?
        public let authorProperties: [String: String]?
        public let created: String?
        public let status: String?
        public let text: TextBody
        public let x: Double?
        public let y: Double?
        public let attributes: [String: String]
        public let anchors: [SourceXMLNode]
        public let replies: [CommentThread]
        public let part: String
        public let rawXML: String
        public init(id: String, authorID: String, authorName: String? = nil, authorInitials: String? = nil, authorProperties: [String: String]? = nil, created: String? = nil, status: String? = nil, text: TextBody, x: Double? = nil, y: Double? = nil, attributes: [String: String] = [:], anchors: [SourceXMLNode] = [], replies: [CommentThread] = [], part: String, rawXML: String = "") {
            self.id = id; self.authorID = authorID; self.authorName = authorName; self.authorInitials = authorInitials; self.authorProperties = authorProperties; self.created = created; self.status = status; self.text = text; self.x = x; self.y = y; self.attributes = attributes; self.anchors = anchors; self.replies = replies; self.part = part; self.rawXML = rawXML
        }
    }
}
