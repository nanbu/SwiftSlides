import Foundation

/// 音声または動画。デコードと再生はしない。
public struct Media: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable { case audio, video }
    public struct Bookmark: Sendable, Equatable, Codable {
        public var name: String
        public var time: Duration
        public init(_ name: String, at time: Duration) { self.name = name; self.time = time }
    }
    public struct Playback: Sendable, Equatable, Codable {
        public enum Start: String, Sendable, Codable { case onClick, automatically, afterPrevious }
        public var start: Start
        /// 先頭と末尾から省く長さ。
        public var trimStart: Duration
        public var trimEnd: Duration
        public var fadeIn: Duration
        public var fadeOut: Duration
        /// 0〜1。
        public var volume: Double
        public var isMuted: Bool
        public var loops: Bool
        public var hidesWhenStopped: Bool
        public var playsFullScreen: Bool
        /// 音声を続けるスライド数。1はこのスライドだけ。
        public var slideCount: Int
        public var bookmarks: [Bookmark]
        public init(start: Start = .onClick, loops: Bool = false, volume: Double = 1) {
            self.start = start; self.loops = loops; self.volume = volume; trimStart = .zero; trimEnd = .zero; fadeIn = .zero; fadeOut = .zero
            isMuted = false; hidesWhenStopped = false; playsFullScreen = false; slideCount = 1; bookmarks = []
        }
    }
    public let kind: Kind
    public let asset: Asset
    public var poster: Image?
    /// 読み取りでは、再生設定を解釈するまで既定値のまま返す。元の指定は`NativeDetails`にある。
    public var playback: Playback
    public init(video asset: Asset, poster: Image? = nil, playback: Playback = .init()) { kind = .video; self.asset = asset; self.poster = poster; self.playback = playback }
    public init(audio asset: Asset, icon: Image? = nil, playback: Playback = .init()) { kind = .audio; self.asset = asset; poster = icon; self.playback = playback }
}
