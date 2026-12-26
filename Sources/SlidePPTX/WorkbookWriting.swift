import Foundation
import SlideCore

/// 埋込ブックの一つのセル。
enum WorkbookValue: Equatable {
    case text(String), number(Double), date(Double)
    static func number(_ value: Double) throws -> String {
        guard value.isFinite else { throw SlideError.invalidModel(detail: "チャート: 数値が有限ではありません") }
        return value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : "\(value)"
    }
    /// キャッシュに書く字句。
    func lexical() throws -> String { switch self { case .text(let text): text; case .number(let value), .date(let value): try Self.number(value) } }
}
/// 一つの値だけを持つ範囲。行と列は1から数える。
struct WorkbookRange: Hashable {
    let sheet: String, firstRow: Int, firstColumn: Int, lastRow: Int, lastColumn: Int
    init(sheet: String, firstRow: Int, firstColumn: Int, lastRow: Int, lastColumn: Int) { self.sheet = sheet; self.firstRow = firstRow; self.firstColumn = firstColumn; self.lastRow = lastRow; self.lastColumn = lastColumn }
    /// `Sheet1!$B$2:$B$5`の形だけを読む。名前や複合の参照ではnil。
    init?(_ formula: String) {
        guard let match = formula.wholeMatch(of: /(?:'((?:[^']|'')+)'|([^'!:,()\s]+))!(\$?[A-Za-z]{1,3}\$?\d+)(?::(\$?[A-Za-z]{1,3}\$?\d+))?/),
              let a = WorkbookData.coordinate(String(match.3)), let b = match.4.map({ WorkbookData.coordinate(String($0)) }) ?? a else { return nil }
        sheet = match.1.map { $0.replacingOccurrences(of: "''", with: "'") } ?? String(match.2 ?? "")
        firstRow = min(a.0, b.0); lastRow = max(a.0, b.0); firstColumn = min(a.1, b.1); lastColumn = max(a.1, b.1)
    }
    var addresses: [String] { (firstRow...lastRow).flatMap { row in (firstColumn...lastColumn).map { WorkbookData.address(row: row, column: $0) } } }
    var count: Int { (lastRow - firstRow + 1) * (lastColumn - firstColumn + 1) }
    var formula: String {
        func absolute(_ row: Int, _ column: Int) -> String { "$" + WorkbookData.address(row: 1, column: column).dropLast() + "$\(row)" }
        let start = absolute(firstRow, firstColumn), end = absolute(lastRow, lastColumn), name = sheet.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil ? sheet : "'" + sheet.replacingOccurrences(of: "'", with: "''") + "'"
        return name + "!" + (start == end ? start : start + ":" + end)
    }
}

/// 一枚のシートだけを持つ最小のブックを作る。
struct WorkbookBuilder {
    static let sheet = "Sheet1"
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private var cells: [Int: [Int: WorkbookValue]] = [:]
    /// 値を置き、その範囲への参照を返す。nilのセルは空にする。
    mutating func place(_ values: [WorkbookValue?], row: Int, column: Int) -> String {
        for (index, value) in values.enumerated() { if let value { cells[row + index, default: [:]][column] = value } }
        return WorkbookRange(sheet: Self.sheet, firstRow: row, firstColumn: column, lastRow: row + max(values.count, 1) - 1, lastColumn: column).formula
    }
    func data() throws -> Data {
        var strings: [String] = [], indices: [String: Int] = [:], rows = "", references = 0
        for (row, columns) in cells.sorted(by: { $0.key < $1.key }) {
            guard row <= 1_048_576, columns.keys.allSatisfy({ $0 <= 16_384 }) else { throw SlideError.limitExceeded(detail: "埋込ブックの行数・列数") }
            rows += "<row r=\"\(row)\">"
            for (column, value) in columns.sorted(by: { $0.key < $1.key }) {
                let address = WorkbookData.address(row: row, column: column)
                switch value {
                case .text(let text):
                    try ModelValidation.string(text)
                    let index = indices[text] ?? strings.count
                    if indices[text] == nil { indices[text] = index; strings.append(text) }
                    references += 1; rows += "<c r=\"\(address)\" t=\"s\"><v>\(index)</v></c>"
                case .number(let number): rows += "<c r=\"\(address)\"><v>\(try WorkbookValue.number(number))</v></c>"
                case .date(let number): rows += "<c r=\"\(address)\" s=\"1\"><v>\(try WorkbookValue.number(number))</v></c>"
                }
            }
            rows += "</row>"
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", types = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        let table = strings.map { "<si><t xml:space=\"preserve\">\(escapeXML($0))</t></si>" }.joined()
        let parts = [
            "[Content_Types].xml": "<Types xmlns=\"\(NS.types)\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"\(types).sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"\(types).worksheet+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"\(types).styles+xml\"/><Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"\(types).sharedStrings+xml\"/></Types>",
            "_rels/.rels": "<Relationships xmlns=\"\(NS.rels)\"><Relationship Id=\"rId1\" Type=\"\(NS.r)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>",
            "xl/workbook.xml": "<workbook xmlns=\"\(Self.main)\" xmlns:r=\"\(NS.r)\"><sheets><sheet name=\"\(Self.sheet)\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels": "<Relationships xmlns=\"\(NS.rels)\"><Relationship Id=\"rId1\" Type=\"\(NS.r)/worksheet\" Target=\"worksheets/sheet1.xml\"/><Relationship Id=\"rId2\" Type=\"\(NS.r)/styles\" Target=\"styles.xml\"/><Relationship Id=\"rId3\" Type=\"\(NS.r)/sharedStrings\" Target=\"sharedStrings.xml\"/></Relationships>",
            "xl/worksheets/sheet1.xml": "<worksheet xmlns=\"\(Self.main)\"><sheetData>\(rows)</sheetData></worksheet>",
            "xl/styles.xml": "<styleSheet xmlns=\"\(Self.main)\"><fonts count=\"1\"><font><sz val=\"11\"/><name val=\"Calibri\"/><family val=\"2\"/></font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/><xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/></cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>",
            "xl/sharedStrings.xml": "<sst xmlns=\"\(Self.main)\" count=\"\(references)\" uniqueCount=\"\(strings.count)\">\(table)</sst>",
        ]
        return try ZIPWriter.write(parts.mapValues { Data((head + $0).utf8) }, compress: true)
    }
}

/// 既存の埋込ブックの、決まったセルだけを書き換える。
final class WorkbookEditor {
    private let archive: PackageArchive
    private let limits: PackageLimits
    private let namespace: String
    /// シート名とパーツのパス。
    private let sheets: [(name: String, path: String)]
    private let hasDefinedNames: Bool
    private var trees: [String: MarkupNode] = [:]
    private var tables: [String: MarkupNode] = [:]
    private var changed: Set<String> = []

    /// 読めないブックではnil。
    init?(_ data: Data, limits: PackageLimits) throws {
        do {
            archive = try PackageArchive(data, limits: limits); self.limits = limits
            let archive = archive
            func tree(_ path: String) throws -> MarkupNode { try MarkupNode.parse(archive.read(path), part: path, limits: limits) }
            func target(_ source: String, _ matches: (MarkupNode) -> Bool) throws -> String? {
                try tree(OPCPackage.relationshipPart(for: source)).children.first(where: matches)?.attr("Target").map { try OPCPackage.resolve($0, from: source) }
            }
            guard let main = try target("", { $0.attr("Type")?.hasSuffix("/officeDocument") == true }) else { return nil }
            let workbook = try tree(main); namespace = workbook.namespace
            sheets = try (workbook.child("sheets", ns: workbook.namespace)?.children ?? []).compactMap { sheet in
                guard let name = sheet.attr("name"), let id = sheet.rel("id"), let path = try target(main, { $0.attr("Id") == id }) else { return nil }
                return (name, path)
            }
            hasDefinedNames = workbook.child("definedNames", ns: workbook.namespace)?.children.isEmpty == false
        } catch is CancellationError { throw CancellationError() } catch { return nil }
    }
    private func tree(_ path: String) throws -> MarkupNode {
        if let tree = trees[path] { return tree }
        let tree = try MarkupNode.parse(archive.read(path), part: path, limits: limits); trees[path] = tree; return tree
    }
    private func path(_ sheet: String) -> String? { sheets.first { $0.name.lowercased() == sheet.lowercased() }?.path }
    private func cells(_ path: String) throws -> [String: MarkupNode] {
        let rows = try tree(path).child("sheetData", ns: namespace)?.children ?? []
        return Dictionary(rows.flatMap(\.children).compactMap { cell in cell.attr("r").map { ($0.replacingOccurrences(of: "$", with: ""), cell) } }, uniquingKeysWith: { first, _ in first })
    }
    /// 参照先に式がなければtrue。
    func isPlain(_ ranges: Set<WorkbookRange>) throws -> Bool {
        for (sheet, group) in Dictionary(grouping: ranges, by: \.sheet) {
            guard let path = path(sheet) else { return false }
            let cells = try cells(path)
            for range in group { for address in range.addresses { if cells[address]?.child("f", ns: namespace) != nil { return false } } }
        }
        return true
    }
    /// チャートの参照先のほかに、値・式・シート・名前などがあるか。表・書式・テーマは数えない。
    func hasOtherContent(than ranges: Set<WorkbookRange>) throws -> Bool {
        guard sheets.count == 1, !hasDefinedNames, ranges.allSatisfy({ $0.sheet.lowercased() == sheets[0].name.lowercased() }) else { return true }
        let known = ["[content_types].xml", "docprops/", "xl/workbook.xml", "xl/styles.xml", "xl/sharedstrings.xml", "xl/theme/", "xl/tables/", "xl/worksheets/", "xl/printersettings/"]
        guard archive.paths.allSatisfy({ path in let path = path.lowercased(); return path.hasSuffix("/") || path.contains("_rels/") || known.contains(where: path.hasPrefix) }) else { return true }
        let used = Set(ranges.flatMap(\.addresses))
        return try cells(sheets[0].path).contains { address, cell in cell.child("f", ns: namespace) != nil || !used.contains(address) && !cell.children.isEmpty }
    }
    /// 一列または一行の範囲へ、同じ数の値を書く。表の列名が重複するときは書けず、falseを返す。
    func set(_ values: [WorkbookValue?], in range: WorkbookRange) throws -> Bool {
        guard let path = path(range.sheet), let data = try tree(path).child("sheetData", ns: namespace) else { throw SlideError.unsafeEdit(detail: "埋込ブックのシートがありません") }
        let existing = try cells(path); changed.insert(path)
        for (address, value) in zip(range.addresses, values) {
            if let cell = existing[address] { try write(value, to: cell) } else if let value { let cell = make("c", ["r": address]); try write(value, to: cell); insert(cell, address, in: data) }
        }
        // 表の見出しと列名が食い違うと、Excelが修復を求める。
        if range.count == 1, case .text(let name)? = values.first ?? nil { return try renameColumn(name, path: path, range: range) }
        return true
    }
    private func make(_ name: String, _ attributes: [String: String] = [:], _ text: String? = nil) -> MarkupNode {
        let node = MarkupNode(name: name, namespace: namespace, qualifiedName: "sx:" + name, namespaces: ["sx": namespace])
        for (key, value) in attributes { node.set(key, value) }
        if let text { node.content = [.text(text)] }; return node
    }
    private func write(_ value: WorkbookValue?, to cell: MarkupNode) throws {
        cell.content = []
        switch value {
        case nil: cell.set("t", nil)
        case .text(let text):
            try ModelValidation.string(text); cell.set("t", "inlineStr")
            let node = make("t", [:], text); node.attributes["http://www.w3.org/XML/1998/namespace|space"] = "preserve"; node.attributeNames["http://www.w3.org/XML/1998/namespace|space"] = "xml:space"
            let holder = make("is"); holder.content = [.node(node)]; cell.content = [.node(holder)]
        case .number(let number), .date(let number): cell.set("t", nil); cell.content = [.node(make("v", [:], try WorkbookValue.number(number)))]
        }
    }
    private func insert(_ cell: MarkupNode, _ address: String, in data: MarkupNode) {
        guard let (number, column) = WorkbookData.coordinate(address) else { return }
        func index(_ node: MarkupNode, _ position: (MarkupNode) -> Int?, _ limit: Int) -> Int { node.content.firstIndex { if case .node(let child) = $0, let value = position(child) { value > limit } else { false } } ?? node.content.count }
        let row: MarkupNode
        if let found = data.children.first(where: { $0.attr("r") == String(number) }) { row = found }
        else { row = make("row", ["r": String(number)]); data.content.insert(.node(row), at: index(data, { $0.attr("r").flatMap(Int.init) }, number)) }
        row.content.insert(.node(cell), at: index(row, { $0.attr("r").flatMap(WorkbookData.coordinate)?.1 }, column))
    }
    private func renameColumn(_ name: String, path: String, range: WorkbookRange) throws -> Bool {
        let relationships = OPCPackage.relationshipPart(for: path)
        guard archive.entries[relationships] != nil else { return true }
        for node in try MarkupNode.parse(archive.read(relationships), part: relationships, limits: limits).children where node.attr("Type")?.hasSuffix("/table") == true {
            guard let target = node.attr("Target") else { continue }
            let tablePath = try OPCPackage.resolve(target, from: path), table = try tables[tablePath] ?? MarkupNode.parse(archive.read(tablePath), part: tablePath, limits: limits)
            guard table.attr("headerRowCount") != "0", let area = table.attr("ref").flatMap({ WorkbookRange("S!" + $0) }), area.firstRow == range.firstRow, (area.firstColumn...area.lastColumn).contains(range.firstColumn) else { continue }
            let columns = table.child("tableColumns", ns: table.namespace)?.children.filter { $0.name == "tableColumn" } ?? [], index = range.firstColumn - area.firstColumn
            guard columns.indices.contains(index) else { continue }
            guard !columns.enumerated().contains(where: { $0.offset != index && $0.element.attr("name")?.lowercased() == name.lowercased() }), !name.isEmpty else { return false }
            columns[index].set("name", name); tables[tablePath] = table
        }
        return true
    }
    func data() throws -> Data {
        let changed = trees.filter { self.changed.contains($0.key) }.merging(tables) { first, _ in first }.mapValues { Data($0.xml.utf8) }
        var parts: [String: Data] = [:]
        for path in archive.paths where !path.hasSuffix("/") { parts[path] = changed[path] ?? Data() }
        return try ZIPWriter.write(parts, compress: true, original: archive, unchanged: Set(parts.keys).subtracting(changed.keys))
    }
}
