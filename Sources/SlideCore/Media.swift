import Foundation

/// 音声または動画。デコードと再生はしない。
public struct Media: Sendable, Hashable, Codable {
    /// 音声か動画か。
    public enum Kind: String, Sendable, Codable { case audio, video }
    /// 途中の位置に付けた印。
    public struct Bookmark: Sendable, Hashable, Codable {
        /// 印の名前。
        public var name: String
        /// 先頭からの時間。
        public var time: Duration
        /// 名前と時間を指定して作る。
        public init(_ name: String, at time: Duration) { self.name = name; self.time = time }
    }
    /// 再生のしかた。
    public struct Playback: Sendable, Hashable, Codable {
        /// 再生が始まるきっかけ。
        public enum Start: String, Sendable, Codable { case onClick, automatically, afterPrevious }
        /// 再生が始まるきっかけ。
        public var start: Start
        /// 先頭と末尾から省く長さ。
        public var trimStart: Duration
        /// 末尾から省く長さ。
        public var trimEnd: Duration
        /// 音量を上げながら始める長さ。
        public var fadeIn: Duration
        /// 音量を下げながら終える長さ。
        public var fadeOut: Duration
        /// 0〜1。
        public var volume: Double
        /// 音を消すか。
        public var isMuted: Bool
        /// 止めるまで繰り返すか。
        public var loops: Bool
        /// 再生していないときに隠すか。
        public var hidesWhenStopped: Bool
        /// 画面全体で再生するか。
        public var playsFullScreen: Bool
        /// 音声を続けるスライド数。1はこのスライドだけ。
        public var slideCount: Int
        /// 途中の位置に付けた印。
        public var bookmarks: [Bookmark]
        public init(start: Start = .onClick, loops: Bool = false, volume: Double = 1) {
            self.start = start; self.loops = loops; self.volume = volume; trimStart = .zero; trimEnd = .zero; fadeIn = .zero; fadeOut = .zero
            isMuted = false; hidesWhenStopped = false; playsFullScreen = false; slideCount = 1; bookmarks = []
        }
    }
    /// 音声か動画か。
    public let kind: Kind
    /// 音声または動画の本体。
    public let asset: Asset
    /// 再生前に見せる画像。nilなら保存時に代わりの画像を置く。
    public var poster: Image?
    /// 読めない指定は既定値で返す。元の指定は`NativeDetails`にある。
    public var playback: Playback
    /// 動画を作る。
    public init(video asset: Asset, poster: Image? = nil, playback: Playback = .init()) { kind = .video; self.asset = asset; self.poster = poster; self.playback = playback }
    /// 音声を作る。`icon`は`poster`に入る。
    public init(audio asset: Asset, icon: Image? = nil, playback: Playback = .init()) { kind = .audio; self.asset = asset; poster = icon; self.playback = playback }
}
