import Foundation

/// 元形式の値から共通モデルを作る。すべてのcodecがこの一つの規則を使う。
package struct ModelConversion {
    private let contentType: (String) -> String?
    /// 一つの文書のチャートで確保する値の数の上限。宣言だけの大きな件数でメモリを使わない。
    private var chartValues: Int
    package init(maxChartValues: Int = 4_000_000, contentType: @escaping (String) -> String?) { chartValues = maxChartValues; self.contentType = contentType }

    // MARK: 資源と塗り

    private func asset(path: String?, external: String?, type: String? = nil) -> Asset? {
        func resolved(_ name: String) -> String { type ?? contentType(name) ?? Asset.contentType(forExtension: (name as NSString).pathExtension) ?? "application/octet-stream" }
        if let path { return .init(part: path, contentType: resolved(path)) }
        guard let external, let url = URL(string: external) ?? external.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init) else { return nil }
        return .init(link: url, contentType: resolved(url.path))
    }
    private func insets(_ crop: NativeDetails.ImageCrop?) -> Insets { .init(top: crop?.top ?? 0, left: crop?.left ?? 0, bottom: crop?.bottom ?? 0, right: crop?.right ?? 0) }
    package func fill(_ native: NativeDetails.Fill?) -> Fill? {
        switch native {
        case nil: return nil
        case Optional.some(.none): return Fill.none
        case .solid(let color): return .solid(color)
        case .gradient(let value):
            let kind: GradientFill.Kind = value.path.map { path in
                .path(["circle": .circle, "rect": .rectangle][path] ?? .shape, focus: value.focus ?? .init(0.5))
            } ?? .linear(angle: value.angle ?? 0, isScaled: value.scaled ?? false)
            return .gradient(.init(kind: kind, stops: value.stops.map { .init($0.position, $0.color) }, rotatesWithShape: value.rotatesWithShape))
        case .pattern(let value):
            return .pattern(.init(.init(rawValue: value.preset ?? "pct5"), foreground: value.foreground ?? .black, background: value.background ?? .white))
        case .picture(let value):
            guard let asset = asset(path: value.image?.path, external: value.image?.externalTarget) else { return nil }
            let mode: ImageFill.Mode = value.isTiled ? .tile(scaleX: value.tileScaleX ?? 1, scaleY: value.tileScaleY ?? 1, offset: value.tileOffset ?? .init(x: 0, y: 0)) : .stretch(value.stretch ?? .zero)
            var fill = ImageFill(.init(asset: asset, crop: insets(value.crop), adjustments: value.adjustments ?? .init()), mode: mode)
            fill.rotatesWithShape = value.rotatesWithShape; return .image(fill)
        }
    }
    package func effects(_ native: NativeDetails.ElementEffects?) -> Effects? {
        guard let direct = native?.direct else { return nil }
        var result = Effects()
        for effect in direct {
            switch effect {
            case .outerShadow(let value):
                var shadow = Shadow(color: value.color ?? .black, blurRadius: value.blurRadius ?? 0, distance: value.distance ?? 0, angle: value.direction ?? 0)
                shadow.scaleX = value.scaleX ?? 1; shadow.scaleY = value.scaleY ?? 1; shadow.rotatesWithShape = value.rotatesWithShape
                // 揃え位置は、影の大きさを変えるときだけ見た目に影響する。
                if value.color == nil || value.skewX != nil || value.skewY != nil || value.alignment != nil && (shadow.scaleX != 1 || shadow.scaleY != 1) || result.shadow != nil { result.hasUnmodeledEffects = true }
                result.shadow = shadow
            case .drawing(let value):
                func n(_ key: String, _ fallback: Double = 0) -> Double { value.values[key] ?? fallback }
                switch value.kind {
                case .innerShdw: result.innerShadow = .init(color: value.colors.first ?? .black, blurRadius: n("blurRad"), distance: n("dist"), angle: n("dir"))
                case .glow: result.glow = .init(color: value.colors.first ?? .black, radius: n("rad"))
                case .softEdge: result.softEdgeRadius = n("rad")
                case .blur: result.blurRadius = n("rad"); if value.attributes["grow"] != nil { result.hasUnmodeledEffects = true }
                case .reflection:
                    result.reflection = .init(opacity: n("stA", 1), length: n("endPos", 1), distance: n("dist"), blurRadius: n("blurRad"))
                    // 図形の下に上下を反転して置く、標準の向き。
                    let standard = ["dir": "5400000", "sy": "-100000", "algn": "bl", "rotWithShape": "0"]
                    if value.attributes.contains(where: { !["stA", "endPos", "dist", "blurRad"].contains($0.key) && standard[$0.key] != $0.value }) { result.hasUnmodeledEffects = true }
                default: result.hasUnmodeledEffects = true
                }
            case .unsupported: result.hasUnmodeledEffects = true
            }
        }
        return result
    }

    // MARK: 文字

    package func style(_ native: NativeDetails.TextStyle) -> TextStyle {
        var result = TextStyle(font: native.font, bold: native.bold, italic: native.italic, language: native.language)
        let appearance = native.appearance
        result.fill = fill(appearance?.fill) ?? native.color.map(Fill.solid)
        // ODFの線種とKeynoteの番号も、共通の名前へそろえる。
        if let name = appearance?.underlineStyle {
            result.underline = .init(rawValue: ["0": "none", "1": "sng", "2": "dbl", "solid": "sng", "wave": "wavy"][name] ?? name)
        } else if let underline = native.underline { result.underline = underline ? .single : Underline.none }
        guard let appearance else { return result }
        if let strike = appearance.strike {
            result.strikethrough = ["noStrike", "none", "0"].contains(strike) ? TextStyle.Strikethrough.none : ["dblStrike", "2"].contains(strike) ? .double : .single
        }
        if let caps = appearance.capitalization { result.capitalization = ["none": TextStyle.Capitalization.none, "normal": TextStyle.Capitalization.none, "small": .small, "small-caps": .small, "all": .all, "uppercase": .all][caps] }
        result.highlight = appearance.highlight
        result.outline = appearance.outlineIsNone == true ? Stroke.none : appearance.outline
        result.effects = effects(appearance.effects)
        result.spacing = appearance.spacing
        result.baselineOffset = appearance.baseline ?? ["super": 0.3, "sub": -0.25][appearance.script ?? ""]
        result.kerningThreshold = appearance.kerning
        return result
    }
    private func levels(_ native: NativeDetails.TextListStyle?) -> [TextLevelStyle] {
        guard let levels = native?.levels, let last = levels.keys.max(), last >= 0 else { return [] }
        var result = (0...last).map { index in levels[index].map { TextLevelStyle(paragraph: $0.paragraph, text: style($0.text)) } ?? .init() }
        while result.last == TextLevelStyle() { result.removeLast() }
        return result
    }
    package func text(_ native: NativeDetails.TextBody) -> TextBody {
        var result = TextBody(paragraphs: native.paragraphs.map { source in
            var paragraph = Paragraph(runs: source.runs.map { source in
                var run = TextRun(source.text, style: style(source.style), link: source.link)
                if let equation = source.equation { run.content = .equation(Equation(equation)) }
                else if let field = source.field { run.content = .field(.init(.init(rawValue: field.type), cachedText: field.cachedText)) }
                return run
            }, style: source.style)
            paragraph.defaultTextStyle = style(source.defaultTextStyle); paragraph.endTextStyle = style(source.endTextStyle)
            return paragraph
        })
        result.insets = native.insets; result.verticalAlignment = native.verticalAlignment; result.wrapsText = native.wrapsText
        result.autofit = native.autofit; result.direction = native.direction; result.columnCount = native.columnCount; result.columnSpacing = native.columnSpacing; result.levelStyles = levels(native.listStyle)
        return result
    }

    // MARK: 図形

    private func path(_ native: NativeDetails.Element) -> ShapePath? {
        // 名前で分かる図形は、同じ形を表すパスよりも名前を使う。
        if native.enhancedGeometry != nil { if native.geometry != nil { return nil }; if let path = native.enhancedGeometry?.evaluatedPath { return path } }
        let frame = native.frame.map(\.size) ?? .init(width: 0, height: 0)
        func unmodeled() -> ShapePath { var path = ShapePath(size: frame); path.hasUnmodeledContent = true; return path }
        guard let custom = native.customGeometry else {
            return native.enhancedGeometry != nil || native.nativeGeometry != nil ? unmodeled() : nil
        }
        guard let source = custom.paths.first else { return unmodeled() }
        var result = ShapePath(size: .init(width: source.width ?? 0, height: source.height ?? 0))
        result.hasUnmodeledContent = custom.paths.count != 1 || !custom.guides.isEmpty || !custom.adjustments.isEmpty || source.width == nil || source.height == nil
            || source.fillMode != nil || source.stroke != nil || source.extrusionOK != nil
        func point(_ p: GeometryPoint) -> Point? { Double(p.x).flatMap { x in Double(p.y).map { .init(x: x, y: $0) } } }
        for command in source.commands {
            switch command {
            case .move(let p): if let p = point(p) { result.move(to: p); continue }
            case .line(let p): if let p = point(p) { result.addLine(to: p); continue }
            case .quadratic(let c, let p): if let c = point(c), let p = point(p) { result.addQuadCurve(to: p, control: c); continue }
            case .cubic(let a, let b, let p): if let a = point(a), let b = point(b), let p = point(p) { result.addCurve(to: p, control1: a, control2: b); continue }
            case .arc(let w, let h, let start, let sweep):
                if let w = Double(w), let h = Double(h), let start = Double(start), let sweep = Double(sweep) { result.addArc(radiusX: w, radiusY: h, startAngle: start / 60_000, sweepAngle: sweep / 60_000); continue }
            case .close: result.close(); continue
            case .unsupported: break
            }
            // 途中までの形を、完全な形のように返さない。
            result.commands = []; result.hasUnmodeledContent = true; break
        }
        return result
    }
    private func geometry(_ native: NativeDetails.Element) -> ShapeGeometry {
        if let path = path(native) { return .init(path) }
        return native.geometry.map { .init($0.preset, adjustments: $0.adjustments) } ?? .inherited
    }
    private func scene(_ native: NativeDetails.Scene3D) -> Scene3D {
        var result = Scene3D(camera: .init(rawValue: native.cameraPreset), rotation: native.cameraRotation.map { .init(x: $0.latitude ?? 0, y: $0.longitude ?? 0, z: $0.revolution ?? 0) }, lightRig: .init(rawValue: native.lightRig))
        result.fieldOfView = native.fieldOfView; return result
    }
    private func solid(_ native: NativeDetails.Shape3D) -> Shape3D {
        func bevel(_ value: NativeDetails.Bevel3D?) -> Bevel? { value.map { .init(.init(rawValue: $0.preset ?? "circle"), width: $0.width ?? 6, height: $0.height ?? 6) } }
        var result = Shape3D(topBevel: bevel(native.topBevel), bottomBevel: bevel(native.bottomBevel), depth: native.extrusionHeight ?? 0, material: native.material.map(Shape3D.Material.init(rawValue:)))
        result.depthColor = native.extrusionColor; result.contourWidth = native.contourWidth ?? 0; result.contourColor = native.contourColor
        return result
    }
    private func image(_ native: NativeDetails.Image, mask: ShapeGeometry) -> Image? {
        guard let asset = asset(path: native.path, external: native.externalTarget, type: native.contentType) else { return nil }
        return .init(asset: asset, crop: insets(native.crop), mask: mask == .inherited ? .rectangle : mask, adjustments: native.adjustments ?? .init(), vector: native.vectorPath.map { .init(part: $0, contentType: "image/svg+xml") })
    }
    package mutating func table(_ native: NativeDetails.Table) -> Table {
        var merges: [TableRange] = []
        let rows = native.rows.enumerated().map { row, cells in
            cells.enumerated().map { column, source -> TableCell in
                var cell = TableCell(fill: fill(source.fill), insets: source.insets)
                cell.text = text(source.text); cell.verticalAlignment = source.verticalAlignment ?? source.text.verticalAlignment; cell.textDirection = source.textDirection
                cell.value = source.value; cell.formula = source.formula
                var borders = CellBorders()
                for border in source.borders ?? [] {
                    let stroke = border.isExplicitlyNone ? Stroke.none : border.stroke
                    switch border.edge {
                    case .top: borders.top = stroke; case .left: borders.left = stroke; case .bottom: borders.bottom = stroke; case .right: borders.right = stroke
                    case .topLeftToBottomRight: borders.diagonalDown = stroke; case .bottomLeftToTopRight: borders.diagonalUp = stroke
                    }
                }
                cell.borders = borders
                if !source.isMergeContinuation, source.rowSpan > 1 || source.columnSpan > 1, source.rowSpan <= native.rows.count - row, source.columnSpan <= cells.count - column {
                    merges.append(.init(rows: row..<row + max(1, source.rowSpan), columns: column..<column + max(1, source.columnSpan)))
                }
                return cell
            }
        }
        var result = Table(columnWidths: native.columnWidths, rowHeights: native.rowHeights, rows: rows, style: native.styleID.map(TableStyle.init(rawValue:)))
        let flags = native.styleFlags
        result.showsHeaderRow = flags.contains("firstRow"); result.showsTotalRow = flags.contains("lastRow"); result.showsFirstColumn = flags.contains("firstCol")
        result.showsLastColumn = flags.contains("lastCol"); result.showsBandedRows = flags.contains("bandRow"); result.showsBandedColumns = flags.contains("bandCol")
        result.setMerges(merges)
        return result
    }

    // MARK: 要素

    package mutating func elements(_ native: [NativeDetails.Element]) throws -> [Element] {
        var result: [Element] = []; result.reserveCapacity(native.count)
        for element in native { try result.append(self.element(element)) }
        return result
    }
    package mutating func element(_ native: NativeDetails.Element) throws -> Element {
        let geometry = geometry(native)
        var content: Element.Content?
        if let media = native.media?.first(where: { $0.kind != .media }) ?? native.media?.first, native.kind != .group,
           let asset = asset(path: media.reference.path, external: media.reference.externalTarget, type: media.contentType) {
            let poster = native.image.flatMap { image($0, mask: geometry) }
            content = .media(media.kind == .audio || asset.contentType.hasPrefix("audio/") ? .init(audio: asset, icon: poster) : .init(video: asset, poster: poster))
        } else if let chart = native.chart, !chart.groups.isEmpty || !chart.axes.isEmpty { content = .chart(try self.chart(chart)) }
        else if let diagram = native.diagram { content = .diagram(.init(layoutName: diagram.layoutName ?? "", nodes: diagram.nodes)) }
        else if let model = native.model3D, let resource = asset(path: model.model.path, external: model.model.externalTarget), let poster = asset(path: model.poster?.path, external: model.poster?.externalTarget) {
            content = .model3D(.init(resource, poster: .init(asset: poster), rotation: .init(x: model.rotation?.latitude ?? 0, y: model.rotation?.longitude ?? 0, z: model.rotation?.revolution ?? 0)))
        } else if let equation = native.equation {
            content = .shape(.init(geometry == .inherited ? .rectangle : geometry, text: .init(paragraphs: [.init(runs: [.init(equation: Equation(equation))])]), isTextBox: true))
        } else {
            switch native.kind {
            case .shape: content = .shape(.init(geometry, text: native.text.map(text), isTextBox: native.isTextBox))
            case .connector:
                func end(_ value: NativeDetails.ConnectionReference?) -> Connector.End { value.map { .site($0.site, of: $0.elementID) } ?? .point(.init(x: 0, y: 0)) }
                content = .connector(.init(geometry, start: end(native.startConnection), end: end(native.endConnection)))
            case .image: content = native.image.flatMap { image($0, mask: geometry) }.map(Element.Content.image)
            case .table: content = native.table.map { .table(table($0)) }
            case .group: content = .group(.init(children: try elements(native.children), childFrame: native.childFrame ?? native.frame ?? .init(x: 0, y: 0, width: 0, height: 0)))
            // 旧形式は、図形の種類が分からない文字だけを返すことがある。
            case .opaque: content = native.text.map { .shape(.init(geometry, text: text($0), isTextBox: true)) }
            }
        }
        var result = Element(id: native.id, name: native.name, content: content ?? .opaque(.init(kind: native.opaqueKind, summary: native.name)), frame: native.frame, rotation: native.rotation, flipH: native.isFlippedHorizontally, flipV: native.isFlippedVertically)
        result.isHidden = native.isHidden ?? false; result.isDecorative = native.isDecorative ?? false
        result.fill = fill(native.fill); result.stroke = native.stroke; result.effects = effects(native.effects)
        result.scene3D = native.scene3D.map(scene); result.shape3D = native.shape3D.map(solid); result.link = native.link
        result.alternativeText = native.alternativeText ?? native.image.flatMap { $0.alternativeText.isEmpty ? nil : $0.alternativeText }
        result.placeholder = native.placeholder.map { .init(.init(rawValue: $0.kind), index: $0.index) }
        return result
    }

    // MARK: チャート

    private mutating func chart(_ native: NativeDetails.Chart) throws -> Chart {
        func kind(_ group: NativeDetails.ChartGroup) -> Chart.Kind {
            var name = group.kind
            if let colon = name.lastIndex(of: ":") { name = String(name[name.index(after: colon)...]) }
            switch name {
            case "barChart", "bar3DChart": return group.orientation == "bar" ? .bar : .column
            case "bar": return group.orientation == "bar" ? .bar : .column
            case "lineChart", "line3DChart", "line": return .line
            case "areaChart", "area3DChart", "area": return .area
            case "pieChart", "pie3DChart", "circle": return .pie
            case "doughnutChart", "ring": return .doughnut
            case "scatterChart", "scatter": return .scatter
            case "bubbleChart", "bubble": return .bubble
            case "radarChart", "filled-radar", "radar": return .radar
            case "stockChart", "stock": return .stock
            case "surfaceChart", "surface3DChart": return .init(rawValue: "surface")
            case "ofPieChart": return .init(rawValue: "ofPie")
            default: return .init(rawValue: group.kind)
            }
        }
        func grouping(_ raw: String?) -> Chart.Grouping { raw.flatMap(Chart.Grouping.init(rawValue:)) ?? .clustered }
        func points(_ data: NativeDetails.ChartData) -> [NativeDetails.ChartPoint] { data.points.isEmpty ? data.workbookPoints ?? [] : data.points }
        /// 欠けた値をnilで残した配列にする。
        func dense<T>(_ data: NativeDetails.ChartData?, _ value: (NativeDetails.ChartPoint) -> T) throws -> [T?] {
            guard let data else { return [] }
            let points = points(data), count = max(data.pointCount ?? 0, (points.map(\.index).max() ?? -1) + 1)
            guard count <= chartValues else { throw SlideError.limitExceeded("チャートの値の数") }
            chartValues -= count
            var result = [T?](repeating: nil, count: count)
            for point in points where result.indices.contains(point.index) { result[point.index] = value(point) }
            return result
        }
        func numbers(_ data: NativeDetails.ChartData?) throws -> [Double?] { try dense(data, \.number).map { $0 ?? nil } }
        let categoryAxes = native.axes.filter { ["catAx", "dateAx", "x", "category", "serAx"].contains($0.kind) }
        func categories(_ data: NativeDetails.ChartData?) throws -> Chart.Categories {
            guard let data else { return .labels([]) }
            if let levels = data.levels, levels.count > 1 {
                // 原本は内側の段から並ぶ。外側の段は変わる位置だけを持つので、直前の名前を引き継ぐ。
                let count = max(data.pointCount ?? 0, (levels.joined().map(\.index).max() ?? -1) + 1)
                guard count * levels.count <= chartValues, count <= 1 << 24 else { throw SlideError.limitExceeded("チャートの値の数") }
                chartValues -= count * levels.count
                let columns = levels.reversed().enumerated().map { depth, level -> [String] in
                    let names = Dictionary(level.map { ($0.index, $0.text) }, uniquingKeysWith: { _, new in new }); var last = ""
                    return (0..<count).map { index in if let name = names[index] { last = name } else if depth == levels.count - 1 { last = "" }; return last }
                }
                return .nested((0..<count).map { index in columns.map { $0[index] } })
            }
            let values = try dense(data, \.text)
            if categoryAxes.first?.kind == "dateAx" {
                let serials = values.compactMap { $0.flatMap(Double.init) }
                if serials.count == values.count, !serials.isEmpty, let dates = Self.dates(serials, uses1904: native.uses1904Dates == true) { return .dates(dates) }
            }
            return .labels(values.map { $0 ?? "" })
        }
        let first = native.groups.first
        var result = Chart(first.map(kind) ?? .init(rawValue: "unknown"), grouping: grouping(first?.grouping), title: native.title, categories: .labels([]), isLinked: native.externalData?.externalTarget != nil)
        let source = native.groups.lazy.flatMap(\.series).first { $0.categories != nil }
        if ![.scatter, .bubble].contains(result.kind) { result.categories = try categories(source?.categories) }
        var ordered: [(order: Int?, series: Chart.Series)] = []
        for group in native.groups {
            let groupKind = kind(group), isSecondary = !group.axisIDs.isEmpty && first.map { Set($0.axisIDs).isDisjoint(with: group.axisIDs) } == true
            for item in group.series {
                let data: Chart.SeriesData
                if [.scatter, .bubble].contains(groupKind) || item.yValues != nil {
                    let y = try numbers(item.yValues ?? item.values), x = try numbers(item.xValues ?? item.categories), size = try numbers(item.bubbleSizes)
                    // xが数値でなければ、表示と同じく1からの番号を使う。
                    let usesNumbers = !x.contains { $0 != nil }
                    data = .points((0..<max(x.count, y.count)).compactMap { index -> Chart.DataPoint? in
                        guard let x = usesNumbers ? Double(index + 1) : x.indices.contains(index) ? x[index] : nil else { return nil }
                        return .init(x: x, y: y.indices.contains(index) ? y[index] : nil, size: size.indices.contains(index) ? size[index] : nil)
                    })
                } else { data = .values(try numbers(item.values)) }
                var series = Chart.Series(data, name: item.title ?? item.titleData.flatMap { points($0).first?.text }, kind: groupKind == result.kind ? nil : groupKind, axis: isSecondary ? .secondary : .primary)
                if grouping(group.grouping) != result.grouping { series.grouping = grouping(group.grouping) }
                series.numberFormat = (item.values ?? item.yValues)?.formatCode; series.fill = fill(item.fill); series.stroke = item.stroke
                series.isSmoothed = item.isSmoothed ?? false; series.marker = item.marker; series.labels = item.labels
                series.pointStyles = item.pointStyles ?? [:]; series.trendlines = item.trendlines ?? []; series.errorBars = item.errorBars
                ordered.append((item.order, series))
            }
        }
        // 組合せグラフの系列は、種類をまたいで番号の順に並ぶ。
        result.series = Self.seriesOrder(ordered.map(\.order)).map { ordered[$0].series }
        func axis(_ native: NativeDetails.ChartAxis) -> Chart.Axis {
            var result = Chart.Axis(title: native.title, minimum: native.minimum, maximum: native.maximum, majorUnit: native.scale?.majorUnit, numberFormat: native.numberFormat, isVisible: native.isDeleted != true)
            result.minorUnit = native.scale?.minorUnit; result.logarithmBase = native.logarithmicBase; result.isReversed = native.scale?.reversed ?? false
            result.labelPosition = native.scale?.tickLabelPosition.flatMap { ["low": .low, "high": .high, "none": Chart.Axis.LabelPosition.none][$0] } ?? .nextToAxis
            result.majorGridlines = native.majorGridlines; result.minorGridlines = native.minorGridlines
            result.titleStyle = native.titleStyle; result.labelStyle = native.labelStyle; result.stroke = native.stroke
            return result
        }
        func belongs(_ axis: NativeDetails.ChartAxis) -> Bool { first.map { $0.axisIDs.isEmpty || axis.id.map($0.axisIDs.contains) ?? true } ?? true }
        let valueAxes = native.axes.filter { ["valAx", "y", "value", "secondary-y"].contains($0.kind) }
        var primary = valueAxes.filter(belongs)
        if let category = categoryAxes.first(where: belongs) { result.categoryAxis = axis(category) }
        else if primary.count > 1 { result.categoryAxis = axis(primary.removeFirst()) }
        if let value = primary.first { result.valueAxis = axis(value) }
        if let secondary = valueAxes.first(where: { !belongs($0) || $0.kind == "secondary-y" }) { result.secondaryValueAxis = axis(secondary) }
        if let position = native.legendPosition { result.legend = .init(["l": .left, "t": .top, "b": .bottom, "tr": .topRight, "start": .left, "top": .top, "bottom": .bottom][position] ?? .right, overlapsPlot: native.legendOverlapsPlot ?? false); result.legend?.textStyle = native.legendStyle }
        result.titleStyle = native.titleStyle; result.textStyle = native.textStyle; result.plotFill = native.plotFill
        result.labels = first?.labels; result.blankDisplay = ["zero": .zero, "span": .connect][native.blankDisplay ?? ""] ?? .gap
        let groups = native.groups.lazy
        result.columnGap = groups.compactMap(\.columnGap).first; result.columnOverlap = groups.compactMap(\.columnOverlap).first; result.holeSize = groups.compactMap(\.holeSize).first; result.startAngle = groups.compactMap(\.startAngle).first
        return result
    }
    /// 番号がそろっていれば番号の順、欠けや重複があれば元の順。
    package static func seriesOrder(_ orders: [Int?]) -> [Int] {
        let values = orders.compactMap(\.self)
        guard values.count == orders.count, Set(values).count == values.count else { return Array(orders.indices) }
        return orders.indices.sorted { orders[$0]! < orders[$1]! }
    }
    /// 日付のシリアル値。1900年方式の架空の2月29日を数える。
    package static func serial(_ date: Chart.CalendarDate, uses1904: Bool) throws -> Double {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = DateComponents(year: date.year, month: date.month, day: date.day), start = DateComponents(year: uses1904 ? 1904 : 1899, month: uses1904 ? 1 : 12, day: uses1904 ? 1 : 30)
        guard let value = calendar.date(from: parts), let epoch = calendar.date(from: start), calendar.dateComponents([.year, .month, .day], from: value) == parts,
              let days = calendar.dateComponents([.day], from: epoch, to: value).day else { throw SlideError.invalidModel("チャート: 日付が不正です") }
        let serial = !uses1904 && days < 61 ? days - 1 : days
        guard serial >= (uses1904 ? 0 : 1) else { throw SlideError.invalidModel("チャート: 1900年より前の日付は保存できません") }
        return Double(serial)
    }
    private static func dates(_ serials: [Double], uses1904: Bool) -> [Chart.CalendarDate]? {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let epoch = calendar.date(from: .init(year: uses1904 ? 1904 : 1899, month: uses1904 ? 1 : 12, day: uses1904 ? 1 : 30)) else { return nil }
        var result: [Chart.CalendarDate] = []
        for serial in serials {
            // 1900年の架空の2月29日より前は、1日ずれる。
            let day = !uses1904 && serial < 60 ? serial + 1 : serial
            guard (0...2_958_465).contains(day), let date = calendar.date(byAdding: .day, value: Int(day), to: epoch) else { return nil }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            result.append(.init(year: parts.year!, month: parts.month!, day: parts.day!))
        }
        return result
    }

    // MARK: スライド

    package mutating func slide(_ native: NativeDetails.Slide) throws -> Slide {
        var result = Slide(id: native.id, name: native.name, elements: try elements(native.elements), notes: native.notes.map(text), background: fill(native.background))
        result.isHidden = native.isHidden; result.showsMasterShapes = native.showsMasterShapes; result.layoutID = native.layoutPath
        result.transition = native.transition.map(transition)
        result.animations = native.timing.map(animations) ?? []
        result.comments = comments(native, elements: result.elements)
        return result
    }
    private func transition(_ native: NativeDetails.SlideTransition) -> SlideTransition {
        // 省略した指定は、書式の既定値で補う。
        var options = native.effectAttributes ?? [:]
        if ["0", "false"].contains(options["thruBlk"]) { options["thruBlk"] = nil }
        if ["push", "wipe", "cover", "pull"].contains(native.effect), options["dir"] == nil { options["dir"] = "l" }
        if native.effect == "morph", options["option"] == nil { options["option"] = "byObject" }
        return .init(.init(name: native.effect ?? "none", options: options), duration: native.durationMilliseconds.map { .milliseconds(Int64($0)) }, advancesOnClick: native.advancesOnClick ?? true,
              advancesAfter: native.advanceAfterMilliseconds.map { .milliseconds(Int64($0)) }, sound: native.sound.flatMap { asset(path: $0.path, external: $0.externalTarget) })
    }
    /// 効果を一項目ずつ、元の順で返す。意味は解釈しない。
    private func animations(_ timing: NativeDetails.SlideTiming) -> [SlideAnimation] {
        typealias Node = NativeDetails.TimingNode
        var result: [SlideAnimation] = []
        func first(_ node: Node, _ name: String) -> Node? {
            for child in node.children { if child.name == name { return child }; if let found = first(child, name) { return found } }; return nil
        }
        func time(_ raw: String?) -> Duration? { raw.flatMap(Double.init).flatMap { $0.isFinite && abs($0) < 1e12 ? .milliseconds($0) : nil } }
        func longest(_ node: Node) -> Duration { node.children.map(longest).reduce(time(node.attributes["dur"]) ?? .zero, max) }
        func delay(_ node: Node) -> Duration { node.children.first { $0.name == "stCondLst" }?.children.compactMap { time($0.attributes["delay"]) }.first ?? .zero }
        func target(_ node: Node) -> SlideAnimation.Target {
            guard let shape = first(node, "spTgt"), let id = shape.attributes["spid"] else { return .element("") }
            if let range = first(shape, "pRg"), let start = range.attributes["st"].flatMap(Int.init), let end = range.attributes["end"].flatMap(Int.init), start >= 0, start <= end { return .paragraphs(start...end, of: id) }
            return .element(id)
        }
        func value(_ node: Node, _ name: String) -> String? { node.attributes.first { $0.key.hasSuffix("|" + name) }?.value }
        func visit(_ node: Node, trigger: String?, depth: Int) {
            guard depth < 256 else { return }
            var trigger = trigger
            if node.name == "cTn" {
                let kind = node.attributes["nodeType"]
                if kind == "interactiveSeq" { trigger = node.children.first { $0.name == "stCondLst" }.flatMap { first($0, "spTgt") }?.attributes["spid"] }
                let isEffect = kind.map { ["clickEffect", "withEffect", "afterEffect"].contains($0) } ?? false
                if isEffect || node.attributes["presetClass"] != nil {
                    let start: SlideAnimation.Start = kind == "withEffect" ? .withPrevious : kind == "afterEffect" ? .afterPrevious : trigger.map { .onClickOf($0) } ?? .onClick
                    let name = [node.attributes["presetClass"], node.attributes["presetID"]].compactMap(\.self).joined(separator: ".")
                    var item = SlideAnimation(id: node.attributes["id"] ?? "timing-\(result.count)", .unmodeled(name: name), target: target(node), start: start, duration: longest(node), delay: delay(node))
                    item.autoreverses = ["1", "true"].contains(node.attributes["autoRev"] ?? "")
                    result.append(item); return
                }
            } else if node.name == "build", let id = node.attributes["objectID"] {
                func seconds(_ key: String) -> Duration { node.attributes[key].flatMap(Double.init).flatMap { $0.isFinite && abs($0) < 1e9 ? .seconds($0) : nil } ?? .zero }
                result.append(.init(id: id, .unmodeled(name: node.attributes["effect"] ?? ""), target: .element(node.attributes["target"] ?? ""), start: node.attributes["automatic"] == "1" ? .afterPrevious : .onClick, duration: seconds("duration"), delay: seconds("delay")))
                return
            } else if node.namespace.contains("opendocument"), let name = value(node, "preset-id"), value(node, "preset-class") != nil {
                // 一つの効果を作る複数の時間指定は、一項目にまとめる。
                func target(_ node: Node) -> String? { value(node, "targetElement") ?? node.children.lazy.compactMap(target).first }
                func seconds(_ raw: String?) -> Duration? { raw.flatMap { $0.hasSuffix("s") ? Double($0.dropLast()) : nil }.flatMap { $0.isFinite && abs($0) < 1e9 ? .seconds($0) : nil } }
                func longest(_ node: Node) -> Duration { node.children.map(longest).reduce(seconds(value(node, "dur")) ?? .zero, max) }
                let start: SlideAnimation.Start = switch value(node, "node-type") { case "with-previous": .withPrevious; case "after-previous": .afterPrevious; default: .onClick }
                result.append(.init(id: "timing-\(result.count)", .unmodeled(name: name), target: .element(target(node) ?? ""), start: start, duration: longest(node), delay: seconds(value(node, "begin")) ?? .zero)); return
            } else if node.namespace.contains("opendocument"), let id = node.attributes.first(where: { $0.key.hasSuffix("|targetElement") })?.value {
                result.append(.init(id: "timing-\(result.count)", .unmodeled(name: node.name), target: .element(id), start: .onClick, duration: .zero, delay: .zero)); return
            }
            for child in node.children { visit(child, trigger: trigger, depth: depth + 1) }
        }
        visit(timing.root, trigger: nil, depth: 0)
        return result
    }
    private func comments(_ native: NativeDetails.Slide, elements: [Element]) -> [SlideComment] {
        func point(_ x: Double?, _ y: Double?) -> Point? { x.flatMap { x in y.map { .init(x: x, y: $0) } } }
        func author(_ name: String?, _ initials: String?, _ id: String?) -> SlideComment.Author { .init(name ?? id ?? "", initials: initials) }
        var result: [SlideComment] = []
        for (index, comment) in (native.comments ?? []).enumerated() {
            let id = [comment.authorID, comment.id].compactMap(\.self).joined(separator: "-")
            result.append(.init(id: id.isEmpty ? "comment-\(index)" : id, text: .init(comment.text), author: author(comment.authorName, comment.authorInitials, comment.authorID), created: Self.date(comment.dateTime), anchor: .slide, position: comment.x == 0 && comment.y == 0 ? nil : point(comment.x, comment.y)))
        }
        for thread in native.commentThreads ?? [] {
            func all(_ node: SourceXMLNode) -> [SourceXMLNode] { [node] + node.children.flatMap(all) }
            func find(_ id: String, _ list: [Element]) -> Element? { list.lazy.compactMap { $0.id == id ? $0 : find(id, $0.children) }.first }
            /// スライドにない図形を指すコメントは、スライドのコメントとして読む。
            func anchor() -> SlideComment.Anchor {
                let nodes = thread.anchors.first.map(all) ?? []
                guard let id = nodes.last(where: { ["spMk", "graphicFrameMk", "picMk", "cxnSpMk", "grpSpMk"].contains($0.name) })?.attributes["id"], let element = find(id, elements) else { return .slide }
                if let mark = nodes.first(where: { $0.name == "txMk" }), let start = mark.attributes["cp"].flatMap(Int.init), let length = mark.attributes["len"].flatMap(Int.init), start >= 0, (1..<Int(Int32.max)).contains(length),
                   let range = element.text?.textRange(utf16: start..<start + length) { return .text(range, of: id) }
                return .element(id)
            }
            result.append(.init(id: thread.id, text: text(thread.text), author: author(thread.authorName, thread.authorInitials, thread.authorID), created: Self.date(thread.created), anchor: anchor(),
                position: point(thread.x, thread.y), isResolved: ["resolved", "closed"].contains(thread.status), replies: thread.replies.map { .init(id: $0.id, text: text($0.text), author: author($0.authorName, $0.authorInitials, $0.authorID), created: Self.date($0.created)) }))
        }
        return result
    }
    /// 時差の指定がない日時は、この環境の時刻帯を使わず協定世界時として読む。
    private static func date(_ raw: String?) -> Date? {
        guard let raw, let match = raw.wholeMatch(of: /(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(\.\d+)?(Z|[+-]\d\d:\d\d)?/) else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: Int(match.4), minute: Int(match.5), second: Int(match.6))
        guard let date = calendar.date(from: parts) else { return nil }
        var offset = 0.0
        if let zone = match.8, zone != "Z", let hours = Double(zone.dropFirst().prefix(2)), let minutes = Double(zone.suffix(2)) { offset = (hours * 3600 + minutes * 60) * (zone.first == "-" ? -1 : 1) }
        return date.addingTimeInterval((match.7.flatMap { Double("0" + $0) } ?? 0) - offset)
    }

    // MARK: マスター

    package mutating func layout(_ native: NativeDetails.SlideLayoutPart) throws -> SlideLayout {
        .init(id: native.path, name: native.name, kind: native.layoutType.map(SlideLayout.Kind.init(rawValue:)), elements: try elements(native.elements), background: fill(native.background), showsMasterShapes: native.showsMasterShapes)
    }
    package mutating func master(_ native: NativeDetails.SlideMasterPart, theme: Theme, layouts: [SlideLayout]) throws -> SlideMaster {
        func levels(_ key: String) -> [TextLevelStyle] { self.levels(native.textStyles[key]) }
        return .init(id: native.path, name: native.name, theme: theme, background: fill(native.background), elements: try elements(native.elements), titleStyles: levels("titleStyle"), bodyStyles: levels("bodyStyle"), otherStyles: levels("otherStyle"), layouts: layouts)
    }
    package static func theme(_ native: NativeDetails.ThemePart) -> Theme {
        var colors = ThemeColors()
        for (name, slot) in ThemeColors.slots { if let color = native.colors[name] { colors[keyPath: slot] = color } }
        // テーマの空のフォント名は、指定がないことを表す。
        func font(_ native: Font) -> Font {
            func name(_ value: String?) -> String? { value.flatMap { $0.isEmpty ? nil : $0 } }
            return .init(family: name(native.family), eastAsianFamily: name(native.eastAsianFamily), complexScriptFamily: name(native.complexScriptFamily), supplementalFamilies: native.supplementalFamilies)
        }
        return .init(name: native.name, titleFont: font(native.titleFont), bodyFont: font(native.bodyFont), colors: colors)
    }
}
extension NativeDetails.Element {
    /// 解釈していない内容の、元形式での種類。
    fileprivate var opaqueKind: String { sourceKind ?? nativeFeatures?.first?.name ?? kind.rawValue }
}
