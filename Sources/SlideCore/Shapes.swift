import Foundation

/// 図形の形。組込図形の名前と調整値、または自由曲線。
public struct ShapeGeometry: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
    /// 組込図形か自由曲線か。
    public enum Kind: Sendable, Hashable, Codable {
        /// 調整値はDrawingMLの値そのもの（`50000`が0.5）。
        case preset(String, adjustments: [String: Double])
        case path(ShapePath)
    }
    /// 組込図形か自由曲線か。
    public var kind: Kind
    /// DrawingMLの組込図形の名前から作る。
    public init(_ preset: String, adjustments: [String: Double] = [:]) { kind = .preset(preset, adjustments: adjustments) }
    /// 自由曲線から作る。
    public init(_ path: ShapePath) { kind = .path(path) }
    public init(stringLiteral value: String) { self.init(value) }
    /// 長方形。
    public static let rectangle: Self = "rect"
    /// 角丸の長方形。角の大きさは既定値。
    public static let roundedRectangle: Self = "roundRect"
    /// 楕円。
    public static let ellipse: Self = "ellipse"
    /// 二等辺三角形。
    public static let triangle: Self = "triangle"
    /// ひし形。
    public static let diamond: Self = "diamond"
    /// 山形。
    public static let chevron: Self = "chevron"
    /// 右向きの矢印。
    public static let rightArrow: Self = "rightArrow"
    /// 直線の図形。
    public static let line: Self = "line"
    /// まっすぐな接続線。
    public static let straightConnector: Self = "straightConnector1"
    /// 直角に曲がる接続線。
    public static let elbowConnector: Self = "bentConnector3"
    /// 曲線の接続線。
    public static let curvedConnector: Self = "curvedConnector3"
    /// 形の指定がなく、レイアウトから継承する。
    public static let inherited: Self = ""
    /// 短い辺に対する角の半径の割合。0〜0.5。
    public static func roundedRectangle(cornerRadius: Double) -> Self { .init("roundRect", adjustments: ["adj": (cornerRadius * 100_000).rounded()]) }
    /// 組込図形の名前。自由曲線と継承ではnil。
    public var preset: String? { if case .preset(let name, _) = kind, !name.isEmpty { name } else { nil } }
}
/// 自由曲線。角度は時計回りの度。
public struct ShapePath: Sendable, Hashable, Codable {
    package enum Command: Sendable, Hashable, Codable {
        case move(Point), line(Point), quadratic(Point, control: Point), cubic(Point, control1: Point, control2: Point)
        case arc(radiusX: Double, radiusY: Double, start: Double, sweep: Double), close
    }
    /// 座標の基準になる大きさ。frameへ拡大縮小して描かれる。
    public let size: Size
    package var commands: [Command]
    /// 式・複数パスなど、この型で表せない内容が原本にある。
    public package(set) var hasUnmodeledContent: Bool
    public init(size: Size) { self.size = size; commands = []; hasUnmodeledContent = false }
    /// 線を引かずに位置を移す。新しい輪郭が始まる。
    public mutating func move(to point: Point) { commands.append(.move(point)) }
    /// 今の位置から直線を引く。
    public mutating func addLine(to point: Point) { commands.append(.line(point)) }
    /// 今の位置から、制御点が一つの曲線を引く。
    public mutating func addQuadCurve(to point: Point, control: Point) { commands.append(.quadratic(point, control: control)) }
    /// 今の位置から、制御点が二つの曲線を引く。
    public mutating func addCurve(to point: Point, control1: Point, control2: Point) { commands.append(.cubic(point, control1: control1, control2: control2)) }
    /// 今の位置を開始角度の点とする楕円弧を引く。角度は時計回りの度。
    public mutating func addArc(radiusX: Double, radiusY: Double, startAngle: Double, sweepAngle: Double) { commands.append(.arc(radiusX: radiusX, radiusY: radiusY, start: startAngle, sweep: sweepAngle)) }
    /// 輪郭を閉じる。
    public mutating func close() { commands.append(.close) }
}
/// 図形またはテキストボックス。
public struct Shape: Sendable, Hashable, Codable {
    /// 図形の形。
    public var geometry: ShapeGeometry
    /// 図形の中の文字。nilは文字なし。
    public var text: TextBody?
    /// テキストボックスと、図形の中のラベルを区別する。
    public var isTextBox: Bool
    /// 形を指定して図形を作る。位置は`Element.frame`で決める。
    public init(_ geometry: ShapeGeometry = .rectangle, text: TextBody? = nil, isTextBox: Bool = false) { self.geometry = geometry; self.text = text; self.isTextBox = isTextBox }
}
/// 線または接続線。
public struct Connector: Sendable, Hashable, Codable {
    /// 接続先の要素の辺。
    public enum Edge: String, Sendable, Codable { case top, left, bottom, right }
    /// 線の端の決め方。
    public enum End: Sendable, Hashable, Codable {
        /// 位置。`Element.frame`・反転・回転と同じ値を保つ。
        case point(Point)
        case edge(Edge, of: String)
        /// 形状ごとの接続点番号。
        case site(Int, of: String)
    }
    /// 線の形。
    public var geometry: ShapeGeometry
    /// 始点。
    public var start: End
    /// 終点。
    public var end: End
    /// 両端を指定して線を作る。
    public init(_ geometry: ShapeGeometry = .straightConnector, start: End, end: End) { self.geometry = geometry; self.start = start; self.end = end }
}

/// 縁の盛り上がり。長さはpt。
public struct Bevel: Sendable, Hashable, Codable {
    /// 縁の形。`rawValue`はDrawingMLの名前。
    public struct Preset: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 丸い縁。
        public static let circle = Self(rawValue: "circle")
        /// なだらかな丸い縁。
        public static let softRound = Self(rawValue: "softRound")
        /// 角のある縁。
        public static let angle = Self(rawValue: "angle")
        /// 斜めの縁。
        public static let slope = Self(rawValue: "slope")
    }
    /// 縁の形。
    public var preset: Preset
    /// 縁の幅（pt）。
    public var width: Double
    /// 縁の高さ（pt）。
    public var height: Double
    /// 縁の形と大きさを指定して作る。
    public init(_ preset: Preset = .circle, width: Double = 6, height: Double = 6) { self.preset = preset; self.width = width; self.height = height }
}
/// 図形の厚みと素材。長さはpt。
public struct Shape3D: Sendable, Hashable, Codable {
    /// 表面の素材。`rawValue`はDrawingMLの名前。
    public struct Material: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// つや消し。
        public static let matte = Self(rawValue: "matte")
        /// プラスチック。
        public static let plastic = Self(rawValue: "plastic")
        /// 金属。
        public static let metal = Self(rawValue: "metal")
        /// 透明。
        public static let clear = Self(rawValue: "clear")
    }
    /// 前面の縁。nilは縁なし。
    public var topBevel: Bevel?
    /// 背面の縁。nilは縁なし。
    public var bottomBevel: Bevel?
    /// 奥行き（pt）。
    public var depth: Double
    /// 奥行きの面の色。nilは自動。
    public var depthColor: Color?
    /// 輪郭の幅（pt）。
    public var contourWidth: Double
    /// 輪郭の色。nilは自動。
    public var contourColor: Color?
    /// 表面の素材。nilは指定なし。
    public var material: Material?
    public init(topBevel: Bevel? = nil, bottomBevel: Bevel? = nil, depth: Double = 0, material: Material? = nil) {
        self.topBevel = topBevel; self.bottomBevel = bottomBevel; self.depth = depth; depthColor = nil; contourWidth = 0; contourColor = nil; self.material = material
    }
}
/// 図形を見る向きと照明。
public struct Scene3D: Sendable, Hashable, Codable {
    /// 見る向き。`rawValue`はDrawingMLの名前。
    public struct Camera: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 正面。遠近はつかない。
        public static let front = Self(rawValue: "orthographicFront")
        /// 等角投影で、上の面が見える向き。
        public static let isometricTopUp = Self(rawValue: "isometricTopUp")
        /// 正面。遠近がつく。
        public static let perspectiveFront = Self(rawValue: "perspectiveFront")
    }
    /// 照明の組。`rawValue`はDrawingMLの名前。
    public struct LightRig: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 3点の照明。
        public static let threePoint = Self(rawValue: "threePt")
        /// 偏りのない照明。
        public static let balanced = Self(rawValue: "balanced")
        /// 柔らかい照明。
        public static let soft = Self(rawValue: "soft")
    }
    /// 3軸の回転（度）。
    public struct Rotation: Sendable, Hashable, Codable {
        /// 横の軸を中心にした回転。
        public var x: Double
        /// 縦の軸を中心にした回転。
        public var y: Double
        /// 奥行きの軸を中心にした回転。
        public var z: Double
        public init(x: Double = 0, y: Double = 0, z: Double = 0) { self.x = x; self.y = y; self.z = z }
    }
    /// 見る向き。
    public var camera: Camera
    /// `camera`からさらに回す角度。nilは指定なし。
    public var rotation: Rotation?
    /// 視野の角度（度）。nilは`camera`の既定。
    public var fieldOfView: Double?
    /// 照明の組。
    public var lightRig: LightRig
    public init(camera: Camera = .front, rotation: Rotation? = nil, lightRig: LightRig = .threePoint) { self.camera = camera; self.rotation = rotation; fieldOfView = nil; self.lightRig = lightRig }
}
/// 3Dモデル。描画はしない。
public struct Model3D: Sendable, Hashable, Codable {
    /// GLB。
    public let asset: Asset
    /// 3Dモデルを表示できないアプリと、読み込み前に見せる画像。
    public var poster: Image
    /// モデルの向き。
    public var rotation: Scene3D.Rotation
    /// GLBと、代わりに見せる画像から作る。
    public init(_ asset: Asset, poster: Image, rotation: Scene3D.Rotation = .init()) { self.asset = asset; self.poster = poster; self.rotation = rotation }
}
