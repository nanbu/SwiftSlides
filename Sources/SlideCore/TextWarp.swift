import Foundation

/// 文字の列を、弧や波などの形に沿わせる変形。文字は編集できるまま残る。PPTXだけに保存できる。
public struct TextWarp: Sendable, Hashable, Codable {
    /// 変形の形。rawValueはOOXMLの名前。
    public enum Style: String, Sendable, Hashable, Codable, CaseIterable {
        /// 変形しない。継承した変形を取り消すときに使う。
        case none = "textNoShape"
        case plain = "textPlain", stop = "textStop", triangle = "textTriangle", triangleInverted = "textTriangleInverted", chevron = "textChevron", chevronInverted = "textChevronInverted"
        case ringInside = "textRingInside", ringOutside = "textRingOutside"
        case archUp = "textArchUp", archDown = "textArchDown", circle = "textCircle", button = "textButton"
        /// `Pour`の付く形は、文字の高さも形に合わせて変える。
        case archUpPour = "textArchUpPour", archDownPour = "textArchDownPour", circlePour = "textCirclePour", buttonPour = "textButtonPour"
        case curveUp = "textCurveUp", curveDown = "textCurveDown", canUp = "textCanUp", canDown = "textCanDown"
        case wave1 = "textWave1", wave2 = "textWave2", doubleWave = "textDoubleWave1", wave4 = "textWave4"
        case inflate = "textInflate", deflate = "textDeflate", inflateBottom = "textInflateBottom", deflateBottom = "textDeflateBottom", inflateTop = "textInflateTop", deflateTop = "textDeflateTop"
        case deflateInflate = "textDeflateInflate", deflateInflateDeflate = "textDeflateInflateDeflate"
        case fadeRight = "textFadeRight", fadeLeft = "textFadeLeft", fadeUp = "textFadeUp", fadeDown = "textFadeDown"
        case slantUp = "textSlantUp", slantDown = "textSlantDown", cascadeUp = "textCascadeUp", cascadeDown = "textCascadeDown"
    }
    /// 変形の形。
    public var style: Style
    /// 形の調整値。名前と単位はOOXMLのまま。空なら標準の形になる。
    public var adjustments: [String: Double]
    /// 形と、必要なら調整値を指定する。
    public init(_ style: Style, adjustments: [String: Double] = [:]) { self.style = style; self.adjustments = adjustments }
    /// 変形しないことの明示。`TextBody.warp`へは`TextWarp.none`と書く。`.none`とだけ書くと、継承を表すnilになる。
    public static let none = TextWarp(.none)
}
/// 文字に付けるふりがな。
public struct Ruby: Sendable, Hashable, Codable {
    /// ふりがなの文字。
    public var text: String
    /// ふりがなの文字を指定する。
    public init(_ text: String) { self.text = text }
}
