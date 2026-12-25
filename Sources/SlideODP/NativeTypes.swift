import SlideCore

// 元形式の値を組み立てる型なので、短い型名は詳細値を指す。
extension ODPPageParser {
    typealias Element = NativeDetails.Element
    typealias Slide = NativeDetails.Slide
    typealias NativeFeatureDescriptor = NativeDetails.NativeFeatureDescriptor
    typealias MediaReference = NativeDetails.MediaReference
    typealias TimingNode = NativeDetails.TimingNode
    typealias TextStyle = NativeDetails.TextStyle
    typealias TextAppearance = NativeDetails.TextAppearance
    typealias TextRun = NativeDetails.TextRun
    typealias Paragraph = NativeDetails.Paragraph
    typealias TextBody = NativeDetails.TextBody
    typealias EquationNode = NativeDetails.EquationNode
    typealias Equation = NativeDetails.Equation
    typealias Fill = NativeDetails.Fill
    typealias TableCell = NativeDetails.TableCell
    typealias Table = NativeDetails.Table
    typealias ChartPoint = NativeDetails.ChartPoint
    typealias ChartData = NativeDetails.ChartData
    typealias ChartSeries = NativeDetails.ChartSeries
    typealias ChartGroup = NativeDetails.ChartGroup
    typealias ChartAxis = NativeDetails.ChartAxis
    typealias Chart = NativeDetails.Chart
    typealias ChartSurface = NativeDetails.ChartSurface
}
