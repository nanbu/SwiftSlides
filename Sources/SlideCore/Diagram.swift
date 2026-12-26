import Foundation

/// 既存のSmartArt。配置の計算はしない。
public struct Diagram: Sendable, Hashable, Codable {
    /// SmartArtの一つの項目。
    public struct Node: Sendable, Hashable, Codable, Identifiable {
        public let id: String
        /// 項目の文字。
        public var text: TextBody
        /// 下の階層の項目。
        public var children: [Node]
        package init(id: String, text: TextBody, children: [Node] = []) { self.id = id; self.text = text; self.children = children }
    }
    /// 元のレイアウト名。
    public let layoutName: String
    /// 文字は変更できる。項目の増減と並べ替えは保存時に拒否する。
    public var nodes: [Node]
    package init(layoutName: String, nodes: [Node]) { self.layoutName = layoutName; self.nodes = nodes }
    /// すべての項目の文字を、改行でつないだもの。
    public var plainText: String {
        func lines(_ nodes: [Node]) -> [String] { nodes.flatMap { [$0.text.plainText] + lines($0.children) }.filter { !$0.isEmpty } }
        return lines(nodes).joined(separator: "\n")
    }
}
/// 通常の図形と接続線で作る図解。SmartArtではない。
public struct ShapeDiagram: Sendable, Hashable, Codable {
    /// 図解の種類。
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 左から右への手順。
        public static let process = Self(rawValue: "process")
        /// 円形に並ぶ循環。
        public static let cycle = Self(rawValue: "cycle")
        /// 組織図・分類。
        public static let hierarchy = Self(rawValue: "hierarchy")
        /// 縦に並ぶ一覧。
        public static let list = Self(rawValue: "list")
    }
    /// 図解の一つの項目。
    public struct Node: Sendable, Hashable, Codable {
        /// 項目の文字。
        public var text: String
        /// 下の階層の項目。
        public var children: [Node]
        /// 文字と、下の階層の項目を指定して作る。
        public init(_ text: String, children: [Node] = []) { self.text = text; self.children = children }
    }
    /// 図解の種類。
    public var kind: Kind
    /// 最も上の階層の項目。
    public var nodes: [Node]
    /// 項目の図形の形。
    public var geometry: ShapeGeometry
    /// 項目の塗り。
    public var fill: Fill
    /// 項目の輪郭。nilは指定なし。
    public var stroke: Stroke?
    /// 項目の文字の書式。
    public var textStyle: TextStyle
    /// 項目をつなぐ線。
    public var connectorStroke: Stroke
    /// 項目の間隔（pt）。
    public var spacing: Double
    /// 種類と項目を指定して作る。
    public init(_ kind: Kind, nodes: [Node], fill: Fill = .solid(.theme(.accent1)), textStyle: TextStyle = .init(), spacing: Double = 24) {
        self.kind = kind; self.nodes = nodes; geometry = .roundedRectangle; self.fill = fill; stroke = nil; self.textStyle = textStyle; self.spacing = spacing
        // 向きのある図解は、線の終わりに矢印を付ける。
        connectorStroke = .init(color: .theme(.text1), endArrow: [.process, .cycle].contains(kind) ? .triangle : .none)
    }
}
