import Foundation

extension NativeDetails {
    /// 図形・スライド背景・表セルの塗り。
    public enum Fill: Sendable, Equatable, Codable {
        case none
        case solid(Color)
        case gradient(GradientFill)
        case pattern(PatternFill)
        case picture(PictureFill)
    }
    public struct GradientStop: Sendable, Equatable, Codable {
        public var position: Double
        public var color: Color
        public init(position: Double, color: Color) { self.position = position; self.color = color }
    }
    /// 線形/経路gradientの直接値。角度は度、stop位置は倍率。pathの詳細はXMLに保持する。
    public struct GradientFill: Sendable, Equatable, Codable {
        private enum CodingKeys: String, CodingKey {
            case stops
            case angle
            case scaled
            case path
            case flip
            case rotatesWithShape = "rotateWithShape"
            case focus
            case rawXML
        }

        public var stops: [GradientStop]
        public var angle: Double?
        public var scaled: Bool?
        public var path: String?
        public var flip: String?
        public var rotatesWithShape: Bool?
        /// 経路グラデーションの中心になる矩形。
        public var focus: Insets?
        public var rawXML: String
        public init(stops: [GradientStop], angle: Double? = nil, scaled: Bool? = nil, path: String? = nil, flip: String? = nil, rotatesWithShape: Bool? = nil, rawXML: String = "") {
            self.stops = stops; self.angle = angle; self.scaled = scaled; self.path = path; self.flip = flip; self.rotatesWithShape = rotatesWithShape; self.rawXML = rawXML
        }
    }
    public struct PatternFill: Sendable, Equatable, Codable {
        public var preset: String?
        public var foreground: Color?
        public var background: Color?
        public var rawXML: String
        public init(preset: String? = nil, foreground: Color? = nil, background: Color? = nil, rawXML: String = "") {
            self.preset = preset; self.foreground = foreground; self.background = background; self.rawXML = rawXML
        }
    }
    /// 画像塗り。内部assetと外部URLを区別し、tile/stretchの詳細はXMLに保持する。
    public struct PictureFill: Sendable, Equatable, Codable {
        private enum CodingKeys: String, CodingKey {
            case part
            case image
            case crop
            case isTiled
            case rotatesWithShape = "rotateWithShape"
            case stretch
            case tileScaleX
            case tileScaleY
            case tileOffset
            case adjustments
            case rawXML
        }

        public var part: String
        /// 省略されたblip参照はnil。継承元を推測して埋めない。
        public var image: PartReference?
        public var crop: ImageCrop?
        public var isTiled: Bool
        public var rotatesWithShape: Bool?
        /// 引き伸ばす領域の、各辺からの割合。
        public var stretch: Insets?
        public var tileScaleX: Double?
        public var tileScaleY: Double?
        public var tileOffset: Point?
        public var adjustments: SlideCore.Image.Adjustments?
        public var rawXML: String
        public init(part: String, image: PartReference? = nil, crop: ImageCrop? = nil, isTiled: Bool = false, rotatesWithShape: Bool? = nil, rawXML: String = "") {
            self.part = part; self.image = image; self.crop = crop; self.isTiled = isTiled; self.rotatesWithShape = rotatesWithShape; self.rawXML = rawXML
        }
    }
    /// DrawingMLで共有されるプリセット名。未知のプリセットも名前のまま保持する。
    public struct ShapeGeometry: Sendable, Equatable, Codable, ExpressibleByStringLiteral {
        public var preset: String
        /// 直接指定された調整値。DrawingMLの値のまま。
        public var adjustments: [String: Double]
        public init(_ preset: String, adjustments: [String: Double] = [:]) { self.preset = preset; self.adjustments = adjustments }
        public init(stringLiteral value: String) { self.init(value) }
        public static let rectangle: Self = "rect"
        public static let roundedRectangle: Self = "roundRect"
        public static let ellipse: Self = "ellipse"
        public static let triangle: Self = "triangle"
        public static let diamond: Self = "diamond"
        public static let chevron: Self = "chevron"
        public static let rightArrow: Self = "rightArrow"
        public static let line: Self = "line"
        public static let straightConnector: Self = "straightConnector1"
        public static let elbowConnector: Self = "bentConnector3"
    }
    /// 画像の切り抜き。100%=1。負値は画像の外への拡張を表す。
    public struct ImageCrop: Sendable, Equatable, Codable {
        public var top: Double?
        public var left: Double?
        public var bottom: Double?
        public var right: Double?
        public init(top: Double? = nil, left: Double? = nil, bottom: Double? = nil, right: Double? = nil) {
            self.top = top; self.left = left; self.bottom = bottom; self.right = right
        }
    }
    /// 保存する画像。読んだ画像はpath参照、新規画像はdataを指定する。
    public struct Image: Sendable, Equatable, Codable {
        public var crop: ImageCrop?
        public var path: String?
        public var data: Data?
        public var contentType: String?
        /// 取得しない外部画像のURL。
        public var externalTarget: String?
        /// 代替画像と組になったSVGのパス。
        public var vectorPath: String?
        public var adjustments: SlideCore.Image.Adjustments?
        public var alternativeText: String
        public init(data: Data, contentType: String, alternativeText: String = "") { self.path = nil; self.data = data; self.contentType = contentType; self.alternativeText = alternativeText }
        package init(externalTarget: String) { self.externalTarget = externalTarget; alternativeText = "" }
        public init(path: String, contentType: String? = nil, alternativeText: String = "") { self.path = path; self.data = nil; self.contentType = contentType; self.alternativeText = alternativeText }
    }
    public struct StyleReference: Sendable, Equatable, Codable {
        public var index: Int?
        public var color: Color?
        public init(index: Int? = nil, color: Color? = nil) { self.index = index; self.color = color }
    }
    /// 外側の影の直接値。nilは属性未指定。長さはpt、角度は度、scaleは倍率。
    public struct OuterShadow: Sendable, Equatable, Codable {
        private enum CodingKeys: String, CodingKey {
            case blurRadius
            case distance
            case direction
            case scaleX
            case scaleY
            case skewX
            case skewY
            case alignment
            case rotatesWithShape = "rotateWithShape"
            case color
        }

        public var blurRadius: Double?
        public var distance: Double?
        public var direction: Double?
        public var scaleX: Double?
        public var scaleY: Double?
        public var skewX: Double?
        public var skewY: Double?
        public var alignment: String?
        public var rotatesWithShape: Bool?
        public var color: Color?
        public init(blurRadius: Double? = nil, distance: Double? = nil, direction: Double? = nil, scaleX: Double? = nil, scaleY: Double? = nil, skewX: Double? = nil, skewY: Double? = nil, alignment: String? = nil, rotatesWithShape: Bool? = nil, color: Color? = nil) {
            self.blurRadius = blurRadius; self.distance = distance; self.direction = direction; self.scaleX = scaleX; self.scaleY = scaleY; self.skewX = skewX; self.skewY = skewY; self.alignment = alignment; self.rotatesWithShape = rotatesWithShape; self.color = color
        }
    }
    public enum VisualEffect: Sendable, Equatable, Codable { case outerShadow(OuterShadow), drawing(DrawingEffect), unsupported(name: String, xml: String) }
    public struct ElementEffects: Sendable, Equatable, Codable {
        public var direct: [VisualEffect]?
        public var reference: StyleReference?
        public init(direct: [VisualEffect]? = nil, reference: StyleReference? = nil) { self.direct = direct; self.reference = reference }
    }
    /// DrawingML効果。lengthはpt、angleは度、percentageは倍率。合成順序を維持する。
    public struct DrawingEffect: Sendable, Equatable, Codable {
        public enum Kind: String, Sendable, Codable {
            case alphaBiLevel, alphaCeiling, alphaFloor, alphaInv, alphaMod, alphaModFix, alphaOutset, alphaRepl
            case biLevel, blend, blur, clrChange, clrRepl, duotone, effect, fill, fillOverlay, glow, grayscl, hsl, innerShdw, lum, outerShdw, prstShdw, reflection, relOff, softEdge, tint, xfrm, cont, effectDag
        }
        public let kind: Kind
        public let values: [String: Double]
        public let attributes: [String: String]
        public let colors: [Color]
        public let fill: Fill?
        public let children: [DrawingEffect]
        public let source: SourceXMLNode
        public init(kind: Kind, values: [String: Double] = [:], attributes: [String: String] = [:], colors: [Color] = [], fill: Fill? = nil, children: [DrawingEffect] = [], source: SourceXMLNode) { self.kind = kind; self.values = values; self.attributes = attributes; self.colors = colors; self.fill = fill; self.children = children; self.source = source }
    }
    /// DrawingMLの直接回転。角度は度、省略はnil。
    public struct Rotation3D: Sendable, Equatable, Codable {
        public let latitude: Double?
        public let longitude: Double?
        public let revolution: Double?
        public init(latitude: Double? = nil, longitude: Double? = nil, revolution: Double? = nil) {
            self.latitude = latitude; self.longitude = longitude; self.revolution = revolution
        }
    }
    /// 図形の3D scene直接値。透視変換・継承・描画は行わない。
    public struct Scene3D: Sendable, Equatable, Codable {
        private struct Value: Sendable, Equatable, Codable {
            let cameraPreset: String
            let fieldOfView: Double?
            let zoom: Double?
            let cameraRotation: Rotation3D?
            let lightRig: String
            let lightDirection: String
            let lightRotation: Rotation3D?
            let source: SourceXMLNode
        }
        private final class Storage: Sendable { let value: Value; init(_ value: Value) { self.value = value } }
        private let storage: Storage
        public var cameraPreset: String { storage.value.cameraPreset }
        public var fieldOfView: Double? { storage.value.fieldOfView }
        public var zoom: Double? { storage.value.zoom }
        public var cameraRotation: Rotation3D? { storage.value.cameraRotation }
        public var lightRig: String { storage.value.lightRig }
        public var lightDirection: String { storage.value.lightDirection }
        public var lightRotation: Rotation3D? { storage.value.lightRotation }
        public var source: SourceXMLNode { storage.value.source }
        public init(cameraPreset: String, fieldOfView: Double? = nil, zoom: Double? = nil, cameraRotation: Rotation3D? = nil,
                    lightRig: String, lightDirection: String, lightRotation: Rotation3D? = nil, source: SourceXMLNode) {
            storage = Storage(.init(cameraPreset: cameraPreset, fieldOfView: fieldOfView, zoom: zoom, cameraRotation: cameraRotation, lightRig: lightRig, lightDirection: lightDirection, lightRotation: lightRotation, source: source))
        }
        public init(from decoder: any Decoder) throws { storage = try Storage(Value(from: decoder)) }
        public func encode(to encoder: any Encoder) throws { try storage.value.encode(to: encoder) }
        public static func == (a: Self, b: Self) -> Bool { a.storage === b.storage || a.storage.value == b.storage.value }
    }
    /// bevelの直接指定。幅・高さはpt。
    public struct Bevel3D: Sendable, Equatable, Codable {
        public let width: Double?
        public let height: Double?
        public let preset: String?
        public init(width: Double? = nil, height: Double? = nil, preset: String? = nil) { self.width = width; self.height = height; self.preset = preset }
    }
    /// 図形の3D直接値。寸法はpt、省略はnil。未知内容はsourceを参照する。
    public struct Shape3D: Sendable, Equatable, Codable {
        private struct Value: Sendable, Equatable, Codable {
            let depth: Double?
            let extrusionHeight: Double?
            let contourWidth: Double?
            let material: String?
            let topBevel: Bevel3D?
            let bottomBevel: Bevel3D?
            let extrusionColor: Color?
            let contourColor: Color?
            let source: SourceXMLNode
        }
        private final class Storage: Sendable { let value: Value; init(_ value: Value) { self.value = value } }
        private let storage: Storage
        public var depth: Double? { storage.value.depth }
        public var extrusionHeight: Double? { storage.value.extrusionHeight }
        public var contourWidth: Double? { storage.value.contourWidth }
        public var material: String? { storage.value.material }
        public var topBevel: Bevel3D? { storage.value.topBevel }
        public var bottomBevel: Bevel3D? { storage.value.bottomBevel }
        public var extrusionColor: Color? { storage.value.extrusionColor }
        public var contourColor: Color? { storage.value.contourColor }
        public var source: SourceXMLNode { storage.value.source }
        public init(depth: Double? = nil, extrusionHeight: Double? = nil, contourWidth: Double? = nil, material: String? = nil,
                    topBevel: Bevel3D? = nil, bottomBevel: Bevel3D? = nil, extrusionColor: Color? = nil, contourColor: Color? = nil, source: SourceXMLNode) {
            storage = Storage(.init(depth: depth, extrusionHeight: extrusionHeight, contourWidth: contourWidth, material: material, topBevel: topBevel, bottomBevel: bottomBevel, extrusionColor: extrusionColor, contourColor: contourColor, source: source))
        }
        public init(from decoder: any Decoder) throws { storage = try Storage(Value(from: decoder)) }
        public func encode(to encoder: any Encoder) throws { try storage.value.encode(to: encoder) }
        public static func == (a: Self, b: Self) -> Bool { a.storage === b.storage || a.storage.value == b.storage.value }
    }
}
