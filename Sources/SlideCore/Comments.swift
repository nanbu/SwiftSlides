import Foundation

/// スライドのコメント。従来形式と新形式を一つの型で表す。
public struct SlideComment: Sendable, Equatable, Codable, Identifiable {
    public struct Author: Sendable, Hashable, Codable, ExpressibleByStringLiteral {
        public var name: String
        public var initials: String
        /// initialsを省くと、名前の先頭の文字を使う。
        public init(_ name: String, initials: String? = nil) { self.name = name; self.initials = initials ?? String(name.prefix(1)) }
        public init(stringLiteral value: String) { self.init(value) }
    }
    public struct Reply: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public var author: Author
        public var text: TextBody
        public var created: Date?
        public init(_ text: String, author: Author, created: Date) { self.init(id: UUID().uuidString, text: .init(text), author: author, created: created) }
        package init(id: String, text: TextBody, author: Author, created: Date?) { self.id = id; self.text = text; self.author = author; self.created = created }
    }
    public enum Anchor: Sendable, Equatable, Codable {
        case slide
        case element(String)
        case text(Range<TextPosition>, of: String)
    }
    public let id: String
    public var author: Author
    public var text: TextBody
    public var created: Date?
    public var anchor: Anchor
    public var position: Point?
    public var isResolved: Bool
    public var replies: [Reply]
    public init(_ text: String, author: Author, created: Date, anchor: Anchor = .slide) { self.init(id: UUID().uuidString, text: .init(text), author: author, created: created, anchor: anchor) }
    package init(id: String, text: TextBody, author: Author, created: Date?, anchor: Anchor, position: Point? = nil, isResolved: Bool = false, replies: [Reply] = []) {
        self.id = id; self.text = text; self.author = author; self.created = created; self.anchor = anchor; self.position = position; self.isResolved = isResolved; self.replies = replies
    }
}
public enum CommentStyle: String, Sendable, Codable {
    /// 返信・解決・要素への固定ができる。PowerPoint 2019以前では読めない。
    case threaded
    /// 古いPowerPointでも読める。返信と解決は保存できない。
    case classic
}
