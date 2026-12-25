import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 120, width: 600, height: 300)
private func document(_ chart: Chart) -> Presentation {
    var slide = Slide(); slide.addChart(chart, frame: frame, alternativeText: "架空の売上")
    return .init(slides: [slide])
}
private func chart(_ p: Presentation) throws -> Chart { try #require(p.slides.flatMap(\.elements).compactMap(\.chart).first) }
private func reread(_ p: Presentation, options: WriteOptions = .init()) throws -> Presentation { try .init(data: p.write(options: options).data) }
private func edit(_ p: Presentation, _ change: (inout Chart) throws -> Void) throws -> Presentation {
    var p = p; let slide = try #require(p.slides.firstIndex { $0.elements.contains { $0.chart != nil } }), index = try #require(p.slides[slide].elements.firstIndex { $0.chart != nil })
    try p.slides[slide].elements[index].editChart(change); return p
}
private func chartPath(_ all: [String: Data]) throws -> String { try #require(all.keys.sorted().first { $0.hasPrefix("ppt/charts/") && $0.hasSuffix(".xml") }) }
private func bookPath(_ all: [String: Data]) throws -> String { try #require(all.keys.sorted().first { $0.hasSuffix(".xlsx") }) }
private func tree(_ data: Data) throws -> MarkupNode { try .parse(data, part: "", limits: .init()) }
/// キャッシュと、式が指す埋込ブックの値が、すべての系列で一致する。
private func expectSynchronized(_ data: Data, _ note: Comment? = nil) throws {
    let p = try Presentation(data: data), found = p.native.slides.flatMap(\.elements).compactMap(\.chart)
    #expect(!found.isEmpty, note)
    for chart in found {
        #expect(chart.workbook != nil, note)
        for series in chart.groups.flatMap(\.series) {
            for item in [series.titleData, series.categories, series.values, series.xValues, series.yValues, series.bubbleSizes] {
                guard let item, item.levels == nil else { continue }
                let actual = try #require(item.workbookPoints, note)
                #expect(actual.map(\.index) == item.points.map(\.index), note)
                #expect(zip(actual, item.points).allSatisfy { $0.text == $1.text || $0.number != nil && $0.number == $1.number }, note)
            }
        }
    }
    #expect(!p.readWarnings.contains { $0.message.contains("不一致") || $0.message.contains("解決できません") }, note)
}
/// 違いのある項目だけを短く示す。
private func difference(_ a: Chart, _ b: Chart) -> Comment {
    let pairs = zip(Mirror(reflecting: a).children, Mirror(reflecting: b).children).filter { "\($0.value)" != "\($1.value)" }
    return .init(rawValue: pairs.map { "\($0.label ?? ""): \($0.value) → \($1.value)" }.joined(separator: "\n"))
}
private func expectRoundTrip(_ value: Chart, _ note: Comment? = nil) throws {
    let result = try document(value).write(), q = try Presentation(data: result.data)
    let saved = try chart(q); #expect(saved == value, difference(value, saved)); #expect(q.slides[0].elements[0].alternativeText == "架空の売上"); #expect(q.slides[0].elements[0].frame == frame)
    #expect(try q.write().data == result.data, note)
    try expectSynchronized(result.data, note)
}
private func columns(_ kind: Chart.Kind = .column, grouping: Chart.Grouping = .clustered) -> Chart {
    var value = Chart(kind, grouping: grouping, title: "架空の売上", categories: ["1Q", "2Q", "3Q"])
    value.addSeries(values: [1.5, nil, 3], name: "A & <B>"); value.addSeries(values: [4, 5e-7, -6], name: "C"); return value
}
private func points(_ kind: Chart.Kind = .scatter) -> Chart {
    var value = Chart(kind, title: "点")
    value.addSeries(points: [.init(x: 1, y: 2, size: kind == .bubble ? 3 : nil), .init(x: 2.5, y: nil, size: kind == .bubble ? 1 : nil), .init(x: 4, y: 8, size: kind == .bubble ? 5 : nil)], name: "P")
    value.addSeries(points: [.init(x: 0, y: 1, size: kind == .bubble ? 2 : nil)], name: "Q"); return value
}
private func stock(_ count: Int) -> Chart {
    var value = Chart(.stock, categories: .dates([.init(year: 2026, month: 1, day: 5), .init(year: 2026, month: 1, day: 6)]))
    for n in 0..<count { value.addSeries(values: [Double(10 + n), Double(20 - n)], name: "S\(n)") }; return value
}

// MARK: 新規作成

@Test func everyAuthorableChartRoundTrips() throws {
    var made = [Chart.Kind.column, .bar, .line, .area].flatMap { kind in [Chart.Grouping.clustered, .stacked, .percentStacked].map { columns(kind, grouping: $0) } }
    made += [columns(.doughnut), columns(.radar), points(.scatter), points(.bubble), stock(3), stock(4)]
    var pie = Chart(.pie, categories: ["東", "西"]); pie.addSeries(values: [2, 3], name: "比率"); pie.startAngle = 90; made.append(pie)
    var unnamed = Chart(.column); unnamed.addSeries(values: [1, 2]); made.append(unnamed)
    for value in made { try expectRoundTrip(value, "\(value.kind.rawValue) \(value.grouping.rawValue)") }
    #expect(Set(made.map(\.kind)) == [.column, .bar, .line, .area, .pie, .doughnut, .scatter, .bubble, .radar, .stock])
    #expect(made.allSatisfy { $0.kind.isAuthorable }); #expect(![Chart.Kind.waterfall, .histogram, .treemap, .sunburst, .funnel, .init(rawValue: "surface")].contains { $0.isAuthorable })
}
@Test func dateAndNestedCategoriesRoundTrip() throws {
    for dates in [[(1900, 1, 1), (1900, 2, 28), (1900, 3, 1)], [(2024, 2, 29), (2026, 12, 31), (9999, 12, 31)]] {
        var value = Chart(.line, categories: .dates(dates.map { .init(year: $0.0, month: $0.1, day: $0.2) })); value.addSeries(values: [1, 2, 3], name: "D"); try expectRoundTrip(value)
    }
    // 隣り合う別の親が、同じ名前の子を持つ。
    var value = Chart(.column, categories: .nested([["2026", "上期", "1Q"], ["2026", "下期", "3Q"], ["2027", "下期", "3Q"], ["2027", "下期", "4Q"]]))
    value.addSeries(values: [1, 2, 3, 4], name: "N"); try expectRoundTrip(value)
}
@Test func combinedChartKeepsSeriesOrderAndAxes() throws {
    var value = Chart(.column, title: "組合せ", categories: ["1Q", "2Q"])
    value.addSeries(values: [0.1, 0.2], name: "率", kind: .line, axis: .secondary); value.addSeries(values: [10, 20], name: "額"); value.addSeries(values: [5, 6], name: "面", kind: .area)
    value.secondaryValueAxis.numberFormat = "0%"; value.secondaryValueAxis.title = "率"; value.valueAxis.minimum = 0; value.columnGap = 0.8; value.legend = .init(.bottom)
    try expectRoundTrip(value)
    let all = try parts(document(value).write().data), xml = try tree(all[chartPath(all)]!)
    let ns = xml.namespace, deleted = xml.descendants("catAx", ns: ns).map { $0.child("delete", ns: ns)?.attr("val") }
    #expect(deleted == ["0", "1"]); #expect(xml.descendants("valAx", ns: ns).count == 2)
    #expect(xml.descendants("valAx", ns: ns).last?.child("crosses", ns: ns)?.attr("val") == "max")
}
@Test func chartFormattingRoundTrips() throws {
    var value = columns(.line), style = TextStyle(font: .init(size: 14), bold: true); style.fill = .solid(.theme(.accent2))
    let line = Stroke(color: .rgb("123456"), width: 1.5, dash: .dash)
    value.title = "二行の\n題名"; value.titleStyle = style; value.textStyle = .init(font: .init(size: 9)); value.plotFill = .solid(.rgb("F0F0F0")); value.blankDisplay = .connect
    value.legend = .init(.topRight, overlapsPlot: true); value.legend?.textStyle = style
    value.labels = .init(showsValue: true, showsCategory: true, position: .above, numberFormat: "0.0"); value.labels?.textStyle = style
    value.categoryAxis = .init(title: "期"); value.categoryAxis.labelStyle = style; value.categoryAxis.labelPosition = .low; value.categoryAxis.isReversed = true
    value.valueAxis = .init(title: "額", minimum: 0.5, maximum: 100, majorUnit: 10, numberFormat: "#,##0"); value.valueAxis.titleStyle = style; value.valueAxis.minorUnit = 5; value.valueAxis.logarithmBase = 10
    value.valueAxis.stroke = line; value.valueAxis.majorGridlines = line; value.valueAxis.minorGridlines = Stroke.none
    value.series[0].numberFormat = "0.00"; value.series[0].fill = .solid(.theme(.accent3)); value.series[0].stroke = line; value.series[0].isSmoothed = true
    value.series[0].marker = .init(.diamond, size: 9, fill: .solid(.rgb("FF0000")), stroke: line)
    value.series[0].pointStyles = [0: .init(stroke: line), 2: .init(fill: .solid(.blue))]
    value.series[0].trendlines = [.init(.linear, stroke: line, showsEquation: true), .init(.polynomial(order: 3)), .init(.movingAverage(period: 2)), .init(.exponential), .init(.logarithmic), .init(.power)]
    value.series[0].errorBars = .init(.percentage(0.05), stroke: line)
    value.series[1].labels = .init(showsValue: false); value.series[1].errorBars = .init(.standardError)
    try expectRoundTrip(value)
    for amount in [Chart.ErrorBars.Amount.fixed(2), .standardDeviation(1.5)] { value.series[1].errorBars = .init(amount); try expectRoundTrip(value) }
    var pie = Chart(.pie, categories: ["a", "b"]); pie.addSeries(values: [1, 2]); pie.series[0].pointStyles = [1: .init(fill: .solid(.rgb("FF0000")), explosion: 0.25)]; pie.labels = .init(showsValue: false, showsPercentage: true, position: .bestFit)
    try expectRoundTrip(pie)
}
@Test func newWorkbookIsMinimalAndDeterministic() throws {
    let value = columns(), first = try document(value).write().data, all = try parts(first)
    #expect(try document(value).write().data == first)
    let book = try WorkbookDataReader.readXLSX(all[bookPath(all)]!)
    #expect(book.sheets.map(\.name) == ["Sheet1"]); let cells = book.sheets[0].cells
    #expect(cells["B1"]?.value == "A & <B>" && cells["A2"]?.value == "1Q" && cells["B3"] == nil && cells["C3"]?.value == "5e-07")
}

// MARK: 既存の編集

@Test func unchangedChartKeepsEveryByteAndMovingKeepsItsPart() throws {
    let data = try fixture("reading-models.pptx"), p = try Presentation(data: data); #expect(try p.write().data == data)
    var moved = p; let index = try #require(moved.slides.firstIndex { $0.elements.contains { $0.chart != nil } }), at = try #require(moved.slides[index].elements.firstIndex { $0.chart != nil })
    moved.slides[index].elements[at].frame?.x = 5
    let before = try parts(data), after = try parts(moved.write().data)
    for name in before.keys where name.hasPrefix("ppt/charts/") || name.hasPrefix("ppt/embeddings/") { #expect(before[name] == after[name]) }
}
@Test func valueEditChangesOnlyItsCellsAndCache() throws {
    let data = try document(columns()).write().data
    var all = try parts(data); let path = try chartPath(all), name = try bookPath(all)
    // 未対応の属性・要素と、チャートが使わないセルを加える。
    let root = try tree(all[path]!), ns = root.namespace, group = try #require(root.descendants("barChart", ns: ns).first); group.set("fictional", "keep")
    root.descendants("ser", ns: ns)[0].set("fictional", "series"); root.descendants("pt", ns: ns).last!.set("formatCode", "0.0"); all[path] = Data(root.xml.utf8)
    var book = try parts(all[name]!); let sheet = String(decoding: book["xl/worksheets/sheet1.xml"]!, as: UTF8.self)
    book["xl/worksheets/sheet1.xml"] = Data(sheet.replacingOccurrences(of: "</sheetData>", with: "<row r=\"9\"><c r=\"H9\"><f>1+1</f><v>2</v></c></row></sheetData>").utf8); all[name] = try ZIPWriter.write(book, compress: true)
    let source = try Presentation(data: ZIPWriter.write(all, compress: true)), changed = try edit(source) { $0.series[1].data = .values([4, 50, -6]); $0.series[0].name = "改名"; $0.categories = ["1Q", "二", "3Q"] }
    let result = try changed.write(), after = try parts(result.data)
    #expect(result.warnings.isEmpty); #expect(try chart(.init(data: result.data)) == chart(changed)); try expectSynchronized(result.data)
    for item in all.keys where item != path && item != name { #expect(all[item] == after[item], "\(item)") }
    let xml = try tree(after[path]!); #expect(xml.descendants("barChart", ns: ns)[0].attr("fictional") == "keep"); #expect(xml.descendants("ser", ns: ns)[0].attr("fictional") == "series"); #expect(xml.descendants("pt", ns: ns).last!.attr("formatCode") == "0.0")
    let saved = try WorkbookDataReader.readXLSX(after[name]!).sheets[0].cells
    #expect(saved["H9"]?.formula == "1+1" && saved["C3"]?.value == "50" && saved["B1"]?.value == "改名" && saved["A3"]?.value == "二")
    let untouched = try parts(after[name]!); for item in book.keys where item != "xl/worksheets/sheet1.xml" { #expect(book[item] == untouched[item]) }
}
@Test func missingValuesAreClearedInsteadOfBecomingZero() throws {
    let changed = try edit(reread(document(columns()))) { $0.series[1].data = .values([nil, 7, -6]) }, result = try changed.write()
    #expect(try chart(.init(data: result.data)).series[1].data == .values([nil, 7, -6])); try expectSynchronized(result.data)
}
@Test func formatEditKeepsDataAndUnmodeledContent() throws {
    let data = try fixture("advanced-reading.pptx"), source = try Presentation(data: data), before = try parts(data)
    let path = try #require(before.keys.first { $0.hasPrefix("ppt/charts/") && $0.hasSuffix(".xml") }), book = try bookPath(before)
    let changed = try edit(source) { $0.series[0].fill = .solid(.rgb("ABCDEF")); $0.title = "変えた題名" }
    let after = try parts(changed.write().data); for name in before.keys where name != path { #expect(before[name] == after[name], "\(name)") }
    #expect(before[book] == after[book]); #expect(try chart(.init(data: changed.write().data)) == chart(changed))
}
@Test func countChangesRebuildTheWorkbook() throws {
    let source = try reread(document(columns()))
    for change: (inout Chart) -> Void in [
        { $0.addSeries(values: [7, 8, 9], name: "追加") }, { $0.series.removeFirst() }, { $0.categories = ["1Q", "2Q", "3Q", "4Q"]; $0.series[0].data = .values([1, 2, 3, 4]) },
        { $0.categories = .nested([["上", "1Q"], ["上", "2Q"], ["下", "3Q"]]) }, { $0.categories = .dates((1...3).map { .init(year: 2026, month: $0, day: 1) }) }, { $0.series.swapAt(0, 1) }, { $0.series[0].name = nil },
    ] {
        let changed = try edit(source, change), result = try changed.write()
        #expect(try chart(.init(data: result.data)) == chart(changed)); try expectSynchronized(result.data); #expect(try parts(result.data).keys.filter { $0.hasSuffix(".xlsx") }.count == 1)
        #expect(result.warnings.allSatisfy { $0.code == .rewrittenContent })
    }
}
@Test func rebuildingReportsLostWorkbookContent() throws {
    var all = try parts(document(columns()).write().data); let name = try bookPath(all); var book = try parts(all[name]!)
    let sheet = String(decoding: book["xl/worksheets/sheet1.xml"]!, as: UTF8.self)
    for (cell, isFormula) in [("<row r=\"9\"><c r=\"H9\"><v>2</v></c></row></sheetData>", false), ("</sheetData>", true)] {
        var text = sheet.replacingOccurrences(of: "</sheetData>", with: cell); if isFormula { text = text.replacingOccurrences(of: "<c r=\"C2\"><v>", with: "<c r=\"C2\"><f>2+2</f><v>") }
        book["xl/worksheets/sheet1.xml"] = Data(text.utf8); all[name] = try ZIPWriter.write(book, compress: true)
        let source = try Presentation(data: ZIPWriter.write(all, compress: true))
        // 式のあるセルでは、数を変えない編集でもブックを作り直す。
        let changed = try edit(source) { if isFormula { $0.series[1].data = .values([40, 5, 6]) } else { $0.series.removeLast() } }
        guard case .lossyWrite(let losses)? = #expect(throws: SlideError.self, performing: { try changed.write() }) else { return }
        #expect(losses.map(\.feature) == ["CHT-005"])
        let result = try changed.write(options: .init(losses: .allow(["CHT-005"]))); #expect(try chart(.init(data: result.data)) == chart(changed)); try expectSynchronized(result.data)
    }
}
@Test func tableColumnFollowsTheHeaderCell() throws {
    var all = try parts(document(columns()).write().data); let name = try bookPath(all); var book = try parts(all[name]!)
    book["xl/worksheets/_rels/sheet1.xml.rels"] = Data("<Relationships xmlns=\"\(NS.rels)\"><Relationship Id=\"rId1\" Type=\"\(NS.r)/table\" Target=\"../tables/table1.xml\"/></Relationships>".utf8)
    book["xl/tables/table1.xml"] = Data("<table xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" id=\"1\" name=\"T\" displayName=\"T\" ref=\"A1:C4\"><tableColumns count=\"3\"><tableColumn id=\"1\" name=\" \"/><tableColumn id=\"2\" name=\"A &amp; &lt;B&gt;\"/><tableColumn id=\"3\" name=\"C\"/></tableColumns></table>".utf8)
    all[name] = try ZIPWriter.write(book, compress: true); let source = try Presentation(data: ZIPWriter.write(all, compress: true))
    let saved = try parts(edit(source) { $0.series[1].name = "新しい名前" }.write().data), table = try tree(parts(saved[bookPath(saved)]!)["xl/tables/table1.xml"]!)
    #expect(table.children[0].children.map { $0.attr("name") } == [" ", "A & <B>", "新しい名前"])
}
@Test func kindCanChangeAndUnplaceableContentIsReported() throws {
    let source = try reread(document(columns()))
    for kind in [Chart.Kind.bar, .line, .area, .radar, .doughnut] { let changed = try edit(source) { $0.kind = kind }, result = try changed.write(); let saved = try chart(.init(data: result.data)), wanted = try chart(changed); #expect(saved == wanted, difference(wanted, saved)); try expectSynchronized(result.data) }
    let scattered = try edit(source) { value in value.kind = .scatter; value.categories = []; value.series = value.series.map { .init(.points([.init(x: 1, y: 2)]), name: $0.name) } }
    #expect(try chart(reread(scattered)) == chart(scattered))
    let mixed = try edit(source) { $0.series[1].kind = .line; $0.series[1].axis = .secondary }; #expect(try chart(reread(mixed)) == chart(mixed))
    let back = try edit(reread(mixed)) { $0.series[1].kind = nil; $0.series[1].axis = .primary }; #expect(try chart(reread(back)) == chart(source))
    var all = try parts(source.write().data); let path = try chartPath(all), root = try tree(all[path]!), ns = root.namespace, ser = root.descendants("ser", ns: ns)[0]
    ser.content.append(.node(MarkupNode(name: "extLst", namespace: ns, qualifiedName: "c:extLst"))); all[path] = Data(root.xml.utf8)
    let changed = try edit(.init(data: ZIPWriter.write(all, compress: true))) { $0.kind = .line }
    guard case .lossyWrite(let losses)? = #expect(throws: SlideError.self, performing: { try changed.write() }) else { return }
    #expect(losses.map(\.feature) == ["CHT-001"])
}
@Test func externalWorkbookNeedsEmbedding() throws {
    var all = try parts(document(columns()).write().data); let path = try chartPath(all), rels = OPCPackage.relationshipPart(for: path), root = try tree(all[rels]!)
    root.children[0].set("Target", "https://example.invalid/book.xlsx"); root.children[0].set("TargetMode", "External"); all[rels] = Data(root.xml.utf8); all[try bookPath(all)] = nil
    let source = try Presentation(data: ZIPWriter.write(all, compress: true)); #expect(try chart(source).isLinkedToExternalWorkbook)
    let styled = try edit(source) { $0.title = "書式だけ" }; #expect(try chart(reread(styled)).isLinkedToExternalWorkbook)
    #expect(throws: SlideError.self) { try edit(source) { $0.series[0].data = .values([1, 2, 3]) }.write() }
    // 外部ブックへのつながりは、新しい要素へ写せない。
    var copied = source; copied.slides[0].addChart(try chart(source), frame: frame); #expect(throws: SlideError.self) { try copied.write() }
    let embedded = try edit(source) { try $0.embedData(); $0.series[0].data = .values([1, 2, 3]) }, result = try embedded.write()
    #expect(try chart(.init(data: result.data)) == chart(embedded)); try expectSynchronized(result.data); #expect(try !String(decoding: parts(result.data)[rels]!, as: UTF8.self).contains("example.invalid"))
    var local = columns(); try local.embedData(); #expect(local == columns())
}
@Test func strictChartStaysStrict() throws {
    // このfixtureのチャートだけは名前空間がTransitionalなので、全部をStrictへそろえる。
    let data = try changedFixture("advanced-reading-strict.pptx") { parts in
        for (name, bytes) in parts where name.hasSuffix(".xml") {
            parts[name] = Data(String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "http://schemas.openxmlformats.org/drawingml/2006/chart", with: "http://purl.oclc.org/ooxml/drawingml/chart").utf8)
        }
    }
    let source = try Presentation(data: data), changed = try edit(source) { value in
        value.series[0].name = "厳格"; value.columnGap = 0.5; value.legend = .init(.left)
        if case .values(var values) = value.series[0].data { values[0] = 99; value.series[0].data = .values(values) }
    }
    let result = try changed.write(options: .init(losses: .report)); #expect(try chart(.init(data: result.data)) == chart(changed))
    let after = try parts(result.data), path = try #require(after.keys.first { $0.hasPrefix("ppt/charts/") && $0.hasSuffix(".xml") })
    #expect(!String(decoding: after[path]!, as: UTF8.self).contains("schemas.openxmlformats.org/drawingml")); #expect(String(decoding: after[path]!, as: UTF8.self).contains("val=\"50%\""))
}

// MARK: 負例

@Test func invalidChartsAreRefused() throws {
    func refuse(_ value: Chart, _ note: Comment) { #expect(throws: SlideError.self, note) { try document(value).write() } }
    func made(_ base: Chart = columns(), _ change: (inout Chart) -> Void) -> Chart { var value = base; change(&value); return value }
    refuse(Chart(.column), "系列なし"); refuse(made { $0.kind = .waterfall }, "作れない種類"); refuse(made { $0.series[0].kind = .bar }, "縦棒と横棒"); refuse(made { $0.series[0].kind = .pie }, "円の組合せ")
    refuse(made { for i in 0..<2 { $0.series[i].axis = .secondary } }, "副軸だけ"); refuse(made(columns(.radar)) { $0.series[0].axis = .secondary }, "レーダーの副軸"); refuse(stock(2), "株価の系列数"); refuse(stock(5), "株価の系列数")
    refuse(made { $0.labels = .init(position: .above) }, "棒の上"); refuse(made(columns(.column, grouping: .stacked)) { $0.labels = .init(position: .outsideEnd) }, "積上げの外側"); refuse(made(columns(.area)) { $0.labels = .init(position: .center) }, "面の位置"); refuse(made(columns(.line)) { $0.labels = .init(position: .bestFit) }, "折れ線の自動")
    refuse(made { $0.categoryAxis.minimum = 1 }, "文字の軸の範囲"); refuse(made { $0.categoryAxis.majorUnit = 1 }, "文字の軸の目盛"); refuse(made { $0.valueAxis.logarithmBase = 1 }, "対数の底"); refuse(made { $0.valueAxis.titleStyle = .init(bold: true) }, "題名のない書式")
    refuse(made { $0.series[0].marker = .init(.circle) }, "棒の印"); refuse(made(columns(.line)) { $0.series[0].marker = .init(.circle, size: 1) }, "印の大きさ"); refuse(made { $0.series[0].isSmoothed = true }, "棒の平滑"); refuse(made { $0.series[0].pointStyles = [3: .init(fill: .solid(.rgb("FF0000")))] }, "ない点")
    refuse(made { $0.series[0].pointStyles = [0: .init(explosion: 0.1)] }, "棒のずらし"); refuse(made(columns(.column, grouping: .stacked)) { $0.series[0].trendlines = [.init(.linear)] }, "積上げの近似曲線"); refuse(made { $0.series[0].trendlines = [.init(.polynomial(order: 7))] }, "次数"); refuse(made { $0.series[0].trendlines = [.init(.movingAverage(period: 1))] }, "区間")
    refuse(made(columns(.radar)) { $0.series[0].errorBars = .init(.fixed(1)) }, "レーダーの誤差"); refuse(made { $0.series[0].errorBars = .init(.fixed(-1)) }, "負の誤差"); refuse(made { $0.series[0].fill = .group }, "グループの塗り")
    refuse(made { $0.series[0].data = .values([.nan, 1, 2]) }, "非有限"); refuse(made { $0.series[0].data = .values([1, 2, 3, 4]) }, "値が多い"); refuse(made { $0.series[0].name = "\u{1}" }, "制御文字"); refuse(made { $0.title = "\u{1}" }, "制御文字"); refuse(made { $0.categories = ["\u{1}", "b", "c"] }, "制御文字")
    refuse(made { $0.categories = .dates([.init(year: 2026, month: 2, day: 30), .init(year: 2026, month: 3, day: 1), .init(year: 2026, month: 3, day: 2)]) }, "ない日付"); refuse(made { $0.categories = .dates((1...3).map { .init(year: 1899, month: 1, day: $0) }) }, "古い日付")
    refuse(made(points(.bubble)) { $0.series[1].data = .points([.init(x: 1, y: 1)]) }, "大きさなし"); refuse(made(columns(.doughnut)) { $0.holeSize = 0.95 }, "穴"); refuse(made(columns(.doughnut)) { $0.startAngle = 400 }, "角度")
    var p = document(columns()); p.slides[0].elements[0].fill = .solid(.rgb("FF0000")); #expect(throws: SlideError.self) { try p.write() }
}
/// 保存の前に`validate()`だけで分かる誤り。保存側にも同じ検査がある値を含む。
@Test func validateFindsInvalidChartsBeforeSaving() throws {
    func refuse(_ value: Chart, _ note: Comment) { #expect(throws: SlideError.self, note) { try value.validate() } }
    func made(_ base: Chart = columns(), _ change: (inout Chart) -> Void) -> Chart { var value = base; change(&value); return value }
    try columns().validate()
    refuse(made { $0.categories = .dates([.init(year: 2026, month: 13, day: 1), .init(year: 2026, month: 3, day: 1), .init(year: 2026, month: 3, day: 2)]) }, "ない月")
    refuse(made { $0.categories = .nested([["上", "1Q"], ["2Q"], ["下", "3Q"]]) }, "階層の深さ"); refuse(made { $0.categories = .nested([[], [], []]) }, "空の階層")
    refuse(made { $0.series = (0..<256).map { _ in .init(.values([1])) } }, "系列の上限"); refuse(made { $0.kind = .pie }, "円の二系列"); refuse(made { $0.kind = .scatter }, "散布図の値"); refuse(made(points(.scatter)) { $0.kind = .column }, "棒の点")
    refuse(made { $0.series[0].data = .values([.infinity]) }, "非有限の値"); refuse(made(points(.scatter)) { $0.series[0].data = .points([.init(x: .nan, y: 1)]) }, "非有限の点"); refuse(made(points(.scatter)) { $0.series[0].data = .points([.init(x: 1, y: .nan)]) }, "非有限の点")
    refuse(made { $0.valueAxis.maximum = .infinity }, "非有限の軸"); refuse(made { $0.valueAxis.minimum = 3; $0.valueAxis.maximum = 3 }, "逆の範囲"); refuse(made { $0.valueAxis.majorUnit = 0 }, "目盛"); refuse(made { $0.valueAxis.minorUnit = -1 }, "目盛")
    refuse(made { $0.columnGap = 5.1 }, "間隔"); refuse(made { $0.columnOverlap = -1.1 }, "重なり"); refuse(made { $0.holeSize = 1.1 }, "穴")
}
@Test func sharedAndOverlappingCellsStayConsistent() throws {
    // 二つの系列が同じセルか、重なるセルを指す。片方だけを変えると、ブックを作り直して分ける。
    let original = try parts(document(columns()).write().data), path = try chartPath(original)
    for (range, first) in [("Sheet1!$C$2:$C$4", [1.0, 2, 3]), ("Sheet1!$C$3:$C$5", [5.0, 6, 7])] {
        var all = original; all[path] = Data(String(decoding: all[path]!, as: UTF8.self).replacingOccurrences(of: "Sheet1!$B$2:$B$4", with: range).utf8)
        let source = try Presentation(data: ZIPWriter.write(all, compress: true))
        let changed = try edit(source) { $0.series[0].data = .values(first.map { $0 }); $0.series[1].data = .values([70, 80, 90]) }, result = try changed.write(options: .init(losses: .allow(["CHT-005"])))
        #expect(try chart(.init(data: result.data)) == chart(changed)); try expectSynchronized(result.data)
    }
}
@Test func missingBubbleSizesCanBeAdded() throws {
    var all = try parts(document(points(.bubble)).write().data); let path = try chartPath(all), root = try tree(all[path]!)
    for ser in root.descendants("ser", ns: root.namespace) { ser.content.removeAll { if case .node(let node) = $0 { node.name == "bubbleSize" } else { false } } }
    all[path] = Data(root.xml.utf8); let source = try Presentation(data: ZIPWriter.write(all, compress: true)), changed = try edit(source) { value in
        for index in value.series.indices { if case .points(let points) = value.series[index].data { value.series[index].data = .points(points.map { .init(x: $0.x, y: $0.y, size: 2) }) } }
    }
    let result = try changed.write(options: .init(losses: .allow(["CHT-005"]))); #expect(try chart(.init(data: result.data)) == chart(changed)); try expectSynchronized(result.data)
}
@Test func duplicateTableHeadersRebuildTheWorkbook() throws {
    var all = try parts(document(columns()).write().data); let name = try bookPath(all); var book = try parts(all[name]!)
    book["xl/worksheets/_rels/sheet1.xml.rels"] = Data("<Relationships xmlns=\"\(NS.rels)\"><Relationship Id=\"rId1\" Type=\"\(NS.r)/table\" Target=\"../tables/table1.xml\"/></Relationships>".utf8)
    book["xl/tables/table1.xml"] = Data("<table xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" id=\"1\" name=\"T\" displayName=\"T\" ref=\"A1:C4\"><tableColumns count=\"3\"><tableColumn id=\"1\" name=\" \"/><tableColumn id=\"2\" name=\"B\"/><tableColumn id=\"3\" name=\"C\"/></tableColumns></table>".utf8)
    all[name] = try ZIPWriter.write(book, compress: true); let changed = try edit(.init(data: ZIPWriter.write(all, compress: true))) { $0.series[1].name = "b" }
    let result = try changed.write(), saved = try parts(result.data); #expect(result.warnings.map(\.feature) == ["CHT-005"]); #expect(try chart(.init(data: result.data)) == chart(changed))
    #expect(try parts(saved[bookPath(saved)]!)["xl/tables/table1.xml"] == nil)
}
@Test func unsafeChartEditsAreRefused() throws {
    let source = try reread(document(columns()))
    #expect(throws: SlideError.self) { try edit(source) { $0.series = [] }.write() }
    // 立体のグラフは、種類を変えなければ直せる。
    var all = try parts(source.write().data); let path = try chartPath(all); var text = String(decoding: all[path]!, as: UTF8.self)
    text = text.replacingOccurrences(of: "c:barChart", with: "c:bar3DChart").replacingOccurrences(of: "<c:plotArea", with: "<c:view3D><c:rotX val=\"15\"></c:rotX></c:view3D><c:plotArea"); all[path] = Data(text.utf8)
    let solid = try Presentation(data: ZIPWriter.write(all, compress: true)), changed = try edit(solid) { $0.series[0].data = .values([9, 9, 9]) }
    #expect(try String(decoding: parts(changed.write().data)[path]!, as: UTF8.self).contains("bar3DChart")); #expect(try chart(reread(changed)) == chart(changed)); #expect(throws: SlideError.self) { try edit(solid) { $0.kind = .line }.write() }
    // 同じパーツを二つの要素が参照する。
    all = try parts(source.write().data); let slide = "ppt/slides/slide1.xml", rels = OPCPackage.relationshipPart(for: slide), root = try tree(all[rels]!), relation = try #require(root.children.first { $0.attr("Type")?.hasSuffix("/chart") == true })
    let copy = MarkupNode(name: relation.name, namespace: relation.namespace, qualifiedName: relation.qualifiedName, attributes: relation.attributes, attributeNames: relation.attributeNames, namespaces: relation.namespaces)
    copy.set("Id", "shared"); root.content.append(.node(copy)); all[rels] = Data(root.xml.utf8)
    #expect(throws: SlideError.self) { try edit(.init(data: ZIPWriter.write(all, compress: true))) { $0.title = "x" }.write() }
    // 値を個別に指定した誤差範囲は、置き換えない。
    all = try parts(source.write().data); let chartRoot = try tree(all[path]!), ns = chartRoot.namespace, ser = chartRoot.descendants("ser", ns: ns)[0], bars = MarkupNode(name: "errBars", namespace: ns, qualifiedName: "c:errBars")
    ser.content.insert(.node(bars), at: 4); all[path] = Data(chartRoot.xml.utf8); let custom = try Presentation(data: ZIPWriter.write(all, compress: true))
    #expect(try chart(custom).series[0].errorBars == nil); #expect(throws: SlideError.self) { try edit(custom) { $0.series[0].errorBars = .init(.standardError) }.write() }
}
