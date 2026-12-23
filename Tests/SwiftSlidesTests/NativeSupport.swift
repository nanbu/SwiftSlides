import Foundation
import Testing
import SwiftSlides

/// 元形式の値を全スライドまとめて読む。読み取りの細部を確かめるテストだけで使う。
struct NativeView {
    var slides: [NativeDetails.Slide] = []
    var themes: [NativeDetails.ThemePart] = []
    var defaultTextStyle: NativeDetails.TextListStyle?
}
extension Presentation {
    var native: NativeView {
        do {
            let document = try nativeDetails()
            return .init(slides: try slides.map { try #require(try nativeDetails(ofSlide: $0.id)) }, themes: document?.themes ?? [], defaultTextStyle: document?.defaultTextStyle)
        } catch { Issue.record(error); return .init() }
    }
    func nativeLayout(ofSlide index: Int) throws -> NativeDetails.SlideLayoutPart {
        let id = try #require(slides[index].layoutID)
        return try #require(try nativeDetails(ofLayout: id))
    }
    func nativeMaster(of layout: NativeDetails.SlideLayoutPart) throws -> NativeDetails.SlideMasterPart {
        let id = try #require(layout.masterPath)
        return try #require(try nativeDetails(ofMaster: id))
    }
}

extension Element {
    /// 組込図形の名前。
    var preset: String? { if case .shape(let shape) = content { shape.geometry.preset } else { nil } }
}
