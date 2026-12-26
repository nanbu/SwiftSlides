import Foundation

/// 詳細な値を原本から読み直す入口。各codecが、読み取った文書とともに渡す。
package struct NativeDetailSource: Sendable {
    package let document: @Sendable (Presentation) throws -> NativeDetails
    package let slide: @Sendable (Presentation, String) throws -> NativeDetails.Slide?
    package let layout: @Sendable (Presentation, String) throws -> NativeDetails.SlideLayoutPart?
    package let master: @Sendable (Presentation, String) throws -> NativeDetails.SlideMasterPart?
    /// 別の形式へ書くときに使う、書式の参照から決まる値。
    package var appearance: @Sendable (Presentation) throws -> SourceAppearance = { presentation in
        var result = SourceAppearance()
        // 種類を区別できない形式では、読めなかった内容をすべて損失として挙げる。
        result.losses = presentation.readWarnings.filter { [.unsupportedContent, .unsupportedPart, .uninterpretedFormatting].contains($0.code) }
        return result
    }
    package init(document: @escaping @Sendable (Presentation) throws -> NativeDetails = { _ in .init() }, slide: @escaping @Sendable (Presentation, String) throws -> NativeDetails.Slide?,
                 layout: @escaping @Sendable (Presentation, String) throws -> NativeDetails.SlideLayoutPart? = { _, _ in nil },
                 master: @escaping @Sendable (Presentation, String) throws -> NativeDetails.SlideMasterPart? = { _, _ in nil }) {
        self.document = document; self.slide = slide; self.layout = layout; self.master = master
    }
}

extension NativeDetails.Slide {
    /// グループの中も含めて探す。
    public func element(id: String) -> NativeDetails.Element? { elements.element(id: id) }
}
extension [NativeDetails.Element] {
    package func element(id: String) -> NativeDetails.Element? {
        for element in self { if element.id == id { return element }; if let found = element.children.element(id: id) { return found } }
        return nil
    }
}

extension Presentation {
    /// 文書全体の既定文字と、テーマ・theme overrideの定義。原本がなければnil。
    public func nativeDetails() throws -> NativeDetails? { try detailSource?.document(self) }
    /// 元のスライドの詳細な値。編集後も原本の値を返す。新しいスライドではnil。
    public func nativeDetails(ofSlide id: String) throws -> NativeDetails.Slide? {
        guard slides.contains(where: { $0.id == id }) else { throw SlideError.slideNotFound(id: id) }
        return try detailSource?.slide(self, id)
    }
    /// 元の要素の詳細な値。新しい要素ではnil。
    public func nativeDetails(ofElement elementID: String, onSlide slideID: String) throws -> NativeDetails.Element? {
        try nativeDetails(ofSlide: slideID)?.element(id: elementID)
    }
    /// `SlideLayout.id`で指定する。
    public func nativeDetails(ofLayout id: String) throws -> NativeDetails.SlideLayoutPart? { try detailSource?.layout(self, id) }
    /// `SlideMaster.id`で指定する。
    public func nativeDetails(ofMaster id: String) throws -> NativeDetails.SlideMasterPart? { try detailSource?.master(self, id) }
    /// 要素の元のXML。新しい要素と、XMLではない形式ではnil。
    public func sourceXML(ofElement elementID: String, onSlide slideID: String) throws -> SourceXMLNode? {
        try nativeDetails(ofElement: elementID, onSlide: slideID)?.sourceProperties
    }
}

/// 元形式の値を一枚ずつ組み立てる読み取り元。共通モデルへの変換はここだけで行う。
package protocol NativeSlideSource: PresentationSlideSource {
    func nativeSlide(at index: Int) throws -> (slide: NativeDetails.Slide, warnings: [SlideDiagnostic])
    func contentType(of path: String) -> String?
}
extension NativeSlideSource {
    package func contentType(of path: String) -> String? { nil }
    package var conversion: ModelConversion { .init(contentType: contentType) }
    package func slide(at index: Int) throws -> SlideReadResult {
        let (native, warnings) = try nativeSlide(at: index)
        var conversion = conversion
        return .init(slide: try conversion.slide(native), warnings: warnings)
    }
    package func nativeDetails(at index: Int) throws -> NativeDetails.Slide? { try nativeSlide(at: index).slide }
}
extension NativeDetailSource {
    /// 原本を開き直し、求められたスライドだけを読む。
    package init(reopening open: @escaping @Sendable (Data) throws -> any PresentationSlideSource) {
        self.init(slide: { presentation, id in
            guard let storage = presentation.storage else { return nil }
            let source = try open(storage.data)
            return try source.slideDescriptors.firstIndex { $0.id == id }.flatMap { try source.nativeDetails(at: $0) }
        })
    }
}
