import Foundation

extension Placeholder {
    private enum Role: Hashable { case title, text, furniture(Kind), other(Kind) }
    private var role: Role {
        switch kind {
        case .title, .centeredTitle: .title
        case .body, .object, .subtitle: .text
        case .date, .footer, .slideNumber: .furniture(kind)
        default: .other(kind)
        }
    }
    /// 日付・フッター・スライド番号。
    package var isFurniture: Bool { if case .furniture = role { true } else { false } }
    /// レイアウトを替えるとき、同じ枠とみなすか。題名と日付などは一つなので番号を問わない。
    package func corresponds(to other: Placeholder) -> Bool {
        guard role == other.role else { return false }
        switch role { case .title, .furniture: return true; case .text, .other: return (index ?? 0) == (other.index ?? 0) }
    }
    /// 枠の種類に合う内容か。文字はどの枠にも入る。
    package func accepts(_ content: Element.Content) -> Bool {
        switch content {
        case .shape: true
        case .image: [.object, .picture, .init(rawValue: "clipArt")].contains(kind)
        case .table: [.object, .table].contains(kind)
        case .chart: [.object, .chart].contains(kind)
        case .diagram: [.object, .init(rawValue: "dgm")].contains(kind)
        case .media: [.object, .init(rawValue: "media")].contains(kind)
        case .connector, .group, .model3D, .opaque: false
        }
    }
    /// 継承元の候補から、対応する枠を選ぶ。スライドの枠は番号、マスターの枠は種類で決まる。
    fileprivate func source(in elements: [Element], onMaster: Bool) -> Element? {
        func first(_ matches: (Placeholder) -> Bool) -> Element? { elements.first { $0.placeholder.map(matches) ?? false } }
        switch role {
        case .title, .furniture: return first { $0.role == role }
        case .text, .other:
            if onMaster { return first { $0.kind == .body } }
            return first { !$0.isFurniture && $0.role != .title && ($0.index ?? 0) == (index ?? 0) }
        }
    }
}

extension SlideInheritance {
    /// プレースホルダーがレイアウトとマスターから受け継ぐ値。文字の書式は段ごとにまとめる。
    package func inherited(by placeholder: Placeholder) -> Element? {
        let empty = Element(id: "", content: .shape(.init(.inherited, text: .init())))
        var probe = empty; probe.placeholder = placeholder; probe.frame = .init(x: 0, y: 0, width: 0, height: 0)
        guard var result = try? probe.detached(from: self) else { return nil }
        let source = sources(of: placeholder).first { $0.frame != nil }
        result.frame = source?.frame; result.rotation = source?.rotation ?? 0
        return result
    }
}
extension Element {
    /// レイアウトの枠から、スライドに置く空の枠を作る。
    fileprivate var emptyPlaceholder: Element? {
        guard let placeholder else { return nil }
        var result = Element(name: name, content: .shape(.init(.inherited, text: .init(paragraphs: [.init()]))))
        result.placeholder = placeholder; return result
    }
    fileprivate var isEmptyPlaceholder: Bool { if placeholder != nil, case .shape = content { plainText.isEmpty } else { false } }
}

extension SlideLayout {
    /// 位置だけを持つ枠を加え、そのIDを返す。`prompt`は編集画面に出る案内文で、省くとアプリの標準の文になる。
    @discardableResult public mutating func addPlaceholder(_ placeholder: Placeholder, frame: Rect, prompt: String? = nil) -> String {
        var element = Element(name: "\(placeholder.kind.rawValue) placeholder", content: .shape(.init(.inherited, text: prompt.map { .init($0) } ?? .init(paragraphs: [.init()]))), frame: frame)
        element.placeholder = placeholder; elements.append(element); return element.id
    }
}

extension Slide {
    /// 該当するプレースホルダーに文字を入れ、要素のIDを返す。見つからない、または一つに決まらなければthrowする。
    /// 元の段落とrunの書式を引き継ぐ。スライド番号の枠では、文字を更新前の表示として使う。
    @discardableResult public mutating func setText(_ text: String, in placeholder: PlaceholderSelector) throws -> String {
        let id = try placeholderID(placeholder)
        try editElement(id: id) { element in
            let isNumber = element.placeholder?.kind == .slideNumber
            try element.editText { body in
                let old = body.paragraphs
                body.paragraphs = text.components(separatedBy: "\n").enumerated().map { index, line in
                    var paragraph = old.isEmpty ? Paragraph() : old[min(index, old.count - 1)]
                    let style = paragraph.runs.first?.style ?? paragraph.endTextStyle
                    paragraph.runs = line.isEmpty ? [] : [isNumber ? .init(field: .init(.slideNumber, cachedText: line), style: style) : .init(line, style: style)]
                    return paragraph
                }
            }
        }
        return id
    }
    /// 画像・表・チャートなどを、プレースホルダーの位置と大きさで入れる。
    /// 位置も切り抜きも指定しない画像は、枠を埋めるように中央で切り抜いて保存する。
    @discardableResult public mutating func setContent(_ content: Element.Content, in placeholder: PlaceholderSelector) throws -> String {
        let id = try placeholderID(placeholder)
        try editElement(id: id) { element in
            guard element.placeholder?.accepts(content) == true else { throw SlideError.invalidModel(detail: "この種類のプレースホルダーに\(content.name)は入れられません") }
            element.content = content
            // 表とチャートは、枠の塗りと線を持てない。
            switch content { case .shape, .image, .media: break; default: element.fill = nil; element.stroke = nil; element.effects = nil }
        }
        return id
    }
}

extension Presentation {
    /// レイアウトのプレースホルダーを持つスライドを加え、そのIDを返す。bodyがthrowしたら何も加えない。
    /// 日付・フッター・スライド番号の枠は、bodyの中で文字を入れたときだけ残す。
    @discardableResult public mutating func addSlide(layout selector: LayoutSelector = .blank, at index: Int? = nil, _ body: (inout Slide) throws -> Void = { _ in }) throws -> String {
        let layout = try layout(selector), position = index ?? slides.count
        guard (0...slides.count).contains(position) else { throw SlideError.invalidModel(detail: "スライドを加える位置が範囲外です") }
        var slide = Slide(elements: layout.elements.compactMap(\.emptyPlaceholder))
        try body(&slide)
        slide.layoutID = layout.id
        slide.elements.removeAll { $0.placeholder?.isFurniture == true && $0.isEmptyPlaceholder }
        var candidate = self
        candidate.slides.insert(slide, at: position); try candidate.validateIdentities()
        self = candidate; return slide.id
    }
    /// `.kind`は文書の順で最初に合うもの。`.named`は、同じ名前が複数あればthrowする。
    public func layout(_ selector: LayoutSelector) throws -> SlideLayout {
        let position = try layoutPosition(selector); return masters[position.master].layouts[position.layout]
    }
    /// レイアウトを編集し、正常終了時だけ反映する。
    @discardableResult public mutating func editLayout<R>(_ selector: LayoutSelector, _ body: (inout SlideLayout) throws -> R) throws -> R {
        let position = try layoutPosition(selector)
        var candidate = masters[position.master].layouts[position.layout]; let id = candidate.id
        let result = try body(&candidate)
        guard candidate.id == id else { throw SlideError.invalidModel(detail: "編集中のレイアウトのIDは変更できません") }
        masters[position.master].layouts[position.layout] = candidate
        return result
    }
    private func layoutPosition(_ selector: LayoutSelector) throws -> (master: Int, layout: Int) {
        var matches: [(Int, Int)] = []
        for (m, master) in masters.enumerated() {
            for (l, layout) in master.layouts.enumerated() {
                let isMatch = switch selector { case .kind(let kind): layout.kind == kind; case .named(let name): layout.name == name; case .id(let id): layout.id == id }
                if isMatch { matches.append((m, l)) }
            }
        }
        guard let first = matches.first else { throw SlideError.invalidModel(detail: "該当するレイアウトがありません") }
        if case .named = selector, matches.count > 1 { throw SlideError.invalidModel(detail: "同じ名前のレイアウトが複数あります。.idで指定してください") }
        return first
    }
    /// 種類と番号が合うプレースホルダーを移す。移せない要素は、いまの位置と文字の書式を固定して残す。
    public mutating func changeLayout(ofSlide id: String, to selector: LayoutSelector) throws {
        let target = try layout(selector)
        guard let index = slides.firstIndex(where: { $0.id == id }) else { throw SlideError.slideNotFound(id: id) }
        var slide = slides[index]
        guard slide.layoutID != target.id else { return }
        let old = inheritance(of: slide)
        var remaining = target.elements.compactMap(\.emptyPlaceholder), elements: [Element] = []
        for element in slide.elements {
            guard let placeholder = element.placeholder else { elements.append(element); continue }
            if let match = remaining.firstIndex(where: { $0.placeholder!.corresponds(to: placeholder) && $0.placeholder!.accepts(element.content) }) {
                var moved = element; moved.placeholder = remaining[match].placeholder; remaining.remove(at: match); elements.append(moved)
            } else if !element.isEmptyPlaceholder { elements.append(try element.detached(from: old)) }
        }
        slide.elements = elements + remaining.filter { !$0.placeholder!.isFurniture }
        slide.layoutID = target.id; slides[index] = slide
    }

    /// スライドが継承するレイアウトとマスター。
    package func inheritance(of slide: Slide) -> SlideInheritance {
        guard let id = try? resolvedLayoutID(of: slide) else { return .init(layout: nil, master: nil) }
        for master in masters { if let layout = master.layouts.first(where: { $0.id == id }) { return .init(layout: layout, master: master) } }
        return .init(layout: nil, master: nil)
    }
    /// 保存で結び付けるレイアウト。指定がなければ白紙、なければ元の最初のスライドのもの、それもなければ先頭。
    package func resolvedLayoutID(of slide: Slide) throws -> String? {
        let layouts = masters.flatMap(\.layouts), originals = storage?.originalMasters.flatMap(\.layouts).map(\.id)
        let original = storage?.originalSlides.first { $0.id == slide.id } ?? slideClones[slide.id]?.baseline
        if let id = slide.layoutID {
            if layouts.contains(where: { $0.id == id }) { return id }
            // 元からマスターの一覧にないレイアウトは、そのまま残す。
            if original?.layoutID == id, originals?.contains(id) != true { return id }
            let isPlaceholder = { (element: Element) in element.placeholder != nil }
            if original != nil || (originals ?? Array(SlideMaster.standardLayoutIDs)).contains(id) || slide.elements.contains(where: isPlaceholder) {
                throw SlideError.invalidModel(detail: "スライドが使うレイアウトが文書にありません")
            }
        } else if original != nil { return nil }
        if let blank = layouts.first(where: { $0.kind == .blank }) { return blank.id }
        return storage?.originalSlides.lazy.compactMap(\.layoutID).first { id in layouts.contains { $0.id == id } } ?? layouts.first?.id
    }
}

/// プレースホルダーの継承元を引く。
package struct SlideInheritance {
    package let layout: SlideLayout?
    package let master: SlideMaster?
    package init(layout: SlideLayout?, master: SlideMaster?) { self.layout = layout; self.master = master }
    /// 近い順の継承元。レイアウトに対応する枠がなければ空。
    package func sources(of placeholder: Placeholder) -> [Element] {
        guard let first = placeholder.source(in: layout?.elements ?? [], onMaster: false) else { return [] }
        return [first] + [(first.placeholder ?? placeholder).source(in: master?.elements ?? [], onMaster: true)].compactMap(\.self)
    }
    package func frame(of placeholder: Placeholder) -> Rect? { sources(of: placeholder).lazy.compactMap(\.frame).first }
    fileprivate func baseStyles(of placeholder: Placeholder) -> [TextLevelStyle] {
        guard let master else { return [] }
        if [.title, .centeredTitle].contains(placeholder.kind) { return master.titleStyles }
        return placeholder.isFurniture ? master.otherStyles : master.bodyStyles
    }
}

extension Element {
    /// 位置を継承する要素を、位置を必要とする書式のために整える。
    package func placed(in inheritance: SlideInheritance) throws -> Element {
        guard let placeholder, frame == nil else { return self }
        var result = self
        switch content {
        case .image(var image):
            guard let frame = inheritance.frame(of: placeholder), image.crop == Insets.zero, let width = image.pixelWidth, let height = image.pixelHeight, frame.width > 0, frame.height > 0, width > 0, height > 0 else { return self }
            let ratio = (Double(width) / Double(height)) / (frame.width / frame.height)
            // 保存できる細かさにそろえる。
            let inset = ((1 - min(ratio, 1 / ratio)) / 2 * 100_000).rounded() / 100_000
            if ratio > 1 { image.crop.left = inset; image.crop.right = inset } else { image.crop.top = inset; image.crop.bottom = inset }
            result.content = .image(image)
        case .table, .chart, .diagram:
            guard let frame = inheritance.frame(of: placeholder) else { throw SlideError.invalidModel(detail: "プレースホルダーの位置がレイアウトにありません") }
            result.frame = frame
        default: break
        }
        return result
    }
    /// レイアウトから外し、継承していた位置と書式を直接の指定にする。
    package func detached(from inheritance: SlideInheritance) throws -> Element {
        guard let placeholder else { return self }
        var result = try placed(in: inheritance), sources = inheritance.sources(of: placeholder)
        result.placeholder = nil
        if result.frame == nil {
            guard let source = sources.first(where: { $0.frame != nil }) else { throw SlideError.invalidModel(detail: "プレースホルダーの位置がレイアウトにありません") }
            result.frame = source.frame; result.rotation = source.rotation
            result.isFlippedHorizontally = source.isFlippedHorizontally; result.isFlippedVertically = source.isFlippedVertically
        }
        guard case .shape(var shape) = result.content else { return result }
        var text = shape.text ?? .init()
        for source in sources {
            result.fill = result.fill ?? source.fill; result.stroke = result.stroke ?? source.stroke; result.effects = result.effects ?? source.effects
            guard case .shape(let inherited) = source.content else { continue }
            if shape.geometry == .inherited { shape.geometry = inherited.geometry }
            guard let base = inherited.text else { continue }
            text.insets = text.insets ?? base.insets; text.verticalAlignment = text.verticalAlignment ?? base.verticalAlignment
            text.wrapsText = text.wrapsText ?? base.wrapsText; text.autofit = text.autofit ?? base.autofit; text.direction = text.direction ?? base.direction
            text.warp = text.warp ?? base.warp; text.columnCount = text.columnCount ?? base.columnCount; text.columnSpacing = text.columnSpacing ?? base.columnSpacing
        }
        if shape.geometry == .inherited { shape.geometry = .rectangle }
        sources.reverse()
        var levels = inheritance.baseStyles(of: placeholder)
        for list in sources.map({ $0.text?.levelStyles ?? [] }) + [text.levelStyles] {
            for (index, level) in list.enumerated() {
                if index == levels.count { levels.append(level) }
                else { levels[index] = .init(paragraph: levels[index].paragraph.overlaying(level.paragraph), text: levels[index].text.overlaying(level.text)) }
            }
        }
        text.levelStyles = levels; shape.text = text; result.content = .shape(shape)
        return result
    }
}
