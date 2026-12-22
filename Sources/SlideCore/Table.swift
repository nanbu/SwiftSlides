import Foundation

/// 表の行と列の範囲。0起点。
public struct TableRange: Sendable, Hashable, Codable {
    public var rows: Range<Int>
    public var columns: Range<Int>
    public init(rows: Range<Int>, columns: Range<Int>) { self.rows = rows; self.columns = columns }
    fileprivate func contains(row: Int, column: Int) -> Bool { rows.contains(row) && columns.contains(column) }
    fileprivate func contains(_ other: TableRange) -> Bool { rows.lowerBound <= other.rows.lowerBound && rows.upperBound >= other.rows.upperBound && columns.lowerBound <= other.columns.lowerBound && columns.upperBound >= other.columns.upperBound }
    fileprivate func overlaps(_ other: TableRange) -> Bool { rows.overlaps(other.rows) && columns.overlaps(other.columns) }
}
/// PowerPointの表スタイル。
public struct TableStyle: RawRepresentable, Hashable, Sendable, Codable {
    /// PowerPointの表スタイルID。
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let noStyle = Self(rawValue: "{2D5ABB26-0587-4C30-8999-92F81FD0307C}")
    public static let plainGrid = Self(rawValue: "{5940675A-B579-460E-94D1-54222C63F5DA}")
    public static let mediumAccent1 = Self(rawValue: "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}")
}
/// セルの各辺の線。nilは表スタイルから継承、`Stroke.none`は線なし。
public struct CellBorders: Sendable, Equatable, Codable {
    public var top: Stroke?
    public var left: Stroke?
    public var bottom: Stroke?
    public var right: Stroke?
    public var diagonalDown: Stroke?
    public var diagonalUp: Stroke?
    public init(top: Stroke? = nil, left: Stroke? = nil, bottom: Stroke? = nil, right: Stroke? = nil, diagonalDown: Stroke? = nil, diagonalUp: Stroke? = nil) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right; self.diagonalDown = diagonalDown; self.diagonalUp = diagonalUp
    }
    /// 四辺を同じ線にする。対角線は含まない。
    public static func all(_ stroke: Stroke) -> CellBorders { .init(top: stroke, left: stroke, bottom: stroke, right: stroke) }
}
/// 表示文字とは独立した元形式の型付きキャッシュ。未知のtypeも字句値を残す。
public struct TableCellValue: Sendable, Equatable, Codable {
    public var type: String
    public var lexicalValue: String?
    public var currency: String?
    public init(type: String, lexicalValue: String? = nil, currency: String? = nil) { self.type = type; self.lexicalValue = lexicalValue; self.currency = currency }
    public var number: Double? { guard ["float", "percentage", "currency"].contains(type), let lexicalValue, let n = Double(lexicalValue), n.isFinite else { return nil }; return n }
    public var boolean: Bool? { guard type == "boolean" else { return nil }; switch lexicalValue { case "true", "1": return true; case "false", "0": return false; default: return nil } }
}
public struct TableCell: Sendable, Equatable, Codable {
    private enum CodingKeys: String, CodingKey { case text, fill, borderBox = "borders", insets, verticalAlignment, textDirection, value, formula }
    public var text: TextBody
    public var fill: Fill?
    private var borderBox: Box<CellBorders>?
    public var borders: CellBorders {
        get { borderBox?.value ?? .init() }
        set { borderBox = newValue == .init() ? nil : Box(newValue) }
    }
    public var insets: Insets?
    public var verticalAlignment: VerticalAlignment?
    public var textDirection: TextBody.Direction?
    /// ODPとKeynoteの表が持つ値と式。PPTXの表には保存できない。
    public var value: TableCellValue?
    public var formula: String?
    public init(_ text: String = "", style: TextStyle = .init(), fill: Fill? = nil, borders: CellBorders = .init(), insets: Insets? = nil) {
        self.text = .init(text, style: style); self.fill = fill; self.insets = insets; self.borders = borders
    }
}
/// 表。columnWidthsとrowHeightsはpt。結合は`merges`だけが持つ。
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
    /// 新しい表は、PowerPointと同じく見出し行と縞模様を有効にする。
    public init(columnWidths: [Double], rowHeights: [Double], rows: [[TableCell]], style: TableStyle? = nil) {
        self.columnWidths = columnWidths; self.rowHeights = rowHeights; self.rows = rows; self.style = style
        showsHeaderRow = true; showsTotalRow = false; showsFirstColumn = false; showsLastColumn = false; showsBandedRows = true; showsBandedColumns = false; merges = []
    }
    package mutating func setMerges(_ value: [TableRange]) { merges = value }
    public subscript(row: Int, column: Int) -> TableCell { get { rows[row][column] } set { rows[row][column] = newValue } }

    private func check(_ range: TableRange) throws {
        guard !range.rows.isEmpty, !range.columns.isEmpty, range.rows.lowerBound >= 0, range.rows.upperBound <= rows.count,
              range.columns.lowerBound >= 0, rows[range.rows].allSatisfy({ range.columns.upperBound <= $0.count }) else { throw SlideError.invalidModel("表の範囲が不正です") }
    }
    /// 左上のセルだけを残し、ほかのセルの文字を消す。範囲外と、既存の結合との部分的な重なりはthrowする。
    public mutating func merge(_ range: TableRange) throws {
        try check(range)
        guard range.rows.count > 1 || range.columns.count > 1 else { throw SlideError.invalidModel("結合には2つ以上のセルが必要です") }
        guard merges.allSatisfy({ range.contains($0) || !range.overlaps($0) }) else { throw SlideError.invalidModel("既存の結合と部分的に重なっています") }
        merges.removeAll { range.contains($0) }
        merges.append(range)
        for row in range.rows { for column in range.columns where row != range.rows.lowerBound || column != range.columns.lowerBound {
            if !rows[row][column].text.plainText.isEmpty { rows[row][column].text.paragraphs = [Paragraph("")] }
        } }
    }
    /// 同じ範囲の結合を解く。なければfalseを返す。
    @discardableResult public mutating func unmerge(_ range: TableRange) -> Bool {
        guard let index = merges.firstIndex(of: range) else { return false }
        merges.remove(at: index); return true
    }
    public func mergedRange(row: Int, column: Int) -> TableRange? { merges.first { $0.contains(row: row, column: column) } }
    /// 途中でthrowした場合は、どのセルも変えない。
    public mutating func editCells(in range: TableRange, _ body: (inout TableCell) throws -> Void) throws {
        try check(range)
        var result = rows
        for row in range.rows { for column in range.columns { try body(&result[row][column]) } }
        rows = result
    }
    public func validate() throws {
        guard !columnWidths.isEmpty, !rows.isEmpty, rowHeights.count == rows.count, rows.allSatisfy({ $0.count == columnWidths.count }) else { throw SlideError.invalidModel("表の行列数・寸法数が不整合です") }
        guard (columnWidths + rowHeights).allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw SlideError.invalidModel("表の寸法が不正です") }
        for (index, range) in merges.enumerated() {
            try check(range)
            guard range.rows.count > 1 || range.columns.count > 1, !merges[..<index].contains(where: { $0.overlaps(range) }) else { throw SlideError.invalidModel("表の結合が重なっているか、1セルだけです") }
        }
    }
    public var plainText: String { rows.map { $0.map { $0.text.plainText }.joined(separator: "\t") }.joined(separator: "\n") }
}
