import Foundation
import SlideCore

extension KeynoteSource {
    /// 音声と動画の再生設定を、元のobjectとビルドから読む。要素のIDは、objectの番号。
    func readPlayback(into slide: inout SlideCore.Slide, timing: NativeDetails.SlideTiming?) throws -> [SlideDiagnostic] {
        var warnings: [SlideDiagnostic] = []
        let chunks = timing?.root.children.filter { $0.name == "chunk" } ?? [], slideID = slide.id, starts = Set(slide.animations.filter(Self.startsMedia).map(\.id))
        func visit(_ elements: inout [SlideCore.Element]) throws {
            for index in elements.indices {
                switch elements[index].content {
                case .group(var group): try visit(&group.children); elements[index].content = .group(group)
                case .media(var media):
                    let id = elements[index].id
                    guard let object = try UInt64(id).map({ try object($0) }), object.type == 3007 else { continue }
                    func note(_ message: String, _ feature: FeatureID = "MED-003") {
                        warnings.append(.init(code: .uninterpretedFormatting, part: object.part, element: "media", message: message, feature: feature, slideID: slideID, elementID: id))
                    }
                    settings(object.fields, into: &media.playback, note: { note($0) })
                    start(id, of: &slide, chunks: chunks, starts: starts, into: &media.playback, note: { note($0, "MED-004") })
                    elements[index].content = .media(media)
                default: continue
                }
            }
        }
        var elements = slide.elements
        try visit(&elements); slide.elements = elements
        return warnings
    }
    private func settings(_ fields: [KeynoteField], into playback: inout Media.Playback, note: (String) -> Void) {
        // 版によって書き方が違っても、文書全体の読み取りは止めない。
        var unreadable = false
        func value<T>(_ field: UInt32, _ read: ([KeynoteField], UInt32) throws -> T?) -> T? {
            guard fields.contains(where: { $0.number == field }) else { return nil }
            do { return try read(fields, field) } catch { unreadable = true; return nil }
        }
        if let start = value(3, Self.float), start > 0 { playback.trimStart = .milliseconds(Int64((min(start, 1e9) * 1000).rounded())) }
        // 終わりは素材の先頭からの時刻。素材の長さは記録されない。
        if let end = value(4, Self.float) { note("再生は素材の\((end * 1000).rounded() / 1000)秒の位置で終わります。素材の長さが記録されていないため、末尾の切り出しがあるかは分かりません") }
        if let volume = value(7, Self.float) { playback.volume = (min(1, max(0, volume)) * 10_000).rounded() / 10_000 }
        let loop = value(24, Self.optionalInteger) ?? 0
        playback.loops = loop != 0
        if loop > 1 { note("往復する繰り返しを、ふつうの繰り返しとして読みます") }
        if value(28, Self.optionalInteger) == 1 { playback.slideCount = 999 }
        if unreadable { note("読めない再生設定があり、既定の値を使います") }
    }
    private static func startsMedia(_ item: SlideAnimation) -> Bool { item.effect == .unmodeled(name: "apple:movie-start") || item.effect == .unmodeled(name: "apple:audio-start") }
    /// 再生を始めるビルドがなければ、Keynoteはスライドを開くと再生を始める。
    private func start(_ id: String, of slide: inout SlideCore.Slide, chunks: [TimingNode], starts: Set<String>, into playback: inout Media.Playback, note: (String) -> Void) {
        let item = slide.animations.firstIndex {
            if case .element(id) = $0.target { Self.startsMedia($0) } else { false }
        }
        guard let item else { playback.start = .automatically; return }
        let chunk = chunks.firstIndex { $0.attributes["buildID"] == slide.animations[item].id }
        let delay = chunk.flatMap { chunks[$0].attributes["delay"] }.flatMap(Double.init).flatMap { $0.isFinite && $0 > 0 && $0 < 1e9 ? $0 : nil } ?? 0
        guard let chunk, chunks[chunk].attributes["automatic"] == "1" else { playback.start = .onClick; slide.animations.remove(at: item); return }
        // 先頭の自動のビルドは、スライドを開くと始まる。ほかは、前のビルドに続く。
        guard chunk > 0 else {
            playback.start = .automatically; slide.animations.remove(at: item)
            if delay > 0 { note("再生を始めるまでの\(delay)秒の待ち時間は読めません") }
            return
        }
        playback.start = .afterPrevious
        if let previous = chunks[chunk - 1].attributes["buildID"], starts.contains(previous) { note("ほかの音声・動画に続けて始める指定です。動きの一覧にはその音声・動画がなく、変換先では先に始まることがあります") }
        slide.animations[item] = .init(id: slide.animations[item].id, .unmodeled(name: "media"), target: .element(id), start: .afterPrevious, duration: .zero, delay: .seconds(delay))
    }
}
