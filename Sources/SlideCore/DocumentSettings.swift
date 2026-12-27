import Foundation

/// 続いたスライドのまとまり。PPTXだけに保存できる。
public struct SlideSection: Sendable, Hashable, Codable, Identifiable {
    /// 文書の中で重ならない番号。
    public let id: String
    /// 一覧に出る名前。
    public var name: String
    /// まとまりに入るスライドのID。空のまとまりも保存できる。
    public var slideIDs: [String]
    /// 名前と、入れるスライドを指定する。
    public init(_ name: String, slideIDs: [String] = [], id: UUID = .init()) { self.init(name: name, slideIDs: slideIDs, rawID: "{\(id.uuidString)}") }
    package init(name: String, slideIDs: [String], rawID: String) { id = rawID; self.name = name; self.slideIDs = slideIDs }
}
/// 発表するときの設定。省いた値は、PowerPointで新しく作る文書と同じになる。
public struct SlideShowSettings: Sendable, Hashable, Codable {
    /// 発表の形。
    public enum Mode: Sendable, Hashable, Codable {
        /// 発表者が全画面で進める。
        case presenter
        /// ウインドウの中で見る。
        case window(showsScrollbar: Bool = true)
        /// 操作なしで繰り返す。操作がない時間が過ぎると、最初に戻る。
        case kiosk(restartAfter: Duration = .seconds(300))
    }
    /// 発表に使うスライド。
    public enum SlideRange: Sendable, Hashable, Codable {
        case all
        /// `Presentation.slides`の位置の範囲。0から数える。スライドを並べ替えても、範囲は変わらない。
        case slides(Range<Int>)
        /// 文書にある目的別スライドショーの番号。目的別スライドショーは作れない。
        case customShow(id: Int)
    }
    /// 発表の形。
    public var mode: Mode
    /// 発表に使うスライド。
    public var range: SlideRange
    /// 最後まで進んだら、最初に戻る。
    public var loops: Bool
    /// 録音した説明を再生する。PPTXだけに保存でき、ほかの形式へ変換すると知らせずに無くなる。
    public var playsNarration: Bool
    /// アニメーションを動かす。
    public var playsAnimations: Bool
    /// 画面切り替えに付けた時間で、自動で進む。
    public var usesTimings: Bool
    /// 発表中に書き込むペンの色。nilは指定なし。PPTXだけに保存できる。
    public var penColor: Color?
    public init(mode: Mode = .presenter, range: SlideRange = .all, loops: Bool = false, playsNarration: Bool = true, playsAnimations: Bool = true, usesTimings: Bool = true, penColor: Color? = nil) {
        self.mode = mode; self.range = range; self.loops = loops; self.playsNarration = playsNarration; self.playsAnimations = playsAnimations; self.usesTimings = usesTimings; self.penColor = penColor
    }
}
/// 文書に保存する、印刷の設定。PPTXだけに保存できる。
///
/// 開いたときに使うかはアプリによる。確かめたMac版のPowerPointは、印刷の画面の初期値に使わない。
public struct PrintSettings: Sendable, Hashable, Codable {
    /// 印刷するもの。
    public enum Content: Sendable, Hashable, Codable {
        case slides
        /// 配布資料。1ページのスライドの数は、1・2・3・4・6・9。
        case handouts(slidesPerPage: Int)
        case notes, outline
    }
    /// 色の使い方。
    public enum ColorMode: String, Sendable, Hashable, Codable { case color, grayscale, blackAndWhite }
    /// 印刷するもの。
    public var content: Content
    /// 色の使い方。
    public var colorMode: ColorMode
    /// 非表示のスライドも印刷する。
    public var includesHiddenSlides: Bool
    /// 用紙に合わせて拡大・縮小する。
    public var scalesToFitPaper: Bool
    /// スライドに枠を付ける。
    public var framesSlides: Bool
    public init(content: Content = .slides, colorMode: ColorMode = .color, includesHiddenSlides: Bool = false, scalesToFitPaper: Bool = false, framesSlides: Bool = false) {
        self.content = content; self.colorMode = colorMode; self.includesHiddenSlides = includesHiddenSlides; self.scalesToFitPaper = scalesToFitPaper; self.framesSlides = framesSlides
    }
}
extension Presentation {
    /// 指定したスライドから、新しいまとまりを始める。続きは次のまとまりの前まで。
    ///
    /// まとまりのない文書の途中から始めると、前のスライドは`Default Section`に入る。
    /// - Returns: 新しいまとまりのID。
    @discardableResult public mutating func addSection(_ name: String, startingAt slideID: String) throws -> String {
        let start = try slideIndex(id: slideID), order = slides.map(\.id)
        var list = SlideSection.arrange(sections, slides: order)
        if list.isEmpty, start > 0 { list = [.init("Default Section", slideIDs: order)] }
        var section = SlideSection(name)
        if let i = list.firstIndex(where: { $0.slideIDs.contains(slideID) }), let j = list[i].slideIDs.firstIndex(of: slideID) {
            section.slideIDs = Array(list[i].slideIDs[j...]); list[i].slideIDs.removeSubrange(j...)
            list.insert(section, at: i + 1)
        } else { section.slideIDs = order; list = [section] }
        sections = list
        return section.id
    }
}
extension SlideSection {
    /// スライドの並びに合わせる。移したスライドと新しいスライドは、直前のスライドのまとまりへ入れる。
    package static func arrange(_ sections: [SlideSection], slides: [String]) -> [SlideSection] {
        guard !sections.isEmpty else { return [] }
        var home: [String: Int] = [:]
        for (index, section) in sections.enumerated() { for id in section.slideIDs where home[id] == nil { home[id] = index } }
        // 元の順を保てる、最も長い並びを残す。
        let known = slides.filter { home[$0] != nil }; var best = [Int](repeating: 1, count: known.count), previous = [Int?](repeating: nil, count: known.count)
        for i in known.indices { for j in 0..<i where home[known[j]]! <= home[known[i]]! && best[j] + 1 > best[i] { best[i] = best[j] + 1; previous[i] = j } }
        var kept: Set<String> = [], cursor = best.indices.max { best[$0] < best[$1] }
        while let index = cursor { kept.insert(known[index]); cursor = previous[index] }
        var result = sections, current = 0
        for i in result.indices { result[i].slideIDs = [] }
        for slide in slides {
            if kept.contains(slide) { current = home[slide]! }
            result[current].slideIDs.append(slide)
        }
        return result
    }
}
/// 文書の状態。変更の有無・計画の照合・等価の判定で、同じ項目を比べる。
package struct ModelSnapshot: Sendable, Equatable, Encodable {
    package let size: Size
    package let slides: [Slide]
    package let metadata: Metadata
    package let masters: [SlideMaster]
    package let firstSlideNumber: Int?
    package let macroProject: Asset?
    package let sections: [SlideSection]
    package let showSettings: SlideShowSettings?
    package let printSettings: PrintSettings?
}
extension Presentation {
    package var snapshot: ModelSnapshot {
        .init(size: size, slides: slides, metadata: metadata, masters: masters, firstSlideNumber: firstSlideNumber, macroProject: macroProject, sections: sections, showSettings: showSettings, printSettings: printSettings)
    }
}
