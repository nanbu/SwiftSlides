import Foundation

/// 図形の形。組込図形の名前と調整値、または自由曲線。
public struct ShapeGeometry: Sendable, Equatable, Codable, ExpressibleByStringLiteral {
    public enum Kind: Sendable, Equatable, Codable {
        /// 調整値はDrawingMLの値そのもの（`50000`が0.5）。
        case preset(String, adjustments: [String: Double])
        case path(ShapePath)
    }
    public var kind: Kind
    public init(_ preset: String, adjustments: [String: Double] = [:]) { kind = .preset(preset, adjustments: adjustments) }
    public init(_ path: ShapePath) { kind = .path(path) }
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
    public static let curvedConnector: Self = "curvedConnector3"
    /// 形の指定がなく、レイアウトから継承する。
    public static let inherited: Self = ""
    /// 短い辺に対する角の半径の割合。0〜0.5。
    public static func roundedRectangle(cornerRadius: Double) -> Self { .init("roundRect", adjustments: ["adj": (cornerRadius * 100_000).rounded()]) }
    /// 組込図形の名前。自由曲線と継承ではnil。
    public var preset: String? { if case .preset(let name, _) = kind, !name.isEmpty { name } else { nil } }
}
/// 自由曲線。角度は時計回りの度。
public struct ShapePath: Sendable, Equatable, Codable {
    package enum Command: Sendable, Equatable, Codable {
        case move(Point), line(Point), quadratic(Point, control: Point), cubic(Point, control1: Point, control2: Point)
        case arc(radiusX: Double, radiusY: Double, start: Double, sweep: Double), close
    }
    /// 座標の基準になる大きさ。frameへ拡大縮小して描かれる。
    public let size: Size
    package var commands: [Command]
    /// 式・複数パスなど、この型で表せない内容が原本にある。
    public package(set) var hasUnmodeledContent: Bool
    public init(size: Size) { self.size = size; commands = []; hasUnmodeledContent = false }
    public mutating func move(to point: Point) { commands.append(.move(point)) }
    public mutating func addLine(to point: Point) { commands.append(.line(point)) }
    public mutating func addQuadCurve(to point: Point, control: Point) { commands.append(.quadratic(point, control: control)) }
    public mutating func addCurve(to point: Point, control1: Point, control2: Point) { commands.append(.cubic(point, control1: control1, control2: control2)) }
    public mutating func addArc(radiusX: Double, radiusY: Double, startAngle: Double, sweepAngle: Double) { commands.append(.arc(radiusX: radiusX, radiusY: radiusY, start: startAngle, sweep: sweepAngle)) }
    public mutating func close() { commands.append(.close) }
}
public struct Shape: Sendable, Equatable, Codable {
    public var geometry: ShapeGeometry
    public var text: TextBody?
    /// テキストボックスと、図形の中のラベルを区別する。
    public var isTextBox: Bool
    public init(_ geometry: ShapeGeometry = .rectangle, text: TextBody? = nil, isTextBox: Bool = false) { self.geometry = geometry; self.text = text; self.isTextBox = isTextBox }
}
/// 線または接続線。
public struct Connector: Sendable, Equatable, Codable {
    public enum Edge: String, Sendable, Codable { case top, left, bottom, right }
    public enum End: Sendable, Equatable, Codable {
        /// 位置。`Element.frame`・反転・回転と同じ値を保つ。
        case point(Point)
        case edge(Edge, of: String)
        /// 形状ごとの接続点番号。
        case site(Int, of: String)
    }
    public var geometry: ShapeGeometry
    public var start: End
    public var end: End
    public init(_ geometry: ShapeGeometry = .straightConnector, start: End, end: End) { self.geometry = geometry; self.start = start; self.end = end }
}

public struct Bevel: Sendable, Equatable, Codable {
    public struct Preset: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let circle = Self(rawValue: "circle")
        public static let softRound = Self(rawValue: "softRound")
        public static let angle = Self(rawValue: "angle")
        public static let slope = Self(rawValue: "slope")
    }
    public var preset: Preset
    public var width: Double
    public var height: Double
    public init(_ preset: Preset = .circle, width: Double = 6, height: Double = 6) { self.preset = preset; self.width = width; self.height = height }
}
/// 図形の厚みと素材。長さはpt。
public struct Shape3D: Sendable, Equatable, Codable {
    public struct Material: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let matte = Self(rawValue: "matte")
        public static let plastic = Self(rawValue: "plastic")
        public static let metal = Self(rawValue: "metal")
        public static let clear = Self(rawValue: "clear")
    }
    public var topBevel: Bevel?
    public var bottomBevel: Bevel?
    public var depth: Double
    public var depthColor: Color?
    public var contourWidth: Double
    public var contourColor: Color?
    public var material: Material?
    public init(topBevel: Bevel? = nil, bottomBevel: Bevel? = nil, depth: Double = 0, material: Material? = nil) {
        self.topBevel = topBevel; self.bottomBevel = bottomBevel; self.depth = depth; depthColor = nil; contourWidth = 0; contourColor = nil; self.material = material
    }
}
/// 図形を見る向きと照明。
public struct Scene3D: Sendable, Equatable, Codable {
    public struct Camera: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let front = Self(rawValue: "orthographicFront")
        public static let isometricTopUp = Self(rawValue: "isometricTopUp")
        public static let perspectiveFront = Self(rawValue: "perspectiveFront")
    }
    public struct LightRig: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let threePoint = Self(rawValue: "threePt")
        public static let balanced = Self(rawValue: "balanced")
        public static let soft = Self(rawValue: "soft")
    }
    public struct Rotation: Sendable, Equatable, Codable {
        public var x: Double
        public var y: Double
        public var z: Double
        public init(x: Double = 0, y: Double = 0, z: Double = 0) { self.x = x; self.y = y; self.z = z }
    }
    public var camera: Camera
    public var rotation: Rotation?
    public var fieldOfView: Double?
    public var lightRig: LightRig
    public init(camera: Camera = .front, rotation: Rotation? = nil, lightRig: LightRig = .threePoint) { self.camera = camera; self.rotation = rotation; fieldOfView = nil; self.lightRig = lightRig }
}
public struct Model3D: Sendable, Equatable, Codable {
    /// GLB。
    public let asset: Asset
    /// 3Dモデルを表示できないアプリと、読み込み前に見せる画像。
    public var poster: Image
    public var rotation: Scene3D.Rotation
    public init(_ asset: Asset, poster: Image, rotation: Scene3D.Rotation = .init()) { self.asset = asset; self.poster = poster; self.rotation = rotation }
}
