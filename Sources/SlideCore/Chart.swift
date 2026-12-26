import Foundation

/// チャート。計算と描画はしない。
public struct Chart: Sendable, Hashable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let column = Self(rawValue: "column")
        public static let bar = Self(rawValue: "bar")
        public static let line = Self(rawValue: "line")
        public static let area = Self(rawValue: "area")
        public static let pie = Self(rawValue: "pie")
        public static let doughnut = Self(rawValue: "doughnut")
        public static let scatter = Self(rawValue: "scatter")
        public static let bubble = Self(rawValue: "bubble")
        public static let radar = Self(rawValue: "radar")
        public static let stock = Self(rawValue: "stock")
        public static let waterfall = Self(rawValue: "waterfall")
        public static let histogram = Self(rawValue: "histogram")
        public static let treemap = Self(rawValue: "treemap")
        public static let sunburst = Self(rawValue: "sunburst")
        public static let funnel = Self(rawValue: "funnel")
        /// 新しく作れる種類か。falseでも、読んだものは元のまま保存できる。
        public var isAuthorable: Bool { Self.authorable.contains(self) }
        private static let authorable: Set<Self> = [.column, .bar, .line, .area, .pie, .doughnut, .scatter, .bubble, .radar, .stock]
    }
    public enum Grouping: String, Sendable, Codable { case clustered, stacked, percentStacked }
    public enum BlankDisplay: String, Sendable, Codable { case gap, zero, connect }

    public var kind: Kind
    public var grouping: Grouping
    public var title: String?
    public var titleStyle: TextStyle?
    public var categories: Categories
    public var series: [Series]
    public var categoryAxis: Axis
    public var valueAxis: Axis
    public var secondaryValueAxis: Axis
    public var legend: Legend?
    public var labels: DataLabels?
    public var plotFill: Fill?
    public var textStyle: TextStyle?
    public var blankDisplay: BlankDisplay
    /// 棒の間隔。棒の幅に対する割合で、0〜5。
    public var columnGap: Double?
    /// 同じ分類の棒の重なり。-1〜1。
    public var columnOverlap: Double?
    public var holeSize: Double?
    public var startAngle: Double?
    /// 外部ブックを参照しているか。参照中のデータ変更は保存時にthrowする。
    public private(set) var isLinkedToExternalWorkbook: Bool

    public init(_ kind: Kind, grouping: Grouping = .clustered, title: String? = nil, categories: Categories = []) {
        self.init(kind, grouping: grouping, title: title, categories: categories, isLinked: false)
        if kind == .doughnut { holeSize = 0.5 }
        if [.column, .bar].contains(kind), grouping != .clustered { columnOverlap = 1 }
    }
    package init(_ kind: Kind, grouping: Grouping, title: String?, categories: Categories, isLinked: Bool) {
        self.kind = kind; self.grouping = grouping; self.title = title; self.categories = categories; isLinkedToExternalWorkbook = isLinked
        titleStyle = nil; series = []; categoryAxis = .init(); valueAxis = .init(); secondaryValueAxis = .init();
        legend = nil; labels = nil; plotFill = nil; textStyle = nil; blankDisplay = .gap; columnGap = nil; columnOverlap = nil; holeSize = nil; startAngle = nil
    }
    public mutating func addSeries(values: [Double?], name: String? = nil, kind: Kind? = nil, axis: AxisGroup = .primary) {
        var item = Series(.values(values), name: name, kind: kind, axis: axis)
        if (kind ?? self.kind) == .stock { item.stroke = Stroke.none }
        series.append(item)
    }
    /// 散布図とバブル。散布図では点だけを描く。線で結ぶときは系列の`stroke`を指定する。
    public mutating func addSeries(points: [DataPoint], name: String? = nil) {
        var item = Series(.points(points), name: name)
        if kind == .scatter { item.stroke = Stroke.none }
        series.append(item)
    }
    /// 外部参照を切り、読み取ったキャッシュを埋込データにする。
    public mutating func embedData() throws {
        guard isLinkedToExternalWorkbook else { return }
        guard series.contains(where: { switch $0.data { case .values(let values): values.contains { $0 != nil }; case .points(let points): !points.isEmpty } }) else { throw SlideError.invalidModel(detail: "チャート: 埋め込む値がありません") }
        isLinkedToExternalWorkbook = false
    }
    /// 系列と分類の件数、種類ごとのデータの形、範囲、有限値を検査する。
    public func validate() throws {
        func fail(_ message: String) -> SlideError { .invalidModel(detail: "チャート: \(message)") }
        func finite(_ values: [Double?]) -> Bool { values.allSatisfy { $0?.isFinite ?? true } }
        let count: Int
        switch categories {
        case .labels(let names): count = names.count
        case .dates(let dates):
            count = dates.count
            guard dates.allSatisfy({ (1...12).contains($0.month) && (1...31).contains($0.day) && (1...9999).contains($0.year) }) else { throw fail("日付が不正です") }
        case .nested(let names):
            count = names.count
            guard Set(names.map(\.count)).count <= 1, names.first?.isEmpty != true else { throw fail("分類の階層の深さがそろっていません") }
        }
        // ExcelとPowerPointの上限。
        guard series.count <= 255 else { throw fail("系列は255までです") }
        guard kind != .pie || series.count <= 1 else { throw fail("円グラフの系列は一つです") }
        for item in series {
            let kind = item.kind ?? kind
            switch item.data {
            case .values(let values):
                guard ![.scatter, .bubble].contains(kind) else { throw fail("散布図とバブルにはpointsを使います") }
                guard finite(values) else { throw fail("数値が有限ではありません") }
                guard count == 0 || values.count <= count else { throw fail("値の数が分類より多くなっています") }
            case .points(let points):
                guard [.scatter, .bubble].contains(kind) else { throw fail("pointsは散布図とバブルに使います") }
                guard points.allSatisfy({ $0.x.isFinite && finite([$0.y, $0.size]) }) else { throw fail("数値が有限ではありません") }
            }
        }
        for axis in [categoryAxis, valueAxis, secondaryValueAxis] {
            guard finite([axis.minimum, axis.maximum, axis.majorUnit, axis.minorUnit, axis.logarithmBase]) else { throw fail("軸の値が有限ではありません") }
            if let low = axis.minimum, let high = axis.maximum, low >= high { throw fail("軸の最小値が最大値以上です") }
            guard axis.majorUnit.map({ $0 > 0 }) ?? true, axis.minorUnit.map({ $0 > 0 }) ?? true else { throw fail("目盛の間隔は正です") }
        }
        guard columnGap.map({ (0...5).contains($0) }) ?? true, columnOverlap.map({ (-1...1).contains($0) }) ?? true, holeSize.map({ (0...1).contains($0) }) ?? true else { throw fail("棒の間隔・重なりが範囲外です") }
    }
}
extension Chart {
    public enum AxisGroup: String, Sendable, Codable { case primary, secondary }
    public struct CalendarDate: Sendable, Hashable, Codable {
        public var year: Int
        public var month: Int
        public var day: Int
        public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }
    }
    public enum Categories: Sendable, Hashable, Codable, ExpressibleByArrayLiteral {
        case labels([String])
        case dates([CalendarDate])
        /// 外側から内側への名前。`[["2026", "上期"], ["2026", "下期"]]`。
        case nested([[String]])
        public init(arrayLiteral elements: String...) { self = .labels(elements) }
    }
    public struct DataPoint: Sendable, Hashable, Codable {
        public var x: Double
        public var y: Double?
        public var size: Double?
        public init(x: Double, y: Double?, size: Double? = nil) { self.x = x; self.y = y; self.size = size }
    }
    public enum SeriesData: Sendable, Hashable, Codable {
        /// nilは欠けた値。0に置き換えない。
        case values([Double?])
        case points([DataPoint])
    }
    public struct Series: Sendable, Hashable, Codable {
        public var name: String?
        public var data: SeriesData
        /// nilは`Chart.kind`と同じ。
        public var kind: Kind?
        public var grouping: Grouping?
        public var axis: AxisGroup
        public var numberFormat: String?
        public var fill: Fill?
        public var stroke: Stroke?
        public var marker: Marker?
        public var isSmoothed: Bool
        public var labels: DataLabels?
        /// 点ごとの書式。キーは0起点の番号。
        public var pointStyles: [Int: PointStyle]
        public var trendlines: [Trendline]
        public var errorBars: ErrorBars?
        public init(_ data: SeriesData, name: String? = nil, kind: Kind? = nil, axis: AxisGroup = .primary) {
            self.data = data; self.name = name; self.kind = kind; self.axis = axis; grouping = nil; numberFormat = nil; fill = nil; stroke = nil; marker = nil
            isSmoothed = false; labels = nil; pointStyles = [:]; trendlines = []; errorBars = nil
        }
    }
    public struct PointStyle: Sendable, Hashable, Codable {
        public var fill: Fill?
        public var stroke: Stroke?
        /// 円グラフで外へずらす割合。
        public var explosion: Double?
        public init(fill: Fill? = nil, stroke: Stroke? = nil, explosion: Double? = nil) { self.fill = fill; self.stroke = stroke; self.explosion = explosion }
    }
    public struct Marker: Sendable, Hashable, Codable {
        public enum Symbol: String, Sendable, Codable { case none, circle, square, diamond, triangle, x, plus, star, dash, dot }
        public var symbol: Symbol
        public var size: Double
        public var fill: Fill?
        public var stroke: Stroke?
        public init(_ symbol: Symbol, size: Double = 5, fill: Fill? = nil, stroke: Stroke? = nil) { self.symbol = symbol; self.size = size; self.fill = fill; self.stroke = stroke }
    }
    public struct Axis: Sendable, Hashable, Codable {
        public enum LabelPosition: String, Sendable, Codable { case nextToAxis, low, high, none }
        public var isVisible: Bool
        public var title: String?
        public var titleStyle: TextStyle?
        public var minimum: Double?
        public var maximum: Double?
        public var majorUnit: Double?
        public var minorUnit: Double?
        public var logarithmBase: Double?
        public var isReversed: Bool
        public var numberFormat: String?
        public var labelPosition: LabelPosition
        public var labelStyle: TextStyle?
        public var stroke: Stroke?
        /// nilは目盛線なし。
        public var majorGridlines: Stroke?
        public var minorGridlines: Stroke?
        public init(title: String? = nil, minimum: Double? = nil, maximum: Double? = nil, majorUnit: Double? = nil, numberFormat: String? = nil, isVisible: Bool = true) {
            self.title = title; self.minimum = minimum; self.maximum = maximum; self.majorUnit = majorUnit; self.numberFormat = numberFormat; self.isVisible = isVisible
            titleStyle = nil; minorUnit = nil; logarithmBase = nil; isReversed = false; labelPosition = .nextToAxis; labelStyle = nil; stroke = nil; majorGridlines = nil; minorGridlines = nil
        }
    }
    public struct Legend: Sendable, Hashable, Codable {
        public enum Position: String, Sendable, Codable { case right, left, top, bottom, topRight }
        public var position: Position
        public var overlapsPlot: Bool
        public var textStyle: TextStyle?
        public init(_ position: Position = .right, overlapsPlot: Bool = false) { self.position = position; self.overlapsPlot = overlapsPlot }
    }
    public struct DataLabels: Sendable, Hashable, Codable {
        public enum Position: String, Sendable, Codable { case center, insideEnd, insideBase, outsideEnd, above, below, left, right, bestFit }
        public var showsValue: Bool
        public var showsCategory: Bool
        public var showsSeriesName: Bool
        public var showsPercentage: Bool
        public var position: Position?
        public var numberFormat: String?
        public var textStyle: TextStyle?
        public init(showsValue: Bool = true, showsCategory: Bool = false, showsSeriesName: Bool = false, showsPercentage: Bool = false, position: Position? = nil, numberFormat: String? = nil) { self.showsValue = showsValue; self.showsCategory = showsCategory; self.showsSeriesName = showsSeriesName; self.showsPercentage = showsPercentage; self.position = position; self.numberFormat = numberFormat }
    }
    public struct Trendline: Sendable, Hashable, Codable {
        public enum Kind: Sendable, Hashable, Codable { case linear, exponential, logarithmic, power, polynomial(order: Int), movingAverage(period: Int) }
        public var kind: Kind
        public var stroke: Stroke?
        public var showsEquation: Bool
        public init(_ kind: Kind, stroke: Stroke? = nil, showsEquation: Bool = false) { self.kind = kind; self.stroke = stroke; self.showsEquation = showsEquation }
    }
    public struct ErrorBars: Sendable, Hashable, Codable {
        public enum Amount: Sendable, Hashable, Codable { case fixed(Double), percentage(Double), standardDeviation(Double), standardError }
        public var amount: Amount
        public var stroke: Stroke?
        public init(_ amount: Amount, stroke: Stroke? = nil) { self.amount = amount; self.stroke = stroke }
    }
}
