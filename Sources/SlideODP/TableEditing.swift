import Foundation
import SlideCore

extension ODPPageEditor {
    /// 行・列・セルの対応を取り、変わった部分だけを差し替えた表。
    func table(_ source: MarkupNode, old: Table, new: Table, element: Element) throws -> MarkupNode {
        try new.validate()
        guard old.style == new.style else { throw unsafe("既存のODPの表のスタイルは変えられません", element.id) }
        guard let trace = trace.tables[ObjectIdentifier(source)], trace.rows.count == old.rows.count, trace.rows.allSatisfy({ $0.cells.count == old.columnWidths.count }) else { throw unsafe("表の行と列の位置を特定できません", element.id) }
        let rows = alignment(old.rows, new.rows)
        func columns(_ table: Table, _ indices: [Int]) -> [[TableCell]] { table.columnWidths.indices.map { c in indices.map { table.rows[$0][c] } } }
        let paired = rows.enumerated().compactMap { j, i in i.map { ($0, j) } }
        let widths = old.columnWidths.count == new.columnWidths.count ? new.columnWidths.indices.map(Optional.init) : alignment(columns(old, paired.map(\.0)), columns(new, paired.map(\.1)))

        /// 新しい行と列は、隣の行と列の書式を引き継ぐ。
        func templates(_ pairs: [Int?]) -> [Int] { var last = pairs.lazy.compactMap { $0 }.first ?? 0; return pairs.map { last = $0 ?? last; return last } }
        let sourceRows = templates(rows), sourceColumns = templates(widths)
        guard !paired.isEmpty, widths.contains(where: { $0 != nil }) else { throw unsafe("表の行と列の対応を取れません", element.id) }
        let result = source.shallow(), flags = (ODPWritingContext.flags(old), ODPWritingContext.flags(new))
        for key in Set(flags.0.keys).union(flags.1.keys) where flags.0[key] != flags.1[key] { result.setODF(key, flags.1[key]) }
        func columnNode(_ c: Int) throws -> MarkupNode {
            let i = sourceColumns[c]
            guard trace.columns.indices.contains(i) else { return ODFNode("table:table-column", ["table:style-name": context.automatic.name(try ODPWritingContext.columnStyle(new.columnWidths[c]), prefix: "co")]).markup }
            let node = trace.columns[i].shallow(); node.setODF("table:number-columns-repeated", nil)
            restyle(node, "table:style-name", family: "table-column", from: try ODPWritingContext.columnStyle(old.columnWidths[i]), to: try ODPWritingContext.columnStyle(new.columnWidths[c]))
            return node
        }
        func rowNode(_ r: Int) throws -> MarkupNode {
            let i = sourceRows[r], node = trace.rows[i].node.shallow(); node.setODF("table:number-rows-repeated", nil)
            restyle(node, "table:style-name", family: "table-row", from: try ODPWritingContext.rowStyle(old.rowHeights[i]), to: try ODPWritingContext.rowStyle(new.rowHeights[r]))
            let cells = try new.columnWidths.indices.map { c -> MarkupNode.Content in
                let j = sourceColumns[c], node = try cell(trace.rows[i].cells[j], (old, i, j), (new, r, c), element: element.id)
                if rows[r] == nil || widths[c] == nil { node.setODF("xml:id", nil) }
                return .node(node)
            }
            let isCell = { (node: MarkupNode) in node.namespace == ODF.table && ["table-cell", "covered-table-cell"].contains(node.name) }, position = node.index(where: isCell) ?? 0
            node.remove(where: isCell); node.content.insert(contentsOf: cells, at: min(position, node.content.count)); return node
        }
        let columnNodes = try new.columnWidths.indices.map(columnNode), rowNodes = try new.rows.indices.map(rowNode)
        let hasSameShape = rows == old.rows.indices.map(Optional.init) && widths == old.columnWidths.indices.map(Optional.init) && trace.columns.count == old.columnWidths.count
        if hasSameShape {
            // 見出しの行などのまとまりを保つ。
            var replacements: [ObjectIdentifier: [MarkupNode]] = [:]
            for (node, column) in zip(columnNodes, trace.columns) { replacements[ObjectIdentifier(column), default: []].append(node) }
            for (node, row) in zip(rowNodes, trace.rows) { replacements[ObjectIdentifier(row.node), default: []].append(node) }
            result.content = source.replacing(replacements).content; return result
        }
        let groups = ["table-columns", "table-header-columns", "table-column-group", "table-column", "table-header-rows", "table-rows", "table-row-group", "table-row"], isGroup = { (node: MarkupNode) in node.namespace == ODF.table && groups.contains(node.name) }
        /// 見出しの行のまとまりだけは、対応する行が続く間、作り直しても残す。
        let headers = Set(source.children(ODF.table, "table-header-rows").flatMap(\.children).map(ObjectIdentifier.init))
        let count = rows.prefix { i in i.map { headers.contains(ObjectIdentifier(trace.rows[$0].node)) } ?? false }.count
        var content = columnNodes.map(MarkupNode.Content.node)
        if count > 0 { let header = source.child("table-header-rows", ns: ODF.table)!.shallow(); header.content = rowNodes.prefix(count).map(MarkupNode.Content.node); content.append(.node(header)) }
        content += rowNodes.dropFirst(count).map(MarkupNode.Content.node)
        let position = result.index(where: isGroup) ?? result.content.count; result.remove(where: isGroup)
        result.content.insert(contentsOf: content, at: min(position, result.content.count)); return result
    }
    private func cell(_ source: ODPTrace.Cell, _ old: (table: Table, row: Int, column: Int), _ new: (table: Table, row: Int, column: Int), element: String) throws -> MarkupNode {
        let a = old.table.rows[old.row][old.column], b = new.table.rows[new.row][new.column]
        func isCovered(_ value: (table: Table, row: Int, column: Int)) -> Bool { value.table.mergedRange(row: value.row, column: value.column).map { $0.rows.lowerBound != value.row || $0.columns.lowerBound != value.column } ?? false }
        let node = source.node.shallow(named: isCovered(old) == isCovered(new) ? nil : isCovered(new) ? "table:covered-table-cell" : "table:table-cell")
        node.setODF("table:number-columns-repeated", nil)
        let from = ODPWritingContext.spans(old.table, row: old.row, column: old.column), to = isCovered(new) ? [:] : ODPWritingContext.spans(new.table, row: new.row, column: new.column)
        for key in Set(from.keys).union(to.keys) where from[key] != to[key] { node.setODF(key, to[key]) }
        guard a != b else { return node }
        let values = (ODPWritingContext.cellAttributes(a), ODPWritingContext.cellAttributes(b))
        for key in Set(values.0.keys).union(values.1.keys) where values.0[key] != values.1[key] { node.setODF(key, values.1[key]) }
        let style = try pair({ try context.ownStyle(a, element: element) }, { try context.ownStyle(b, element: element) })
        restyle(node, "table:style-name", family: "table-cell", from: style.old, to: style.new, inherited: source.style)
        if a.text.paragraphs != b.text.paragraphs {
            node.content = try text(source.node, old: a.text, new: b.text, isOutline: false, levels: { self.levels(element, row: old.row, column: old.column) }, repeatsBase: true, element: element)
        }
        return node
    }
}
