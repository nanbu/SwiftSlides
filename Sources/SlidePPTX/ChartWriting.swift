import Foundation
import SlideCore

/// チャートのパーツと埋込ブックを作り、直す。新しいチャートは、空の骨組みを直して作る。
struct ChartEditor {
    private typealias Kind = Chart.Kind
    /// 同じ種類・積み方・軸の系列は、一つのまとまりになる。
    private struct Key: Hashable {
        let kind: Kind, grouping: Chart.Grouping, axis: Chart.AxisGroup
        init(_ series: Chart.Series, in chart: Chart) {
            kind = series.kind ?? chart.kind; axis = series.axis
            grouping = ChartEditor.stackable.contains(kind) ? series.grouping ?? chart.grouping : .clustered
        }
    }
    /// 系列が参照する一つの値の並び。
    private struct Piece { let node: MarkupNode, element: String, values: [WorkbookValue?] }
    private static let stackable: Set<Kind> = [.column, .bar, .line, .area], mixable: Set<Kind> = [.column, .line, .area]
    private static let axisless: Set<Kind> = [.pie, .doughnut, .init(rawValue: "ofPie")], xy: Set<Kind> = [.scatter, .bubble]
    private static let groupNames: [Kind: String] = [.column: "barChart", .bar: "barChart", .line: "lineChart", .area: "areaChart", .pie: "pieChart", .doughnut: "doughnutChart", .scatter: "scatterChart", .bubble: "bubbleChart", .radar: "radarChart", .stock: "stockChart"]
    private static let spaceOrder = ["date1904", "lang", "roundedCorners", "AlternateContent", "style", "clrMapOvr", "pivotSource", "protection", "chart", "spPr", "txPr", "externalData", "printSettings", "userShapes", "extLst"]
    private static let chartOrder = ["title", "autoTitleDeleted", "pivotFmts", "view3D", "floor", "sideWall", "backWall", "plotArea", "legend", "plotVisOnly", "dispBlanksAs", "showDLblsOverMax", "extLst"]
    private static let groupOrder = ["barDir", "ofPieType", "radarStyle", "scatterStyle", "wireframe", "grouping", "varyColors", "ser", "dLbls", "dropLines", "hiLowLines", "upDownBars", "marker", "smooth", "bubble3D", "gapWidth", "gapDepth", "overlap", "splitType", "splitPos", "custSplit", "secondPieSize", "serLines", "shape", "firstSliceAng", "holeSize", "bubbleScale", "showNegBubbles", "sizeRepresents", "bandFmts", "axId", "extLst"]
    private static let seriesOrder = ["idx", "order", "tx", "spPr", "invertIfNegative", "pictureOptions", "marker", "explosion", "dPt", "dLbls", "trendline", "errBars", "cat", "xVal", "val", "yVal", "bubbleSize", "bubble3D", "smooth", "shape", "extLst"]
    private static let pointOrder = ["idx", "invertIfNegative", "marker", "bubble3D", "explosion", "spPr", "pictureOptions", "extLst"]
    private static let labelOrder = ["dLbl", "delete", "numFmt", "spPr", "txPr", "dLblPos", "showLegendKey", "showVal", "showCatName", "showSerName", "showPercent", "showBubbleSize", "separator", "showLeaderLines", "leaderLines", "extLst"]
    private static let axisOrder = ["axId", "scaling", "delete", "axPos", "majorGridlines", "minorGridlines", "title", "numFmt", "majorTickMark", "minorTickMark", "tickLblPos", "spPr", "txPr", "crossAx", "crosses", "crossesAt", "crossBetween", "auto", "lblAlgn", "lblOffset", "baseTimeUnit", "tickLblSkip", "tickMarkSkip", "noMultiLvlLbl", "majorUnit", "majorTimeUnit", "minorUnit", "minorTimeUnit", "dispUnits", "extLst"]
    private static let scalingOrder = ["logBase", "orientation", "max", "min", "extLst"], legendOrder = ["legendPos", "legendEntry", "layout", "overlay", "spPr", "txPr", "extLst"], titleOrder = ["tx", "layout", "overlay", "spPr", "txPr", "extLst"]
    private static let trendlineOrder = ["name", "spPr", "trendlineType", "order", "period", "forward", "backward", "intercept", "dispRSqr", "dispEq", "trendlineLbl", "extLst"], errorOrder = ["errDir", "errBarType", "errValType", "noEndCap", "plus", "minus", "val", "spPr", "extLst"], markerOrder = ["symbol", "size", "spPr", "extLst"]

    let writer: PPTXWriter
    let path: String
    let root: MarkupNode
    let rels: MarkupNode
    let xml: PPTXXML
    let ns: String
    let lose: (String, String, FeatureID) -> Void

    // MARK: 入口

    static func create(_ chart: Chart, for editor: PartEditor, elementID: String) throws -> String {
        try chart.validate()
        guard !chart.series.isEmpty else { throw SlideError.invalidModel(detail: "チャート: 系列がありません") }
        let c = PPTXXML(strict: editor.strict), path = editor.writer.unique("ppt/charts", "xml")
        let plot = c.c("plotArea", nil, [c.c("layout")])
        let root = c.c("chartSpace", nil, [c.c("date1904", "0"), c.c("roundedCorners", "0"), c.c("chart", nil, [c.c("autoTitleDeleted", "1"), plot, c.c("plotVisOnly", "1"), c.c("dispBlanksAs", "gap")])])
        editor.writer.put(path, root.xml, type: "application/vnd.openxmlformats-officedocument.drawingml.chart+xml")
        try ChartEditor(editor, path: path, root: root, elementID: elementID).apply(from: nil, to: chart)
        return try editor.writer.addRelationship(editor.rels, type: "chart", target: "/" + path, strict: editor.strict)
    }
    static func patch(relationship id: String, from old: Chart, to new: Chart, for editor: PartEditor, elementID: String) throws {
        // 読んだグラフがもともと規則に合わないときは、変えた値だけを書くときに検査する。
        if (try? old.validate()) != nil { try new.validate() }
        guard let relationship = editor.rels.children.first(where: { $0.attr("Id") == id }), relationship.attr("TargetMode") != "External", let target = relationship.attr("Target") else { throw SlideError.unsafeEdit(detail: "チャートのパーツがこの文書にありません") }
        let path = try OPCPackage.resolve(target, from: editor.path)
        guard editor.writer.referenceCounts[path, default: 0] <= 1 else { throw SlideError.unsafeEdit(detail: "複数の要素が同じチャートを参照しています") }
        try ChartEditor(editor, path: path, root: editor.writer.parse(path), elementID: elementID).apply(from: old, to: new)
    }
    private init(_ editor: PartEditor, path: String, root: MarkupNode, elementID: String) throws {
        writer = editor.writer; self.path = path; self.root = root; ns = root.namespace; let writer = writer, strict = ns == chartNamespaces[1] || root.namespaces.values.contains(NS.strictA), rels = try writer.relationships(path); self.rels = rels
        let lose: (String, String, FeatureID) -> Void = { writer.warnings.add(.droppedContent, part: path, element: $0, message: $1, feature: $2, slideID: editor.slideID, elementID: elementID) }
        self.lose = lose; xml = PPTXXML(strict: strict, chartNamespace: ns, assetID: { try writer.assetID($0, rels: rels, strict: strict) }, lose: lose)
    }

    // MARK: 木の操作

    private func child(_ node: MarkupNode?, _ name: String) -> MarkupNode? { node?.child(name, ns: ns) }
    private func children(_ node: MarkupNode, _ name: String) -> [MarkupNode] { node.children.filter { $0.namespace == ns && $0.name == name } }
    private func remove(_ names: Set<String>, from node: MarkupNode) { node.content.removeAll { if case .node(let child) = $0 { child.namespace == ns && names.contains(child.name) } else { false } } }
    private func insert(_ made: MarkupNode, in node: MarkupNode, _ order: [String]) {
        let rank = order.firstIndex(of: made.name) ?? order.count
        let index = node.content.firstIndex { item in
            guard case .node(let other) = item, let position = order.firstIndex(of: other.name) else { return false }
            return position > rank
        }
        node.content.insert(.node(made), at: index ?? node.content.count)
    }
    /// 値だけの子要素を書く。nilなら取り除く。
    private func set(_ name: String, _ value: String?, in node: MarkupNode, _ order: [String]) {
        guard let value else { remove([name], from: node); return }
        if let existing = child(node, name) { existing.set("val", value) } else { insert(xml.c(name, value), in: node, order) }
    }
    private func ensure(_ name: String, in node: MarkupNode, _ order: [String]) -> MarkupNode {
        if let existing = child(node, name) { return existing }
        let made = xml.c(name); insert(made, in: node, order); return made
    }
    private func flag(_ value: Bool) -> String { PPTXXML.flag(value) }
    private func number(_ value: Double) throws -> String { try WorkbookValue.number(value) }
    /// 百分率。Strictでは単位を付ける。
    private func percent(_ value: Double, _ range: ClosedRange<Double>, _ name: String) throws -> String { try PPTXXML.scaled(value, 100, range, name) + (ns == chartNamespaces[1] ? "%" : "") }

    // MARK: 書式

    private func patchShape(_ node: MarkupNode, _ order: [String], fill: (Fill?, Fill?) = (nil, nil), stroke: (Stroke?, Stroke?) = (nil, nil)) throws {
        guard fill.0 != fill.1 || stroke.0 != stroke.1 else { return }
        if fill.1 == .group { throw SlideError.invalidModel(detail: "チャートにグループの塗りは使えません") }
        let existing = child(node, "spPr"), properties = existing ?? xml.c("spPr")
        if fill.0 != fill.1 { try xml.patchFill(properties, from: fill.0, to: fill.1, order: PPTXXML.shapeOrder) }
        try xml.patchStroke(in: properties, named: "ln", from: stroke.0, to: stroke.1, order: PPTXXML.shapeOrder)
        if existing == nil { if !properties.isBlank { insert(properties, in: node, order) } } else if properties.isBlank { remove(["spPr"], from: node) }
    }
    private func patchText(_ node: MarkupNode, _ order: [String], from old: TextStyle?, to new: TextStyle?) throws {
        guard old != new else { return }
        guard let new else { remove(["txPr"], from: node); return }
        try ModelValidation.style(new)
        let holder = child(node, "txPr") ?? xml.c("txPr", nil, [xml.a("bodyPr"), xml.a("lstStyle"), xml.a("p", [:], [xml.a("pPr")])])
        let paragraph = holder.child("p") ?? xml.a("p"); if holder.child("p") == nil { holder.content.append(.node(paragraph)) }
        let properties = paragraph.child("pPr") ?? xml.a("pPr"); if paragraph.child("pPr") == nil { paragraph.content.insert(.node(properties), at: 0) }
        let defaults = properties.child("defRPr") ?? xml.a("defRPr"); if properties.child("defRPr") == nil { properties.insert(defaults, order: PPTXXML.paragraphOrder) }
        try xml.patchStyle(defaults, from: old ?? .init(), to: new)
        if child(node, "txPr") == nil { insert(holder, in: node, order) }
    }
    private func patchTitle(_ node: MarkupNode, _ order: [String], from old: (String?, TextStyle?), to new: (String?, TextStyle?)) throws {
        guard old.0 != new.0 || old.1 != new.1 else { return }
        guard let text = new.0 else {
            guard new.1 == nil || new.1 == old.1 else { throw SlideError.invalidModel(detail: "チャート: 書式を指定する題名がありません") }
            remove(["title"], from: node); return
        }
        try ModelValidation.string(text); if let style = new.1 { try ModelValidation.style(style) }
        let title = child(node, "title") ?? xml.c("title", nil, [xml.c("overlay", "0")]); if child(node, "title") == nil { insert(title, in: node, order) }
        let style = new.1 ?? .init(), rich = child(child(title, "tx"), "rich")
        if old.0 != text || rich == nil {
            let first = rich?.child("p"), properties = first?.child("pPr"), run = first?.child("r")?.child("rPr")
            let made = xml.c("rich", nil, [rich?.child("bodyPr") ?? xml.a("bodyPr"), rich?.child("lstStyle") ?? xml.a("lstStyle")])
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                let node = xml.a("p", [:], [properties?.copy() ?? xml.a("pPr", [:], [xml.a("defRPr")])]), value = xml.a("t"); value.content = [.text(String(line))]
                node.content.append(.node(xml.a("r", [:], [run?.copy() ?? xml.a("rPr"), value]))); made.content.append(.node(node))
            }
            remove(["tx"], from: title); insert(xml.c("tx", nil, [made]), in: title, Self.titleOrder)
        }
        // 段落の既定と文字の両方に書く。アプリによって読む場所が違う。
        for target in child(child(title, "tx"), "rich")?.named("p").flatMap({ [$0.child("pPr")?.child("defRPr")] + $0.named("r").map { run in run.child("rPr") ?? { let made = xml.a("rPr"); run.content.insert(.node(made), at: 0); return made }() } }) ?? [] {
            if let target { try xml.patchStyle(target, from: old.1 ?? .init(), to: style) }
        }
    }
    private func patchLabels(_ node: MarkupNode, _ order: [String], from old: Chart.DataLabels?, to new: Chart.DataLabels?, kind: Chart.Kind, grouping: Chart.Grouping) throws {
        guard old != new else { return }
        guard let new else { remove(["dLbls"], from: node); return }
        if let position = new.position, old?.position != position {
            let names: [Chart.DataLabels.Position: String] = [.center: "ctr", .insideEnd: "inEnd", .insideBase: "inBase", .outsideEnd: "outEnd", .above: "t", .below: "b", .left: "l", .right: "r", .bestFit: "bestFit"]
            let allowed: Set<Chart.DataLabels.Position> = switch kind {
            case .column, .bar: grouping == .clustered ? [.center, .insideEnd, .insideBase, .outsideEnd] : [.center, .insideEnd, .insideBase]
            case .line, .scatter, .bubble, .stock: [.above, .below, .left, .right, .center]
            case .pie: [.center, .insideEnd, .outsideEnd, .bestFit]
            default: []
            }
            guard allowed.contains(position) else { throw SlideError.invalidModel(detail: "チャート: \(kind.rawValue)ではラベルの位置\(position.rawValue)を使えません") }
            let labels = ensure("dLbls", in: node, order); remove(["delete"], from: labels); set("dLblPos", names[position], in: labels, Self.labelOrder)
        }
        let labels = ensure("dLbls", in: node, order); remove(["delete"], from: labels)
        if new.position == nil { remove(["dLblPos"], from: labels) }
        if old?.numberFormat != new.numberFormat { try patchFormat(labels, Self.labelOrder, new.numberFormat) }
        try patchText(labels, Self.labelOrder, from: old?.textStyle, to: new.textStyle)
        for (name, value) in [("showLegendKey", nil), ("showVal", new.showsValue), ("showCatName", new.showsCategory), ("showSerName", new.showsSeriesName), ("showPercent", new.showsPercentage), ("showBubbleSize", nil)] as [(String, Bool?)] {
            if let value { set(name, flag(value), in: labels, Self.labelOrder) } else if child(labels, name) == nil { set(name, "0", in: labels, Self.labelOrder) }
        }
    }
    private func patchFormat(_ node: MarkupNode, _ order: [String], _ format: String?) throws {
        remove(["numFmt"], from: node); guard let format else { return }
        try ModelValidation.string(format); let made = xml.c("numFmt"); made.set("formatCode", format); made.set("sourceLinked", "0"); insert(made, in: node, order)
    }

    // MARK: 全体

    private func apply(from old: Chart?, to new: Chart) throws {
        guard let chart = child(root, "chart"), let plot = child(chart, "plotArea") else { throw SlideError.unsafeEdit(detail: "チャートの原本構造がありません") }
        let used = ranges(root.descendants("ser", ns: ns)), nodes = try patchSeries(plot, from: old, to: new)
        try patchData(nodes, used: used, from: old, to: new)
        try patchTitle(chart, Self.chartOrder, from: (old?.title, old?.titleStyle), to: (new.title, new.titleStyle))
        if old?.title != new.title { set("autoTitleDeleted", flag(new.title == nil), in: chart, Self.chartOrder) }
        if old?.legend != new.legend {
            if let legend = new.legend {
                let node = child(chart, "legend") ?? xml.c("legend"); if child(chart, "legend") == nil { insert(node, in: chart, Self.chartOrder) }
                let names: [Chart.Legend.Position: String] = [.right: "r", .left: "l", .top: "t", .bottom: "b", .topRight: "tr"]
                if old?.legend?.position != legend.position { set("legendPos", names[legend.position], in: node, Self.legendOrder); if old != nil { remove(["layout"], from: node) } }
                if old?.legend?.overlapsPlot != legend.overlapsPlot { set("overlay", flag(legend.overlapsPlot), in: node, Self.legendOrder) }
                try patchText(node, Self.legendOrder, from: old?.legend?.textStyle, to: legend.textStyle)
            } else { remove(["legend"], from: chart) }
        }
        try patchShape(plot, ["layout", "axId", "dTable", "spPr", "extLst"], fill: (old?.plotFill, new.plotFill))
        try patchText(root, Self.spaceOrder, from: old?.textStyle, to: new.textStyle)
        if old?.blankDisplay != new.blankDisplay { set("dispBlanksAs", [.gap: "gap", .zero: "zero", .connect: "span"][new.blankDisplay], in: chart, Self.chartOrder) }
        writer.put(path, root.xml); try writer.saveRelationships(path, rels)
    }

    // MARK: 系列のまとまり

    /// 系列を、種類・積み方・軸ごとのまとまりへ置く。返すのは新しい系列の順のノードと、元の系列の番号。
    private func patchSeries(_ plot: MarkupNode, from old: Chart?, to new: Chart) throws -> [(node: MarkupNode, source: Int?)] {
        var groups = plot.children.filter { $0.namespace == ns && $0.name.hasSuffix("Chart") }
        let found = groups.flatMap { group in children(group, "ser").map { (group, $0) } }
        let order = ModelConversion.seriesOrder(found.map { child($0.1, "order")?.attr("val").flatMap(Int.init) }), before = old?.series ?? [], after = new.series
        guard found.count == before.count else { throw SlideError.unsafeEdit(detail: "系列と原本の対応が不明です") }
        let sources = order.map { found[$0] }, oldKeys = old.map { chart in chart.series.map { Key($0, in: chart) } } ?? [], keys = after.map { Key($0, in: new) }
        let map: [Int?] = before.count == after.count && zip(before, after).allSatisfy({ $0.name == $1.name || !after.map(\.name).contains($0.name) }) ? after.indices.map { $0 }
            : alignSequence(before.count, after.count) { i, j in before[i] == after[j] ? 100 : before[i].name == after[j].name ? 60 : 1 }
        let isSame = map == Array(before.indices) && before.count == after.count && oldKeys == keys
        if !isSame { try validateStructure(keys, in: new) }

        var result: [(node: MarkupNode, source: Int?)] = []
        if isSame { result = sources.enumerated().map { ($0.element.1, $0.offset) } }
        else {
            guard !after.isEmpty else { throw SlideError.invalidModel(detail: "チャート: 系列がありません") }
            var homes: [Key: MarkupNode] = [:]
            for (index, key) in oldKeys.enumerated() where homes[key] == nil { homes[key] = sources[index].0 }
            var indices = Set(sources.compactMap { child($0.1, "idx")?.attr("val").flatMap(Int.init) })
            for group in groups { remove(["ser"], from: group) }
            for (position, key) in keys.enumerated() {
                let group: MarkupNode
                if let home = homes[key] { group = home }
                else {
                    guard key.kind.isAuthorable else { throw SlideError.unsafeEdit(detail: "この種類のチャートは作成できません: \(key.kind.rawValue)") }
                    guard child(child(root, "chart"), "view3D") == nil else { throw SlideError.unsafeEdit(detail: "立体のグラフの種類は変更できません") }
                    group = makeGroup(key, in: new); homes[key] = group
                    let last = plot.content.lastIndex { if case .node(let node) = $0 { groups.contains { $0 === node } } else { false } } ?? plot.content.lastIndex { if case .node(let node) = $0 { node.namespace == ns && node.name == "layout" } else { false } }
                    plot.content.insert(.node(group), at: last.map { $0 + 1 } ?? 0); groups.append(group)
                }
                let source = map[position], node: MarkupNode
                if let source { node = sources[source].1; if oldKeys[source].kind != key.kind { convert(node, to: key.kind) } }
                else {
                    var index = position; while !indices.insert(index).inserted { index += 1 }
                    node = xml.c("ser", nil, [xml.c("idx", String(index))]); if [.column, .bar, .bubble].contains(key.kind) { node.content.append(.node(xml.c("invertIfNegative", "0"))) }
                }
                set("order", String(position), in: node, Self.seriesOrder)
                insert(node, in: group, Self.groupOrder); result.append((node, source))
            }
            for group in groups where children(group, "ser").isEmpty { plot.content.removeAll { if case .node(let node) = $0 { node === group } else { false } } }
            groups.removeAll { children($0, "ser").isEmpty }
            // 既定の種類は、最初のまとまりから読む。
            if let first = groups.first(where: { group in keys.contains { $0.kind == new.kind && homes[$0] === group } }), let index = plot.content.firstIndex(where: { if case .node(let node) = $0 { node === groups[0] } else { false } }), first !== groups[0] {
                plot.content.removeAll { if case .node(let node) = $0 { node === first } else { false } }; plot.content.insert(.node(first), at: index)
            }
        }
        let homes = Dictionary(zip(keys, result.map { item in groups.first { children($0, "ser").contains { $0 === item.node } }! }), uniquingKeysWith: { first, _ in first })
        try patchAxes(plot, homes, from: old, to: new, isSame: isSame)
        for (index, item) in result.enumerated() {
            try OperationCancellation.check()
            try patch(item.node, from: item.source.map { before[$0] }, to: after[index], key: keys[index], isConverted: item.source.map { oldKeys[$0].kind != keys[index].kind } ?? false)
        }
        for (key, group) in homes { try patch(group, key: key, from: old.flatMap { oldKeys.contains(key) ? $0 : nil }, to: new) }
        return result
    }
    private func validateStructure(_ keys: [Key], in chart: Chart) throws {
        let kinds = Set(keys.map(\.kind)), secondary = Set(keys.filter { $0.axis == .secondary }.map(\.kind))
        guard kinds.count <= 1 || kinds.isSubset(of: Self.mixable) else { throw SlideError.invalidModel(detail: "チャート: この種類の組合せは作れません") }
        guard secondary.isSubset(of: Self.mixable.union([.bar, .scatter])) else { throw SlideError.invalidModel(detail: "チャート: この種類では副軸を使えません") }
        guard keys.isEmpty || keys.contains(where: { $0.axis == .primary }) else { throw SlideError.invalidModel(detail: "チャート: 主軸の系列がありません") }
        if kinds == [.stock], ![3, 4].contains(keys.count) { throw SlideError.invalidModel(detail: "チャート: 株価には3つか4つの系列が必要です") }
    }
    private func makeGroup(_ key: Key, in chart: Chart) -> MarkupNode {
        let node = xml.c(Self.groupNames[key.kind]!), order = Self.groupOrder
        if Self.stackable.contains(key.kind) {
            if [.column, .bar].contains(key.kind) { set("barDir", key.kind == .bar ? "bar" : "col", in: node, order) }
            set("grouping", key.grouping == .clustered ? [.line, .area].contains(key.kind) ? "standard" : "clustered" : key.grouping.rawValue, in: node, order)
        }
        switch key.kind {
        case .scatter: set("scatterStyle", "lineMarker", in: node, order)
        case .radar: set("radarStyle", "marker", in: node, order)
        case .line: set("marker", "1", in: node, order)
        case .stock:
            insert(xml.c("hiLowLines"), in: node, order)
            if chart.series.count == 4 { insert(xml.c("upDownBars", nil, [xml.c("gapWidth", "150"), xml.c("upBars"), xml.c("downBars")]), in: node, order) }
        default: break
        }
        if key.kind != .stock { set("varyColors", flag(Self.axisless.contains(key.kind)), in: node, order) }
        return node
    }
    /// 新しい種類に置けない要素を取り除く。
    private func convert(_ node: MarkupNode, to kind: Chart.Kind) {
        var allowed: Set<String> = ["idx", "order", "tx", "spPr", "dPt", "dLbls", "cat", "val", "xVal", "yVal", "extLst"]
        switch kind {
        case .column, .bar: allowed.formUnion(["invertIfNegative", "pictureOptions", "trendline", "errBars"])
        case .line, .stock: allowed.formUnion(["marker", "trendline", "errBars", "smooth"])
        case .area: allowed.formUnion(["pictureOptions", "trendline", "errBars"])
        case .pie, .doughnut: allowed.insert("explosion")
        case .scatter: allowed.formUnion(["marker", "trendline", "errBars", "smooth"])
        case .bubble: allowed.formUnion(["invertIfNegative", "trendline", "errBars", "bubbleSize", "bubble3D"])
        case .radar: allowed.insert("marker")
        default: break
        }
        for item in node.children where !allowed.contains(item.name) || item.name == "extLst" {
            if ["extLst", "pictureOptions"].contains(item.name) { lose(item.name, "系列の種類を変えたため、元の系列の追加情報が出力から消えます", "CHT-001") }
            node.content.removeAll { if case .node(let child) = $0 { child === item } else { false } }
        }
        // ラベルの位置は種類ごとに使える値が違う。
        for labels in children(node, "dLbls") { remove(["dLblPos"], from: labels); for label in children(labels, "dLbl") { remove(["dLblPos"], from: label) } }
        if [.column, .bar, .bubble].contains(kind), child(node, "invertIfNegative") == nil { set("invertIfNegative", "0", in: node, Self.seriesOrder) }
    }
    private func patch(_ group: MarkupNode, key: Key, from old: Chart?, to new: Chart) throws {
        let order = Self.groupOrder
        if [.column, .bar].contains(key.kind) {
            if old == nil || old?.columnGap != new.columnGap { set("gapWidth", try new.columnGap.map { try percent($0, 0...5, "棒の間隔") }, in: group, order) }
            if child(group, "overlap") != nil || group.name == "barChart" {
                let overlap = new.columnOverlap ?? (key.grouping == .clustered ? nil : 1)
                if old == nil || old?.columnOverlap != new.columnOverlap { set("overlap", try overlap.map { try percent($0, -1...1, "棒の重なり") }, in: group, order) }
            }
        }
        if key.kind == .doughnut, old == nil || old?.holeSize != new.holeSize { set("holeSize", try new.holeSize.map { try percent($0, 0.01...0.9, "穴の大きさ") }, in: group, order) }
        if [.pie, .doughnut].contains(key.kind), old?.startAngle != new.startAngle { set("firstSliceAng", try new.startAngle.map { try PPTXXML.scaled($0, 1, 0...360, "開始角度") }, in: group, order) }
        try patchLabels(group, order, from: old?.labels, to: new.labels, kind: key.kind, grouping: key.grouping)
    }

    // MARK: 系列

    private func patch(_ node: MarkupNode, from old: Chart.Series?, to new: Chart.Series, key: Key, isConverted: Bool) throws {
        let order = Self.seriesOrder, kind = key.kind
        try patchShape(node, order, fill: (old?.fill, new.fill), stroke: (old?.stroke, new.stroke))
        if old?.marker != new.marker || isConverted {
            guard new.marker == nil || [.line, .scatter, .radar, .stock].contains(kind) else { throw SlideError.invalidModel(detail: "チャート: この種類では点の印を使えません") }
            if let marker = new.marker {
                let holder = ensure("marker", in: node, order), before = isConverted && child(holder, "symbol") == nil ? nil : old?.marker
                if before?.symbol != marker.symbol { set("symbol", marker.symbol.rawValue, in: holder, Self.markerOrder) }
                if before?.size != marker.size { set("size", try PPTXXML.scaled(marker.size, 1, 2...72, "点の印の大きさ"), in: holder, Self.markerOrder) }
                try patchShape(holder, Self.markerOrder, fill: (before?.fill, marker.fill), stroke: (before?.stroke, marker.stroke))
            } else { remove(["marker"], from: node) }
        }
        if old == nil || old?.isSmoothed != new.isSmoothed || isConverted {
            guard !new.isSmoothed || [.line, .scatter, .stock].contains(kind) else { throw SlideError.invalidModel(detail: "チャート: この種類では線を滑らかにできません") }
            set("smooth", [.line, .scatter, .stock].contains(kind) ? flag(new.isSmoothed) : nil, in: node, order)
        }
        for (index, style) in new.pointStyles.sorted(by: { $0.key < $1.key }) where old?.pointStyles[index] != style {
            guard index >= 0, index < new.data.count else { throw SlideError.invalidModel(detail: "チャート: 書式を付ける点がありません") }
            let existing = children(node, "dPt").first { child($0, "idx")?.attr("val") == String(index) }, point = existing ?? xml.c("dPt", nil, [xml.c("idx", String(index))])
            if existing == nil {
                if [.column, .bar, .bubble].contains(kind) { set("invertIfNegative", "0", in: point, Self.pointOrder) }
                if [.column, .bar, .pie, .doughnut, .bubble].contains(kind) { set("bubble3D", "0", in: point, Self.pointOrder) }
                // 点の書式は番号の順に並べる。
                let next = node.content.firstIndex { if case .node(let other) = $0 { other.namespace == ns && other.name == "dPt" && (child(other, "idx")?.attr("val").flatMap(Int.init) ?? 0) > index } else { false } }
                if let next { node.content.insert(.node(point), at: next) } else { insert(point, in: node, order) }
            }
            let before = old?.pointStyles[index]
            if before?.explosion != style.explosion {
                guard style.explosion == nil || [.pie, .doughnut].contains(kind) else { throw SlideError.invalidModel(detail: "チャート: 外へずらす指定は円とドーナツで使えます") }
                set("explosion", try style.explosion.map { try PPTXXML.scaled($0, 100, 0...4, "外へずらす割合") }, in: point, Self.pointOrder)
            }
            try patchShape(point, Self.pointOrder, fill: (before?.fill, style.fill), stroke: (before?.stroke, style.stroke))
        }
        for index in Set(old?.pointStyles.keys.map { $0 } ?? []).subtracting(new.pointStyles.keys) { node.content.removeAll { if case .node(let point) = $0 { point.namespace == ns && point.name == "dPt" && child(point, "idx")?.attr("val") == String(index) } else { false } } }
        try patchLabels(node, order, from: old?.labels, to: new.labels, kind: kind, grouping: key.grouping)
        if old?.trendlines != new.trendlines || isConverted { try patchTrendlines(node, from: isConverted && children(node, "trendline").isEmpty ? [] : old?.trendlines ?? [], to: new.trendlines, key: key) }
        if old?.errorBars != new.errorBars || isConverted { try patchErrorBars(node, from: old?.errorBars, to: new.errorBars, kind: kind) }
    }
    private func patchTrendlines(_ node: MarkupNode, from old: [Chart.Trendline], to new: [Chart.Trendline], key: Key) throws {
        guard new.isEmpty || [.column, .bar, .line, .area, .scatter, .bubble, .stock].contains(key.kind) && key.grouping == .clustered else { throw SlideError.invalidModel(detail: "チャート: この種類では近似曲線を使えません") }
        let nodes = children(node, "trendline"); guard nodes.count == old.count else { throw SlideError.unsafeEdit(detail: "近似曲線と原本の対応が不明です") }
        let map = alignSequence(old.count, new.count) { i, j in old[i] == new[j] ? 100 : old[i].kind == new[j].kind ? 60 : 1 }
        remove(["trendline"], from: node)
        for (index, line) in new.enumerated() {
            let before = map[index].map { old[$0] }, target = map[index].map { nodes[$0] } ?? xml.c("trendline"), order = Self.trendlineOrder
            try patchShape(target, order, stroke: (before?.stroke, line.stroke))
            if before?.kind != line.kind {
                var type = "linear", degree: Int?, period: Int?
                switch line.kind {
                case .linear: break
                case .exponential: type = "exp"
                case .logarithmic: type = "log"
                case .power: type = "power"
                case .polynomial(let n): type = "poly"; degree = n; guard (2...6).contains(n) else { throw SlideError.invalidModel(detail: "チャート: 近似曲線の次数は2〜6です") }
                case .movingAverage(let n): type = "movingAvg"; period = n; guard (2...255).contains(n) else { throw SlideError.invalidModel(detail: "チャート: 移動平均の区間は2〜255です") }
                }
                set("trendlineType", type, in: target, order); set("order", degree.map(String.init), in: target, order); set("period", period.map(String.init), in: target, order)
            }
            if before == nil { set("dispRSqr", "0", in: target, order) }
            if before?.showsEquation != line.showsEquation { set("dispEq", flag(line.showsEquation), in: target, order) }
            insert(target, in: node, Self.seriesOrder)
        }
    }
    private func patchErrorBars(_ node: MarkupNode, from old: Chart.ErrorBars?, to new: Chart.ErrorBars?, kind: Chart.Kind) throws {
        let existing = children(node, "errBars")
        guard let new else { if old != nil { remove(["errBars"], from: node) }; return }
        guard [.column, .bar, .line, .area, .scatter, .bubble, .stock].contains(kind) else { throw SlideError.invalidModel(detail: "チャート: この種類では誤差範囲を使えません") }
        guard old != nil || existing.isEmpty else { throw SlideError.unsafeEdit(detail: "個別に指定された誤差範囲は変更できません") }
        let order = Self.errorOrder, bars = existing.first ?? xml.c("errBars")
        if existing.isEmpty {
            if Self.xy.contains(kind) { set("errDir", "y", in: bars, order) }
            set("errBarType", "both", in: bars, order); set("noEndCap", "0", in: bars, order)
        }
        if old?.amount != new.amount || existing.isEmpty {
            let type: String, value: Double?
            switch new.amount {
            case .fixed(let n): type = "fixedVal"; value = n
            case .percentage(let n): type = "percentage"; value = n * 100
            case .standardDeviation(let n): type = "stdDev"; value = n
            case .standardError: type = "stdErr"; value = nil
            }
            guard value.map({ $0.isFinite && $0 >= 0 }) ?? true else { throw SlideError.invalidModel(detail: "チャート: 誤差の大きさが不正です") }
            set("errValType", type, in: bars, order); set("val", try value.map(number), in: bars, order)
        }
        try patchShape(bars, order, stroke: (existing.isEmpty ? nil : old?.stroke, new.stroke))
        if existing.isEmpty { insert(bars, in: node, Self.seriesOrder) }
    }

    // MARK: 軸

    private func patchAxes(_ plot: MarkupNode, _ homes: [Key: MarkupNode], from old: Chart?, to new: Chart, isSame: Bool) throws {
        let axisNames: Set<String> = ["catAx", "valAx", "dateAx", "serAx"]
        func axes() -> [MarkupNode] { plot.children.filter { $0.namespace == ns && axisNames.contains($0.name) } }
        func id(_ axis: MarkupNode) -> String { child(axis, "axId")?.attr("val") ?? "" }
        func ids(_ group: MarkupNode) -> [String] { children(group, "axId").compactMap { $0.attr("val") } }
        let isXY = homes.keys.contains { Self.xy.contains($0.kind) }, isBar = homes.keys.contains { $0.kind == .bar }
        let categoryName: String = if isXY { "valAx" } else if case .dates = new.categories { "dateAx" } else { "catAx" }
        let changesCategory = switch (old?.categories, new.categories) { case (.dates?, .dates), (.labels?, .labels), (.nested?, .nested), (.labels?, .nested), (.nested?, .labels): false; default: true }
        var used = Set<String>()
        for group in [Chart.AxisGroup.primary, .secondary] {
            let members = homes.filter { $0.key.axis == group }.sorted { $0.key.kind.rawValue < $1.key.kind.rawValue }
            guard !members.isEmpty, !members.allSatisfy({ Self.axisless.contains($0.key.kind) }) else { for (_, node) in members { remove(["axId"], from: node) }; continue }
            let shared = members.map { ids($0.value) }.first { !$0.isEmpty } ?? []
            var pair = shared.compactMap { name in axes().first { id($0) == name } }
            let ordered = axes(); pair.sort { a, b in ordered.firstIndex { $0 === a }! < ordered.firstIndex { $0 === b }! }
            var category = pair.first { $0.name != "valAx" && $0.name != "serAx" } ?? (pair.count > 1 ? pair.first : nil), value = pair.last { $0.name == "valAx" && $0 !== category }
            if !isSame || changesCategory, let existing = category, existing.name != categoryName, categoryName != "catAx" || existing.name != "serAx" {
                // 分類の種類が変わると、軸の種類も変わる。共通の指定は移す。
                let common: Set<String> = ["axId", "scaling", "delete", "axPos", "majorGridlines", "minorGridlines", "title", "numFmt", "majorTickMark", "minorTickMark", "tickLblPos", "spPr", "txPr", "crossAx", "crosses", "crossesAt", "extLst"]
                let made = xml.c(categoryName); made.content = existing.children.filter { common.contains($0.name) }.map(MarkupNode.Content.node)
                if categoryName == "valAx" { insert(xml.c("crossBetween", "midCat"), in: made, Self.axisOrder) } else if categoryName == "dateAx" { insert(xml.c("auto", "1"), in: made, Self.axisOrder) }
                if let index = plot.content.firstIndex(where: { if case .node(let node) = $0 { node === existing } else { false } }) { plot.content[index] = .node(made) }
                category = made
            }
            let isNew = category == nil || value == nil
            if isNew {
                var taken = Set(axes().map(id)); func fresh() -> String { var n = 500_000_001; while !taken.insert(String(n)).inserted { n += 1 }; return String(n) }
                for axis in pair { plot.content.removeAll { if case .node(let node) = $0 { node === axis } else { false } } }
                let a = fresh(), b = fresh(), isSecondary = group == .secondary
                func make(_ name: String, _ id: String, _ other: String, _ position: String, _ extra: [(String, String)]) -> MarkupNode {
                    let node = xml.c(name, nil, [xml.c("axId", id), xml.c("scaling", nil, [xml.c("orientation", "minMax")]), xml.c("delete", "0"), xml.c("axPos", position), xml.c("majorTickMark", "out"), xml.c("minorTickMark", "none"), xml.c("tickLblPos", "nextTo"), xml.c("crossAx", other), xml.c("crosses", "autoZero")])
                    for (name, value) in extra { insert(xml.c(name, value), in: node, Self.axisOrder) }; return node
                }
                let made = make(categoryName, a, b, isBar ? "l" : "b", categoryName == "valAx" ? [("crossBetween", "midCat")] : categoryName == "dateAx" ? [("auto", "1"), ("lblOffset", "100")] : [("auto", "1"), ("lblAlgn", "ctr"), ("lblOffset", "100"), ("noMultiLvlLbl", "0")])
                let measure = make("valAx", b, a, isBar ? isSecondary ? "t" : "b" : isSecondary ? "r" : "l", [("crossBetween", isXY || members.allSatisfy { $0.key.kind == .area } ? "midCat" : "between")])
                if isSecondary { set("delete", "1", in: made, Self.axisOrder); set("crosses", "max", in: measure, Self.axisOrder) }
                let anchor = plot.content.lastIndex { if case .node(let node) = $0 { node.namespace == ns && (axisNames.contains(node.name) || node.name.hasSuffix("Chart") || node.name == "layout") } else { false } }
                plot.content.insert(contentsOf: [.node(made), .node(measure)], at: anchor.map { $0 + 1 } ?? 0)
                category = made; value = measure
            }
            guard let category, let value else { continue }
            used.formUnion([id(category), id(value)]); used.formUnion(pair.map(id))
            for (_, node) in members where Set(ids(node)).isDisjoint(with: [id(category), id(value)]) || ids(node).isEmpty {
                remove(["axId"], from: node); for name in [id(category), id(value)] { insert(xml.c("axId", name), in: node, Self.groupOrder) }
            }
            // 向きが変わったときは、軸の場所も入れ替える。
            if !isSame { let onSide = ["l", "r"].contains(child(category, "axPos")?.attr("val")); if onSide != isBar { set("axPos", isBar ? "l" : "b", in: category, Self.axisOrder); set("axPos", isBar ? group == .secondary ? "t" : "b" : group == .secondary ? "r" : "l", in: value, Self.axisOrder) } }
            let base = isNew ? nil : old
            if group == .primary { try patch(category, from: base?.categoryAxis, to: new.categoryAxis); try patch(value, from: base?.valueAxis, to: new.valueAxis) }
            else { try patch(value, from: base?.secondaryValueAxis, to: new.secondaryValueAxis) }
        }
        if !isSame { plot.content.removeAll { if case .node(let node) = $0 { node.namespace == ns && axisNames.contains(node.name) && !used.contains(id(node)) } else { false } } }
    }
    private func patch(_ node: MarkupNode, from old: Chart.Axis?, to new: Chart.Axis) throws {
        let before = old ?? .init(), order = Self.axisOrder
        guard before != new else { return }
        if before.isVisible != new.isVisible { set("delete", flag(!new.isVisible), in: node, order) }
        if (before.minimum, before.maximum, before.logarithmBase) != (new.minimum, new.maximum, new.logarithmBase) || before.isReversed != new.isReversed {
            guard node.name == "valAx" || node.name == "dateAx" || new.minimum == nil && new.maximum == nil && new.logarithmBase == nil else { throw SlideError.invalidModel(detail: "チャート: 文字の分類軸には範囲と対数を指定できません") }
            guard new.logarithmBase.map({ (2...1000).contains($0) }) ?? true else { throw SlideError.invalidModel(detail: "チャート: 対数の底は2〜1000です") }
            let scaling = ensure("scaling", in: node, order)
            for (name, a, b) in [("logBase", before.logarithmBase, new.logarithmBase), ("max", before.maximum, new.maximum), ("min", before.minimum, new.minimum)] where a != b { set(name, try b.map(number), in: scaling, Self.scalingOrder) }
            if before.isReversed != new.isReversed { set("orientation", new.isReversed ? "maxMin" : "minMax", in: scaling, Self.scalingOrder) }
        }
        for (name, a, b) in [("majorUnit", before.majorUnit, new.majorUnit), ("minorUnit", before.minorUnit, new.minorUnit)] where a != b {
            guard node.name != "catAx" || b == nil else { throw SlideError.invalidModel(detail: "チャート: 文字の分類軸には目盛の間隔を指定できません") }
            set(name, try b.map(number), in: node, order)
        }
        try patchTitle(node, order, from: (before.title, before.titleStyle), to: (new.title, new.titleStyle))
        if before.numberFormat != new.numberFormat { try patchFormat(node, order, new.numberFormat) }
        if before.labelPosition != new.labelPosition { set("tickLblPos", new.labelPosition == .nextToAxis ? "nextTo" : new.labelPosition.rawValue, in: node, order) }
        try patchShape(node, order, stroke: (before.stroke, new.stroke)); try patchText(node, order, from: before.labelStyle, to: new.labelStyle)
        for (name, a, b) in [("majorGridlines", before.majorGridlines, new.majorGridlines), ("minorGridlines", before.minorGridlines, new.minorGridlines)] where a != b {
            if let b { let line = ensure(name, in: node, order); try patchShape(line, ["spPr"], stroke: (child(line, "spPr") == nil ? nil : a, b)) } else { remove([name], from: node) }
        }
    }

    // MARK: データ

    private func categoryValues(_ categories: Chart.Categories, uses1904: Bool) throws -> [[WorkbookValue?]] {
        switch categories {
        case .labels(let names): return names.isEmpty ? [] : [names.map { .text($0) }]
        case .dates(let dates): return dates.isEmpty ? [] : [try dates.map { .date(try ModelConversion.serial($0, uses1904: uses1904)) }]
        case .nested(let names):
            let depth = names.first?.count ?? 0
            // 外側の段は、名前が変わる位置だけに書く。
            return (0..<depth).map { level in names.indices.map { row in level == depth - 1 || row == 0 || names[row][...level] != names[row - 1][...level] ? .text(names[row][level]) : nil } }
        }
    }
    private func values(_ data: Chart.SeriesData, kind: Chart.Kind, isOriginal: Bool = false) throws -> [(String, [WorkbookValue?])] {
        switch data {
        case .values(let values): return [("val", values.map { $0.map(WorkbookValue.number) })]
        case .points(let points):
            let base: [(String, [WorkbookValue?])] = [("xVal", points.map { .number($0.x) }), ("yVal", points.map { $0.y.map(WorkbookValue.number) })]
            guard kind == .bubble else { return base }
            guard isOriginal || points.allSatisfy({ $0.y == nil || $0.size != nil }) else { throw SlideError.invalidModel(detail: "チャート: バブルの点には大きさが必要です") }
            return base + [("bubbleSize", points.map { $0.size.map(WorkbookValue.number) })]
        }
    }
    private func patchData(_ nodes: [(node: MarkupNode, source: Int?)], used: Set<WorkbookRange>, from old: Chart?, to new: Chart) throws {
        for (index, item) in nodes.enumerated() where item.source.flatMap({ old?.series[$0].numberFormat }) != new.series[index].numberFormat {
            for name in ["val", "yVal"] { if let cache = child(item.node, name)?.children.first?.child("numCache", ns: ns) ?? child(child(item.node, name), "numLit") { setFormat(cache, new.series[index].numberFormat) } }
        }
        let isAligned = old.map { $0.series.count == new.series.count } == true && nodes.enumerated().allSatisfy { $0.offset == $0.element.source }
        let hasSameKinds = old.map { old in zip(old.series, new.series).allSatisfy { ($0.kind ?? old.kind) == ($1.kind ?? new.kind) || !Self.xy.contains($0.kind ?? old.kind) && !Self.xy.contains($1.kind ?? new.kind) } } ?? false
        if let old, isAligned, hasSameKinds, old.categories == new.categories, old.isLinkedToExternalWorkbook == new.isLinkedToExternalWorkbook, zip(old.series, new.series).allSatisfy({ $0.name == $1.name && $0.data == $1.data }) { return }
        guard !new.isLinkedToExternalWorkbook else { throw SlideError.unsafeEdit(detail: "外部ブックを参照するチャートのデータは変更できません。embedData()で値を埋め込んでください") }
        if let old, isAligned, hasSameKinds, old.isLinkedToExternalWorkbook == new.isLinkedToExternalWorkbook, try patchInPlace(nodes.map(\.node), from: old, to: new) { return }
        try rebuild(nodes.map(\.node), used: used, from: old, to: new)
    }
    private func setFormat(_ cache: MarkupNode, _ format: String?) {
        remove(["formatCode"], from: cache); guard let format else { return }
        let node = xml.c("formatCode"); node.content = [.text(format)]; cache.content.insert(.node(node), at: 0)
    }
    /// 参照の要素（`strRef`など）、またはリテラルの要素。
    private func reference(_ holder: MarkupNode?) -> MarkupNode? { holder?.children.first { $0.namespace == ns && ["strRef", "numRef", "multiLvlStrRef", "strLit", "numLit", "v"].contains($0.name) } }
    private func formula(_ holder: MarkupNode?) -> String? { child(reference(holder), "f")?.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func ranges(_ nodes: [MarkupNode]) -> Set<WorkbookRange> { Set(nodes.flatMap { node in ["tx", "cat", "val", "xVal", "yVal", "bubbleSize"].compactMap { formula(child(node, $0)).flatMap(WorkbookRange.init) } }) }
    private func workbookPath() throws -> String? {
        guard let id = child(root, "externalData")?.rel("id"), let node = rels.children.first(where: { $0.attr("Id") == id }), node.attr("TargetMode") != "External", let target = node.attr("Target") else { return nil }
        return try OPCPackage.resolve(target, from: path)
    }
    private func openWorkbook() throws -> (path: String, editor: WorkbookEditor)? {
        guard let path = try workbookPath(), writer.parts[path] != nil, let editor = try WorkbookEditor(writer.bytes(path), limits: writer.presentation.storage?.limits ?? .init()) else { return nil }
        return (path, editor)
    }
    /// 数の変わらない変更を、参照先のセルとキャッシュへ書く。できなければ、何も変えずにfalseを返す。
    private func patchInPlace(_ nodes: [MarkupNode], from old: Chart, to new: Chart) throws -> Bool {
        let uses1904 = child(root, "date1904").map { $0.attr("val") != "0" && $0.attr("val") != "false" } ?? false
        var pieces: [Piece] = []
        for (index, node) in nodes.enumerated() {
            let before = old.series[index], after = new.series[index], kind = after.kind ?? new.kind
            if before.name != after.name { guard let name = after.name, child(node, "tx") != nil else { return false }; pieces.append(.init(node: node, element: "tx", values: [.text(name)])) }
            if old.categories != new.categories {
                let previous = try categoryValues(old.categories, uses1904: uses1904), next = try categoryValues(new.categories, uses1904: uses1904)
                guard previous.count == 1, next.count == 1, previous[0].count == next[0].count, child(node, "cat") != nil else { return false }
                pieces.append(.init(node: node, element: "cat", values: next[0]))
            }
            guard before.data != after.data else { continue }
            for ((element, a), (_, b)) in zip(try values(before.data, kind: kind, isOriginal: true), try values(after.data, kind: kind)) where a != b { guard child(node, element) != nil else { return false }; pieces.append(.init(node: node, element: element, values: b)) }
        }
        var edits: [(WorkbookRange, [WorkbookValue?])] = []
        for piece in pieces {
            guard let formula = formula(child(piece.node, piece.element)) else { continue }
            guard let range = WorkbookRange(formula), range.count == piece.values.count, range.firstRow == range.lastRow || range.firstColumn == range.lastColumn else { return false }
            if let existing = edits.first(where: { $0.0 == range }) { guard existing.1 == piece.values else { return false } } else { edits.append((range, piece.values)) }
        }
        // 重なる範囲へ違う値を書くと、どちらかの系列と食い違う。
        let cells = edits.flatMap { range, _ in range.addresses.map { range.sheet.lowercased() + "!" + $0 } }
        guard Set(cells).count == cells.count else { return false }
        if !edits.isEmpty {
            guard let (path, workbook) = try openWorkbook(), writer.referenceCounts[path, default: 0] <= 1, try workbook.isPlain(ranges(nodes)) else { return false }
            for (range, values) in edits { guard try workbook.set(values, in: range) else { return false } }
            writer.parts[path] = try workbook.data(); writer.unchanged.remove(path)
        }
        for piece in pieces { try setCache(child(piece.node, piece.element)!, piece.element, piece.values) }
        return true
    }
    /// 参照を残し、キャッシュの値だけを直す。
    private func setCache(_ holder: MarkupNode, _ element: String, _ values: [WorkbookValue?]) throws {
        if element == "tx", child(holder, "strRef") == nil { try write(holder, element, values, formula: nil, format: nil); return }
        let isNumeric = values.contains { if case .text? = $0 { false } else { $0 != nil } } || element != "cat" && element != "tx"
        guard let reference = reference(holder), let cache = reference.name.hasSuffix("Lit") ? reference : reference.children.first(where: { $0.namespace == ns && $0.name.hasSuffix("Cache") }), cache.name.hasPrefix("num") == isNumeric else {
            try write(holder, element, values, formula: formula(holder), format: nil); return
        }
        let points = Dictionary(children(cache, "pt").compactMap { point in point.attr("idx").map { ($0, point) } }, uniquingKeysWith: { first, _ in first })
        remove(["pt", "ptCount"], from: cache); insertPoints(cache, try values.map { try $0?.lexical() }, points)
    }
    private func insertPoints(_ cache: MarkupNode, _ values: [String?], _ existing: [String: MarkupNode] = [:]) {
        let end = cache.content.firstIndex { if case .node(let node) = $0 { node.name == "extLst" } else { false } } ?? cache.content.count
        var made = [MarkupNode.Content.node(xml.c("ptCount", String(values.count)))]
        for (index, value) in values.enumerated() {
            guard let value else { continue }
            let point = existing[String(index)] ?? xml.c("pt"), text = xml.c("v"); point.set("idx", String(index)); text.content = [.text(value)]
            point.content = [.node(text)]; made.append(.node(point))
        }
        cache.content.insert(contentsOf: made, at: end)
    }
    /// 参照とキャッシュを新しく書く。
    private func write(_ holder: MarkupNode, _ element: String, _ values: [WorkbookValue?], formula: String?, format: String?) throws {
        for value in values { if case .text(let text)? = value { try ModelValidation.string(text) } }
        let source = xml.c("f"); source.content = [.text(formula ?? "")]
        if element == "tx" {
            let text = try (values.first ?? nil)?.lexical() ?? ""
            guard formula != nil else { let node = xml.c("v"); node.content = [.text(text)]; holder.content = [.node(node)]; return }
            let cache = xml.c("strCache"); insertPoints(cache, [text]); holder.content = [.node(xml.c("strRef", nil, [source, cache]))]; return
        }
        let isNumeric = element != "cat" || values.contains { if case .date? = $0 { true } else { false } }
        let cache = xml.c(isNumeric ? formula == nil ? "numLit" : "numCache" : formula == nil ? "strLit" : "strCache")
        insertPoints(cache, try values.map { try $0?.lexical() }); if isNumeric { setFormat(cache, format) }
        holder.content = [.node(formula == nil ? cache : xml.c(isNumeric ? "numRef" : "strRef", nil, [source, cache]))]
    }
    /// 埋込ブックを作り直し、すべての系列の参照を付け替える。
    private func rebuild(_ nodes: [MarkupNode], used: Set<WorkbookRange>, from old: Chart?, to new: Chart) throws {
        if old != nil {
            if let (_, workbook) = try openWorkbook() {
                if try workbook.hasOtherContent(than: used) { lose("externalData", "チャートが使っていないセルや式などが、埋込ブックから消えます", "CHT-005") }
                else { writer.warning(path, "externalData", "埋込ブックを作り直しました。セルの書式は標準に戻ります", feature: "CHT-005") }
            } else if try workbookPath() != nil { lose("externalData", "読み取れない埋込ブックを、新しいブックに置き換えます", "CHT-005") }
        }
        var book = WorkbookBuilder(), column = 1
        let categories = try categoryValues(new.categories, uses1904: false), isXY = new.series.contains { Self.xy.contains($0.kind ?? new.kind) }
        let last = categories.map(\.count).max() ?? 0, depth = max(categories.count, 1)
        for (index, level) in categories.enumerated() where !isXY { _ = book.place(level, row: 2, column: index + 1) }
        if !isXY { column = depth + 1 }
        for (index, node) in nodes.enumerated() {
            try OperationCancellation.check()
            let series = new.series[index], kind = series.kind ?? new.kind, data = try values(series.data, kind: kind)
            if let name = series.name {
                let holder = child(node, "tx") ?? xml.c("tx"); if child(node, "tx") == nil { insert(holder, in: node, Self.seriesOrder) }
                try write(holder, "tx", [.text(name)], formula: book.place([.text(name)], row: 1, column: isXY ? column + 1 : column), format: nil)
            } else { remove(["tx"], from: node) }
            for name in ["cat", "val", "xVal", "yVal", "bubbleSize"] where name == "cat" ? isXY || categories.isEmpty : !data.contains(where: { $0.0 == name }) { remove([name], from: node) }
            if !isXY, !categories.isEmpty {
                let holder = ensure("cat", in: node, Self.seriesOrder), range = WorkbookRange(sheet: WorkbookBuilder.sheet, firstRow: 2, firstColumn: 1, lastRow: last + 1, lastColumn: categories.count).formula
                if case .nested = new.categories {
                    let source = xml.c("f"); source.content = [.text(range)]
                    // キャッシュは内側の段から並べる。
                    let cache = xml.c("multiLvlStrCache", nil, [xml.c("ptCount", String(last))])
                    for level in categories.reversed() { let node = xml.c("lvl"); insertPoints(node, try level.map { try $0?.lexical() }); remove(["ptCount"], from: node); cache.content.append(.node(node)) }
                    holder.content = [.node(xml.c("multiLvlStrRef", nil, [source, cache]))]
                } else { try write(holder, "cat", categories[0], formula: range, format: "yyyy\\-mm\\-dd") }
            }
            for (name, values) in data {
                try write(ensure(name, in: node, Self.seriesOrder), name, values, formula: book.place(values, row: 2, column: column), format: name == "val" || name == "yVal" ? series.numberFormat : nil); column += 1
            }
        }
        if let flag = child(root, "date1904") { flag.set("val", "0") }
        let target = writer.unique("ppt/embeddings", "xlsx")
        writer.parts[target] = try book.data(); writer.overrides[target] = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        if let previous = try workbookPath() {
            writer.removeRelationships(path, rels, to: [previous]); if writer.referenceCounts[previous, default: 0] <= 1 { writer.removePart(previous) }
        } else if let id = child(root, "externalData")?.rel("id") { rels.content.removeAll { if case .node(let node) = $0 { node.attr("Id") == id } else { false } } }
        remove(["externalData"], from: root)
        let data = xml.c("externalData", nil, [xml.c("autoUpdate", "0")]); data.setRel("id", try writer.addRelationship(rels, type: "package", target: "/" + target, strict: xml.strict), strict: xml.strict)
        insert(data, in: root, Self.spaceOrder)
    }
}
extension Chart.SeriesData { fileprivate var count: Int { switch self { case .values(let values): values.count; case .points(let points): points.count } } }
