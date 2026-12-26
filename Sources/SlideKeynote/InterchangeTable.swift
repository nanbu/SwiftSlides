import Foundation
import SlideCore

extension KIFContext {
    func table(_ table: Table, of element: Element) throws -> KIFValue {
        guard let f = element.frame else { throw SlideError.invalidModel(detail: "要素の位置がありません: \(element.id)") }
        try table.validate()
        let id = element.id, rows = table.rows.count, columns = table.columnWidths.count, widths = table.columnWidths.map { max(1, $0) }, heights = table.rowHeights.map { max(1, $0) }
        if element.rotation != 0 || element.isFlippedHorizontally || element.isFlippedVertically { lose("GEO-001", "表の回転と反転は残りません", element: id) }
        if let style = table.style, style != .noStyle {
            if [.plainGrid, .mediumAccent1].contains(style) { note("表のスタイルを、セルの書式にします", feature: "STY-009", element: id) }
            else { lose("STY-009", "表のスタイル\(style.rawValue)の見た目は残りません", element: id) }
        }
        /// 結合したセルは、左上のセルの書式で囲む。
        func owner(_ r: Int, _ c: Int) -> (Int, Int) { table.mergedRange(row: r, column: c).map { ($0.rows.lowerBound, $0.columns.lowerBound) } ?? (r, c) }
        /// 隣り合うセルで食い違わないように決めた、一つの辺の線。
        func edge(_ r: Int, _ c: Int, _ side: KeyPath<CellBorders, Stroke?>, _ dr: Int, _ dc: Int, _ opposite: KeyPath<CellBorders, Stroke?>) throws -> KIFValue {
            let here = owner(r, c), hasOther = (0..<rows).contains(r + dr) && (0..<columns).contains(c + dc), there = hasOther ? owner(r + dr, c + dc) : nil
            if let there, there == here { return "empty" }
            // どちらのセルから見ても同じ順番で選ぶ。
            var sides = [(here, side)] + (there.map { [($0, opposite)] } ?? []); if dr + dc < 0 { sides.reverse() }
            let own = sides.lazy.compactMap { table[$0.0.0, $0.0.1].borders[keyPath: $0.1] }.first, look = sides.lazy.compactMap { table.look(row: $0.0.0, column: $0.0.1).borders[keyPath: $0.1] }.first
            return try stroke(own ?? look, element: id)
        }
        var content: [KIFValue] = []
        for r in 0..<rows {
            try OperationCancellation.check()
            var cells: [KIFValue] = []
            for c in 0..<columns {
                let strokes = KIFValue.object(["top": try edge(r, c, \.top, -1, 0, \.bottom), "bottom": try edge(r, c, \.bottom, 1, 0, \.top), "left": try edge(r, c, \.left, 0, -1, \.right), "right": try edge(r, c, \.right, 0, 1, \.left)])
                let here = owner(r, c), source = table[here.0, here.1], look = table.look(row: here.0, column: here.1)
                let i = source.insets ?? Self.defaultInsets, size = Size(width: widths[c], height: heights[r])
                let fill = source.fill ?? look.fill
                var value = KIFValue.object(["strokes": strokes, "cell_properties": .object([
                    "fill": fill == nil || fill == Fill.none ? .null : try self.fill(fill, size: size, element: id), "text_wrap": true, "vertical_alignment": vertical(source.verticalAlignment),
                    "padding": Self.padding(i)])])
                if here == (r, c) { value = value.adding(try contents(source, text: look.text, element: id)) }
                cells.append(value)
            }
            content.append(.object(["row_identifier": .string("r\(r + 1)"), "row_height": .number(heights[r]), "cells": .array(cells)]))
        }
        /// 見出しをまたぐ結合があれば、見出しとして扱わない。
        func splits(_ ranges: [Range<Int>], at line: Int) -> Bool { ranges.contains { $0.lowerBound < line && $0.upperBound > line } }
        let rowRanges = table.merges.map(\.rows), columnRanges = table.merges.map(\.columns)
        let header = table.showsHeaderRow && rows > 1 && !splits(rowRanges, at: 1), footer = table.showsTotalRow && rows > (header ? 2 : 1) && !splits(rowRanges, at: rows - 1), side = table.showsFirstColumn && columns > 1 && !splits(columnRanges, at: 1)
        if header != table.showsHeaderRow || footer != table.showsTotalRow || side != table.showsFirstColumn || table.showsLastColumn { note("Keynoteで表せない見出しの指定を、見た目だけ残します", feature: "TBL-006", element: id) }
        let merges = table.merges.map { KIFValue.one("row_column_id_range", .object(["top_left_row_identifier": .string("r\($0.rows.lowerBound + 1)"), "top_left_column_identifier": .string("c\($0.columns.lowerBound + 1)"),
                                                                                    "bottom_right_row_identifier": .string("r\($0.rows.upperBound)"), "bottom_right_column_identifier": .string("c\($0.columns.upperBound)")])) }
        let size = Size(width: widths.reduce(0, +), height: heights.reduce(0, +))
        return common(element).adding(["geometry": try Self.geometry(center: .init(x: f.x + size.width / 2, y: f.y + size.height / 2), size: size, rotation: 0, flipH: false, flipV: false),
            "number_of_rows": .integer(rows), "number_of_columns": .integer(columns), "number_of_header_rows": header ? 1 : 0, "number_of_header_columns": side ? 1 : 0, "number_of_footer_rows": footer ? 1 : 0,
            "column_headers": .array(widths.enumerated().map { .object(["column_identifier": .string("c\($0 + 1)"), "column_width": .number($1)]) }), "content": .array(content), "merges": .array(merges),
            "title": .object(["is_visible": false, "text": .one("string", .string("Table \(nextTable())"))]), "caption": .object(["is_visible": false]),
            "visual_properties": .one("overall_properties", .object(["has_alternating_rows": false, "auto_resize": false, "behaves_like_spreadsheet": false]))])
    }
    private func contents(_ cell: TableCell, text look: TextStyle, element: String) throws -> [String: KIFValue?] {
        if cell.formula != nil { lose("TBL-010", "表の式は残りません。表示中の文字を残します", element: element) }
        if [cell.borders.diagonalUp, cell.borders.diagonalDown].contains(where: { $0 != nil && $0 != Stroke.none }) { lose("TBL-004", "表のセルの斜めの罫線は残りません", element: element) }
        if let direction = cell.textDirection, direction != .horizontal { lose("TXT-015", "表のセルの縦書きは残りません", element: element, substituted: true) }
        let levels = Self.levels(cell.text.levelStyles, base: Self.defaultText.overlaying(look)), plain = cell.text.plainText
        var result: [String: KIFValue?] = ["value": .string(plain)]
        let paragraphs = cell.text.paragraphs, runs = paragraphs.first?.runs ?? []
        if let value = cell.value, value.type != "string" {
            // 表示が数字そのものなら、数値として書く。
            if value.type == "float", let number = value.number, value.lexicalValue == plain, paragraphs.count == 1, runs.count == 1, runs[0].link == nil, abs(number) < 1e12, number == (number * 1e6).rounded() / 1e6 {
                let style = levels[0].text.overlaying(paragraphs[0].defaultTextStyle).overlaying(runs[0].style)
                result["unformatted_value"] = .one("number", .number(number))
                result["text_properties"] = try plainStyle(style, alignment: levels[0].paragraph.overlaying(paragraphs[0].style).alignment ?? .left, element: element)
                return result
            }
            lose("TBL-009", "表の値の型は残りません。表示中の文字を残します", element: element)
        }
        result["unformatted_value"] = .one("rich_text", try text(cell.text, levels: levels, element: element))
        return result
    }
}
