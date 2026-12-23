import Foundation

/// 動きが始まる辺。
public enum SlideEdge: String, Sendable, Codable { case left, right, top, bottom }
public struct SlideTransition: Sendable, Equatable, Codable {
    public struct Effect: Sendable, Equatable, Codable {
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
        public var isAuthorable: Bool { false }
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
public struct SlideAnimation: Sendable, Equatable, Codable, Identifiable {
    /// 出現と終了に共通の動き。
    public struct Preset: Sendable, Equatable, Codable {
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
    public enum Emphasis: Sendable, Equatable, Codable {
        case pulse
        case spin(degrees: Double)
        case scale(Double)
        case fillColor(Color)
        case textColor(Color)
        case opacity(Double)
    }
    public enum Effect: Sendable, Equatable, Codable {
        case entrance(Preset)
        case exit(Preset)
        case emphasis(Emphasis)
        /// 要素の現在位置を原点とする、スライド座標の経路。
        case motion(ShapePath)
        /// 未解釈の項目。順番の移動と削除だけができる。
        case unmodeled(name: String)
    }
    public enum Target: Sendable, Equatable, Codable {
        case element(String)
        case paragraphs(ClosedRange<Int>, of: String)
        case chart(ChartBuild, of: String)
    }
    public enum ChartBuild: String, Sendable, Codable { case bySeries, byCategory }
    public enum TextBuild: String, Sendable, Codable { case allAtOnce, byParagraph, byWord, byLetter }
    public enum Start: Sendable, Equatable, Codable {
        case onClick
        case withPrevious
        case afterPrevious
        /// 指定した要素をクリックしたとき。
        case onClickOf(String)
    }
    public enum Repeat: Sendable, Equatable, Codable { case count(Double), untilNextClick, untilEndOfSlide }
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
}
