import Foundation

/// 動きが始まる辺。
public enum SlideEdge: String, Sendable, Codable { case left, right, top, bottom }
/// このスライドへ切り替わるときの動き。
public struct SlideTransition: Sendable, Hashable, Codable {
    /// 切り替えの効果。
    public struct Effect: Sendable, Hashable, Codable {
        /// 元形式での名前。
        public let name: String
        /// 向きなど、効果ごとの指定。元形式の字句値。
        package let options: [String: String]
        package init(name: String, options: [String: String] = [:]) { self.name = name; self.options = options }
        private static func moving(_ name: String, from edge: SlideEdge) -> Self {
            .init(name: name, options: ["dir": [SlideEdge.left: "r", .right: "l", .top: "d", .bottom: "u"][edge]!])
        }
        /// 変形で対応させる単位。
        public enum MorphUnit: String, Sendable, Codable { case object, word, character }
        /// 動きなしで切り替える。
        public static let cut = Self(name: "cut")
        /// 徐々に現れる。
        public static let fade = Self(name: "fade")
        /// 細かい点で溶けるように変わる。
        public static let dissolve = Self(name: "dissolve")
        /// 指定した辺から、前のスライドを押し出す。
        public static func push(from edge: SlideEdge) -> Self { moving("push", from: edge) }
        /// 指定した辺から、拭うように現れる。
        public static func wipe(from edge: SlideEdge) -> Self { moving("wipe", from: edge) }
        /// 指定した辺から、前のスライドの上に重なる。
        public static func cover(from edge: SlideEdge) -> Self { moving("cover", from: edge) }
        /// 前のスライドが動いて、下から現れる。
        public static func uncover(from edge: SlideEdge) -> Self { moving("pull", from: edge) }
        /// 前後のスライドで対応する要素を、なめらかに変える。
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
    /// 切り替えの効果。
    public var effect: Effect
    /// かかる時間。nilは指定なし。
    public var duration: Duration?
    /// クリックで次へ進むか。
    public var advancesOnClick: Bool
    /// nilは自動で進まない。
    public var advancesAfter: Duration?
    /// 切り替えるときに鳴らす音。
    public var sound: Asset?
    /// 効果を指定して作る。
    public init(_ effect: Effect, duration: Duration? = nil, advancesOnClick: Bool = true, advancesAfter: Duration? = nil, sound: Asset? = nil) { self.effect = effect; self.duration = duration; self.advancesOnClick = advancesOnClick; self.advancesAfter = advancesAfter; self.sound = sound }
}

/// 上から順に再生するアニメーションの一項目。
public struct SlideAnimation: Sendable, Hashable, Codable, Identifiable {
    /// 出現と終了に共通の動き。
    public struct Preset: Sendable, Hashable, Codable {
        /// 動きの名前。
        public let name: String
        package let edge: SlideEdge?
        package init(name: String, edge: SlideEdge? = nil) { self.name = name; self.edge = edge }
        /// 動きなしで現れる。
        public static let appear = Self(name: "appear")
        /// 徐々に現れる。
        public static let fade = Self(name: "fade")
        /// 拡大しながら現れる。
        public static let zoom = Self(name: "zoom")
        /// 指定した辺の外から入る。
        public static func flyIn(from edge: SlideEdge) -> Self { .init(name: "flyIn", edge: edge) }
        /// 指定した辺から、拭うように現れる。
        public static func wipe(from edge: SlideEdge) -> Self { .init(name: "wipe", edge: edge) }
        /// 指定した辺の側から、徐々に現れながら少し動く。PPTXには`.top`と`.bottom`だけを保存できる。
        public static func float(from edge: SlideEdge) -> Self { .init(name: "float", edge: edge) }
    }
    /// 表示したまま目立たせる動き。
    public enum Emphasis: Sendable, Hashable, Codable {
        case pulse
        case spin(degrees: Double)
        case scale(Double)
        case fillColor(Color)
        case textColor(Color)
        case opacity(Double)
    }
    /// 動きの種類。
    public enum Effect: Sendable, Hashable, Codable {
        case entrance(Preset)
        case exit(Preset)
        case emphasis(Emphasis)
        /// 要素の現在位置を原点とする、スライド座標の経路。
        case motion(ShapePath)
        /// 未解釈の項目。順番の移動と削除だけができる。
        case unmodeled(name: String)
    }
    /// 動かす対象。
    public enum Target: Sendable, Hashable, Codable {
        case element(String)
        case paragraphs(ClosedRange<Int>, of: String)
        case chart(ChartBuild, of: String)
    }
    /// チャートを分けて動かす単位。
    public enum ChartBuild: String, Sendable, Codable { case bySeries, byCategory }
    /// 文字を分けて動かす単位。
    public enum TextBuild: String, Sendable, Codable { case allAtOnce, byParagraph, byWord, byLetter }
    /// 始まるきっかけ。
    public enum Start: Sendable, Hashable, Codable {
        case onClick
        case withPrevious
        case afterPrevious
        /// 指定した要素をクリックしたとき。
        case onClickOf(String)
    }
    /// 繰り返し方。
    public enum Repeat: Sendable, Hashable, Codable { case count(Double), untilNextClick, untilEndOfSlide }
    public let id: String
    /// 動きの種類。
    public var effect: Effect
    /// 動かす対象。
    public var target: Target
    /// 始まるきっかけ。
    public var start: Start
    /// 1回にかかる時間。
    public var duration: Duration
    /// きっかけから始まるまでの時間。
    public var delay: Duration
    /// 文字を分けて動かす単位。
    public var textBuild: TextBuild
    /// 繰り返し方。nilは1回だけ。
    public var repeats: Repeat?
    /// 終わりまで動いた後、逆向きに戻すか。
    public var autoreverses: Bool
    /// 動きと対象を指定して作る。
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
    /// アニメーションを末尾へ追加し、そのIDを返す。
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
