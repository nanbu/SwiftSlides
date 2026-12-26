import Foundation
import SlideCore

extension TextPatcher {
    private static let edges: [(String, WritableKeyPath<CellBorders, Stroke?> & Sendable)] = [("lnL", \.left), ("lnR", \.right), ("lnT", \.top), ("lnB", \.bottom), ("lnTlToBr", \.diagonalDown), ("lnBlToTr", \.diagonalUp)]

    func make(_ table: Table) throws -> MarkupNode {
        let node = xml.a("tbl", [:], [xml.a("tblPr"), xml.a("tblGrid", [:], table.columnWidths.map { xml.a("gridCol", ["w": PPTXXML.emu($0)]) })])
        var empty = Table(columnWidths: [], rowHeights: [], rows: []); empty.showsHeaderRow = false; empty.showsBandedRows = false
        try patchStyle(node.child("tblPr")!, from: empty, to: table)
        for (row, height) in table.rowHeights.enumerated() {
            try OperationCancellation.check()
            node.content.append(.node(xml.a("tr", ["h": PPTXXML.emu(height)], try table.rows[row].map(make))))
        }
        for (row, line) in node.named("tr").enumerated() { for (column, cell) in line.named("tc").enumerated() { Self.patchMerge(cell, from: nil, to: Self.merge(table, row, column)) } }
        return node
    }
    private func make(_ cell: TableCell) throws -> MarkupNode {
        let empty = TableCell(), node = xml.a("tc", [:], [try make(cell.text, p: false), xml.a("tcPr")])
        try patchProperties(node.child("tcPr")!, from: empty, to: cell); return node
    }
    /// PowerPointは、結合の左上に範囲を、残りのセルに続きの印を書く。上端と左端の続きには、向かい合う向きの範囲も書く。
    private struct Merge: Equatable { var rowSpan = 1, columnSpan = 1, isHorizontal = false, isVertical = false }
    private static func merge(_ table: Table, _ row: Int, _ column: Int) -> Merge {
        guard let range = table.mergedRange(row: row, column: column) else { return .init() }
        let isTop = row == range.rows.lowerBound, isLeft = column == range.columns.lowerBound
        return .init(rowSpan: isTop ? range.rows.count : 1, columnSpan: isLeft ? range.columns.count : 1, isHorizontal: !isLeft, isVertical: !isTop)
    }
    private static func patchMerge(_ cell: MarkupNode, from old: Merge?, to new: Merge) {
        guard old != new else { return }
        cell.set("rowSpan", new.rowSpan > 1 ? String(new.rowSpan) : nil); cell.set("gridSpan", new.columnSpan > 1 ? String(new.columnSpan) : nil)
        cell.set("hMerge", new.isHorizontal ? "1" : nil); cell.set("vMerge", new.isVertical ? "1" : nil)
    }
    /// 行と列を元の並びと照合し、残った行・列・セルは元のノードを使う。
    func patch(_ node: MarkupNode, from old: Table, to new: Table) throws {
        let rows = node.named("tr"), grid = node.child("tblGrid"), columns = grid?.named("gridCol") ?? []
        guard let grid, rows.count == old.rows.count, columns.count == old.columnWidths.count, zip(rows, old.rows).allSatisfy({ $0.named("tc").count == $1.count }) else { throw SlideError.unsafeEdit(detail: "表の原本行列との対応が不明です") }
        let sameShape = old.rows.count == new.rows.count && old.columnWidths.count == new.columnWidths.count
        var rowMap = Array(new.rows.indices).map(Optional.some), columnMap = Array(new.columnWidths.indices).map(Optional.some)
        if !sameShape {
            let before = old.rows.map { $0.map(\.text.plainText) }, after = new.rows.map { $0.map(\.text.plainText) }
            func score(_ a: [String], _ b: [String]) -> Int {
                if a == b { return 100 }
                let shared = Set(a).subtracting([""]).intersection(b).count
                return 1 + 98 * shared / max(1, a.count, b.count)
            }
            if old.rows.count != new.rows.count { rowMap = alignSequence(old.rows.count, new.rows.count) { score(before[$0], after[$1]) } }
            if old.columnWidths.count != new.columnWidths.count {
                let pairs = rowMap.enumerated().compactMap { new, old in old.map { ($0, new) } }
                columnMap = alignSequence(old.columnWidths.count, new.columnWidths.count) { i, j in score(pairs.map { before[$0.0][i] }, pairs.map { after[$0.1][j] }) }
            }
        }
        for (row, source) in rows.enumerated() { for (column, cell) in source.named("tc").enumerated() where !rowMap.contains(row) || !columnMap.contains(column) {
            if let body = cell.child("txBody") { reportRemoval(body) }
        } }
        if old.columnWidths != new.columnWidths {
            grid.content = columnMap.enumerated().map { index, source in
                let width = new.columnWidths[index]
                guard let source else { return .node(xml.a("gridCol", ["w": PPTXXML.emu(width)])) }
                if old.columnWidths[source] != width { columns[source].set("w", PPTXXML.emu(width)) }
                return .node(columns[source])
            }
        }
        var result: [MarkupNode] = []
        for (row, source) in rowMap.enumerated() {
            try OperationCancellation.check()
            guard let source else {
                let line = xml.a("tr", ["h": PPTXXML.emu(new.rowHeights[row])], try new.rows[row].map(make))
                for (column, cell) in line.named("tc").enumerated() { Self.patchMerge(cell, from: nil, to: Self.merge(new, row, column)) }
                result.append(line); continue
            }
            let line = rows[source], cells = line.named("tc")
            if old.rowHeights[source] != new.rowHeights[row] { line.set("h", PPTXXML.emu(new.rowHeights[row])) }
            var nodes: [MarkupNode] = []
            for (column, origin) in columnMap.enumerated() {
                let cell = new.rows[row][column]
                guard let origin else {
                    let made = try make(cell); Self.patchMerge(made, from: nil, to: Self.merge(new, row, column))
                    nodes.append(made); continue
                }
                if cell != old.rows[source][origin] { try patch(cells[origin], from: old.rows[source][origin], to: cell) }
                Self.patchMerge(cells[origin], from: Self.merge(old, source, origin), to: Self.merge(new, row, column))
                nodes.append(cells[origin])
            }
            if !sameShape { line.remove(["tc"]); line.content.insert(contentsOf: nodes.map(MarkupNode.Content.node), at: 0) }
            result.append(line)
        }
        if !sameShape {
            let position = node.content.firstIndex { if case .node(let child) = $0 { child.isA && child.name == "tr" } else { false } } ?? node.content.count
            node.remove(["tr"]); node.content.insert(contentsOf: result.map(MarkupNode.Content.node), at: position)
        }
        let properties = node.child("tblPr") ?? xml.a("tblPr")
        try patchStyle(properties, from: old, to: new)
        if node.child("tblPr") == nil, !properties.isBlank { node.content.insert(.node(properties), at: 0) }
    }
    private func patchStyle(_ node: MarkupNode, from old: Table, to new: Table) throws {
        for (name, flag) in [("firstRow", \Table.showsHeaderRow), ("lastRow", \.showsTotalRow), ("firstCol", \.showsFirstColumn), ("lastCol", \.showsLastColumn), ("bandRow", \.showsBandedRows), ("bandCol", \.showsBandedColumns)] where old[keyPath: flag] != new[keyPath: flag] {
            node.set(name, new[keyPath: flag] ? "1" : nil)
        }
        guard old.style != new.style else { return }
        if let style = new.style { try ModelValidation.string(style.rawValue) }
        node.remove(["tableStyle"])
        node.put(new.style.map { let id = xml.a("tableStyleId"); id.content = [.text($0.rawValue)]; return id }, named: "tableStyleId", order: PPTXXML.fillOrder + ["effectLst", "effectDag", "tableStyleId", "extLst"])
    }
    private func patch(_ node: MarkupNode, from old: TableCell, to new: TableCell) throws {
        if old.text != new.text {
            if let body = node.child("txBody") { try patch(body, from: old.text, to: new.text) } else { node.content.insert(.node(try make(new.text, p: false)), at: 0) }
        }
        let properties = node.child("tcPr") ?? xml.a("tcPr")
        try patchProperties(properties, from: old, to: new)
        if node.child("tcPr") == nil, !properties.isBlank { node.insert(properties, order: ["txBody", "tcPr", "extLst"]) }
    }
    private func patchProperties(_ node: MarkupNode, from old: TableCell, to new: TableCell) throws {
        guard old.value == new.value, old.formula == new.formula else { throw SlideError.unsafeEdit(detail: "セルの値・式はPPTXの表に保存できません") }
        for (name, edge) in Self.edges { try xml.patchStroke(in: node, named: name, from: old.borders[keyPath: edge], to: new.borders[keyPath: edge], order: PPTXXML.cellOrder) }
        if old.fill != new.fill { try xml.patchFill(node, from: old.fill, to: new.fill, order: PPTXXML.cellOrder) }
        for (key, before, after) in [("marL", old.insets?.left, new.insets?.left), ("marR", old.insets?.right, new.insets?.right), ("marT", old.insets?.top, new.insets?.top), ("marB", old.insets?.bottom, new.insets?.bottom)] where before != after { node.set(key, after.map(PPTXXML.emu)) }
        if old.verticalAlignment != new.verticalAlignment { node.set("anchor", new.verticalAlignment?.rawValue) }
        if old.textDirection != new.textDirection { node.set("vert", xml.direction(new.textDirection)) }
    }
}
