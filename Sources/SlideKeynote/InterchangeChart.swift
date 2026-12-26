import Foundation
import SlideCore

/// グラフの種類・データ・系列・軸を書く。
struct KIFChartWriter {
    let context: KIFContext
    let element: Element
    private var id: String { element.id }
    private static let accents: [ThemeColor] = [.accent1, .accent2, .accent3, .accent4, .accent5, .accent6]
    private static let hidden = KIFValue.object(["is_visible": false])
    init(context: KIFContext, element: Element) { self.context = context; self.element = element }
    private func lose(_ feature: FeatureID, _ message: String) { context.lose(feature, message, element: id, substituted: true) }
    private func drop(_ feature: FeatureID, _ message: String) { context.lose(feature, message, element: id) }

    func write(_ chart: Chart) throws -> KIFValue {
        try chart.validate()
        let isRound = [.pie, .doughnut].contains(chart.kind), isPoints = [.scatter, .bubble].contains(chart.kind), isStacked = chart.grouping != .clustered
        let combines = [.column, .bar, .line, .area].contains(chart.kind)
        let isTwoAxis = combines && chart.series.contains { $0.axis == .secondary }, isMixed = combines && chart.series.contains { $0.kind != nil && $0.kind != chart.kind }
        if !combines, chart.series.contains(where: { $0.kind != nil && $0.kind != chart.kind }) { lose("CHT-003", "この種類のグラフでは、系列ごとの種類は残りません") }
        if !combines, !isRound, chart.series.contains(where: { $0.axis == .secondary }) { lose("CHT-006", "この種類のグラフでは、第2軸は残りません") }
        var name: String
        switch chart.kind {
        case .column: name = isStacked ? "stacked_column" : "column"
        case .bar: name = isStacked ? "stacked_bar" : "bar"
        case .area: name = isStacked ? "stacked_area" : "area"
        case .line: name = "line"; if isStacked { lose("CHT-003", "積み上げの折れ線を、積み上げない折れ線にします") }
        case .pie: name = "pie"
        case .doughnut: name = "donut"
        case .scatter: name = "scatter"
        case .bubble: name = "bubble"
        case .radar: name = "radar"
        case .stock: name = "line"; lose("CHT-002", "株価のグラフを、折れ線にします")
        default: throw SlideError.invalidModel(detail: "この種類のグラフは書けません: \(chart.kind.rawValue)")
        }
        if isTwoAxis || isMixed {
            name = isTwoAxis ? "two_axis" : "mixed"
            if isStacked { lose("CHT-003", "種類を組み合わせたグラフの積み上げは残りません") }
            if chart.kind == .bar || chart.series.contains(where: { $0.kind.map { ![.column, .line, .area].contains($0) } ?? false }) { lose("CHT-003", "組み合わせられない種類の系列を、縦棒にします") }
        }
        if chart.series.contains(where: { $0.grouping != nil && $0.grouping != chart.grouping }) { lose("CHT-003", "系列ごとの積み上げの違いは残りません") }
        decorations(chart)

        let (geometry, legendFrame) = try layout(chart, name: name)
        var value = KIFValue.object(["show_legend": .bool(chart.legend != nil), "geometry": geometry, "caption": Self.hidden,
                                     "title": try title(chart.title, chart.titleStyle, size: 18), "data": isRound ? wedges(chart) : isPoints ? points(chart) : grid(chart)])
        if let legend = chart.legend {
            value = value.adding(["legend": .make(["label_text_style": try textStyle(chart, legend.textStyle), "geometry": legendFrame])])
        }
        value = value.adding(["series": .array(isRound ? try wedgeSeries(chart) : try series(chart, combines: isTwoAxis || isMixed))])
        if isPoints { value = value.adding(["value_axis_x": try valueAxis(chart.categoryAxis, chart, group: nil), "value_axis_y": try valueAxis(chart.valueAxis, chart, group: .primary)]) }
        else if !isRound {
            value = value.adding(["category_axis": try categoryAxis(chart), "value_axis": try valueAxis(chart.valueAxis, chart, group: .primary, isPercentage: chart.grouping == .percentStacked && name.hasPrefix("stacked"))])
            if isTwoAxis { value = value.adding(["value_axis_secondary": try valueAxis(chart.secondaryValueAxis, chart, group: .secondary)]) }
        }
        return .one("chart", .one(name, value.adding(context.common(element).members)))
    }
    /// 書式に置き場所のない飾り。
    private func decorations(_ chart: Chart) {
        if chart.columnGap != nil || chart.grouping == .clustered && (chart.columnOverlap ?? 0) != 0 { lose("CHT-009", "棒の間隔と重なりは残りません") }
        if let hole = chart.holeSize, abs(hole - 0.5) > 1e-9 { lose("CHT-009", "ドーナツの穴の大きさは残りません") }
        if let angle = chart.startAngle, angle != 0 { lose("CHT-009", "最初の扇の角度は残りません") }
        if let fill = chart.plotFill, fill != .none { drop("CHT-009", "グラフの背景の塗りは残りません") }
        if chart.series.contains(where: { !$0.trendlines.isEmpty || $0.errorBars != nil }) { drop("CHT-008", "近似線と誤差範囲は残りません") }
        let isRound = [.pie, .doughnut].contains(chart.kind)
        if chart.series.contains(where: { !$0.pointStyles.isEmpty }), !isRound || chart.series.contains(where: { $0.pointStyles.values.contains { ($0.explosion ?? 0) != 0 } }) { lose("CHT-009", "点ごとの書式と、扇を離す指定は残りません") }
        let hasBlanks = chart.series.contains { if case .values(let values) = $0.data { values.contains { $0 == nil } } else { false } }
        if hasBlanks, chart.blankDisplay == .connect { lose("CHT-009", "欠けた値の前後を線で結ぶ指定は残りません") }
    }

    // MARK: 位置

    /// 文字の幅の見積もり。
    private static func width(_ text: String, _ size: Double) -> Double { text.unicodeScalars.reduce(0) { $0 + ($1.value < 0x2E80 ? 0.6 : 1) } * size }
    /// 値の軸の目盛の文字の幅の見積もり。
    private func labelWidth(_ axis: Chart.Axis, _ values: [Double], _ size: Double, isPercentage: Bool) -> Double {
        // 全体を100%とする軸では、Keynote 16.0は文字の指定を使わず、約24ポイントで描く。
        if isPercentage { return Self.width("100%", max(size, 24)) }
        let ends = [axis.minimum ?? min(values.min() ?? 0, 0), axis.maximum ?? max(values.max() ?? 1, 0)]
        let longest = ends.map { Self.width(String(format: "%.0f", $0), size) }.max() ?? 0
        let code = axis.numberFormat ?? "", places = code.split(separator: ".").dropFirst().first?.prefix { $0 == "0" }.count ?? 1
        return longest + Self.width(String(repeating: "0", count: min(places, 6)) + (code.hasSuffix("%") ? ".%" : "."), size)
    }
    /// Keynoteのグラフの枠は、目盛の内側だけを指す。題名・凡例・軸の文字は枠の外に描かれるので、元の枠に全体が収まるように内側へ縮める。
    /// 凡例の位置は、縮めた枠の中心から左上までの距離で書く。
    private func layout(_ chart: Chart, name: String) throws -> (geometry: KIFValue, legend: KIFValue?) {
        guard let frame = element.frame else { throw SlideError.invalidModel(detail: "要素の位置がありません: \(element.id)") }
        let isRound = [.pie, .doughnut].contains(chart.kind), isPoints = [.scatter, .bubble].contains(chart.kind), base = chart.textStyle?.font.size ?? 10, gap = 6.0
        var top = 0.0, bottom = 0.0, left = 0.0, right = 0.0
        if !isRound {
            func text(_ axis: Chart.Axis) -> Double { axis.isVisible && axis.labelPosition != .none ? axis.labelStyle?.font.size ?? base : 0 }
            func title(_ axis: Chart.Axis) -> Double { axis.isVisible && axis.title?.isEmpty == false ? (axis.titleStyle?.font.size ?? 10) * 1.2 + gap : 0 }
            func values(_ group: Chart.AxisGroup) -> [Double] {
                chart.series.filter { $0.axis == group }.flatMap { item -> [Double] in switch item.data { case .values(let v): v.compactMap { $0 }; case .points(let v): v.compactMap(\.y) } }
            }
            let isPercentage = chart.grouping == .percentStacked && name.hasPrefix("stacked")
            let size = text(chart.valueAxis), across = size > 0 ? labelWidth(chart.valueAxis, values(.primary), size, isPercentage: isPercentage) + gap : 0
            let categorySize = text(chart.categoryAxis), along = categorySize > 0 ? categorySize * 1.2 + gap : 0
            if chart.kind == .radar { top = along; bottom = along; left = along; right = along }
            else if name == "bar" || name == "stacked_bar" {
                let names: [String] = switch chart.categories { case .labels(let v): v; case .dates: ["0000/00/00"]; case .nested(let v): v.map { $0.joined(separator: " ") } }
                left = (categorySize > 0 ? (names.map { Self.width($0, categorySize) }.max() ?? 0) + gap : 0) + title(chart.categoryAxis)
                bottom = (size > 0 ? size * 1.2 + gap : 0) + title(chart.valueAxis); right = size
            } else {
                left = across + title(chart.valueAxis); bottom = along + title(chart.categoryAxis); top = size / 2; right = isPoints ? categorySize : 0
                if name == "two_axis" { let size = text(chart.secondaryValueAxis); right += (size > 0 ? labelWidth(chart.secondaryValueAxis, values(.secondary), size, isPercentage: false) + gap : 0) + title(chart.secondaryValueAxis) }
            }
        }
        if let title = chart.title, !title.isEmpty { top += Double(title.components(separatedBy: "\n").count) * (chart.titleStyle?.font.size ?? 18) * 1.2 + 2 * gap }
        var legendSize = Size(width: 0, height: 0)
        if let legend = chart.legend {
            let size = legend.textStyle?.font.size ?? base
            let names: [String] = isRound ? labels(chart) : chart.series.enumerated().map { $1.name ?? "Series \($0 + 1)" }
            let widths = names.map { Self.width($0, size) + size * 4 }, isColumn = [.left, .right, .topRight].contains(legend.position)
            if isColumn { legendSize = Size(width: min(widths.max() ?? 0, frame.width * 0.4), height: min(Double(names.count) * size * 1.5, frame.height)) }
            else { legendSize = Size(width: min(widths.reduce(0, +), frame.width), height: size * 1.5) }
            if !legend.overlapsPlot {
                switch legend.position {
                case .right, .topRight: right += legendSize.width + 2 * gap
                case .left: left += legendSize.width + 2 * gap
                case .top: top += legendSize.height + gap
                case .bottom: bottom += legendSize.height + gap
                }
            }
        }
        // 小さい枠でも、目盛の内側を縦横とも4割は残す。
        func fit(_ a: inout Double, _ b: inout Double, _ length: Double) { let limit = length * 0.6; if a + b > limit { let k = limit / (a + b); a *= k; b *= k } }
        fit(&left, &right, frame.width); fit(&top, &bottom, frame.height)
        let plot = Size(width: frame.width - left - right, height: frame.height - top - bottom)
        let dx = (left - right) / 2, dy = (top - bottom) / 2, a = element.rotation * .pi / 180
        let center = Point(x: frame.midX + dx * cos(a) - dy * sin(a), y: frame.midY + dx * sin(a) + dy * cos(a))
        let geometry = try KIFContext.geometry(center: center, size: plot, rotation: element.rotation, flipH: element.isFlippedHorizontally, flipV: element.isFlippedVertically)
        guard let legend = chart.legend else { return (geometry, nil) }
        // 重ねる凡例は目盛の内側に、重ねない凡例は元の枠の端に置く。
        let area = legend.overlapsPlot ? (left: 0.0, top: 0.0, right: plot.width, bottom: plot.height) : (left: -left, top: -top, right: plot.width + right, bottom: plot.height + bottom)
        let middle = Point(x: (plot.width - legendSize.width) / 2, y: (plot.height - legendSize.height) / 2)
        let corner: Point = switch legend.position {
        case .right: .init(x: area.right - legendSize.width, y: middle.y)
        case .topRight: .init(x: area.right - legendSize.width, y: area.top)
        case .left: .init(x: area.left, y: middle.y)
        case .top: .init(x: middle.x, y: area.top)
        case .bottom: .init(x: middle.x, y: area.bottom - legendSize.height)
        }
        return (geometry, .object(["position": .point(.init(x: corner.x - plot.width / 2, y: corner.y - plot.height / 2)), "size": .size(legendSize)]))
    }

    // MARK: データ

    private func labels(_ chart: Chart) -> [String] {
        switch chart.categories {
        case .labels(let values): return values
        case .dates(let dates): context.note("日付の分類を、文字にします", feature: "CHT-004", element: id); return dates.map { String(format: "%04d/%02d/%02d", $0.year, $0.month, $0.day) }
        case .nested(let values): lose("CHT-004", "階層のある分類を、一つの文字にします"); return values.map { $0.joined(separator: " ") }
        }
    }
    private static func number(_ value: Double?, _ chart: Chart) -> KIFValue { (value ?? (chart.blankDisplay == .zero ? 0 : nil)).map { .one("number", .number($0)) } ?? "empty" }
    private static func values(_ item: Chart.Series) -> [Double?] { if case .values(let values) = item.data { values } else { [] } }
    private static func names(_ chart: Chart) -> [KIFValue] { chart.series.enumerated().map { .string($1.name ?? "Series \($0 + 1)") } }
    private func data(rows: [[KIFValue]], rowLabels: [KIFValue], columnLabels: [KIFValue], byRows: Bool) -> KIFValue {
        .object(["chart_data_source": "chart_data_grid", "plot_direction": byRows ? "rows_as_series" : "columns_as_series", "row_labels": .array(rowLabels), "column_labels": .array(columnLabels),
                 "rows": .array(rows.map { .object(["values": .array($0)]) })])
    }
    /// 一つの行が一つの系列。
    private func grid(_ chart: Chart) -> KIFValue {
        let names = labels(chart), count = max(names.count, chart.series.map { Self.values($0).count }.max() ?? 0)
        let rows = chart.series.map { item in let values = Self.values(item); return (0..<count).map { values.indices.contains($0) ? Self.number(values[$0], chart) : "empty" } }
        return data(rows: rows, rowLabels: Self.names(chart), columnLabels: (0..<count).map { .string(names.indices.contains($0) ? names[$0] : "\($0 + 1)") }, byRows: true)
    }
    /// 円とドーナツでは、一つの系列が一つの扇になる。
    private func wedges(_ chart: Chart) -> KIFValue {
        if chart.series.count > 1 { drop("CHT-001", "円とドーナツの、2つ目より後の系列は残りません") }
        let names = labels(chart), values = chart.series.first.map(Self.values) ?? [], count = max(names.count, values.count)
        return data(rows: (0..<count).map { [values.indices.contains($0) ? Self.number(values[$0], chart) : "empty"] }, rowLabels: (0..<count).map { .string(names.indices.contains($0) ? names[$0] : "\($0 + 1)") },
                    columnLabels: [.string(chart.series.first?.name ?? "Series 1")], byRows: true)
    }
    /// 最初の列が横の値、続く列が系列ごとの縦の値（バブルでは縦の値と大きさ）。
    private func points(_ chart: Chart) -> KIFValue {
        let all = chart.series.map { item -> [Chart.DataPoint] in if case .points(let points) = item.data { points } else { [] } }
        let isBubble = chart.kind == .bubble, width = isBubble ? 2 : 1
        let sharesX = Set(all.map { $0.map(\.x) }).count <= 1
        var rows: [[KIFValue]] = []
        func cells(_ point: Chart.DataPoint) -> [KIFValue] { [Self.number(point.y, chart)] + (isBubble ? [Self.number(point.size, chart)] : []) }
        if sharesX { rows = (all.first ?? []).indices.map { i in [.one("number", .number(all[0][i].x))] + all.flatMap { cells($0[i]) } } }
        else {
            // 横の値が違う系列は、行を分けて並べる。
            for (index, points) in all.enumerated() { for point in points {
                var row = Array(repeating: KIFValue.string("empty"), count: 1 + all.count * width)
                row[0] = .one("number", .number(point.x)); row.replaceSubrange((1 + index * width)..<(1 + (index + 1) * width), with: cells(point)); rows.append(row)
            } }
        }
        let names = Self.names(chart)
        return data(rows: rows, rowLabels: rows.indices.map { .string("\($0 + 1)") }, columnLabels: ["X"] + names.flatMap { isBubble ? [$0, "Size"] : [$0] }, byRows: false).adding(["shared_xvalues": true])
    }

    // MARK: 文字

    private func textStyle(_ chart: Chart?, _ own: TextStyle?, size: Double = 10, bold: Bool = false) throws -> KIFValue {
        let base = TextStyle(font: .init(family: "+mn-lt", size: size, eastAsianFamily: "+mn-ea"), bold: bold, color: .theme(.text1))
        return try context.plainStyle(base.overlaying(chart?.textStyle ?? .init()).overlaying(own ?? .init()), element: id)
    }
    private func title(_ value: String?, _ style: TextStyle?, size: Double) throws -> KIFValue {
        guard let value, !value.isEmpty else { return Self.hidden }
        let lines = value.components(separatedBy: "\n"), properties = try textStyle(nil, style, size: size, bold: true)
        return .object(["is_visible": true, "paragraph_properties": properties, "text": .one("paragraphs", .array(lines.enumerated().map {
            .object(["style": properties, "contents": .array([.one("run", .object(["string": .string($1)]))]), "break_type": $0 == lines.count - 1 ? "none" : "para"])
        }))])
    }
    /// 数値の書式。表せない書式では、値に合わせた桁数にする。
    private func format(_ code: String?) -> [String: KIFValue?] {
        var places = 253, usesSeparator = false, isPercentage = false
        if let code, code != "General", !code.isEmpty {
            var rest = code; isPercentage = rest.hasSuffix("%"); if isPercentage { rest.removeLast() }
            let parts = rest.components(separatedBy: ".")
            if ["0", "#,##0"].contains(parts[0]), parts.count == 1 || parts.count == 2 && !parts[1].isEmpty && parts[1].count <= 30 && parts[1].allSatisfy({ $0 == "0" }) { places = parts.count == 2 ? parts[1].count : 0; usesSeparator = parts[0] != "0" }
            else { isPercentage = false; lose("CHT-007", "数値の表示書式\(code)は残りません") }
        }
        return ["label_format_type": isPercentage ? "percentage" : "number", "label_number_format": .object(["decimal_places": .integer(places), "use_thousands_separator": .bool(usesSeparator), "negative_number_style": "minus"])]
    }

    // MARK: 系列

    private func valueLabels(_ value: Chart.DataLabels?, _ chart: Chart, numberFormat: String?, isRound: Bool) throws -> [String: KIFValue?] {
        guard let value, value.showsValue || value.showsCategory || value.showsSeriesName || value.showsPercentage else { return ["show_value_labels": false] }
        if value.showsCategory || value.showsSeriesName { drop("CHT-007", "ラベルの分類名と系列名は残りません") }
        if value.showsPercentage { lose("CHT-007", "割合のラベルは、Keynoteの円グラフの表示に合わせます") }
        guard value.showsValue || value.showsPercentage else { return ["show_value_labels": false] }
        let style = try textStyle(chart, value.textStyle)
        let position: KIFValue = switch value.position {
        case nil, .bestFit?: "auto"
        case .center?: "center"
        case .insideEnd?: isRound ? "inside" : "inside_top"
        case .insideBase?: "inside_bottom"
        case .outsideEnd?: "outside"
        case .above?: "top"
        case .below?: "bottom"
        case .left?: "left"
        case .right?: "right"
        }
        var result = format(value.showsPercentage && !value.showsValue ? "0%" : value.numberFormat ?? numberFormat)
        result.merge(["show_value_labels": true, "value_label_position": position, "value_label_text_style": style, "value_label_outside_text_style": style]) { $1 }
        if [.scatter, .bubble].contains(chart.kind) { result["value_labels_selection"] = "y" }
        return result
    }
    private func wedgeSeries(_ chart: Chart) throws -> [KIFValue] {
        guard let item = chart.series.first else { return [] }
        let size = element.frame?.size ?? .init(width: 100, height: 100), count = max(Self.values(item).count, labels(chart).count)
        let labels = try valueLabels(item.labels ?? chart.labels, chart, numberFormat: item.numberFormat, isRound: true)
        return try (0..<count).map { i in
            let style = item.pointStyles[i]
            return try KIFValue.make(["series_index": .integer(i), "fill": context.fill(style?.fill ?? item.fill ?? .solid(.theme(Self.accents[i % 6])), size: size, element: id), "stroke": context.stroke(style?.stroke ?? item.stroke, element: id)]).adding(labels)
        }
    }
    private func series(_ chart: Chart, combines: Bool) throws -> [KIFValue] {
        let size = element.frame?.size ?? .init(width: 100, height: 100)
        return try chart.series.enumerated().map { index, item in
            let kind = combines || chart.kind == .stock ? item.kind ?? chart.kind : chart.kind, accent = Fill.solid(.theme(Self.accents[index % 6])), isLine = [.line, .scatter, .radar, .stock].contains(kind)
            var value: [String: KIFValue?] = ["series_index": .integer(index)]
            var line = item.stroke
            if isLine { line = item.stroke ?? (kind == .scatter ? Stroke.none : Stroke(fill: item.fill ?? accent, width: 2.25)) }
            // 株価の系列は、高値と安値を結ぶ線で見せるので自分の線を持たない。折れ線では、線がないと何も見えない。
            if kind == .stock, line?.fill == Fill.none { line = Stroke(fill: accent, width: 1.5) }
            let isJoined = isLine && line?.fill != Fill.none
            value["fill"] = isLine ? .null : try context.fill(item.fill ?? accent, size: size, element: id)
            // バブルの丸は、データの記号として塗る。
            if kind == .bubble { value["symbol_fill"] = value["fill"]; value["fill"] = KIFValue?.none; value["symbol_stroke"] = try context.stroke(line, element: id) } else { value["stroke"] = try context.stroke(line, element: id) }
            if isLine { value["connection_line_type"] = !isJoined ? "none" : item.isSmoothed ? "curved" : "straight" }
            if isLine || kind == .area {
                let marker = item.marker ?? (kind == .scatter ? Chart.Marker(.circle) : Chart.Marker(.none))
                let symbol: KIFValue
                switch marker.symbol {
                case .none: symbol = "none"
                case .circle: symbol = "circle"
                case .square: symbol = "square"
                case .diamond: symbol = "diamond"
                case .triangle: symbol = "triangle"
                case .x: symbol = "x"
                case .plus: symbol = "plus"
                case .star, .dash, .dot: symbol = "circle"; lose("CHT-008", "星・横線・点の記号を、円にします")
                }
                value["symbol_type"] = symbol
                if marker.symbol != .none {
                    guard marker.size > 0, marker.size.isFinite else { throw SlideError.invalidModel(detail: "記号の大きさは正です") }
                    let paint = marker.fill ?? (isJoined ? line?.fill : nil) ?? item.fill ?? accent
                    value["symbol_size"] = .number(marker.size); value["symbol_fill"] = try context.fill(paint, size: .init(width: marker.size, height: marker.size), element: id)
                    // 線だけの記号は、輪郭の色で描かれる。
                    value["symbol_stroke"] = try context.stroke(marker.stroke ?? ([.x, .plus].contains(marker.symbol) ? Stroke(fill: paint, width: 1) : nil), element: id)
                }
            }
            if combines {
                value["mixed_series_type"] = kind == .line ? "line" : kind == .area ? "area" : "column"
                value["y_axis_selection"] = item.axis == .secondary ? 1 : 0
            }
            value.merge(try valueLabels(item.labels ?? chart.labels, chart, numberFormat: item.numberFormat, isRound: false)) { $1 }
            return .make(value)
        }
    }

    // MARK: 軸

    private func axis(_ axis: Chart.Axis, _ chart: Chart) throws -> [String: KIFValue?] {
        if axis.isReversed { lose("CHT-006", "軸の向きを逆にする指定は残りません") }
        if axis.labelPosition == .high { lose("CHT-006", "目盛の文字の位置は残りません") }
        let plain = Stroke(fill: .solid(.theme(.text1)))
        if [axis.stroke, axis.majorGridlines, axis.minorGridlines].contains(where: { $0 != nil && $0 != plain && $0 != Stroke.none }) { lose("CHT-009", "軸と目盛線の色と太さは残りません") }
        let shows = axis.isVisible, hasTitle = shows && axis.title?.isEmpty == false
        return ["show_axis": .bool(shows && axis.stroke != Stroke.none), "show_labels": .bool(shows && axis.labelPosition != .none), "show_title": .bool(hasTitle), "title": hasTitle ? .string(axis.title!) : nil,
                "title_text_style": hasTitle ? try textStyle(nil, axis.titleStyle, bold: true) : nil, "label_text_style": try textStyle(chart, axis.labelStyle),
                "show_major_gridlines": .bool(axis.majorGridlines != nil && axis.majorGridlines != Stroke.none), "show_major_tickmarks": .bool(shows), "show_minor_tickmarks": false]
    }
    private func categoryAxis(_ chart: Chart) throws -> KIFValue {
        let value = chart.categoryAxis
        if value.minorGridlines != nil && value.minorGridlines != Stroke.none { drop("CHT-006", "分類の軸の補助目盛線は残りません") }
        if value.minimum != nil || value.maximum != nil || value.majorUnit != nil { lose("CHT-006", "分類の軸の範囲と間隔は残りません") }
        return try KIFValue.make(axis(value, chart)).adding(["label_spacing": "auto_fit"])
    }
    /// `group`がnilなら、横の値の軸。
    private func valueAxis(_ value: Chart.Axis, _ chart: Chart, group: Chart.AxisGroup?, isPercentage: Bool = false) throws -> KIFValue {
        var result = try axis(value, chart)
        // 刻みは、両端が決まっていて割り切れるときだけ段の数で書ける。
        func steps(_ length: Double?, _ unit: Double) -> Int? { guard let length else { return nil }; let n = (length / unit).rounded(); return n >= 1 && n <= 1000 && abs(n * unit - length) < 1e-6 * max(1, abs(length)) ? Int(n) : nil }
        let length = value.minimum.flatMap { low in value.maximum.map { $0 - low } }
        if let unit = value.majorUnit { if let n = steps(length, unit), value.logarithmBase == nil { result["number_of_major_gridlines"] = .integer(n) } else { lose("CHT-006", "両端の決まっていない軸の、目盛の間隔は残りません") } }
        if let minor = value.minorUnit { if let n = steps(value.majorUnit, minor), value.logarithmBase == nil { result["number_of_minor_gridlines"] = .integer(n) } else { lose("CHT-006", "主目盛を割り切れない補助目盛の間隔は残りません") } }
        result["min"] = value.minimum.map { .one("number", .number($0)) }; result["max"] = value.maximum.map { .one("number", .number($0)) }
        result["show_minor_gridlines"] = .bool(value.minorGridlines != nil && value.minorGridlines != Stroke.none)
        result["scale"] = isPercentage ? "percent" : value.logarithmBase != nil ? "log" : "linear"
        if let base = value.logarithmBase, base != 10 { lose("CHT-006", "対数の底を10にします") }
        let code = value.numberFormat ?? group.flatMap { group in chart.series.first { $0.axis == group }?.numberFormat }
        result.merge(isPercentage && code == nil ? format("0%") : format(code)) { $1 }
        return .make(result)
    }
}
