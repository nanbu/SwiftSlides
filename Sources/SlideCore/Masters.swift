import Foundation

/// テーマの12色。
public struct ThemeColors: Sendable, Equatable, Codable {
    public var dark1: Color
    public var light1: Color
    public var dark2: Color
    public var light2: Color
    public var accent1: Color
    public var accent2: Color
    public var accent3: Color
    public var accent4: Color
    public var accent5: Color
    public var accent6: Color
    public var hyperlink: Color
    public var followedHyperlink: Color
    public init() {
        dark1 = .rgb("000000"); light1 = .rgb("FFFFFF"); dark2 = .rgb("172B4D"); light2 = .rgb("F4F6F8")
        accent1 = .rgb("2364AA"); accent2 = .rgb("24A19C"); accent3 = .rgb("E8AA42"); accent4 = .rgb("7952B3"); accent5 = .rgb("D65A5A"); accent6 = .rgb("748DA6")
        hyperlink = .rgb("0563C1"); followedHyperlink = .rgb("954F72")
    }
    package static let slots: [(String, WritableKeyPath<ThemeColors, Color> & Sendable)] = [("dk1", \.dark1), ("lt1", \.light1), ("dk2", \.dark2), ("lt2", \.light2), ("accent1", \.accent1), ("accent2", \.accent2),
        ("accent3", \.accent3), ("accent4", \.accent4), ("accent5", \.accent5), ("accent6", \.accent6), ("hlink", \.hyperlink), ("folHlink", \.followedHyperlink)]
    /// DrawingMLの名前で引く表。`ColorResolver`の`theme`へそのまま渡せる。
    public var bySchemeName: [String: Color] { Dictionary(uniqueKeysWithValues: Self.slots.map { ($0.0, self[keyPath: $0.1]) }) }
}
public struct Theme: Sendable, Equatable, Codable {
    public var name: String
    public var titleFont: Font
    public var bodyFont: Font
    public var colors: ThemeColors
    public init(name: String = "SwiftSlides", titleFont: Font = .init(family: "Aptos Display", eastAsianFamily: "Yu Gothic"), bodyFont: Font = .init(family: "Aptos", eastAsianFamily: "Yu Gothic"), colors: ThemeColors = .init()) { self.name = name; self.titleFont = titleFont; self.bodyFont = bodyFont; self.colors = colors }
}
/// レイアウトから位置と書式を継承する枠。
public struct Placeholder: Sendable, Equatable, Codable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let title = Self(rawValue: "title")
        public static let centeredTitle = Self(rawValue: "ctrTitle")
        public static let subtitle = Self(rawValue: "subTitle")
        public static let body = Self(rawValue: "body")
        public static let object = Self(rawValue: "obj")
        public static let picture = Self(rawValue: "pic")
        public static let chart = Self(rawValue: "chart")
        public static let table = Self(rawValue: "tbl")
        public static let date = Self(rawValue: "dt")
        public static let footer = Self(rawValue: "ftr")
        public static let slideNumber = Self(rawValue: "sldNum")
    }
    public var kind: Kind
    public var index: Int?
    public init(_ kind: Kind, index: Int? = nil) { self.kind = kind; self.index = index }
}
public enum PlaceholderSelector: Sendable, Equatable {
    /// titleとcenteredTitle。
    case title
    case subtitle
    /// bodyとobject。複数あるレイアウトではthrowするので、indexを使う。
    case content
    case date
    case footer
    case slideNumber
    case index(Int)
}
/// スライドのレイアウト。
public struct SlideLayout: Sendable, Equatable, Codable, Identifiable {
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let title = Self(rawValue: "title")
        public static let titleAndContent = Self(rawValue: "obj")
        public static let sectionHeader = Self(rawValue: "secHead")
        public static let twoContent = Self(rawValue: "twoObj")
        public static let titleOnly = Self(rawValue: "titleOnly")
        public static let blank = Self(rawValue: "blank")
    }
    public let id: String
    public var name: String
    public var kind: Kind?
    public var elements: [Element]
    public var background: Fill?
    public var showsMasterShapes: Bool?
    public init(name: String, kind: Kind? = nil, elements: [Element] = []) { self.init(id: UUID().uuidString, name: name, kind: kind, elements: elements) }
    package init(id: String, name: String, kind: Kind?, elements: [Element], background: Fill? = nil, showsMasterShapes: Bool? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.elements = elements; self.background = background; self.showsMasterShapes = showsMasterShapes
    }
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R { try elements.edit(id: id, body) }
}
public struct TextLevelStyle: Sendable, Equatable, Codable {
    public var paragraph: ParagraphStyle
    public var text: TextStyle
    public init(paragraph: ParagraphStyle = .init(), text: TextStyle = .init()) { self.paragraph = paragraph; self.text = text }
}
/// スライドマスター。
public struct SlideMaster: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public var name: String
    public var theme: Theme
    public var background: Fill?
    public var elements: [Element]
    /// 添字は段落レベル0〜8。直接の指定がある最後のレベルまでを持つ。
    public var titleStyles: [TextLevelStyle]
    public var bodyStyles: [TextLevelStyle]
    public var otherStyles: [TextLevelStyle]
    public var layouts: [SlideLayout]
    package init(id: String, name: String = "", theme: Theme, background: Fill? = nil, elements: [Element] = [], titleStyles: [TextLevelStyle] = [], bodyStyles: [TextLevelStyle] = [], otherStyles: [TextLevelStyle] = [], layouts: [SlideLayout]) {
        self.id = id; self.name = name; self.theme = theme; self.background = background; self.elements = elements; self.titleStyles = titleStyles; self.bodyStyles = bodyStyles; self.otherStyles = otherStyles; self.layouts = layouts
    }
    /// 新しい文書のマスター。白紙のレイアウトを一つ持つ。
    package static func blank(theme: Theme) -> SlideMaster { .init(id: "master", theme: theme, layouts: [.init(id: "blank", name: "Blank", kind: .blank, elements: [])]) }
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R { try elements.edit(id: id, body) }
}
public enum LayoutSelector: Sendable, Equatable {
    case kind(SlideLayout.Kind)
    case named(String)
    case id(String)
    public static let title = Self.kind(.title)
    public static let titleAndContent = Self.kind(.titleAndContent)
    public static let sectionHeader = Self.kind(.sectionHeader)
    public static let twoContent = Self.kind(.twoContent)
    public static let titleOnly = Self.kind(.titleOnly)
    public static let blank = Self.kind(.blank)
}
