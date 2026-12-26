import Foundation
import SlideCore

let chartNamespaces = ["http://schemas.openxmlformats.org/drawingml/2006/chart", "http://purl.oclc.org/ooxml/drawingml/chart"]
extension PPTXReader {
    func partReference(_ id: String, rels: [String:Relationship], part: String, expected: String? = nil) throws -> PartReference {
        guard let rel = rels[id], expected == nil || rel.type == expected else { throw SlideError.invalidRelationship(part:part,detail:"型または参照先が不正: \(id)") }
        return .init(relationshipID:id,path:rel.path,externalTarget:rel.isExternal ? rel.target : nil)
    }
    func chart(_ graphic: MarkupNode?, rels: [String:Relationship], part: String) throws -> Chart? {
        guard let node = graphic?.children.first(where:{ chartNamespaces.contains($0.namespace) && $0.name == "chart" }) else { return nil }
        guard let rid = node.rel("id") else { throw SlideError.invalidRelationship(part:part,detail:"chartのrelationshipがありません") }
        let reference = try partReference(rid,rels:rels,part:part,expected:"chart")
        guard let path = reference.path else { warn(part,node,.unsupportedContent,"外部chartを取得しません",feature:"CHT-001"); return .init(part:reference,groups:[],axes:[],title:nil,legendPosition:nil,externalData:nil,rawXML:xml(node)) }
        let root = try tree(path)
        guard chartNamespaces.contains(root.namespace), root.name == "chartSpace" else { throw SlideError.corruptedContainer(detail: "不正なchart: \(path)") }
        let ns = root.namespace
        func child(_ n: MarkupNode?, _ name: String) -> MarkupNode? { n?.child(name,ns:ns) }
        func val(_ n: MarkupNode?, _ name: String) -> String? { child(n,name)?.attr("val") }
        func data(_ container: MarkupNode?) throws -> ChartData? {
            guard let container else { return nil }
            let sources: [String:ChartData.Source] = ["strCache":.stringCache,"numCache":.numberCache,"strLit":.stringLiteral,"numLit":.numberLiteral,"multiLvlStrCache":.multiLevelStringCache]
            let ref = container.children.first { $0.namespace == ns && ["strRef","numRef","multiLvlStrRef"].contains($0.name) }
            let parent = ref ?? container
            guard let cache = parent.children.first(where:{ $0.namespace == ns && sources[$0.name] != nil }), let source = sources[cache.name] else {
                warn(path,container,.unsupportedContent,"chartのキャッシュが欠落または未対応です",feature:"CHT-004")
                guard let ref else { return nil }
                let source: ChartData.Source = ref.name == "numRef" ? .numberReference : ref.name == "multiLvlStrRef" ? .multiLevelStringReference : .stringReference
                return .init(source:source,formula:child(ref,"f")?.text,pointCount:nil,formatCode:nil,points:[],rawXML:xml(container))
            }
            func points(_ node: MarkupNode) throws -> [ChartPoint] {
                var points: [ChartPoint] = [], indices = Set<Int>()
                for point in node.children where point.namespace == ns && point.name == "pt" {
                    try OperationCancellation.check()
                    guard let index = point.attr("idx").flatMap(Int.init), index >= 0, indices.insert(index).inserted, let value = child(point,"v") else { throw SlideError.corruptedContainer(detail: "chartのcache pointが不正または重複しています") }
                    points.append(.init(index:index,text:value.text))
                    if source == .numberCache || source == .numberLiteral, points.last?.number == nil { warn(path,point,.unsupportedContent,"不正なchart数値を字句のまま保持します",feature:"CHT-004") }
                }
                return points
            }
            let values = try points(cache)
            var result = ChartData(source:source,formula:child(ref,"f")?.text,pointCount:val(cache,"ptCount").flatMap(Int.init),formatCode:child(cache,"formatCode")?.text,points:values,rawXML:xml(container))
            if source == .multiLevelStringCache { result.levels = try cache.children.filter { $0.namespace == ns && $0.name == "lvl" }.map(points) }
            if let raw = val(cache,"ptCount") {
                guard let count = Int(raw), count >= 0 else { throw SlideError.corruptedContainer(detail: "chart pointCount不正") }
                if (values + (result.levels ?? []).flatMap { $0 }).contains(where: { $0.index >= count }) { warn(path,cache,.unsupportedContent,"chartのpointCountとindexが不整合です",feature:"CHT-004") }
            }
            return result
        }
        let chartNode = child(root,"chart"), plot = child(chartNode,"plotArea")
        func flag(_ node: MarkupNode?, _ name: String) -> Bool? { child(node,name).map { boolean($0.attr("val")) ?? true } }
        func gridlines(_ axis: MarkupNode, _ name: String) throws -> Stroke? {
            try child(axis,name).map { try stroke(child($0,"spPr")?.child("ln"),part:path) ?? .init(fill:.solid(.theme(.text1))) }
        }
        /// 文字の既定の書式。直接の指定がなければnil。
        func textProperties(_ node: MarkupNode?) -> SlideCore.TextStyle? {
            guard let defaults = child(node,"txPr")?.child("p")?.child("pPr")?.child("defRPr") else { return nil }
            let style = conversion.style(textStyle(defaults,part:path)); return style == .init() ? nil : style
        }
        func titleText(_ node: MarkupNode?) -> String? {
            node.map { title in
                let paragraphs = title.descendants("p"); return paragraphs.isEmpty ? "" : paragraphs.map { $0.descendants("t").map(\.text).joined() }.joined(separator:"\n")
            }
        }
        func titleStyle(_ node: MarkupNode?) -> SlideCore.TextStyle? {
            guard let node else { return nil }
            let paragraph = child(child(node,"tx"),"rich")?.child("p")
            guard let source = paragraph?.child("r")?.child("rPr") ?? paragraph?.child("pPr")?.child("defRPr") else { return textProperties(node) }
            let style = conversion.style(textStyle(source,part:path)); return style == .init() ? nil : style
        }
        func number(_ node: MarkupNode?, _ name: String) throws -> Double? { try finite(val(node,name).map { $0.replacingOccurrences(of:"%",with:"") },part:path,name:name) }
        func pointStyles(_ ser: MarkupNode) throws -> [Int: SlideCore.Chart.PointStyle] {
            var result: [Int: SlideCore.Chart.PointStyle] = [:]
            for point in ser.children where point.namespace == ns && point.name == "dPt" {
                guard let index = val(point,"idx").flatMap(Int.init), index >= 0 else { continue }
                let props = child(point,"spPr")
                let style = try SlideCore.Chart.PointStyle(fill:conversion.fill(fill(props,part:path)),stroke:stroke(props?.child("ln"),part:path),explosion:number(point,"explosion").map { $0 / 100 })
                if style != .init() { result[index] = style }
            }
            return result
        }
        func trendlines(_ ser: MarkupNode) throws -> [SlideCore.Chart.Trendline] {
            try ser.children.filter { $0.namespace == ns && $0.name == "trendline" }.map { node in
                let kind: SlideCore.Chart.Trendline.Kind
                switch val(node,"trendlineType") {
                case "exp": kind = .exponential
                case "log": kind = .logarithmic
                case "power": kind = .power
                case "poly": kind = .polynomial(order:val(node,"order").flatMap(Int.init) ?? 2)
                case "movingAvg": kind = .movingAverage(period:val(node,"period").flatMap(Int.init) ?? 2)
                default: kind = .linear
                }
                return try .init(kind,stroke:stroke(child(node,"spPr")?.child("ln"),part:path),showsEquation:flag(node,"dispEq") ?? false)
            }
        }
        /// 両側に同じ大きさを持つY方向の誤差だけを返す。
        func errorBars(_ ser: MarkupNode) throws -> SlideCore.Chart.ErrorBars? {
            let bars = ser.children.filter { $0.namespace == ns && $0.name == "errBars" }
            guard bars.count == 1, let node = bars.first, val(node,"errDir") != "x", val(node,"errBarType") == "both" else { return nil }
            let value = try number(node,"val"), amount: SlideCore.Chart.ErrorBars.Amount
            switch (val(node,"errValType"),value) {
            case ("fixedVal",let value?): amount = .fixed(value)
            case ("percentage",let value?): amount = .percentage(value / 100)
            case ("stdDev",let value?): amount = .standardDeviation(value)
            case ("stdErr",_): amount = .standardError
            default: return nil
            }
            return try .init(amount,stroke:stroke(child(node,"spPr")?.child("ln"),part:path))
        }
        /// 全体のラベルがある図で、系列だけがラベルを消しているときは、すべてfalseの値で返す。
        func labels(_ container: MarkupNode, group: SlideCore.Chart.DataLabels? = nil) -> SlideCore.Chart.DataLabels? {
            guard let node = child(container,"dLbls") else { return nil }
            guard flag(node,"delete") != true else { return group == nil ? nil : .init(showsValue:false) }
            let positions: [String: SlideCore.Chart.DataLabels.Position] = ["ctr":.center,"inEnd":.insideEnd,"inBase":.insideBase,"outEnd":.outsideEnd,"t":.above,"b":.below,"l":.left,"r":.right,"bestFit":.bestFit]
            var result = SlideCore.Chart.DataLabels(showsValue:flag(node,"showVal") ?? false,showsCategory:flag(node,"showCatName") ?? false,showsSeriesName:flag(node,"showSerName") ?? false,showsPercentage:flag(node,"showPercent") ?? false,position:val(node,"dLblPos").flatMap { positions[$0] },numberFormat:child(node,"numFmt")?.attr("formatCode"))
            result.textStyle = textProperties(node)
            if result.showsValue || result.showsCategory || result.showsSeriesName || result.showsPercentage { return result }
            return group == nil ? nil : .init(showsValue:false)
        }
        func ratio(_ node: MarkupNode, _ name: String) throws -> Double? { try finite(val(node,name).map { $0.replacingOccurrences(of:"%",with:"") },part:path,name:name).map { $0 / 100 } }
        guard chartNode != nil, plot != nil else { throw SlideError.corruptedContainer(detail: "chartのplotAreaがありません") }
        var groups: [ChartGroup] = [], axes: [ChartAxis] = []
        for group in plot?.children ?? [] where group.namespace == ns {
            try OperationCancellation.check()
            if group.name.hasSuffix("Chart") {
                if !["barChart","lineChart","pieChart","areaChart","scatterChart","bubbleChart","doughnutChart","radarChart","stockChart","surfaceChart","bar3DChart","line3DChart","pie3DChart","area3DChart","surface3DChart","ofPieChart"].contains(group.name) { warn(path,group,.unsupportedContent,"このchart種別の表示は未対応です",feature:"CHT-001") }
                if let grouping = val(group,"grouping"), !["clustered","standard"].contains(grouping) { warn(path,group,.uninterpretedFormatting,"積上げ等のgroupingを保持します",feature:"CHT-001") }
                var series: [ChartSeries] = []
                for ser in group.children where ser.namespace == ns && ser.name == "ser" {
                    let tx = child(ser,"tx"), props = child(ser,"spPr")
                    var value = ChartSeries(index:val(ser,"idx").flatMap(Int.init),order:val(ser,"order").flatMap(Int.init),title:child(tx,"v")?.text,
                        titleData:try data(tx.flatMap { child($0,"strRef") == nil ? nil : $0 }),categories:try data(child(ser,"cat")),values:try data(child(ser,"val")),fill:try fill(props,part:path),stroke:try stroke(props?.child("ln"),part:path),rawXML:xml(ser))
                    value.isSmoothed = flag(ser,"smooth"); value.labels = labels(ser,group:labels(group))
                    value.pointStyles = try pointStyles(ser); value.trendlines = try trendlines(ser); value.errorBars = try errorBars(ser)
                    if let marker = child(ser,"marker"), let symbol = val(marker,"symbol").flatMap(SlideCore.Chart.Marker.Symbol.init(rawValue:)) {
                        let props = child(marker,"spPr")
                        value.marker = try .init(symbol,size:finite(val(marker,"size"),part:path,name:"marker size") ?? 5,fill:conversion.fill(fill(props,part:path)),stroke:stroke(props?.child("ln"),part:path))
                    }
                    value.xValues = try data(child(ser,"xVal")); value.yValues = try data(child(ser,"yVal")); value.bubbleSizes = try data(child(ser,"bubbleSize"))
                    if collectsDetails { value.properties = try SourceXMLNode(ser) }; series.append(value)
                }
                var value = ChartGroup(kind:group.name,grouping:val(group,"grouping"),orientation:val(group,"barDir"),series:series,axisIDs:group.children.filter { $0.namespace == ns && $0.name == "axId" }.compactMap { $0.attr("val") },rawXML:xml(group))
                value.columnGap = try ratio(group,"gapWidth"); value.columnOverlap = try ratio(group,"overlap"); value.holeSize = try ratio(group,"holeSize")
                value.startAngle = try finite(val(group,"firstSliceAng"),part:path,name:"firstSliceAng"); value.labels = labels(group)
                if collectsDetails { value.properties = try SourceXMLNode(group) }; groups.append(value)
                warn(path,group,.uninterpretedFormatting,"高度なchart書式・ラベルはXMLで保持します。表示は呼出側で判断してください",feature:"CHT-001")
            } else if ["catAx","valAx","dateAx","serAx"].contains(group.name) {
                let scaling = child(group,"scaling")
                var axis = ChartAxis(kind:group.name,id:val(group,"axId"),crossAxisID:val(group,"crossAx"),position:val(group,"axPos"),minimum:try finite(val(scaling,"min"),part:path,name:"axis min"),maximum:try finite(val(scaling,"max"),part:path,name:"axis max"),logarithmicBase:try finite(val(scaling,"logBase"),part:path,name:"axis logBase"),numberFormat:child(group,"numFmt")?.attr("formatCode"),isDeleted:boolean(val(group,"delete")),rawXML:xml(group))
                if collectsDetails { axis.properties = try SourceXMLNode(group) }
                axis.scale = try .init(majorUnit: finite(val(group,"majorUnit"),part:path,name:"majorUnit"), minorUnit: finite(val(group,"minorUnit"),part:path,name:"minorUnit"), crossesAt: finite(val(group,"crossesAt"),part:path,name:"crossesAt"), reversed: val(scaling,"orientation").map { $0 == "maxMin" }, crosses: val(group,"crosses"), majorTickMark: val(group,"majorTickMark"), minorTickMark: val(group,"minorTickMark"), tickLabelPosition: val(group,"tickLblPos"), baseTimeUnit: val(group,"baseTimeUnit"), majorTimeUnit: val(group,"majorTimeUnit"), minorTimeUnit: val(group,"minorTimeUnit"))
                axis.title = titleText(child(group,"title")); axis.titleStyle = titleStyle(child(group,"title")); axis.labelStyle = textProperties(group); axis.stroke = try stroke(child(group,"spPr")?.child("ln"),part:path)
                axis.majorGridlines = try gridlines(group,"majorGridlines"); axis.minorGridlines = try gridlines(group,"minorGridlines")
                axes.append(axis)
                if val(scaling,"logBase") != nil { warn(path,group,.uninterpretedFormatting,"log軸を保持します。表示の評価は未対応です",feature:"CHT-001") }
            }
        }
        var external: PartReference?
        if let ext = child(root,"externalData"), let id = ext.rel("id") { external = try partReference(id,rels:relationships(from:path),part:path); warn(path,ext,.unsupportedContent,"外部・埋込workbookは再計算しません",feature:"CHT-004") }
        let title = titleText(child(chartNode,"title"))
        var result = Chart(part:reference,groups:groups,axes:axes,title:title,legendPosition:val(child(chartNode,"legend"),"legendPos"),externalData:external,rawXML:xml(root))
        result.legendOverlapsPlot = flag(child(chartNode,"legend"),"overlay"); result.blankDisplay = val(chartNode,"dispBlanksAs"); result.uses1904Dates = flag(root,"date1904")
        result.titleStyle = titleStyle(child(chartNode,"title")); result.textStyle = textProperties(root); result.legendStyle = textProperties(child(chartNode,"legend"))
        result.plotFill = conversion.fill(try fill(child(plot,"spPr"),part:path))
        if let view = child(chartNode, "view3D") {
            func n(_ name: String) throws -> Double? { try finite(val(view, name), part: path, name: name) }
            result.view3D = try .init(rotationX: n("rotX"), rotationY: n("rotY"), perspective: n("perspective"), depth: n("depthPercent").map { $0 / 100 }, height: n("hPercent").map { $0 / 100 }, rightAngleAxes: boolean(val(view,"rAngAx")), source: source(view))
        }
        let surfaces = try ["floor", "sideWall", "backWall"].compactMap { name -> ChartSurface? in
            guard let node = child(chartNode, name) else { return nil }; let props = child(node, "spPr")
            return try .init(kind: name, thickness: finite(val(node, "thickness"), part: path, name: "thickness"), fill: fill(props, part: path), stroke: try stroke(props?.child("ln"), part: path), scene3D: scene3D(props?.child("scene3d"), part: path), shape3D: shape3D(props?.child("sp3d"), part: path), source: source(node))
        }
        result.surfaces = surfaces.isEmpty ? nil : surfaces
        if collectsDetails { result.properties = try SourceXMLNode(root) }
        if let external {
            let bytes: Data?
            if let internalPath = external.path { bytes = try extraParts[internalPath] ?? package.archive.read(internalPath) }
            else { bytes = try options.workbookProvider?(external) }
            if let bytes {
                guard bytes.starts(with: [0x50, 0x4b]) else { warn(path, root, .unsupportedContent, "XLSX以外のworkbookは参照と原本に保持します", feature: "CHT-004"); return result }
                let workbook = try WorkbookDataReader.readXLSX(bytes, limits: options.limits)
                try tableBudget.consume(workbook.sheets.reduce(0) { $0 + $1.cells.count }, limit: options.limits.maxTableCells)
                result.workbook = workbook
                func resolve(_ data: inout ChartData?) throws {
                    guard var value = data, let formula = value.formula else { return }
                    do {
                        let resolved = try workbook.resolve(formula, maxCells: options.limits.maxTableCells)
                        value.workbookPoints = resolved.points
                        let cache = Dictionary(uniqueKeysWithValues: value.points.map { ($0.index, $0.text) })
                        let actual = Dictionary(uniqueKeysWithValues: resolved.points.map { ($0.index, $0.text) })
                        let numeric = [.numberCache, .numberLiteral, .numberReference].contains(value.source)
                        let equal = cache.keys == actual.keys && cache.allSatisfy { key, cached in
                            guard let stored = actual[key] else { return false }
                            if numeric, let a = Double(cached), let b = Double(stored), a.isFinite, b.isFinite { return a == b }; return cached == stored
                        }
                        if !value.points.isEmpty && !equal { warn(path, root, .unsupportedContent, "chart cacheとworkbookの保存済み値が不一致です", feature: "CHT-004") }
                        data = value
                    } catch is CancellationError { throw CancellationError() }
                    catch SlideError.limitExceeded(let message) { throw SlideError.limitExceeded(detail: message) }
                    catch { warn(path, root, .unsupportedContent, "workbook参照を解決できません: \(error)", feature: "CHT-004") }
                }
                for g in result.groups.indices { for s in result.groups[g].series.indices {
                    try resolve(&result.groups[g].series[s].titleData); try resolve(&result.groups[g].series[s].categories); try resolve(&result.groups[g].series[s].values)
                    try resolve(&result.groups[g].series[s].xValues); try resolve(&result.groups[g].series[s].yValues); try resolve(&result.groups[g].series[s].bubbleSizes)
                } }
            }
        }
        return result
    }
}
