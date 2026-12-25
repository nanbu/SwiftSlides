import Foundation

extension NativeDetails {
    public struct ChartPoint: Sendable, Equatable, Codable {
        public var index: Int
        /// 空・不正な数値も字句のまま保持。欠落pointは配列へ追加しない。
        public var text: String
        public var number: Double? { guard let n = Double(text), n.isFinite else { return nil }; return n }
        public init(index: Int, text: String) { self.index = index; self.text = text }
    }
    public struct ChartData: Sendable, Equatable, Codable {
        public var workbookPoints: [ChartPoint]?
        /// 多段カテゴリの各level。各点のindexを維持し、欠落点を補わない。
        public var levels: [[ChartPoint]]?
        public enum Source: String, Sendable, Codable { case stringCache, numberCache, stringLiteral, numberLiteral, multiLevelStringCache, stringReference, numberReference, multiLevelStringReference }
        public var source: Source
        public var formula: String?
        public var pointCount: Int?
        public var formatCode: String?
        public var points: [ChartPoint]
        public var rawXML: String
        public init(source: Source, formula: String?, pointCount: Int?, formatCode: String?, points: [ChartPoint], rawXML: String) { self.source = source; self.formula = formula; self.pointCount = pointCount; self.formatCode = formatCode; self.points = points; self.rawXML = rawXML }
    }
    public struct ChartSeries: Sendable, Equatable, Codable {
        public var xValues: ChartData?
        public var yValues: ChartData?
        public var bubbleSizes: ChartData?
        /// label・marker・trendline・error bar等の全構造。
        public var properties: SourceXMLNode?
        public var index: Int?
        public var order: Int?
        public var title: String?
        public var titleData: ChartData?
        public var categories: ChartData?
        public var values: ChartData?
        public var fill: Fill?
        public var stroke: Stroke?
        public var isSmoothed: Bool?
        public var marker: SlideCore.Chart.Marker?
        public var labels: SlideCore.Chart.DataLabels?
        /// 点の番号ごとの塗り・線・ずらし。
        public var pointStyles: [Int: SlideCore.Chart.PointStyle]?
        public var trendlines: [SlideCore.Chart.Trendline]?
        /// 両側に同じ大きさを持つ誤差範囲。ほかの形は`properties`にある。
        public var errorBars: SlideCore.Chart.ErrorBars?
        /// 点別書式・ラベル・マーカーなども原本を保持する。
        public var rawXML: String
        public init(index: Int?, order: Int?, title: String?, titleData: ChartData?, categories: ChartData?, values: ChartData?, fill: Fill?, stroke: Stroke?, rawXML: String) { self.index = index; self.order = order; self.title = title; self.titleData = titleData; self.categories = categories; self.values = values; self.fill = fill; self.stroke = stroke; self.rawXML = rawXML }
    }
    public struct ChartGroup: Sendable, Equatable, Codable {
        public var properties: SourceXMLNode?
        public var kind: String
        public var grouping: String?
        public var orientation: String?
        public var series: [ChartSeries]
        public var axisIDs: [String]
        /// 棒の幅に対する間隔、棒の重なり、穴の大きさの割合と、開始角度。
        public var columnGap: Double?
        public var columnOverlap: Double?
        public var holeSize: Double?
        public var startAngle: Double?
        public var labels: SlideCore.Chart.DataLabels?
        public var rawXML: String
        public init(kind: String, grouping: String?, orientation: String?, series: [ChartSeries], axisIDs: [String], rawXML: String) { self.kind = kind; self.grouping = grouping; self.orientation = orientation; self.series = series; self.axisIDs = axisIDs; self.rawXML = rawXML }
    }
    public struct ChartAxis: Sendable, Equatable, Codable {
        public var nativeValues: [String:NativeValue]?
        public var scale: ChartAxisScale?
        public var nativeProperties: [String: String]?
        public var title: String?
        public var titleStyle: SlideCore.TextStyle?
        public var labelStyle: SlideCore.TextStyle?
        public var stroke: Stroke?
        public var scaleType: String?
        public var properties: SourceXMLNode?
        public var kind: String
        public var id: String?
        public var crossAxisID: String?
        public var position: String?
        public var minimum: Double?
        public var maximum: Double?
        public var logarithmicBase: Double?
        public var numberFormat: String?
        public var isDeleted: Bool?
        public var majorGridlines: Stroke?
        public var minorGridlines: Stroke?
        public var rawXML: String
        public init(kind: String, id: String?, crossAxisID: String?, position: String?, minimum: Double?, maximum: Double?, logarithmicBase: Double?, numberFormat: String?, isDeleted: Bool?, rawXML: String) { self.kind = kind; self.id = id; self.crossAxisID = crossAxisID; self.position = position; self.minimum = minimum; self.maximum = maximum; self.logarithmicBase = logarithmicBase; self.numberFormat = numberFormat; self.isDeleted = isDeleted; self.rawXML = rawXML }
    }
    public struct Chart: Sendable, Equatable, Codable {
        public var view3D: ChartView3D?
        public var surfaces: [ChartSurface]?
        public var nativeProperties: [String: String]?
        public var workbook: WorkbookData?
        public var properties: SourceXMLNode?
        public var part: PartReference
        public var groups: [ChartGroup]
        public var axes: [ChartAxis]
        public var title: String?
        public var titleStyle: SlideCore.TextStyle?
        public var textStyle: SlideCore.TextStyle?
        public var legendStyle: SlideCore.TextStyle?
        public var plotFill: SlideCore.Fill?
        public var legendPosition: String?
        public var legendOverlapsPlot: Bool?
        public var blankDisplay: String?
        public var uses1904Dates: Bool?
        public var externalData: PartReference?
        public var rawXML: String
        public init(part: PartReference, groups: [ChartGroup], axes: [ChartAxis], title: String?, legendPosition: String?, externalData: PartReference?, rawXML: String) { self.part = part; self.groups = groups; self.axes = axes; self.title = title; self.legendPosition = legendPosition; self.externalData = externalData; self.rawXML = rawXML }
    }
    /// chartの立体表示指示。角度は度、百分率は倍率。
    public final class ChartView3D: Sendable, Equatable, Codable {
        public let rotationX: Double?, rotationY: Double?, perspective: Double?, depth: Double?, height: Double?
        public let rightAngleAxes: Bool?
        public let source: SourceXMLNode
        public init(rotationX: Double? = nil, rotationY: Double? = nil, perspective: Double? = nil, depth: Double? = nil, height: Double? = nil, rightAngleAxes: Bool? = nil, source: SourceXMLNode) { self.rotationX = rotationX; self.rotationY = rotationY; self.perspective = perspective; self.depth = depth; self.height = height; self.rightAngleAxes = rightAngleAxes; self.source = source }
        public static func == (a: ChartView3D, b: ChartView3D) -> Bool { a === b || (a.rotationX == b.rotationX && a.rotationY == b.rotationY && a.perspective == b.perspective && a.depth == b.depth && a.height == b.height && a.rightAngleAxes == b.rightAngleAxes && a.source == b.source) }
    }
    public final class ChartSurface: Sendable, Equatable, Codable {
        public let kind: String
        public let thickness: Double?
        public let fill: Fill?
        public let stroke: Stroke?
        public let scene3D: Scene3D?
        public let shape3D: Shape3D?
        public let source: SourceXMLNode
        public init(kind: String, thickness: Double? = nil, fill: Fill? = nil, stroke: Stroke? = nil, scene3D: Scene3D? = nil, shape3D: Shape3D? = nil, source: SourceXMLNode) { self.kind = kind; self.thickness = thickness; self.fill = fill; self.stroke = stroke; self.scene3D = scene3D; self.shape3D = shape3D; self.source = source }
        public static func == (a: ChartSurface, b: ChartSurface) -> Bool { a === b || (a.kind == b.kind && a.thickness == b.thickness && a.fill == b.fill && a.stroke == b.stroke && a.scene3D == b.scene3D && a.shape3D == b.shape3D && a.source == b.source) }
    }
    /// 軸の刻み・向き・交点・目盛・時間単位。nilは未指定。
    public final class ChartAxisScale: Sendable, Equatable, Codable {
        public let majorUnit: Double?, minorUnit: Double?, crossesAt: Double?
        public let reversed: Bool?
        public let crosses: String?, majorTickMark: String?, minorTickMark: String?, tickLabelPosition: String?
        public let baseTimeUnit: String?, majorTimeUnit: String?, minorTimeUnit: String?
        public init(majorUnit: Double? = nil, minorUnit: Double? = nil, crossesAt: Double? = nil, reversed: Bool? = nil, crosses: String? = nil, majorTickMark: String? = nil, minorTickMark: String? = nil, tickLabelPosition: String? = nil, baseTimeUnit: String? = nil, majorTimeUnit: String? = nil, minorTimeUnit: String? = nil) { self.majorUnit = majorUnit; self.minorUnit = minorUnit; self.crossesAt = crossesAt; self.reversed = reversed; self.crosses = crosses; self.majorTickMark = majorTickMark; self.minorTickMark = minorTickMark; self.tickLabelPosition = tickLabelPosition; self.baseTimeUnit = baseTimeUnit; self.majorTimeUnit = majorTimeUnit; self.minorTimeUnit = minorTimeUnit }
        public static func == (a: ChartAxisScale, b: ChartAxisScale) -> Bool { a === b || (a.majorUnit == b.majorUnit && a.minorUnit == b.minorUnit && a.crossesAt == b.crossesAt && a.reversed == b.reversed && a.crosses == b.crosses && a.majorTickMark == b.majorTickMark && a.minorTickMark == b.minorTickMark && a.tickLabelPosition == b.tickLabelPosition && a.baseTimeUnit == b.baseTimeUnit && a.majorTimeUnit == b.majorTimeUnit && a.minorTimeUnit == b.minorTimeUnit) }
    }
}
