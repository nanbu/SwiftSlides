import Foundation

extension Presentation {
    /// 指定IDのスライドを編集し、正常終了時だけ反映する。保存可否はwriterで検査する。
    @discardableResult public mutating func editSlide<R>(id: String, _ body: (inout Slide) throws -> R) throws -> R {
        let index = try slideIndex(id: id)
        try validateElementIdentities(slides[index].elements)
        var candidate = slides[index]
        let result = try body(&candidate)
        guard candidate.id == id else { throw SlideError.invalidModel(detail: "編集中のスライドIDは変更できません") }
        try validateElementIdentities(candidate.elements)
        try OperationCancellation.check()
        slides[index] = candidate
        return result
    }

    /// 全スライドのIDを確かめ、対象の位置を返す。中の要素は調べない。
    package func slideIndex(id: String) throws -> Int {
        var ids: Set<String> = [], found: Int?
        ids.reserveCapacity(slides.count)
        for (index, slide) in slides.enumerated() {
            guard !slide.id.isEmpty, ids.insert(slide.id).inserted else { throw SlideError.invalidModel(detail: "空または重複したスライドID") }
            if slide.id == id { found = index }
        }
        guard let found else { throw SlideError.slideNotFound(id: id) }
        return found
    }

    package func validateIdentities() throws {
        var ids: Set<String> = []
        for slide in slides {
            try OperationCancellation.check()
            guard !slide.id.isEmpty, ids.insert(slide.id).inserted else { throw SlideError.invalidModel(detail: "空または重複したスライドID") }
            try validateElementIdentities(slide.elements)
        }
    }
}

extension Slide {
    /// group内も含めて指定IDの要素を編集する。失敗時はスライド全体を維持する。
    @discardableResult public mutating func editElement<R>(id: String, _ body: (inout Element) throws -> R) throws -> R { try elements.edit(id: id, body) }
}

extension [Element] {
    package mutating func edit<R>(id: String, _ body: (inout Element) throws -> R) throws -> R {
        try validateElementIdentities(self)
        guard let path = elementPath(id: id, in: self) else { throw SlideError.elementNotFound(id: id) }
        // 対象だけを写して編集する。throwしたら、まだ何も変えていない。
        let original = path.dropFirst().reduce(self[path[0]]) { $0.children[$1] }
        var element = original
        let result = try body(&element)
        guard element.id == id else { throw SlideError.invalidModel(detail: "編集中の要素IDは変更できません") }
        if element.children.isEmpty && original.children.isEmpty {
            try replaceElement(in: &self, path: path[...], with: element)
        } else {
            var candidate = self
            try replaceElement(in: &candidate, path: path[...], with: element)
            try validateElementIdentities(candidate)
            self = candidate
        }
        return result
    }
}

extension Element {
    private mutating func edit<Value, R>(_ expected: String, _ value: Value?, _ make: (Value) -> Content, _ body: (inout Value) throws -> R) throws -> R {
        try OperationCancellation.check()
        guard var candidate = value else { throw SlideError.contentMismatch(expected: expected, actual: content.name) }
        let result = try body(&candidate)
        try OperationCancellation.check()
        content = make(candidate)
        return result
    }
    /// 図形の文字を編集する。文字のない図形では空の`TextBody`から始める。失敗時は変更しない。
    @discardableResult public mutating func editText<R>(_ body: (inout TextBody) throws -> R) throws -> R {
        var shape: Shape?
        if case .shape(let value) = content { shape = value }
        return try edit("shape", shape.map { $0.text ?? TextBody() }, { text in var shape = shape!; shape.text = text; return .shape(shape) }, body)
    }
    /// 画像を編集する。画像でなければ`contentMismatch`、throwすると何も変えない。
    @discardableResult public mutating func editImage<R>(_ body: (inout Image) throws -> R) throws -> R { try edit("image", image, Content.image, body) }
    /// 表を編集する。表でなければ`contentMismatch`、throwすると何も変えない。
    @discardableResult public mutating func editTable<R>(_ body: (inout Table) throws -> R) throws -> R { try edit("table", table, Content.table, body) }
    /// チャートを編集する。チャートでなければ`contentMismatch`、throwすると何も変えない。
    @discardableResult public mutating func editChart<R>(_ body: (inout Chart) throws -> R) throws -> R { try edit("chart", chart, Content.chart, body) }
    /// SmartArtを編集する。SmartArtでなければ`contentMismatch`、throwすると何も変えない。
    @discardableResult public mutating func editDiagram<R>(_ body: (inout Diagram) throws -> R) throws -> R { try edit("diagram", diagram, Content.diagram, body) }
    /// 音声または動画を編集する。種類が違えば`contentMismatch`、throwすると何も変えない。
    @discardableResult public mutating func editMedia<R>(_ body: (inout Media) throws -> R) throws -> R { try edit("media", media, Content.media, body) }
}

extension CodecSet {
    /// 複数の編集を元形式のwriterで検査し、成功時だけ確定する。ファイル保存はしない。
    /// マクロを持つ編集結果はPPTMで検査する。検査で生成したbytesと警告を返す。
    public func transaction(_ presentation: inout Presentation, options: WriteOptions = .init(),
                            _ body: (inout Presentation) throws -> Void) throws -> WriteResult {
        try OperationCancellation.check()
        var candidate = presentation
        try body(&candidate)
        try candidate.validateIdentities()
        // マクロを加えた編集は、マクロを入れられる形式で検査する。
        let format = candidate.macroProject == nil ? presentation.sourceFormat ?? .pptx : .pptm
        let result = try write(candidate, as: format, options: options)
        try OperationCancellation.check()
        presentation = candidate
        return result
    }
}

private func validateElementIdentities(_ elements: [Element]) throws {
    func visit(_ elements: [Element], depth: Int, _ ids: inout Set<String>) throws {
        guard depth <= 128 else { throw SlideError.invalidModel(detail: "要素の階層が深すぎます") }
        for index in elements.indices {
            guard !elements[index].id.isEmpty, ids.insert(elements[index].id).inserted else { throw SlideError.invalidModel(detail: "空または重複した要素ID") }
            if case .group(let group) = elements[index].content, !group.children.isEmpty { try visit(group.children, depth: depth + 1, &ids) }
        }
    }
    try OperationCancellation.check()
    var ids = Set<String>(minimumCapacity: elements.count)
    try visit(elements, depth: 0, &ids)
}

private func elementPath(id: String, in elements: [Element]) -> [Int]? {
    for index in elements.indices {
        if elements[index].id == id { return [index] }
        if case .group(let group) = elements[index].content, let child = elementPath(id: id, in: group.children) { return [index] + child }
    }
    return nil
}

private func replaceElement(in elements: inout [Element], path: ArraySlice<Int>, with element: Element) throws {
    let index = path.first!
    guard path.count > 1 else { elements[index] = element; return }
    guard case .group(var group) = elements[index].content else { throw SlideError.invalidModel(detail: "要素の階層が不正です") }
    try replaceElement(in: &group.children, path: path.dropFirst(), with: element)
    elements[index].content = .group(group)
}
