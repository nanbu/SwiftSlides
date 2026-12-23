import Foundation

extension NativeDetails {
    /// 表セル。rowSpan/columnSpanと継続セルのフラグを保持する。
    public struct TableCell: Sendable, Equatable, Codable {
        public var nativeProperties: NativeCellProperties?
        public var nativeFormula: CellFormula?
        public var borders: [TableCellBorder]?
        public var value: TableCellValue?
        public var formula: String?
        public var text: TextBody
        public var fill: Fill?
        public var border: Stroke?
        public var insets: Insets?
        public var verticalAlignment: VerticalAlignment?
        public var textDirection: SlideCore.TextBody.Direction?
        public var rowSpan: Int
        public var columnSpan: Int
        public var isMergeContinuation: Bool
        public init(_ text: String = "", style: TextStyle = .init(), fill: Fill? = nil, border: Stroke? = nil, insets: Insets? = nil, rowSpan: Int = 1, columnSpan: Int = 1, isMergeContinuation: Bool = false) {
            self.text = .init(text, style: style); self.fill = fill; self.border = border; self.insets = insets; self.rowSpan = rowSpan; self.columnSpan = columnSpan; self.isMergeContinuation = isMergeContinuation
        }
    }
    /// 表。columnWidthsとrowHeightsはポイント。
    public struct Table: Sendable, Equatable, Codable {
        public var columnWidths: [Double]
        public var rowHeights: [Double]
        public var rows: [[TableCell]]
        public var styleID: String?
        /// 表スタイルを適用する部分（`firstRow`、`bandRow`など）。
        public var styleFlags: Set<String> = []
        public init(columnWidths: [Double], rowHeights: [Double], rows: [[TableCell]], styleID: String? = nil) { self.columnWidths = columnWidths; self.rowHeights = rowHeights; self.rows = rows; self.styleID = styleID }
        public var plainText: String { rows.map { $0.map { $0.text.plainText }.joined(separator: "\t") }.joined(separator: "\n") }
    }
    public struct TableCellBorder: Sendable, Equatable, Codable {
        public enum Edge: String, Sendable, Codable { case left, right, top, bottom, topLeftToBottomRight, bottomLeftToTopRight }
        public var edge: Edge
        public var stroke: Stroke?
        public var isExplicitlyNone: Bool
        public var rawXML: String
        public init(edge: Edge, stroke: Stroke? = nil, isExplicitlyNone: Bool = false, rawXML: String = "") {
            self.edge = edge; self.stroke = stroke; self.isExplicitlyNone = isExplicitlyNone; self.rawXML = rawXML
        }
    }
    /// レイアウト上のプレースホルダー。継承値の自動解決は行わない。
    public struct Placeholder: Sendable, Equatable, Codable {
        public var kind: String
        public var index: Int?
        public init(kind: String = "obj", index: Int? = nil) { self.kind = kind; self.index = index }
    }
}
