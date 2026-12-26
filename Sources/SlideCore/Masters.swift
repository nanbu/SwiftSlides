import Foundation

/// テーマの12色。
public struct ThemeColors: Sendable, Hashable, Codable {
    /// 1番目の濃い色。通常は文字に使う。
    public var dark1: Color
    /// 1番目の薄い色。通常は背景に使う。
    public var light1: Color
    /// 2番目の濃い色。
    public var dark2: Color
    /// 2番目の薄い色。
    public var light2: Color
    /// アクセント1。
    public var accent1: Color
    /// アクセント2。
    public var accent2: Color
    /// アクセント3。
    public var accent3: Color
    /// アクセント4。
    public var accent4: Color
    /// アクセント5。
    public var accent5: Color
    /// アクセント6。
    public var accent6: Color
    /// リンクの色。
    public var hyperlink: Color
    /// 表示済みのリンクの色。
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
/// 文書に共通の色とフォント。
public struct Theme: Sendable, Hashable, Codable {
    /// テーマの名前。
    public var name: String
    /// 題名のフォント。大きさは使わない。
    public var titleFont: Font
    /// 本文のフォント。大きさは使わない。
    public var bodyFont: Font
    /// 12色の組。
    public var colors: ThemeColors
    public init(name: String = "SwiftSlides", titleFont: Font = .init(family: "Aptos Display", eastAsianFamily: "Yu Gothic"), bodyFont: Font = .init(family: "Aptos", eastAsianFamily: "Yu Gothic"), colors: ThemeColors = .init()) { self.name = name; self.titleFont = titleFont; self.bodyFont = bodyFont; self.colors = colors }
}
/// レイアウトから位置と書式を継承する枠。
public struct Placeholder: Sendable, Hashable, Codable {
    /// 枠の種類。`rawValue`はOOXMLの名前。
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 題名。
        public static let title = Self(rawValue: "title")
        /// 表紙の中央の題名。
        public static let centeredTitle = Self(rawValue: "ctrTitle")
        /// 副題。
        public static let subtitle = Self(rawValue: "subTitle")
        /// 本文。
        public static let body = Self(rawValue: "body")
        /// 文字・表・チャートなど、何でも入る枠。
        public static let object = Self(rawValue: "obj")
        /// 画像。
        public static let picture = Self(rawValue: "pic")
        /// チャート。
        public static let chart = Self(rawValue: "chart")
        /// 表。
        public static let table = Self(rawValue: "tbl")
        /// 日付。
        public static let date = Self(rawValue: "dt")
        /// フッター。
        public static let footer = Self(rawValue: "ftr")
        /// スライド番号。
        public static let slideNumber = Self(rawValue: "sldNum")
    }
    /// 枠の種類。
    public var kind: Kind
    /// レイアウトの枠と対応させる番号。nilは0と同じ。
    public var index: Int?
    /// 種類と番号を指定して作る。
    public init(_ kind: Kind, index: Int? = nil) { self.kind = kind; self.index = index }
}
/// スライドの枠を探す条件。
public enum PlaceholderSelector: Sendable, Hashable {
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
public struct SlideLayout: Sendable, Hashable, Codable, Identifiable {
    /// レイアウトの種類。`rawValue`はOOXMLの名前。
    public struct Kind: RawRepresentable, Hashable, Sendable, Codable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        /// 表紙。
        public static let title = Self(rawValue: "title")
        /// 題名と本文。
        public static let titleAndContent = Self(rawValue: "obj")
        /// 節の見出し。
        public static let sectionHeader = Self(rawValue: "secHead")
        /// 題名と二つの本文。
        public static let twoContent = Self(rawValue: "twoObj")
        /// 題名だけ。
        public static let titleOnly = Self(rawValue: "titleOnly")
        /// 白紙。
        public static let blank = Self(rawValue: "blank")
    }
    public let id: String
    /// レイアウトの名前。
    public var name: String
    /// レイアウトの種類。nilは指定なし。
    public var kind: Kind?
    /// 枠と飾りの図形。
    public var elements: [Element]
    /// 背景。nilはマスターから継承する。
    public var background: Fill?
    /// マスターの図形を表示するか。nilは指定なし。
    public var showsMasterShapes: Bool?
    public init(name: String, kind: Kind? = nil, elements: [Element] = []) { self.init(id: UUID().uuidString, name: name, kind: kind, elements: elements) }
    package init(id: String, name: String, kind: Kind?, elements: [Element], background: Fill? = nil, showsMasterShapes: Bool? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.elements = elements; self.background = background; self.showsMasterShapes = showsMasterShapes
    }
    /// 要素をIDで編集する。グループの中も探し、throwすると何も変えない。
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R { try elements.edit(id: id, body) }
}
/// 一つの段落レベルの既定の書式。
public struct TextLevelStyle: Sendable, Hashable, Codable {
    /// 段落の書式。
    public var paragraph: ParagraphStyle
    /// 文字の書式。
    public var text: TextStyle
    public init(paragraph: ParagraphStyle = .init(), text: TextStyle = .init()) { self.paragraph = paragraph; self.text = text }
}
/// スライドマスター。
public struct SlideMaster: Sendable, Hashable, Codable, Identifiable {
    public let id: String
    /// マスターの名前。
    public var name: String
    /// このマスターの色とフォント。
    public var theme: Theme
    /// 背景。nilは指定なし。
    public var background: Fill?
    /// 枠と、すべてのレイアウトに共通の図形。
    public var elements: [Element]
    /// 添字は段落レベル0〜8。直接の指定がある最後のレベルまでを持つ。
    public var titleStyles: [TextLevelStyle]
    /// 本文の既定の書式。添字は段落レベル0〜8。
    public var bodyStyles: [TextLevelStyle]
    /// 題名と本文のほかの文字の既定の書式。添字は段落レベル0〜8。
    public var otherStyles: [TextLevelStyle]
    /// このマスターのレイアウト。
    public var layouts: [SlideLayout]
    package init(id: String, name: String = "", theme: Theme, background: Fill? = nil, elements: [Element] = [], titleStyles: [TextLevelStyle] = [], bodyStyles: [TextLevelStyle] = [], otherStyles: [TextLevelStyle] = [], layouts: [SlideLayout]) {
        self.id = id; self.name = name; self.theme = theme; self.background = background; self.elements = elements; self.titleStyles = titleStyles; self.bodyStyles = bodyStyles; self.otherStyles = otherStyles; self.layouts = layouts
    }
    /// 要素をIDで編集する。グループの中も探し、throwすると何も変えない。
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R { try elements.edit(id: id, body) }
}
/// レイアウトを種類・名前・IDで選ぶ。
public enum LayoutSelector: Sendable, Hashable {
    case kind(SlideLayout.Kind)
    case named(String)
    case id(String)
    /// 表紙。
    public static let title = Self.kind(.title)
    /// 題名と本文。
    public static let titleAndContent = Self.kind(.titleAndContent)
    /// 節の見出し。
    public static let sectionHeader = Self.kind(.sectionHeader)
    /// 題名と二つの本文。
    public static let twoContent = Self.kind(.twoContent)
    /// 題名だけ。
    public static let titleOnly = Self.kind(.titleOnly)
    /// 白紙。
    public static let blank = Self.kind(.blank)
}
