import Foundation

/// チャート。計算と描画はしない。
public struct Chart: Sendable, Hashable, Codable {
    /// チャートの種類。`rawValue`は、この型で決めた名前。
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 縦棒。
        public static let column = Self(rawValue: "column")
        /// 横棒。
        public static let bar = Self(rawValue: "bar")
        /// 折れ線。
        public static let line = Self(rawValue: "line")
        /// 面。
        public static let area = Self(rawValue: "area")
        /// 円。
        public static let pie = Self(rawValue: "pie")
        /// ドーナツ。
        public static let doughnut = Self(rawValue: "doughnut")
        /// 散布図。
        public static let scatter = Self(rawValue: "scatter")
        /// バブル。
        public static let bubble = Self(rawValue: "bubble")
        /// レーダー。
        public static let radar = Self(rawValue: "radar")
        /// 株価。
        public static let stock = Self(rawValue: "stock")
        /// ウォーターフォール。
        public static let waterfall = Self(rawValue: "waterfall")
        /// ヒストグラム。
        public static let histogram = Self(rawValue: "histogram")
        /// ツリーマップ。
        public static let treemap = Self(rawValue: "treemap")
        /// サンバースト。
        public static let sunburst = Self(rawValue: "sunburst")
        /// じょうご。
        public static let funnel = Self(rawValue: "funnel")
        /// 新しく作れる種類か。falseでも、読んだものは元のまま保存できる。
        public var isAuthorable: Bool { Self.authorable.contains(self) }
        private static let authorable: Set<Self> = [.column, .bar, .line, .area, .pie, .doughnut, .scatter, .bubble, .radar, .stock]
    }
    /// 同じ分類の系列の並べ方。
    public enum Grouping: String, Sendable, Codable { case clustered, stacked, percentStacked }
    /// 値がない点の表し方。
    public enum BlankDisplay: String, Sendable, Codable { case gap, zero, connect }

    /// チャートの種類。系列ごとに変えるには`Series.kind`を使う。
    public var kind: Kind
    /// 系列の並べ方。系列ごとに変えるには`Series.grouping`を使う。
    public var grouping: Grouping
    /// 題名。nilは題名なし。
    public var title: String?
    /// 題名の書式。
    public var titleStyle: TextStyle?
    /// 横に並ぶ分類。散布図とバブルでは使わない。
    public var categories: Categories
    /// 系列。配列の順に並ぶ。
    public var series: [Series]
    /// 分類の軸。散布図とバブルでは横の数値軸。
    public var categoryAxis: Axis
    /// 主の数値軸。
    public var valueAxis: Axis
    /// 第2の数値軸。`Series.axis`が`.secondary`の系列が使う。
    public var secondaryValueAxis: Axis
    /// 凡例。nilは凡例なし。
    public var legend: Legend?
    /// 全系列に共通のデータラベル。nilは指定なし。
    public var labels: DataLabels?
    /// 描画領域の塗り。
    public var plotFill: Fill?
    /// チャート全体の文字の既定の書式。
    public var textStyle: TextStyle?
    /// 値がない点の表し方。
    public var blankDisplay: BlankDisplay
    /// 棒の間隔。棒の幅に対する割合で、0〜5。
    public var columnGap: Double?
    /// 同じ分類の棒の重なり。-1〜1。
    public var columnOverlap: Double?
    /// ドーナツの穴の大きさの割合。0〜1で、PPTXには0.01〜0.9を保存できる。
    public var holeSize: Double?
    /// 円とドーナツの最初の項目が始まる角度。真上から時計回りの度で、0〜360。
    public var startAngle: Double?
    /// 外部ブックを参照しているか。参照中のデータ変更は保存時にthrowする。
    public private(set) var isLinkedToExternalWorkbook: Bool

    /// 系列のないチャートを作る。系列は`addSeries`で加える。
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
    /// 分類ごとの値を持つ系列を加える。nilは欠けた値。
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
    /// 系列が使う数値軸。
    public enum AxisGroup: String, Sendable, Codable { case primary, secondary }
    /// 分類に使う日付。時刻と時差は持たない。
    public struct CalendarDate: Sendable, Hashable, Codable {
        /// 西暦の年。
        public var year: Int
        /// 月。1〜12。
        public var month: Int
        /// 日。1〜31。
        public var day: Int
        public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }
    }
    /// 分類の名前、日付、または入れ子の名前。
    public enum Categories: Sendable, Hashable, Codable, ExpressibleByArrayLiteral {
        case labels([String])
        case dates([CalendarDate])
        /// 外側から内側への名前。`[["2026", "上期"], ["2026", "下期"]]`。
        case nested([[String]])
        public init(arrayLiteral elements: String...) { self = .labels(elements) }
    }
    /// 散布図とバブルの一点。
    public struct DataPoint: Sendable, Hashable, Codable {
        /// 横の値。
        public var x: Double
        /// 縦の値。nilは欠けた値。
        public var y: Double?
        /// バブルの大きさ。散布図ではnil。
        public var size: Double?
        public init(x: Double, y: Double?, size: Double? = nil) { self.x = x; self.y = y; self.size = size }
    }
    /// 系列のデータ。
    public enum SeriesData: Sendable, Hashable, Codable {
        /// nilは欠けた値。0に置き換えない。
        case values([Double?])
        case points([DataPoint])
    }
    /// 一つの系列。
    public struct Series: Sendable, Hashable, Codable {
        /// 凡例に出る名前。
        public var name: String?
        /// 値、または点。
        public var data: SeriesData
        /// nilは`Chart.kind`と同じ。
        public var kind: Kind?
        /// この系列の並べ方。nilは`Chart.grouping`と同じ。
        public var grouping: Grouping?
        /// 使う数値軸。
        public var axis: AxisGroup
        /// 値の表示形式。`#,##0`のような表計算の書式。
        public var numberFormat: String?
        /// 塗り。nilはテーマの色。
        public var fill: Fill?
        /// 線。nilは種類ごとの既定。
        public var stroke: Stroke?
        /// 点の印。折れ線・散布図・レーダー・株価で使える。
        public var marker: Marker?
        /// 線をなめらかな曲線にするか。折れ線・散布図・株価で使える。
        public var isSmoothed: Bool
        /// この系列のデータラベル。nilは`Chart.labels`と同じ。
        public var labels: DataLabels?
        /// 点ごとの書式。キーは0起点の番号。
        public var pointStyles: [Int: PointStyle]
        /// 近似曲線。
        public var trendlines: [Trendline]
        /// 誤差範囲。
        public var errorBars: ErrorBars?
        /// データから系列を作る。書式は後から設定する。
        public init(_ data: SeriesData, name: String? = nil, kind: Kind? = nil, axis: AxisGroup = .primary) {
            self.data = data; self.name = name; self.kind = kind; self.axis = axis; grouping = nil; numberFormat = nil; fill = nil; stroke = nil; marker = nil
            isSmoothed = false; labels = nil; pointStyles = [:]; trendlines = []; errorBars = nil
        }
    }
    /// 一つの点だけに付ける書式。
    public struct PointStyle: Sendable, Hashable, Codable {
        /// 塗り。nilは系列と同じ。
        public var fill: Fill?
        /// 線。nilは系列と同じ。
        public var stroke: Stroke?
        /// 円グラフで外へずらす割合。
        public var explosion: Double?
        public init(fill: Fill? = nil, stroke: Stroke? = nil, explosion: Double? = nil) { self.fill = fill; self.stroke = stroke; self.explosion = explosion }
    }
    /// 点の印。
    public struct Marker: Sendable, Hashable, Codable {
        /// 印の形。
        public enum Symbol: String, Sendable, Codable { case none, circle, square, diamond, triangle, x, plus, star, dash, dot }
        /// 印の形。
        public var symbol: Symbol
        /// 印の大きさ（pt）。PPTXには2〜72を保存できる。
        public var size: Double
        /// 印の塗り。
        public var fill: Fill?
        /// 印の輪郭。
        public var stroke: Stroke?
        /// 形を指定して印を作る。
        public init(_ symbol: Symbol, size: Double = 5, fill: Fill? = nil, stroke: Stroke? = nil) { self.symbol = symbol; self.size = size; self.fill = fill; self.stroke = stroke }
    }
    /// 軸。数値の指定がnilなら、表示するアプリが自動で決める。
    public struct Axis: Sendable, Hashable, Codable {
        /// 目盛の文字を置く場所。
        public enum LabelPosition: String, Sendable, Codable { case nextToAxis, low, high, none }
        /// 軸を表示するか。
        public var isVisible: Bool
        /// 軸の題名。nilは題名なし。
        public var title: String?
        /// 題名の書式。
        public var titleStyle: TextStyle?
        /// 最小値。nilは自動。
        public var minimum: Double?
        /// 最大値。nilは自動。
        public var maximum: Double?
        /// 主な目盛の間隔。正の値で、nilは自動。
        public var majorUnit: Double?
        /// 補助の目盛の間隔。正の値で、nilは自動。
        public var minorUnit: Double?
        /// 対数目盛の底。PPTXには2〜1000を保存できる。nilは対数にしない。
        public var logarithmBase: Double?
        /// 値を逆の順に並べるか。
        public var isReversed: Bool
        /// 目盛の表示形式。`#,##0`のような表計算の書式。
        public var numberFormat: String?
        /// 目盛の文字を置く場所。
        public var labelPosition: LabelPosition
        /// 目盛の文字の書式。
        public var labelStyle: TextStyle?
        /// 軸の線。
        public var stroke: Stroke?
        /// nilは目盛線なし。
        public var majorGridlines: Stroke?
        /// 補助の目盛線。nilは目盛線なし。
        public var minorGridlines: Stroke?
        public init(title: String? = nil, minimum: Double? = nil, maximum: Double? = nil, majorUnit: Double? = nil, numberFormat: String? = nil, isVisible: Bool = true) {
            self.title = title; self.minimum = minimum; self.maximum = maximum; self.majorUnit = majorUnit; self.numberFormat = numberFormat; self.isVisible = isVisible
            titleStyle = nil; minorUnit = nil; logarithmBase = nil; isReversed = false; labelPosition = .nextToAxis; labelStyle = nil; stroke = nil; majorGridlines = nil; minorGridlines = nil
        }
    }
    /// 凡例。
    public struct Legend: Sendable, Hashable, Codable {
        /// 凡例を置く場所。
        public enum Position: String, Sendable, Codable { case right, left, top, bottom, topRight }
        /// 凡例を置く場所。
        public var position: Position
        /// 描画領域に重ねるか。
        public var overlapsPlot: Bool
        /// 文字の書式。
        public var textStyle: TextStyle?
        /// 場所を指定して凡例を作る。
        public init(_ position: Position = .right, overlapsPlot: Bool = false) { self.position = position; self.overlapsPlot = overlapsPlot }
    }
    /// 点に付ける文字。
    public struct DataLabels: Sendable, Hashable, Codable {
        /// 点に対する文字の場所。使える場所はチャートの種類で違う。
        public enum Position: String, Sendable, Codable { case center, insideEnd, insideBase, outsideEnd, above, below, left, right, bestFit }
        /// 値を出すか。
        public var showsValue: Bool
        /// 分類の名前を出すか。
        public var showsCategory: Bool
        /// 系列の名前を出すか。
        public var showsSeriesName: Bool
        /// 全体に対する割合を出すか。円とドーナツで使う。
        public var showsPercentage: Bool
        /// 文字の場所。nilは種類ごとの既定。
        public var position: Position?
        /// 値の表示形式。`#,##0`のような表計算の書式。
        public var numberFormat: String?
        /// 文字の書式。
        public var textStyle: TextStyle?
        public init(showsValue: Bool = true, showsCategory: Bool = false, showsSeriesName: Bool = false, showsPercentage: Bool = false, position: Position? = nil, numberFormat: String? = nil) { self.showsValue = showsValue; self.showsCategory = showsCategory; self.showsSeriesName = showsSeriesName; self.showsPercentage = showsPercentage; self.position = position; self.numberFormat = numberFormat }
    }
    /// 近似曲線。計算は表示するアプリが行う。
    public struct Trendline: Sendable, Hashable, Codable {
        /// 近似の種類。
        public enum Kind: Sendable, Hashable, Codable { case linear, exponential, logarithmic, power, polynomial(order: Int), movingAverage(period: Int) }
        /// 近似の種類。
        public var kind: Kind
        /// 線。nilは既定の線。
        public var stroke: Stroke?
        /// 数式を表示するか。
        public var showsEquation: Bool
        /// 種類を指定して近似曲線を作る。
        public init(_ kind: Kind, stroke: Stroke? = nil, showsEquation: Bool = false) { self.kind = kind; self.stroke = stroke; self.showsEquation = showsEquation }
    }
    /// 誤差範囲。
    public struct ErrorBars: Sendable, Hashable, Codable {
        /// 誤差の量の決め方。
        public enum Amount: Sendable, Hashable, Codable { case fixed(Double), percentage(Double), standardDeviation(Double), standardError }
        /// 誤差の量。
        public var amount: Amount
        /// 線。nilは既定の線。
        public var stroke: Stroke?
        /// 誤差の量を指定して作る。
        public init(_ amount: Amount, stroke: Stroke? = nil) { self.amount = amount; self.stroke = stroke }
    }
}
