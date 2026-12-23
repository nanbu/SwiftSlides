import Foundation

public struct StyleOrigin: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable { case presentation, master, layout, direct, theme }
    public let kind: Kind
    public let part: String
    public let elementID: String?
    public init(kind: Kind, part: String, elementID: String? = nil) { self.kind=kind;self.part=part;self.elementID=elementID }
}
/// 限定範囲の継承解決。直接モデルと原本は変更しない。
public struct ElementStyleResolution: Sendable {
    public let theme: NativeDetails.ThemePart?
    /// 継承値を補った要素。
    public let element: Element
    /// 継承値を補った元形式の値。
    public let details: NativeDetails.Element
    public let background: Fill?
    public let colorMap: [String:String]
    public let origins: [String:StyleOrigin]
    public let diagnostics: [SlideDiagnostic]
    package init(element: Element, details: NativeDetails.Element, background: Fill?, colorMap: [String:String], origins: [String:StyleOrigin], diagnostics: [SlideDiagnostic], theme: NativeDetails.ThemePart? = nil) { self.theme=theme;self.element=element;self.details=details;self.background=background;self.colorMap=colorMap;self.origins=origins;self.diagnostics=diagnostics }
}
