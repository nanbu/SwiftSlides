import Foundation

/// 表の行と列の範囲。0起点。
public struct TableRange: Sendable, Hashable, Codable {
    /// 行の範囲。
    public var rows: Range<Int>
    /// 列の範囲。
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
    /// スタイルなし、罫線なし。
    public static let noStyle = Self(rawValue: "{2D5ABB26-0587-4C30-8999-92F81FD0307C}")
    /// スタイルなし、格子の罫線あり。
    public static let plainGrid = Self(rawValue: "{5940675A-B579-460E-94D1-54222C63F5DA}")
    /// アクセント1を使う中間のスタイル。PowerPointの新しい表の既定。
    public static let mediumAccent1 = Self(rawValue: "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}")
}
/// セルの各辺の線。nilは表スタイルから継承、`Stroke.none`は線なし。
public struct CellBorders: Sendable, Hashable, Codable {
    /// 上の線。
    public var top: Stroke?
    /// 左の線。
    public var left: Stroke?
    /// 下の線。
    public var bottom: Stroke?
    /// 右の線。
    public var right: Stroke?
    /// 左上から右下への線。
    public var diagonalDown: Stroke?
    /// 左下から右上への線。
    public var diagonalUp: Stroke?
    public init(top: Stroke? = nil, left: Stroke? = nil, bottom: Stroke? = nil, right: Stroke? = nil, diagonalDown: Stroke? = nil, diagonalUp: Stroke? = nil) {
        self.top = top; self.left = left; self.bottom = bottom; self.right = right; self.diagonalDown = diagonalDown; self.diagonalUp = diagonalUp
    }
    /// 四辺を同じ線にする。対角線は含まない。
    public static func all(_ stroke: Stroke) -> CellBorders { .init(top: stroke, left: stroke, bottom: stroke, right: stroke) }
}
/// 表示文字とは独立した元形式の型付きキャッシュ。未知のtypeも字句値を残す。
public struct TableCellValue: Sendable, Hashable, Codable {
    /// 値の種類。`float`や`date`など、元形式の語。
    public var type: String
    /// 値の元の文字。
    public var lexicalValue: String?
    /// 通貨のコード。`JPY`など。
    public var currency: String?
    public init(type: String, lexicalValue: String? = nil, currency: String? = nil) { self.type = type; self.lexicalValue = lexicalValue; self.currency = currency }
    /// 数値・割合・通貨の値。ほかの種類や、読めない値ではnil。
    public var number: Double? { guard ["float", "percentage", "currency"].contains(type), let lexicalValue, let n = Double(lexicalValue), n.isFinite else { return nil }; return n }
    /// 真偽値。ほかの種類ではnil。
    public var boolean: Bool? { guard type == "boolean" else { return nil }; switch lexicalValue { case "true", "1": return true; case "false", "0": return false; default: return nil } }
}
/// 表の一つのセル。
public struct TableCell: Sendable, Hashable, Codable {
    private enum CodingKeys: String, CodingKey { case text, fill, borderBox = "borders", insets, verticalAlignment, textDirection, value, formula }
    /// 表示する文字。
    public var text: TextBody
    /// 塗り。nilは表スタイルから継承する。
    public var fill: Fill?
    private var borderBox: Box<CellBorders>?
    /// 各辺の線。
    public var borders: CellBorders {
        get { borderBox?.value ?? .init() }
        set { borderBox = newValue == .init() ? nil : Box(newValue) }
    }
    /// 文字のまわりの余白（pt）。nilは既定の余白。
    public var insets: Insets?
    /// 文字の縦の位置。nilは指定なし。
    public var verticalAlignment: VerticalAlignment?
    /// 文字の向き。nilは指定なし。
    public var textDirection: TextBody.Direction?
    /// ODPとKeynoteの表が持つ値と式。ODPに保存でき、PPTXでは表示中の文字だけが残る。
    public var value: TableCellValue?
    /// 計算式。元形式の字句のままで、計算はしない。
    public var formula: String?
    /// 文字と書式を指定してセルを作る。
    public init(_ text: String = "", style: TextStyle = .init(), fill: Fill? = nil, borders: CellBorders = .init(), insets: Insets? = nil) {
        self.text = .init(text, style: style); self.fill = fill; self.insets = insets; self.borders = borders
    }
    /// 書式だけを残し、一つの空のrunにする。
    fileprivate var blankCopy: TableCell {
        var result = self
        var paragraph = text.paragraphs.first ?? Paragraph()
        var style = paragraph.runs.first { $0.equation == nil }?.style ?? paragraph.endTextStyle
        // 型で表せない効果は、別のセルへ写せない。
        style.effects?.hasUnmodeledEffects = false; paragraph.endTextStyle.effects?.hasUnmodeledEffects = false; paragraph.defaultTextStyle.effects?.hasUnmodeledEffects = false
        paragraph.runs = [TextRun("", style: style)]
        result.text.paragraphs = [paragraph]; result.value = nil; result.formula = nil
        return result
    }
}
extension TableCell: ExpressibleByStringInterpolation {
    public init(stringLiteral value: String) { self.init(value, style: .init()) }
}
/// 表。columnWidthsとrowHeightsはpt。結合は`merges`だけが持つ。
public struct Table: Sendable, Hashable, Codable {
    /// 列の幅（pt）。左から順。
    public var columnWidths: [Double]
    /// 行の高さ（pt）。上から順。
    public var rowHeights: [Double]
    /// 行ごとのセル。どの行も列の数だけ持つ。
    public var rows: [[TableCell]]
    /// 表スタイル。nilは指定なし。
    public var style: TableStyle?
    /// 先頭の行を見出しとして目立たせるか。
    public var showsHeaderRow: Bool
    /// 最後の行を集計として目立たせるか。
    public var showsTotalRow: Bool
    /// 先頭の列を目立たせるか。
    public var showsFirstColumn: Bool
    /// 最後の列を目立たせるか。
    public var showsLastColumn: Bool
    /// 行を縞模様にするか。
    public var showsBandedRows: Bool
    /// 列を縞模様にするか。
    public var showsBandedColumns: Bool
    /// 結合の範囲。変えるには`merge(_:)`と`unmerge(_:)`を使う。
    public private(set) var merges: [TableRange]
    /// 新しい表は、PowerPointと同じく見出し行と縞模様を有効にする。
    public init(columnWidths: [Double], rowHeights: [Double], rows: [[TableCell]], style: TableStyle? = nil) {
        self.columnWidths = columnWidths; self.rowHeights = rowHeights; self.rows = rows; self.style = style
        showsHeaderRow = true; showsTotalRow = false; showsFirstColumn = false; showsLastColumn = false; showsBandedRows = true; showsBandedColumns = false; merges = []
    }
    /// すべての行を同じ高さにした表。既定の高さは、PowerPointの新しい表と同じ。
    public init(rows: [[TableCell]], columnWidths: [Double], rowHeight: Double = 29.2, style: TableStyle? = nil) {
        self.init(columnWidths: columnWidths, rowHeights: Array(repeating: rowHeight, count: rows.count), rows: rows, style: style)
    }
    package mutating func setMerges(_ value: [TableRange]) { merges = value }
    /// 行と列の番号でセルを読み書きする。0起点で、範囲外は実行時エラーになる。
    public subscript(row: Int, column: Int) -> TableCell { get { rows[row][column] } set { rows[row][column] = newValue } }

    private func check(_ range: TableRange) throws {
        guard !range.rows.isEmpty, !range.columns.isEmpty, range.rows.lowerBound >= 0, range.rows.upperBound <= rows.count,
              range.columns.lowerBound >= 0, rows[range.rows].allSatisfy({ range.columns.upperBound <= $0.count }) else { throw SlideError.invalidModel(detail: "表の範囲が不正です") }
    }
    /// 左上のセルだけを残し、ほかのセルの文字を消す。範囲外と、既存の結合との部分的な重なりはthrowする。
    public mutating func merge(_ range: TableRange) throws {
        try check(range)
        guard range.rows.count > 1 || range.columns.count > 1 else { throw SlideError.invalidModel(detail: "結合には2つ以上のセルが必要です") }
        guard merges.allSatisfy({ range.contains($0) || !range.overlaps($0) }) else { throw SlideError.invalidModel(detail: "既存の結合と部分的に重なっています") }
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
    /// そのセルを含む結合の範囲。結合していなければnil。
    public func mergedRange(row: Int, column: Int) -> TableRange? { merges.first { $0.contains(row: row, column: column) } }
    /// `index`の前に加える。直前の行（先頭では元の先頭）の高さと書式を引き継ぐ。結合の途中なら結合を広げる。
    public mutating func insertRows(at index: Int, count: Int = 1) throws {
        try checkInsertion(index, count, limit: rows.count)
        let source = max(index - 1, 0), line = rows[source].map(\.blankCopy)
        rows.insert(contentsOf: repeatElement(line, count: count), at: index); rowHeights.insert(contentsOf: repeatElement(rowHeights[source], count: count), at: index)
        for i in merges.indices { merges[i].rows = Self.inserting(count, at: index, into: merges[i].rows) }
    }
    /// 結合は縮める。結合の左上が消えるときは、その内容を残った範囲の左上へ移す。
    public mutating func deleteRows(at index: Int, count: Int = 1) throws {
        let range = try checkDeletion(index, count, limit: rows.count)
        for merge in merges where range.contains(merge.rows.lowerBound) && merge.rows.upperBound > range.upperBound {
            rows[range.upperBound][merge.columns.lowerBound] = rows[merge.rows.lowerBound][merge.columns.lowerBound]
        }
        rows.removeSubrange(range); rowHeights.removeSubrange(range)
        merges = merges.compactMap { Self.remaining(.init(rows: Self.deleting(range, from: $0.rows), columns: $0.columns)) }
    }
    /// `index`の前に加える。直前の列（先頭では元の先頭）の幅と書式を引き継ぐ。結合の途中なら結合を広げる。
    public mutating func insertColumns(at index: Int, count: Int = 1) throws {
        try checkInsertion(index, count, limit: columnWidths.count)
        let source = max(index - 1, 0)
        for row in rows.indices { rows[row].insert(contentsOf: repeatElement(rows[row][source].blankCopy, count: count), at: index) }
        columnWidths.insert(contentsOf: repeatElement(columnWidths[source], count: count), at: index)
        for i in merges.indices { merges[i].columns = Self.inserting(count, at: index, into: merges[i].columns) }
    }
    /// 結合は縮める。結合の左上が消えるときは、その内容を残った範囲の左上へ移す。
    public mutating func deleteColumns(at index: Int, count: Int = 1) throws {
        let range = try checkDeletion(index, count, limit: columnWidths.count)
        for merge in merges where range.contains(merge.columns.lowerBound) && merge.columns.upperBound > range.upperBound {
            rows[merge.rows.lowerBound][range.upperBound] = rows[merge.rows.lowerBound][merge.columns.lowerBound]
        }
        for row in rows.indices { rows[row].removeSubrange(range) }
        columnWidths.removeSubrange(range)
        merges = merges.compactMap { Self.remaining(.init(rows: $0.rows, columns: Self.deleting(range, from: $0.columns))) }
    }
    private func checkInsertion(_ index: Int, _ count: Int, limit: Int) throws {
        try validate()
        guard count > 0, (0...limit).contains(index) else { throw SlideError.invalidModel(detail: "表へ加える位置または数が不正です") }
    }
    private func checkDeletion(_ index: Int, _ count: Int, limit: Int) throws -> Range<Int> {
        try validate()
        guard count > 0, index >= 0, index < limit, count <= limit - index else { throw SlideError.invalidModel(detail: "表から取り除く範囲が不正です") }
        guard count < limit else { throw SlideError.invalidModel(detail: "表のすべての行または列は取り除けません") }
        return index..<index + count
    }
    private static func inserting(_ count: Int, at index: Int, into range: Range<Int>) -> Range<Int> {
        (range.lowerBound >= index ? range.lowerBound + count : range.lowerBound)..<(range.upperBound > index ? range.upperBound + count : range.upperBound)
    }
    private static func deleting(_ removed: Range<Int>, from range: Range<Int>) -> Range<Int> {
        func moved(_ n: Int) -> Int { n - min(max(n - removed.lowerBound, 0), removed.count) }
        return moved(range.lowerBound)..<moved(range.upperBound)
    }
    private static func remaining(_ range: TableRange) -> TableRange? { !range.rows.isEmpty && !range.columns.isEmpty && (range.rows.count > 1 || range.columns.count > 1) ? range : nil }
    /// 途中でthrowした場合は、どのセルも変えない。
    public mutating func editCells(in range: TableRange, _ body: (inout TableCell) throws -> Void) throws {
        try check(range)
        var result = rows
        for row in range.rows { for column in range.columns { try body(&result[row][column]) } }
        rows = result
    }
    /// 行と列の数、寸法、結合の範囲を検査する。
    public func validate() throws {
        guard !columnWidths.isEmpty, !rows.isEmpty, rowHeights.count == rows.count, rows.allSatisfy({ $0.count == columnWidths.count }) else { throw SlideError.invalidModel(detail: "表の行列数・寸法数が不整合です") }
        guard (columnWidths + rowHeights).allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw SlideError.invalidModel(detail: "表の寸法が不正です") }
        for (index, range) in merges.enumerated() {
            try check(range)
            guard range.rows.count > 1 || range.columns.count > 1, !merges[..<index].contains(where: { $0.overlaps(range) }) else { throw SlideError.invalidModel(detail: "表の結合が重なっているか、1セルだけです") }
        }
    }
    /// セルの文字。列はタブ、行は改行で区切る。
    public var plainText: String { rows.map { $0.map { $0.text.plainText }.joined(separator: "\t") }.joined(separator: "\n") }
}

extension Table {
    /// よく使う表スタイルの見た目。ほかのスタイルは直接の書式だけを残す。
    package func look(row: Int, column: Int) -> (fill: Fill?, text: TextStyle, borders: CellBorders) {
        switch style {
        case .plainGrid?: return (nil, .init(), .all(.init(color: .theme(.text1), width: 1)))
        case .mediumAccent1?:
            let line = Stroke(color: .theme(.background1), width: 1), isHeader = showsHeaderRow && row == 0, isTotal = showsTotalRow && row == rows.count - 1
            let isSide = showsFirstColumn && column == 0 || showsLastColumn && column == columnWidths.count - 1
            var borders = CellBorders.all(line)
            if isHeader { borders.bottom?.width = 3 }; if isTotal { borders.top?.width = 3 }
            if isHeader || isTotal || isSide { return (.solid(.theme(.accent1)), .init(bold: true, color: .theme(.background1)), borders) }
            func tint(_ amount: Int) -> Fill { .solid(.init(.init(base: .scheme("accent1"), transforms: [.init(name: "tint", value: "\(amount)000")]))) }
            let isBand = showsBandedRows && (row - (showsHeaderRow ? 1 : 0)).isMultiple(of: 2) || showsBandedColumns && column.isMultiple(of: 2)
            return (tint(isBand ? 40 : 20), .init(), borders)
        default: return (nil, .init(), .init())
        }
    }
}
