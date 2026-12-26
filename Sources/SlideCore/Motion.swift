import Foundation

/// 動きが始まる辺。
public enum SlideEdge: String, Sendable, Codable { case left, right, top, bottom }
public struct SlideTransition: Sendable, Hashable, Codable {
    public struct Effect: Sendable, Hashable, Codable {
        /// 元形式での名前。
        public let name: String
        /// 向きなど、効果ごとの指定。元形式の字句値。
        package let options: [String: String]
        package init(name: String, options: [String: String] = [:]) { self.name = name; self.options = options }
        private static func moving(_ name: String, from edge: SlideEdge) -> Self {
            .init(name: name, options: ["dir": [SlideEdge.left: "r", .right: "l", .top: "d", .bottom: "u"][edge]!])
        }
        public enum MorphUnit: String, Sendable, Codable { case object, word, character }
        public static let cut = Self(name: "cut")
        public static let fade = Self(name: "fade")
        public static let dissolve = Self(name: "dissolve")
        public static func push(from edge: SlideEdge) -> Self { moving("push", from: edge) }
        public static func wipe(from edge: SlideEdge) -> Self { moving("wipe", from: edge) }
        public static func cover(from edge: SlideEdge) -> Self { moving("cover", from: edge) }
        public static func uncover(from edge: SlideEdge) -> Self { moving("pull", from: edge) }
        public static func morph(by unit: MorphUnit = .object) -> Self { .init(name: "morph", options: ["option": [MorphUnit.object: "byObject", .word: "byWord", .character: "byChar"][unit]!]) }
        /// 新しく作れる効果か。falseでも、読んだものは元のまま保存できる。
        public var isAuthorable: Bool {
            switch name {
            case "cut", "fade", "dissolve": options.isEmpty
            case "push", "wipe", "cover", "pull": options.count == 1 && ["l", "r", "u", "d"].contains(options["dir"])
            case "morph": options.count == 1 && ["byObject", "byWord", "byChar"].contains(options["option"])
            default: false
            }
        }
    }
    public var effect: Effect
    public var duration: Duration?
    public var advancesOnClick: Bool
    /// nilは自動で進まない。
    public var advancesAfter: Duration?
    public var sound: Asset?
    public init(_ effect: Effect, duration: Duration? = nil, advancesOnClick: Bool = true, advancesAfter: Duration? = nil, sound: Asset? = nil) { self.effect = effect; self.duration = duration; self.advancesOnClick = advancesOnClick; self.advancesAfter = advancesAfter; self.sound = sound }
}

/// 上から順に再生するアニメーションの一項目。
public struct SlideAnimation: Sendable, Hashable, Codable, Identifiable {
    /// 出現と終了に共通の動き。
    public struct Preset: Sendable, Hashable, Codable {
        public let name: String
        package let edge: SlideEdge?
        package init(name: String, edge: SlideEdge? = nil) { self.name = name; self.edge = edge }
        public static let appear = Self(name: "appear")
        public static let fade = Self(name: "fade")
        public static let zoom = Self(name: "zoom")
        public static func flyIn(from edge: SlideEdge) -> Self { .init(name: "flyIn", edge: edge) }
        public static func wipe(from edge: SlideEdge) -> Self { .init(name: "wipe", edge: edge) }
        public static func float(from edge: SlideEdge) -> Self { .init(name: "float", edge: edge) }
    }
    public enum Emphasis: Sendable, Hashable, Codable {
        case pulse
        case spin(degrees: Double)
        case scale(Double)
        case fillColor(Color)
        case textColor(Color)
        case opacity(Double)
    }
    public enum Effect: Sendable, Hashable, Codable {
        case entrance(Preset)
        case exit(Preset)
        case emphasis(Emphasis)
        /// 要素の現在位置を原点とする、スライド座標の経路。
        case motion(ShapePath)
        /// 未解釈の項目。順番の移動と削除だけができる。
        case unmodeled(name: String)
    }
    public enum Target: Sendable, Hashable, Codable {
        case element(String)
        case paragraphs(ClosedRange<Int>, of: String)
        case chart(ChartBuild, of: String)
    }
    public enum ChartBuild: String, Sendable, Codable { case bySeries, byCategory }
    public enum TextBuild: String, Sendable, Codable { case allAtOnce, byParagraph, byWord, byLetter }
    public enum Start: Sendable, Hashable, Codable {
        case onClick
        case withPrevious
        case afterPrevious
        /// 指定した要素をクリックしたとき。
        case onClickOf(String)
    }
    public enum Repeat: Sendable, Hashable, Codable { case count(Double), untilNextClick, untilEndOfSlide }
    public let id: String
    public var effect: Effect
    public var target: Target
    public var start: Start
    public var duration: Duration
    public var delay: Duration
    public var textBuild: TextBuild
    public var repeats: Repeat?
    public var autoreverses: Bool
    public init(_ effect: Effect, target: Target, start: Start = .onClick, duration: Duration = .milliseconds(500), delay: Duration = .zero, textBuild: TextBuild = .allAtOnce) {
        self.init(id: UUID().uuidString, effect, target: target, start: start, duration: duration, delay: delay); self.textBuild = textBuild
    }
    package init(id: String, _ effect: Effect, target: Target, start: Start, duration: Duration, delay: Duration) {
        self.id = id; self.effect = effect; self.target = target; self.start = start; self.duration = duration; self.delay = delay; textBuild = .allAtOnce; repeats = nil; autoreverses = false
    }
    /// 音声・動画の始まる位置だけを示す項目。
    package var isMediaStart: Bool { effect == .unmodeled(name: "media") }
}

extension Slide {
    @discardableResult public mutating func addAnimation(_ effect: SlideAnimation.Effect, to elementID: String, start: SlideAnimation.Start = .onClick, duration: Duration = .milliseconds(500), delay: Duration = .zero, textBuild: SlideAnimation.TextBuild = .allAtOnce) -> String {
        addAnimation(.init(effect, target: .element(elementID), start: start, duration: duration, delay: delay, textBuild: textBuild))
    }
    /// 並べ替えと細かな指定は`animations`を直接編集する。
    @discardableResult public mutating func addAnimation(_ animation: SlideAnimation) -> String { animations.append(animation); return animation.id }

    /// 「直前の動作の後」に再生するものは、一覧の末尾に位置を加える。
    @discardableResult public mutating func addMedia(_ media: Media, frame: Rect, name: String = "", alternativeText: String? = nil) -> String {
        var element = Element(name: name, content: .media(media), frame: frame)
        element.alternativeText = alternativeText; elements.append(element)
        if media.playback.start == .afterPrevious { addAnimation(.unmodeled(name: "media"), to: element.id, start: .afterPrevious, duration: .zero) }
        return element.id
    }

    /// 要素と、それを指すアニメーション・コメント・接続を一緒に取り除く。未解釈の参照があればthrowする。
    public mutating func removeElement(id: String) throws {
        func ids(_ element: Element) -> Set<String> { element.children.reduce(into: [element.id]) { $0.formUnion(ids($1)) } }
        var removed: Set<String>?
        func detached(_ elements: [Element]) -> [Element] {
            elements.compactMap { element in
                if element.id == id { removed = ids(element); return nil }
                guard case .group(var group) = element.content else { return element }
                let children = detached(group.children); guard children != group.children else { return element }
                var result = element; group.children = children; result.content = .group(group); return result
            }
        }
        var kept = detached(elements)
        guard let removed else { throw SlideError.elementNotFound(id: id) }
        func disconnect(_ elements: inout [Element]) {
            for index in elements.indices {
                switch elements[index].content {
                case .group(var group):
                    let before = group.children; disconnect(&group.children)
                    if group.children != before { elements[index].content = .group(group) }
                case .connector(var connector):
                    let element = elements[index], frame = element.frame ?? .init(x: 0, y: 0, width: 0, height: 0)
                    /// 線の見た目は変えず、端点だけを外す。
                    func released(_ end: Connector.End, _ corner: Point) -> Connector.End? {
                        switch end { case .edge(_, let target), .site(_, let target): removed.contains(target) ? .point(element.placed(corner, in: frame)) : nil; case .point: nil }
                    }
                    let start = released(connector.start, .init(x: 0, y: 0)), end = released(connector.end, .init(x: 1, y: 1))
                    guard start != nil || end != nil else { continue }
                    connector.start = start ?? connector.start; connector.end = end ?? connector.end
                    elements[index].content = .connector(connector); elements[index].frame = element.frame
                default: break
                }
            }
        }
        disconnect(&kept)
        let isKept = { (animation: SlideAnimation) -> Bool in
            if case .onClickOf(let trigger) = animation.start, removed.contains(trigger) { return false }
            switch animation.target { case .element(let target), .paragraphs(_, let target), .chart(_, let target): return !removed.contains(target) }
        }
        elements = kept; animations.removeAll { !isKept($0) }
        comments.removeAll { switch $0.anchor { case .element(let target), .text(_, let target): removed.contains(target); case .slide: false } }
    }
}
