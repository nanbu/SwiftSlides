import Foundation
import SlideCore

/// グラフの軸と系列の値の表示書式。
enum ODFNumberFormat {
    /// 表せる書式だけを、データスタイルにする。
    static func node(_ code: String) -> ODFNode? {
        if let date = date(code) { return date }
        guard let match = code.wholeMatch(of: /(#,##)?0(?:\.(0+))?(%)?/) else { return nil }
        let isGrouped = match.output.1 != nil, places = match.output.2.map { $0.count } ?? 0, isPercentage = match.output.3 != nil
        var number = ODFNode("number:number", ["number:decimal-places": "\(places)", "number:min-decimal-places": "\(places)", "number:min-integer-digits": "1"])
        if isGrouped { number["number:grouping"] = "true" }
        var result = ODFNode(isPercentage ? "number:percentage-style" : "number:number-style", [:], [number])
        if isPercentage { result.children.append(ODFNode("number:text", text: "%")) }
        return result
    }
    private static let fields: [(String, String, String?)] = [("yyyy", "year", "long"), ("yy", "year", nil), ("mm", "month", "long"), ("m", "month", nil), ("dd", "day", "long"), ("d", "day", nil)]
    /// 年月日と区切りだけの書式。
    private static func date(_ code: String) -> ODFNode? {
        var rest = Substring(code.lowercased()), children: [ODFNode] = []
        while !rest.isEmpty {
            if let field = fields.first(where: { rest.hasPrefix($0.0) }) { children.append(ODFNode("number:\(field.1)", ["number:style": field.2])); rest = rest.dropFirst(field.0.count) }
            else if "-/. 年月日".contains(rest.first!) { children.append(ODFNode("number:text", text: String(rest.removeFirst()))) }
            else { return nil }
        }
        return children.contains { $0.name != "number:text" } ? ODFNode("number:date-style", [:], children) : nil
    }
    static func code(_ node: MarkupNode) -> String? {
        if node.name == "date-style" {
            var result = ""
            for child in node.children {
                if child.name == "text" { result += child.text }
                else if let field = fields.first(where: { $0.1 == child.name && $0.2 == (child.attributes[ODFNode.key("number:style")] == "long" ? "long" : nil) }) { result += field.0 }
                else { return nil }
            }
            return result
        }
        guard ["number-style", "percentage-style"].contains(node.name), let number = node.children.first(where: { $0.matches("number:number") }) else { return nil }
        func key(_ name: String) -> String? { number.attributes[ODFNode.key("number:" + name)] }
        // 桁数の指定がない書式は、標準の表示。
        guard let places = key("decimal-places").flatMap(Int.init), (0...30).contains(places) else { return nil }
        return (key("grouping") == "true" ? "#,##0" : "0") + (places > 0 ? "." + String(repeating: "0", count: places) : "") + (node.name == "percentage-style" ? "%" : "")
    }
}

/// 埋め込みグラフの文書を組み立てる。
final class ODPChartWriter {
    private let context: ODPWritingContext, element: String, styles = ODFStyles(), formats = ODFStyles()
    init(context: ODPWritingContext, element: String) { self.context = context; self.element = element }
    private static func column(_ index: Int) -> String { index < 26 ? String(UnicodeScalar(UInt8(65 + index))) : column(index / 26 - 1) + column(index % 26) }
    private static func range(_ column: Int, _ last: Int? = nil, rows: ClosedRange<Int>) -> String {
        let from = "local-table.$\(Self.column(column))$\(rows.lowerBound)", to = ".$\(Self.column(last ?? column))$\(rows.upperBound)"; return from + ":" + to
    }
    private func style(_ chart: [String: String], graphic: [String: String] = [:], text: [String: String] = [:], format: String? = nil) -> String {
        var node = ODFNode("style:style", ["style:family": "chart"], [ODFNode("style:chart-properties", chart.mapValues { $0 }), ODFNode("style:graphic-properties", graphic.mapValues { $0 }), ODFNode("style:text-properties", text.mapValues { $0 })].filter { !$0.isBare })
        if let format {
            if let definition = ODFNumberFormat.node(format) { node["style:data-style-name"] = formats.name(definition, prefix: "N") }
            else if format != "General" { context.lose("CHT-007", "数値の表示書式\(format)は残りません", element: element, substituted: true) }
        }
        return styles.name(node, prefix: "ch")
    }
    private func paint(_ fill: Fill?, _ stroke: Stroke?) throws -> [String: String] { try context.fill(fill, element: element).merging(context.stroke(stroke, element: element)) { $1 } }
    private func title(_ value: String?, _ style: TextStyle?, size: Double) throws -> [ODFNode] {
        guard let value else { return [] }
        let text = TextStyle(font: .init(family: "+mn-lt", size: size, eastAsianFamily: "+mn-ea"), bold: true, color: .theme(.text1)).overlaying(style ?? .init())
        return [ODFNode("chart:title", ["chart:style-name": self.style([:], text: try context.text(text, element: element))], value.components(separatedBy: "\n").map { ODFNode("text:p", text: $0) })]
    }
    private static func className(_ kind: Chart.Kind) -> String {
        "chart:" + ([Chart.Kind.column: "bar", .bar: "bar", .line: "line", .area: "area", .pie: "circle", .doughnut: "ring", .scatter: "scatter", .bubble: "bubble", .radar: "radar", .stock: "stock"][kind] ?? "bar")
    }
    private func labels(_ value: Chart.DataLabels?) throws -> (chart: [String: String], text: [String: String]) {
        guard let value else { return ([:], [:]) }
        var result = ["chart:data-label-number": value.showsValue ? value.showsPercentage ? "value-and-percentage" : "value" : value.showsPercentage ? "percentage" : "none",
                      "chart:data-label-text": value.showsCategory ? "true" : "false", "chart:data-label-series": value.showsSeriesName ? "true" : "false"]
        if let position = value.position {
            result["chart:label-position"] = ["center": "center", "insideEnd": "inside", "insideBase": "near-origin", "outsideEnd": "outside", "above": "top", "below": "bottom", "left": "left", "right": "right", "bestFit": "avoid-overlap"][position.rawValue]
        }
        return (result, try value.textStyle.map { try context.text($0, element: element) } ?? [:])
    }

    func document(_ original: Chart, size: Size) throws -> ODFNode {
        try original.validate()
        var chart = original
        if chart.kind == .stock {
            // 高値・安値・終値の順を、安値・高値・終値の順にする。
            if chart.series.count == 3 { chart.series.swapAt(0, 1) } else if chart.series.count == 4 { chart.series.swapAt(1, 2) }
        }
        let isPoints = [.scatter, .bubble].contains(chart.kind)
        var header: [String] = [], columns: [[ODFNode]] = []
        func text(_ value: String) -> ODFNode { ODFNode("table:table-cell", ["office:value-type": "string"], [ODFNode("text:p", text: value)]) }
        func number(_ value: Double?) throws -> ODFNode { let s = value.map { "\($0)" } ?? "NaN"; return ODFNode("table:table-cell", ["office:value-type": "float", "office:value": s], [ODFNode("text:p", text: s)]) }
        // 先頭の列は、分類を使わないグラフでも空けておく。
        var categories: [ODFNode] = [], isDates = false
        if !isPoints {
            switch chart.categories {
            case .labels(let values): categories = values.map(text)
            case .nested(let values):
                var previous: [String] = []
                categories = values.map { names in
                    var node = text(names.joined(separator: " "))
                    // 前の行と同じ上の段は空にし、見出しをまとめる。
                    node.children.append(ODFNode("text:list", [:], names.enumerated().map { i, name in
                        ODFNode("text:list-item", [:], [ODFNode("text:p", text: i < names.count - 1 && previous.count == names.count && previous[...i] == names[...i] ? "" : name)])
                    }))
                    previous = names; return node
                }
            case .dates(let dates): isDates = true; categories = try dates.map { let day = try ModelConversion.serial($0, uses1904: false); return try number(day < 60 ? day + 1 : day) }
            }
        }
        header.append(""); columns.append(categories)
        var ranges: [(values: String, label: String?, domains: [String], count: Int)] = []
        for item in chart.series {
            func add(_ name: String, _ cells: [ODFNode]) -> Int { header.append(name); columns.append(cells); return columns.count - 1 }
            switch item.data {
            case .values(let values):
                let c = add(item.name ?? "", try values.map(number)), last = max(2, values.count + 1)
                ranges.append((Self.range(c, rows: 2...last), item.name.map { _ in "local-table.$\(Self.column(c))$1" }, [], values.count))
            case .points(let points):
                let x = add("", try points.map { try number($0.x) }), y = add(item.name ?? "", try points.map { try number($0.y) }), rows = 2...max(2, points.count + 1)
                let label = item.name.map { _ in "local-table.$\(Self.column(y))$1" }
                if (item.kind ?? chart.kind) == .bubble { let z = add("", try points.map { try number($0.size) }); ranges.append((Self.range(z, rows: rows), label, [Self.range(y, rows: rows), Self.range(x, rows: rows)], points.count)) }
                else { ranges.append((Self.range(y, rows: rows), label, [Self.range(x, rows: rows)], points.count)) }
            }
        }
        let rowCount = columns.map(\.count).max() ?? 0

        var plot = ["chart:include-hidden-cells": "false", "chart:auto-position": "true", "chart:auto-size": "true", "chart:treat-empty-cells": [Chart.BlankDisplay.gap: "leave-gap", .zero: "use-zero", .connect: "ignore"][chart.blankDisplay]!]
        if chart.kind == .bar { plot["chart:vertical"] = "true" }
        if chart.grouping == .stacked { plot["chart:stacked"] = "true" }; if chart.grouping == .percentStacked { plot["chart:percentage"] = "true" }
        if [.pie, .doughnut].contains(chart.kind) {
            var angle = (90 - (chart.startAngle ?? 0)).truncatingRemainder(dividingBy: 360); if angle < 0 { angle += 360 }
            plot["chart:angle-offset"] = "\(Int(angle.rounded()))"
            if let hole = chart.holeSize, abs(hole - 0.5) > 1e-9 { context.lose("CHT-009", "ドーナツの穴の大きさは残りません", element: element, substituted: true) }
        }
        if chart.series.contains(where: { ($0.kind ?? chart.kind) == .scatter && $0.stroke != nil }) { plot["chart:lines"] = "true" }
        if chart.series.contains(where: \.isSmoothed) {
            plot["chart:interpolation"] = "cubic-spline"
            if chart.series.contains(where: { !$0.isSmoothed }) { context.lose("CHT-009", "滑らかな線の指定が、すべての系列に及びます", element: element, substituted: true) }
        }

        // 円とドーナツは値の軸、レーダーは分類の軸を逆にすると時計回りになる。
        let isRound = [.pie, .doughnut].contains(chart.kind)
        let hasSecondary = chart.series.contains { $0.axis == .secondary }
        func axis(_ value: Chart.Axis, _ dimension: String, _ name: String, extra: [String: String] = [:], children: [ODFNode] = []) throws -> ODFNode {
            var c = extra
            c["chart:display-label"] = value.labelPosition == .none ? "false" : "true"
            c["chart:axis-label-position"] = [Chart.Axis.LabelPosition.nextToAxis: "near-axis", .low: "outside-start", .high: "outside-end"][value.labelPosition]
            c["chart:visible"] = value.isVisible ? "true" : "false"; if !value.isVisible { c["chart:display-label"] = "false" }
            c["chart:reverse-direction"] = value.isReversed != (isRound && dimension == "y" || chart.kind == .radar && dimension == "x") ? "true" : "false"
            if isRound { c["chart:visible"] = "false" }
            // 目盛の間に分類を置く。
            if dimension == "x", !isPoints, !isRound, ![.area, .radar].contains(chart.kind) { c["loext:major-origin"] = "0.5" }
            c["chart:minimum"] = value.minimum.map { "\($0)" }; c["chart:maximum"] = value.maximum.map { "\($0)" }; c["chart:interval-major"] = value.majorUnit.map { "\($0)" }
            if let major = value.majorUnit, let minor = value.minorUnit { c["chart:interval-minor-divisor"] = "\(max(1, Int((major / minor).rounded())))" }
            else if value.minorUnit != nil { context.lose("CHT-006", "主目盛のない補助目盛は残りません", element: element, substituted: true) }
            if let base = value.logarithmBase { c["chart:logarithmic"] = "true"; if base != 10 { context.lose("CHT-006", "対数の底を10にします", element: element, substituted: true) } }
            let label = TextStyle(font: .init(family: "+mn-lt", size: 10, eastAsianFamily: "+mn-ea"), color: .theme(.text1)).overlaying(chart.textStyle ?? .init()).overlaying(value.labelStyle ?? .init())
            let line = value.stroke ?? Stroke(color: .rgb("8B8B8B"), width: 0.75)
            let format = value.numberFormat ?? (dimension == "y" ? chart.series.first { ($0.axis == .secondary) == (name == "secondary-y") }?.numberFormat : nil)
            c["chart:link-data-style-to-source"] = value.numberFormat == nil ? "true" : "false"
            var node = ODFNode("chart:axis", ["chart:dimension": dimension, "chart:name": name, "chart:style-name": style(c, graphic: try context.stroke(line, element: element), text: try context.text(label, element: element), format: format)])
            node.children = try title(value.title, value.titleStyle, size: 10) + children
            for (kind, grid) in [("major", value.majorGridlines), ("minor", value.minorGridlines)] { if var grid { if grid == Stroke(fill: .solid(.theme(.text1))) { grid = line }; node.children.append(ODFNode("chart:grid", ["chart:class": kind, "chart:style-name": style([:], graphic: try context.stroke(grid, element: element))])) } }
            return node
        }
        var axes: [ODFNode] = []
        let addresses = categories.isEmpty ? [] : [ODFNode("chart:categories", ["table:cell-range-address": Self.range(0, rows: 2...rowCount + 1)])]
        var gap: [String: String] = [:]
        if [.column, .bar].contains(chart.kind) {
            gap["chart:gap-width"] = "\(Int(((chart.columnGap ?? 1.5) * 100).rounded()))"; gap["chart:overlap"] = chart.columnOverlap.map { "\(Int(($0 * 100).rounded()))" }
        }
        var categoryAxis = chart.categoryAxis
        if isDates { categoryAxis.numberFormat = categoryAxis.numberFormat ?? "yyyy/mm/dd" }
        axes.append(try axis(categoryAxis, "x", "primary-x", children: addresses))
        if isDates { axes[0]["chartooo:axis-type"] = "date"; axes[0].children.insert(ODFNode("chartooo:date-scale"), at: axes[0].children.firstIndex { $0.name == "chart:categories" } ?? 0) }
        axes.append(try axis(chart.valueAxis, "y", "primary-y", extra: gap))
        if hasSecondary { axes.append(try axis(chart.secondaryValueAxis, "y", "secondary-y", extra: gap)) }

        let accents: [ThemeColor] = [.accent1, .accent2, .accent3, .accent4, .accent5, .accent6]
        var series: [ODFNode] = []
        for (index, item) in chart.series.enumerated() {
            let kind = item.kind ?? chart.kind, range = ranges[index], accent = Fill.solid(.theme(accents[index % 6])), isLine = [.line, .scatter, .radar, .stock].contains(kind)
            if let grouping = item.grouping, grouping != chart.grouping { context.lose("CHT-003", "系列ごとの積み上げの違いは残りません", element: element, substituted: true) }
            var c = try labels(item.labels ?? chart.labels), graphic = try context.fill(item.fill ?? (isLine ? nil : accent), element: element)
            if isLine {
                // 散布図は、線を指定したときだけ点を結ぶ。
                let line = item.stroke ?? (kind == .scatter ? Stroke.none : kind == .stock ? Stroke(color: .black, width: 0.75) : Stroke(fill: item.fill ?? accent, width: 2.25))
                graphic.merge(try context.stroke(line, element: element)) { $1 }
                // 記号は系列の塗りの色で描かれる。
                if graphic["draw:fill-color"] == nil { graphic.merge(try context.fill(item.marker?.fill ?? (line.fill == .none ? accent : line.fill), element: element)) { $1 } }
            } else { graphic.merge(try context.stroke(item.stroke ?? Stroke.none, element: element)) { $1 } }
            if item.isSmoothed { c.chart["chart:interpolation"] = "cubic-spline" }
            if let marker = item.marker {
                let names: [Chart.Marker.Symbol: String] = [.circle: "circle", .square: "square", .diamond: "diamond", .triangle: "arrow-up", .x: "x", .plus: "plus", .star: "star", .dash: "horizontal-bar", .dot: "circle"]
                c.chart["chart:symbol-type"] = marker.symbol == .none ? "none" : "named-symbol"; c.chart["chart:symbol-name"] = names[marker.symbol]
                if marker.symbol != .none { c.chart["chart:symbol-width"] = try ODFValue.points(marker.size); c.chart["chart:symbol-height"] = try ODFValue.points(marker.size) }
                if marker.symbol == .dot { context.lose("CHT-008", "点の記号を、円にします", element: element, substituted: true) }
                if marker.stroke != nil { context.lose("CHT-008", "記号の輪郭は残りません", element: element, substituted: true) }
            } else if [.line, .scatter, .radar].contains(kind) { c.chart["chart:symbol-type"] = "automatic" }
            var node = ODFNode("chart:series", ["chart:class": Self.className(kind == .doughnut ? .pie : kind), "chart:values-cell-range-address": range.values, "chart:label-cell-address": range.label, "chart:attached-axis": item.axis == .secondary ? "secondary-y" : hasSecondary ? "primary-y" : nil,
                "chart:style-name": style(c.chart, graphic: graphic, text: c.text, format: item.labels?.numberFormat ?? chart.labels?.numberFormat ?? item.numberFormat)])
            node.children = range.domains.map { ODFNode("chart:domain", ["table:cell-range-address": $0]) }
            for line in item.trendlines {
                let type: (String, String?, String?)
                switch line.kind { case .linear: type = ("linear", nil, nil); case .exponential: type = ("exponential", nil, nil); case .logarithmic: type = ("logarithmic", nil, nil); case .power: type = ("power", nil, nil)
                case .polynomial(let order): type = ("polynomial", "\(order)", nil); case .movingAverage(let period): type = ("moving-average", nil, "\(period)") }
                var p = ["chart:regression-type": type.0]; p["chart:regression-max-degree"] = type.1; p["chart:regression-period"] = type.2
                node.children.append(ODFNode("chart:regression-curve", ["chart:style-name": style(p, graphic: try context.stroke(line.stroke ?? Stroke(color: .black, width: 1), element: element))],
                    line.showsEquation ? [ODFNode("chart:equation", ["chart:display-equation": "true", "chart:display-r-square": "false"])] : []))
            }
            if let bars = item.errorBars {
                var p = ["chart:error-lower-indicator": "true", "chart:error-upper-indicator": "true"]
                switch bars.amount {
                case .fixed(let n): p["chart:error-category"] = "constant"; p["chart:error-lower-limit"] = "\(n)"; p["chart:error-upper-limit"] = "\(n)"
                case .percentage(let n): p["chart:error-category"] = "percentage"; p["chart:error-percentage"] = "\(n * 100)"
                case .standardDeviation(let n): p["chart:error-category"] = "standard-deviation"; p["chart:error-margin"] = "\(n)"
                case .standardError: p["chart:error-category"] = "standard-error"
                }
                node.children.append(ODFNode("chart:error-indicator", ["chart:dimension": "y", "chart:style-name": style(p, graphic: try context.stroke(bars.stroke ?? Stroke(color: .black, width: 1), element: element))]))
            }
            var point = 0
            while point < range.count {
                var style = item.pointStyles[point] ?? .init()
                if [.pie, .doughnut].contains(kind), style.fill == nil, item.fill == nil { style.fill = .solid(.theme(accents[point % 6])) }
                func definition(_ value: Chart.PointStyle) throws -> String? {
                    let paint = try paint(value.fill, value.stroke), offset = value.explosion.map { ["chart:pie-offset": "\(Int(($0 * 100).rounded()))"] } ?? [:]
                    return paint.isEmpty && offset.isEmpty ? nil : self.style(offset, graphic: paint)
                }
                let name = try definition(style)
                var end = point + 1
                if name == nil { while end < range.count, item.pointStyles[end] == nil { end += 1 } }
                node.children.append(ODFNode("chart:data-point", ["chart:style-name": name, "chart:repeated": end - point > 1 ? "\(end - point)" : nil])); point = end
            }
            series.append(node)
        }

        var root = ODFNode("chart:chart", ["svg:width": try ODFValue.points(size.width), "svg:height": try ODFValue.points(size.height), "xlink:href": ".", "xlink:type": "simple", "chart:class": Self.className(chart.kind), "chart:style-name": style([:], graphic: ["draw:stroke": "none", "draw:fill": "none"], text: try chart.textStyle.map { try context.text($0, element: element) } ?? [:])])
        var children = try title(chart.title, chart.titleStyle, size: 18)
        if let legend = chart.legend {
            let text = TextStyle(font: .init(family: "+mn-lt", size: 10, eastAsianFamily: "+mn-ea"), color: .theme(.text1)).overlaying(chart.textStyle ?? .init()).overlaying(legend.textStyle ?? .init())
            children.append(ODFNode("chart:legend", ["chart:legend-position": [Chart.Legend.Position.right: "end", .left: "start", .top: "top", .bottom: "bottom", .topRight: "top-end"][legend.position], "loext:overlay": legend.overlapsPlot ? "true" : nil, "chart:style-name": style([:], graphic: ["draw:stroke": "none", "draw:fill": "none"], text: try context.text(text, element: element))]))
        }
        children.append(ODFNode("chart:plot-area", ["chart:style-name": style(plot)], axes + series + [ODFNode("chart:wall", ["chart:style-name": style([:], graphic: try context.fill(chart.plotFill ?? Fill.none, element: element).merging(["draw:stroke": "none"]) { $1 })])]))
        let rows = (0..<rowCount).map { r in ODFNode("table:table-row", [:], columns.map { $0.indices.contains(r) ? $0[r] : ODFNode("table:table-cell", [:], [ODFNode("text:p")]) }) }
        children.append(ODFNode("table:table", ["table:name": "local-table"], [
            ODFNode("table:table-header-columns", [:], [ODFNode("table:table-column")]),
            ODFNode("table:table-columns", [:], header.count > 1 ? [ODFNode("table:table-column", ["table:number-columns-repeated": header.count > 2 ? "\(header.count - 1)" : nil])] : []),
            ODFNode("table:table-header-rows", [:], [ODFNode("table:table-row", [:], header.map(text))]), ODFNode("table:table-rows", [:], rows)]))
        root.children = children
        return ODFNode("office:document-content", ["office:version": "1.3"], [ODFNode("office:automatic-styles", [:], formats.nodes + styles.nodes), ODFNode("office:body", [:], [ODFNode("office:chart", [:], [root])])])
    }
}
