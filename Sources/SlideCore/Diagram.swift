import Foundation

/// 既存のSmartArt。配置の計算はしない。
public struct Diagram: Sendable, Equatable, Codable {
    public struct Node: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public var text: TextBody
        public var children: [Node]
        package init(id: String, text: TextBody, children: [Node] = []) { self.id = id; self.text = text; self.children = children }
    }
    /// 元のレイアウト名。
    public let layoutName: String
    /// 文字は変更できる。項目の増減と並べ替えは保存時に拒否する。
    public var nodes: [Node]
    package init(layoutName: String, nodes: [Node]) { self.layoutName = layoutName; self.nodes = nodes }
    public var plainText: String {
        func lines(_ nodes: [Node]) -> [String] { nodes.flatMap { [$0.text.plainText] + lines($0.children) }.filter { !$0.isEmpty } }
        return lines(nodes).joined(separator: "\n")
    }
}
/// 通常の図形と接続線で作る図解。SmartArtではない。
public struct ShapeDiagram: Sendable, Equatable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 左から右への手順。
        public static let process = Self(rawValue: "process")
        public static let cycle = Self(rawValue: "cycle")
        /// 組織図・分類。
        public static let hierarchy = Self(rawValue: "hierarchy")
        public static let list = Self(rawValue: "list")
    }
    public struct Node: Sendable, Equatable, Codable {
        public var text: String
        public var children: [Node]
        public init(_ text: String, children: [Node] = []) { self.text = text; self.children = children }
    }
    public var kind: Kind
    public var nodes: [Node]
    public var geometry: ShapeGeometry
    public var fill: Fill
    public var stroke: Stroke?
    public var textStyle: TextStyle
    public var connectorStroke: Stroke
    public var spacing: Double
    public init(_ kind: Kind, nodes: [Node], fill: Fill = .solid(.theme(.accent1)), textStyle: TextStyle = .init(), spacing: Double = 24) {
        self.kind = kind; self.nodes = nodes; geometry = .roundedRectangle; self.fill = fill; stroke = nil; self.textStyle = textStyle; self.spacing = spacing
        // 向きのある図解は、線の終わりに矢印を付ける。
        connectorStroke = .init(color: .theme(.text1), endArrow: [.process, .cycle].contains(kind) ? .triangle : .none)
    }
}
