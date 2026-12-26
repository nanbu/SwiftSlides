import Foundation
import SlideCore

private let chartNS = "urn:oasis:names:tc:opendocument:xmlns:chart:1.0"
extension ODPPageParser {
    func chartObject(_ node:MarkupNode) throws -> Chart? {
        guard let href=node.odf(ODF.xlink,"href") else {
            guard !node.children.isEmpty else { throw SlideError.corruptedContainer(detail: "ODP object参照なし") }
            return nil
        }
        let ref=try reference(href)
        guard let path=ref.path else { return nil }
        guard path.hasSuffix(".xml") else { return nil }
        let root=try MarkupNode.parse(archive.read(path),part:path,limits:options.limits)
        guard let chart=root.child("body",ns:ODF.office)?.child("chart",ns:ODF.office)?.child("chart",ns:chartNS) else { return nil }
        let plot=chart.child("plot-area",ns:chartNS)
        guard let plot else { throw SlideError.corruptedContainer(detail: "ODP chart plot-area不在") }
        let stylePath = (path as NSString).deletingLastPathComponent + "/styles.xml"
        let styleRoot = try archive.entries[stylePath].map { _ in try MarkupNode.parse(archive.read(stylePath), part: stylePath, limits: options.limits) } ?? root
        let chartStyles = try ODPStyleIndex(content: root, styles: styleRoot === root ? MarkupNode(name: "document-styles", namespace: ODF.office, qualifiedName: "office:document-styles") : styleRoot, limits: options.limits)
        func properties(_ node: MarkupNode) throws -> [String: String] {
            let resolved = try chartStyles.resolve(name: node.odf(chartNS,"style-name"), family: "chart")
            for unresolved in resolved.unresolved { warn(node, "未解決chart style: \(unresolved)") }
            return resolved.properties.merging(node.attributes) { _, direct in direct }
        }
        func numeric(_ props: [String: String], _ name: String) throws -> Double? {
            guard let raw = props[ODF.key(chartNS, name)] else { return nil }
            guard let n = Double(raw), n.isFinite else { throw SlideError.corruptedContainer(detail: "ODP chart数値: \(name)") }; return n
        }
        func chartFlag(_ props: [String: String], _ name: String) throws -> Bool? {
            guard let raw = props[ODF.key(chartNS, name)] else { return nil }; guard ["true", "false", "1", "0"].contains(raw) else { throw SlideError.corruptedContainer(detail: "ODP chart真偽値") }; return raw == "true" || raw == "1"
        }
        /// 直接の書式。軸・系列の塗り、線、文字に使う。
        func own(_ node: MarkupNode?) -> ODPProperties {
            painted(chartStyles.inherited(node?.odf(chartNS, "style-name"), family: "chart", part: "content.xml", includesDefault: false))
        }
        /// グラフでは、色だけの指定は単色の塗り。
        func painted(_ properties: ODPProperties) -> ODPProperties {
            var result = properties
            if result["draw:fill"] == nil, result["draw:fill-color"] != nil { result.values[ODFNode.key("draw:fill")] = "solid" }
            return result
        }
        let paint = ODPPageParser(archive: archive, styles: chartStyles, options: options, slideID: slideID, contentTypes: contentTypes, pageIDs: pageIDs)
        defer { for warning in paint.warnings.result { warnings.add(warning) } }
        let conversion = ModelConversion { [contentTypes] in contentTypes[$0] }
        func fill(_ node: MarkupNode?) throws -> SlideCore.Fill? { let p = own(node); return conversion.fill(try paint.fill(p, p, node: node ?? plot)) }
        func stroke(_ node: MarkupNode?) throws -> Stroke? { let p = own(node); return try paint.stroke(p, p) }
        func text(_ node: MarkupNode?) throws -> SlideCore.TextStyle? {
            var value = try paint.textStyle(own(node), node: node ?? plot)
            // 題名の文字の書式は、段落の中の要素が持つことがある。
            if let node, node.name == "title", let span = node.descendants("span", ns: ODF.text).first { value = value.overlaying(try paint.textStyle(chartStyles.own(span.odf(ODF.text, "style-name"), family: "text", part: "content.xml"), node: span)) }
            let style = conversion.style(value); return style == .init() ? nil : style
        }
        let plotProperties = try properties(plot), chartClass = chart.odf(chartNS, "class") ?? ""
        let local = chart.child("table", ns: ODF.table), localName = local?.odf(ODF.table, "name")
        let grid = try local.map(chartGrid) ?? []
        /// 同じlocal tableの矩形。quoteされたtable名も受け付ける。
        func range(_ raw: String?) -> [ODPChartCell?]? {
            guard let raw else { return nil }
            let terms = raw.split(separator: ":", omittingEmptySubsequences: false); guard (1...2).contains(terms.count) else { return nil }
            func cell(_ value: Substring) -> (Int, Int)? {
                let components = value.split(separator: ".", omittingEmptySubsequences: false); guard components.count == 2 else { return nil }
                let table = components[0].replacingOccurrences(of: "$", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "'"))
                guard table.isEmpty || table == localName else { return nil }
                let token = components[1].replacingOccurrences(of: "$", with: ""), letters = token.prefix { $0.isASCII && $0.isLetter }, digits = token.dropFirst(letters.count)
                guard !letters.isEmpty, !digits.isEmpty, digits.allSatisfy(\.isNumber), let row = Int(digits), row > 0 else { return nil }
                var column = 0
                for scalar in letters.uppercased().unicodeScalars { guard column <= (Int.max - 26) / 26 else { return nil }; column = column * 26 + Int(scalar.value - 64) }
                return (row - 1, column - 1)
            }
            guard let start = cell(terms[0]), let end = cell(terms.count == 1 ? terms[0] : terms[1]), start.0 <= end.0, start.1 <= end.1, end.0 < grid.count || start.0 == grid.count else { return nil }
            var values: [ODPChartCell?] = []
            for row in start.0...end.0 where row < grid.count { for column in start.1...end.1 { guard grid[row].indices.contains(column) else { return nil }; values.append(grid[row][column]) } }
            return values
        }
        func data(_ raw: String?, numeric: Bool) -> ChartData? {
            guard let raw else { return nil }
            let cells = range(raw)
            if cells == nil { warn(chart, "ODP chart rangeを解決できません: \(raw)", feature: "CHT-005") }
            var result = ChartData(source: numeric ? .numberReference : .stringReference, formula: raw, pointCount: cells?.count, formatCode: nil, points: (cells ?? []).enumerated().compactMap { index, cell in cell.map { .init(index: index, text: $0.text) } }, rawXML: chart.xml)
            // 分類の段は、外側から並ぶ。値は内側から並べる。
            let depth = cells?.compactMap { $0?.levels.count }.max() ?? 0
            if !numeric, depth > 1 {
                result.levels = (0..<depth).reversed().map { level in (cells ?? []).enumerated().compactMap { index, cell in
                    guard let names = cell?.levels, names.indices.contains(level), !names[level].isEmpty || level == depth - 1 else { return nil }; return .init(index: index, text: names[level])
                } }
            }
            return result
        }
        let axisNodes = plot.children(chartNS, "axis"), hasSecondary = axisNodes.contains { ($0.odf(chartNS, "name") ?? "").hasPrefix("secondary-y") }
        let isDate = axisNodes.first { $0.odf(chartNS, "dimension") == "x" }?.attributes[ODFNode.key("chartooo:axis-type")] == "date"
        var categories = data(plot.descendants("categories", ns: chartNS).first?.odf(ODF.table, "cell-range-address"), numeric: false)
        // 1900年2月までの通し番号は、表計算の番号と1日ずれる。
        if isDate, let points = categories?.points { categories?.points = points.map { p in Double(p.text).map { .init(index: p.index, text: "\($0 <= 60 ? $0 - 1 : $0)") } ?? p } }
        var groups: [ChartGroup] = [], axes: [ChartAxis] = []
        let isRound = ["chart:circle", "chart:ring"].contains(chartClass)
        for (index, series) in plot.children(chartNS, "series").enumerated() {
            var kind = series.odf(chartNS, "class") ?? chartClass; if chartClass == "chart:ring", kind == "chart:circle" { kind = chartClass }
            let label = series.odf(chartNS, "label-cell-address"), props = try properties(series)
            var value = ChartSeries(index: index, order: index, title: range(label)?.first??.text, titleData: data(label, numeric: false), categories: categories, values: data(series.odf(chartNS, "values-cell-range-address"), numeric: true), fill: nil, stroke: nil, rawXML: series.xml)
            value.properties = try SourceXMLNode(series)
            let look = painted(.init(values: props)); value.fill = try paint.fill(look, look, node: series); value.stroke = try paint.stroke(look, look)
            value.values?.formatCode = numberFormat(chartStyles, series)
            let domains = series.children(chartNS, "domain").compactMap { $0.odf(ODF.table, "cell-range-address") }
            if kind == "chart:bubble" {
                // バブルの範囲は、縦・横・大きさの順に並ぶ。
                value.bubbleSizes = value.values; value.yValues = data(domains.first, numeric: true); value.xValues = data(domains.count > 1 ? domains[1] : nil, numeric: true)
            } else if let first = domains.first { value.xValues = data(first, numeric: true) }
            if let mode = props[ODFNode.key("chart:interpolation")] { value.isSmoothed = mode == "none" ? nil : true }
            value.marker = try marker(props); value.labels = try labels(props, text: text(series))
            value.pointStyles = try pointStyles(series, count: value.values?.pointCount ?? 0) { node in .init(fill: try fill(node), stroke: try stroke(node), explosion: try numeric(own(node).values, "pie-offset").flatMap { $0 == 0 ? nil : $0 / 100 }) }
            let curves = series.children(chartNS, "regression-curve").compactMap { node -> SlideCore.Chart.Trendline? in
                let p = own(node), degree = p["chart:regression-max-degree"].flatMap(Int.init) ?? 2, period = p["chart:regression-period"].flatMap(Int.init) ?? 2
                let kinds: [String: SlideCore.Chart.Trendline.Kind] = ["linear": .linear, "exponential": .exponential, "logarithmic": .logarithmic, "power": .power, "polynomial": .polynomial(order: degree), "moving-average": .movingAverage(period: period)]
                guard let kind = kinds[p["chart:regression-type"] ?? ""] else { return nil }
                return .init(kind, stroke: try? stroke(node), showsEquation: flag(node.child("equation", ns: chartNS)?.odf(chartNS, "display-equation")) == true)
            }
            if !curves.isEmpty { value.trendlines = curves }
            let bars = series.children(chartNS, "error-indicator").filter { $0.odf(chartNS, "dimension") != "x" }
            if let bar = bars.first {
                let p = own(bar); func n(_ key: String) -> Double { p[key].flatMap(Double.init) ?? 0 }
                let amount: SlideCore.Chart.ErrorBars.Amount? = switch p["chart:error-category"] {
                case "constant" where n("chart:error-lower-limit") == n("chart:error-upper-limit"): .fixed(n("chart:error-upper-limit"))
                case "percentage": .percentage(n("chart:error-percentage") / 100)
                case "standard-deviation": .standardDeviation(p["chart:error-margin"].flatMap(Double.init) ?? 1)
                case "standard-error": .standardError
                default: nil
                }
                if let amount { value.errorBars = .init(amount, stroke: try stroke(bar)) } else { warn(bar, "この誤差範囲は共通モデルでは表せません", feature: "CHT-008") }
            }
            let ids = hasSecondary ? series.odf(chartNS, "attached-axis")?.hasPrefix("secondary") == true ? ["secondary-x", "secondary-y"] : ["primary-x", "primary-y"] : []
            if let i = groups.firstIndex(where: { $0.kind == kind && $0.axisIDs == ids }) { groups[i].series.append(value) }
            else {
                var group = ChartGroup(kind: kind, grouping: try chartFlag(plotProperties, "percentage") == true ? "percentStacked" : chartFlag(plotProperties, "stacked") == true ? "stacked" : nil, orientation: try chartFlag(plotProperties, "vertical").map { $0 ? "bar" : "col" }, series: [value], axisIDs: ids, rawXML: plot.xml)
                group.properties = try SourceXMLNode(plot)
                if isRound, let angle = try numeric(plotProperties, "angle-offset") { let start = (450 - angle).truncatingRemainder(dividingBy: 360); group.startAngle = start == 0 ? nil : start }
                if chartClass == "chart:ring" { group.holeSize = 0.5 }
                groups.append(group)
            }
        }
        if chartClass == "chart:stock", groups.count == 1 {
            // 安値・高値・終値の順を、高値・安値・終値の順に戻す。
            if groups[0].series.count == 3 { groups[0].series.swapAt(0, 1) } else if groups[0].series.count == 4 { groups[0].series.swapAt(1, 2) }
            for i in groups[0].series.indices { groups[0].series[i].index = i; groups[0].series[i].order = i }
        }
        // すべての系列に同じラベルがあれば、グラフ全体のラベルとする。
        let shared = groups.flatMap(\.series).map(\.labels)
        if let first = shared.first, first != nil, shared.allSatisfy({ $0 == first }) { for i in groups.indices { groups[i].labels = first; for j in groups[i].series.indices { groups[i].series[j].labels = nil } } }
        for axis in axisNodes {
            let props = try properties(axis), dimension = axis.odf(chartNS, "dimension") ?? "", isDateAxis = isDate && dimension == "x"
            var value = try ChartAxis(kind: isDateAxis ? "dateAx" : dimension, id: axis.odf(chartNS, "name"), crossAxisID: nil, position: props[ODF.key(chartNS, "axis-position")], minimum: numeric(props, "minimum"), maximum: numeric(props, "maximum"), logarithmicBase: chartFlag(props, "logarithmic") == true ? 10 : nil,
                numberFormat: nil, isDeleted: !isRound && chartFlag(props, "visible") == false ? true : nil, rawXML: axis.xml)
            if let min = value.minimum, let max = value.maximum, min > max { throw SlideError.corruptedContainer(detail: "ODP chart軸min/max") }
            let major = try numeric(props, "interval-major"), divisor = try numeric(props, "interval-minor-divisor")
            if let major, major <= 0 { throw SlideError.corruptedContainer(detail: "ODP chart major unit") }; if let divisor, divisor <= 0 { throw SlideError.corruptedContainer(detail: "ODP chart minor divisor") }
            let position = props[ODF.key(chartNS, "axis-label-position")].flatMap { ["outside-start": "low", "outside-end": "high"][$0] }
            let labelPosition = try chartFlag(props, "display-label") == false && value.isDeleted != true ? "none" : position
            var isReversed = try chartFlag(props, "reverse-direction")
            // 時計回りにするための反転は、軸の指定ではない。
            if isRound && dimension == "y" || chartClass == "chart:radar" && dimension == "x" { isReversed = isReversed.map { !$0 } }
            value.scale = try .init(majorUnit: major, minorUnit: major.flatMap { m in divisor.map { m / $0 } }, crossesAt: numeric(props, "axis-position-value"), reversed: isReversed, crosses: props[ODF.key(chartNS, "axis-position")], tickLabelPosition: labelPosition)
            if props[ODFNode.key("chart:link-data-style-to-source")] != "true" { value.numberFormat = numberFormat(chartStyles, axis) }
            let title = axis.child("title", ns: chartNS)
            value.title = title?.descendants("p", ns: ODF.text).map(\.text).joined(separator: "\n"); value.titleStyle = try title.flatMap { try text($0) }
            value.labelStyle = try text(axis); value.stroke = try stroke(axis)
            for line in axis.children(chartNS, "grid") { let stroke = try stroke(line) ?? Stroke(); if line.odf(chartNS, "class") == "minor" { value.minorGridlines = stroke } else { value.majorGridlines = stroke } }
            value.scaleType = try chartFlag(props, "logarithmic").map { $0 ? "logarithmic" : "linear" }
            value.nativeProperties = props; value.properties = try SourceXMLNode(axis); axes.append(value)
            if dimension == "y" { for i in groups.indices where groups[i].axisIDs.isEmpty || value.id.map(groups[i].axisIDs.contains) ?? false {
                groups[i].columnGap = try numeric(props, "gap-width").map { $0 / 100 }; groups[i].columnOverlap = try numeric(props, "overlap").map { $0 / 100 }
            } }
        }
        let title = chart.child("title", ns: chartNS), legend = chart.child("legend", ns: chartNS)
        var result = Chart(part: ref, groups: groups, axes: axes, title: title?.descendants("p", ns: ODF.text).map(\.text).joined(separator: "\n"), legendPosition: legend.map { let p = $0.odf(chartNS, "legend-position") ?? "end"; return p == "top-end" ? "tr" : p }, externalData: nil, rawXML: root.xml)
        result.properties = try SourceXMLNode(root); result.nativeProperties = plotProperties
        result.titleStyle = try title.flatMap { try text($0) }; result.legendStyle = try legend.flatMap { try text($0) }; result.textStyle = try text(chart)
        result.legendOverlapsPlot = legend.flatMap { flag($0.odf(ODF.loext, "overlay")) }
        result.blankDisplay = ["use-zero": "zero", "ignore": "span"][plotProperties[ODFNode.key("chart:treat-empty-cells")] ?? ""]
        let surfaces = try ["wall", "floor"].compactMap { name -> ChartSurface? in
            guard let node = plot.child(name, ns: chartNS) else { return nil }
            let p = ODPProperties(values: try properties(node)); return try .init(kind: name, fill: paint.fill(p, p, node: node), source: SourceXMLNode(node))
        }
        result.surfaces = surfaces.isEmpty ? nil : surfaces
        result.plotFill = try fill(plot.child("wall", ns: chartNS)).flatMap { $0 == .none ? nil : $0 }
        return result
    }

    /// 系列と軸の数値の書式。
    private func numberFormat(_ styles: ODPStyleIndex, _ node: MarkupNode) -> String? {
        styles.dataStyle(ofStyle: node.odf(chartNS, "style-name"), family: "chart", part: "content.xml").flatMap(ODFNumberFormat.code)
    }
    private func marker(_ props: [String: String]) throws -> SlideCore.Chart.Marker? {
        func value(_ name: String) -> String? { props[ODFNode.key("chart:" + name)] }
        switch value("symbol-type") {
        case "none": return .init(.none)
        case "named-symbol":
            let names: [String: SlideCore.Chart.Marker.Symbol] = ["circle": .circle, "square": .square, "diamond": .diamond, "arrow-up": .triangle, "x": .x, "plus": .plus, "star": .star, "asterisk": .star, "horizontal-bar": .dash]
            return .init(names[value("symbol-name") ?? ""] ?? .square, size: try points(value("symbol-width")) ?? 5)
        default: return nil
        }
    }
    private func labels(_ props: [String: String], text: SlideCore.TextStyle?) throws -> SlideCore.Chart.DataLabels? {
        func value(_ name: String) -> String? { props[ODFNode.key("chart:" + name)] }
        let number = value("data-label-number") ?? "none", category = flag(value("data-label-text")) == true, series = flag(value("data-label-series")) == true
        guard number != "none" || category || series else { return nil }
        let positions: [String: SlideCore.Chart.DataLabels.Position] = ["center": .center, "inside": .insideEnd, "near-origin": .insideBase, "outside": .outsideEnd, "top": .above, "bottom": .below, "left": .left, "right": .right, "avoid-overlap": .bestFit]
        var result = SlideCore.Chart.DataLabels(showsValue: number.hasPrefix("value"), showsCategory: category, showsSeriesName: series, showsPercentage: number.hasSuffix("percentage"), position: value("label-position").flatMap { positions[$0] })
        result.textStyle = text; return result
    }
    private func pointStyles(_ series: MarkupNode, count: Int, _ style: (MarkupNode) throws -> SlideCore.Chart.PointStyle) throws -> [Int: SlideCore.Chart.PointStyle]? {
        var result: [Int: SlideCore.Chart.PointStyle] = [:], index = 0
        for node in series.children(chartNS, "data-point") where index < count {
            let n = max(1, node.odf(chartNS, "repeated").flatMap(Int.init) ?? 1), end = n < count - index ? index + n : count, value = try style(node)
            if value != .init() { for i in index..<end { result[i] = value } }
            index = end
        }
        return result.isEmpty ? nil : result
    }
    /// 埋め込まれた表の値。空のセルはnil。
    private func chartGrid(_ node: MarkupNode) throws -> [[ODPChartCell?]] {
        var rows: [[ODPChartCell?]] = []
        for row in node.descendants("table-row", ns: ODF.table) {
            try OperationCancellation.check()
            var cells: [ODPChartCell?] = []
            for cell in row.children where cell.namespace == ODF.table && ["table-cell", "covered-table-cell"].contains(cell.name) {
                let n = try repeated(cell, "number-columns-repeated"); guard n <= options.limits.maxTableCells - cells.count else { throw SlideError.limitExceeded(detail: "ODP tableセル数") }
                let words = cell.children(ODF.text, "p").map(\.text).joined(separator: "\n"), type = cell.odf(ODF.office, "value-type")
                let value = ["float", "percentage", "currency"].contains(type) ? cell.odf(ODF.office, "value") : type == "string" ? cell.odf(ODF.office, "string-value") : cell.odf(ODF.office, "date-value") ?? cell.odf(ODF.office, "boolean-value") ?? cell.odf(ODF.office, "time-value")
                let text = value ?? words, levels = cell.children(ODF.text, "list").flatMap { $0.children(ODF.text, "list-item") }.map { $0.children(ODF.text, "p").map(\.text).joined(separator: "\n") }
                let isNumber = type.map { $0 != "string" } ?? false
                let bytes = text.utf8.count + levels.reduce(0) { $0 + $1.utf8.count }, remaining = min(options.limits.maxPartBytes, options.limits.maxExpandedBytes) - textBytes
                guard bytes == 0 || n <= remaining / bytes else { throw SlideError.limitExceeded(detail: "ODP反復セル文字の展開予算") }
                textBytes += n * bytes
                cells += Array(repeating: text.isEmpty || isNumber && Double(text)?.isFinite == false ? nil : .init(text: text, levels: levels), count: n)
            }
            let n = try repeated(row, "number-rows-repeated")
            guard !cells.isEmpty, n <= (options.limits.maxTableCells - tableCells) / cells.count else { throw SlideError.limitExceeded(detail: "ODP table反復展開予算") }
            tableCells += n * cells.count; rows += Array(repeating: cells, count: n)
        }
        return rows
    }
}
struct ODPChartCell { var text: String; var levels: [String] }
