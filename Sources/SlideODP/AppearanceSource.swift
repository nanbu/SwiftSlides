import Foundation
import SlideCore

/// ODPから別の形式へ書くときに、スタイルの継承とマスターページを値にする。
enum ODPAppearance {
    static func collect(_ presentation: Presentation, _ document: ODPDocument) throws -> SourceAppearance {
        var result = SourceAppearance(), layouts: [String: Layout] = [:], order: [String] = [], warnings: [SlideDiagnostic] = []
        let current = Dictionary(uniqueKeysWithValues: presentation.slides.map { ($0.id, $0) })
        for index in document.pages.indices {
            let descriptor = document.descriptors[index]
            guard let model = current[descriptor.id] else { continue }
            try OperationCancellation.check()
            let node = try document.pageIndex.page(document.pages[index], limits: document.options.limits), name = node.odf(ODF.draw, "master-page-name") ?? ""
            if layouts[name] == nil { layouts[name] = try layout(name, document, &warnings); order.append(name) }
            let (native, parser) = try document.decode(index, options: document.options, resolves: true)
            var conversion = document.conversion, slide = try conversion.slide(native.slide); parser.finish(&slide)
            result.layoutIDs[slide.id] = name
            if let background = slide.background, background != layouts[name]!.background { result.backgrounds[slide.id] = background }
            // 種類の同じ枠には、レイアウトの枠と同じ順の番号を付ける。
            var counts: [Placeholder.Kind: Int] = [:]
            func visit(_ element: SlideCore.Element) {
                var value = element
                if let kind = element.placeholder?.kind {
                    let n = counts[kind, default: 0]; counts[kind] = n + 1
                    let placeholder = layouts[name]!.placeholder(kind, n)
                    result.placeholders[slide.id, default: [:]][element.id] = .some(placeholder)
                    if let base = placeholder.flatMap({ p in layouts[name]!.frames.first { $0.placeholder == p } }) { value.markUnbulleted(); value.unfill(from: base) }
                }
                // 図形と画像のほかは、塗りや線を持てない。
                switch element.content {
                case .shape: break
                case .image: value.fill = nil
                case .connector: value.fill = nil; value.effects = nil
                default: value.fill = nil; value.stroke = nil; value.effects = nil
                }
                result.elements[slide.id, default: [:]][element.id] = value
                element.children.forEach(visit)
            }
            slide.elements.forEach(visit)
            result.additions[slide.id] = try additions(node, master: name, slide: model, document)
            var known: Set<String> = []
            func collect(_ elements: [SlideCore.Element]) { for e in elements { if case .opaque = e.content {} else { known.insert(e.id); collect(e.children) } } }
            collect(model.elements)
            // 解釈できない要素は、変換する側が一つの損失として挙げる。
            warnings += native.warnings.filter { $0.location.elementID.map(known.contains) ?? true }
        }
        var master = SlideMaster.standard(theme: presentation.theme, size: presentation.size)
        master.layouts = order.map { layouts[$0]!.model }
        if !order.isEmpty { result.masters = [master] }
        result.losses = (document.initialWarnings + warnings).filter { warning in
            switch warning.code {
            case .unsupportedContent: true
            case .unsupportedPart where ODPDocument.isContent(warning.location.part): true
            default: warning.location.sourceElement == "settings" && warning.feature != nil
            }
        }
        return result
    }

    private struct Layout {
        var model: SlideLayout
        var frames: [SlideCore.Element]
        let background: SlideCore.Fill?
        /// 足りない本文の枠は、最初の枠を写して足す。
        mutating func placeholder(_ kind: Placeholder.Kind, _ index: Int) -> Placeholder? {
            let same = frames.filter { $0.placeholder?.kind == kind }
            if same.indices.contains(index) { return same[index].placeholder }
            guard kind == .body, var copy = same.first else { return nil }
            let placeholder = Placeholder(.body, index: (frames.compactMap { $0.placeholder?.index }.max() ?? 0) + 1)
            copy.id += "-\(index + 1)"; copy.placeholder = placeholder; frames.append(copy); model.elements.append(copy)
            return placeholder
        }
    }
    private static func masterElements(_ name: String, _ document: ODPDocument, _ warnings: inout [SlideDiagnostic]) throws -> [(name: String?, element: SlideCore.Element)] {
        guard let node = document.styles.masterPage(name) else { return [] }
        let parser = document.parser(slideID: name, options: document.options, part: "styles.xml", resolves: true)
        parser.reserve(node)
        var conversion = document.conversion
        let nodes = node.children.filter { $0.namespace == ODF.draw || $0.namespace == ODF.dr3d }
        var slide = try conversion.slide(.init(id: name, elements: nodes.map(parser.element)))
        parser.finish(&slide)
        warnings += parser.warnings.result.map { var w = $0; w.location.slideID = nil; w.location.elementID = nil; return w }
        return zip(nodes, slide.elements).map { ($0.odf(ODF.presentation, "class"), $1) }
    }
    private static func layout(_ name: String, _ document: ODPDocument, _ warnings: inout [SlideDiagnostic]) throws -> Layout {
        var elements: [SlideCore.Element] = [], frames: [SlideCore.Element] = [], bodies = 0
        for (kind, element) in try masterElements(name, document, &warnings) {
            guard let kind else { elements.append(element); continue }
            guard ["title", "subtitle", "outline"].contains(kind), var placeholder = element.placeholder, case .shape(var shape) = element.content else { continue }
            // 枠の中の文字は、書式の見本。
            if placeholder.kind != .title { bodies += 1; placeholder.index = bodies }
            var frame = element; frame.placeholder = placeholder
            shape.geometry = .rectangle; shape.isTextBox = false; var text = shape.text ?? .init(); text.paragraphs = [.init()]; shape.text = text
            frame.content = .shape(shape); frame.markUnbulleted(); frames.append(frame)
        }
        let parser = document.parser(slideID: name, options: document.options, part: "styles.xml", resolves: true)
        var background: SlideCore.Fill?
        if let node = document.styles.masterPage(name) {
            let style = document.styles.inherited(document.styles.masterStyle(name), family: "drawing-page", part: "styles.xml")
            background = document.conversion.fill(try parser.fill(style, style, node: node))
        }
        let title = document.styles.masterPage(name)?.odf(ODF.style, "display-name") ?? name
        let model = SlideLayout(id: name, name: title, kind: nil, elements: elements + frames, background: background ?? .solid(.white), showsMasterShapes: false)
        return .init(model: model, frames: frames, background: background)
    }
    /// マスターページにあり、ページごとに表示を選ぶ番号・日付・フッター。
    private static func additions(_ node: MarkupNode, master: String, slide: SlideCore.Slide, _ document: ODPDocument) throws -> [SlideCore.Element] {
        let style = document.styles.inherited(node.odf(ODF.draw, "style-name"), family: "drawing-page", part: "content.xml")
        let shown = [("page-number", "display-page-number"), ("date-time", "display-date-time"), ("footer", "display-footer"), ("header", "display-header")].filter { style["presentation:\($0.1)"] == "true" }.map(\.0)
        guard !shown.isEmpty else { return [] }
        var ignored: [SlideDiagnostic] = []
        return try masterElements(master, document, &ignored).compactMap { name, element in
            guard let name, shown.contains(name), !slide.elements.contains(where: { $0.placeholder?.kind == element.placeholder?.kind && element.placeholder != nil }), case .shape(var shape) = element.content, var text = shape.text else { return nil }
            if name != "page-number" {
                guard let declared = document.declarations["\(name)|\(node.odf(ODF.presentation, "use-\(name)-name") ?? "")"], !declared.isEmpty else { return nil }
                var paragraph = text.paragraphs.first ?? .init(); paragraph.runs = [.init(declared, style: paragraph.runs.first?.style ?? paragraph.endTextStyle)]; text.paragraphs = [paragraph]
            }
            guard !text.plainText.isEmpty || text.paragraphs.contains(where: { !$0.runs.isEmpty }) else { return nil }
            var element = element; shape.text = text; shape.geometry = .rectangle; shape.isTextBox = true; element.content = .shape(shape)
            element.id = "\(master)-\(name)"; element.placeholder = nil; return element
        }
    }
}

extension SlideCore.Element {
    /// 本文の枠の、記号を持たない段に「記号なし」と書く。変換先では、マスターの本文の記号を継承するため。
    fileprivate mutating func markUnbulleted() {
        guard let kind = placeholder?.kind, kind != .title, case .shape(var shape) = content, var levels = shape.text?.levelStyles, let first = levels.first else { return }
        if kind != .body { levels += Array(repeating: first, count: max(0, 9 - levels.count)) }
        for i in levels.indices where levels[i].paragraph.bullet == nil { levels[i].paragraph.bullet = Bullet.none }
        shape.text?.levelStyles = levels; content = .shape(shape)
    }
    /// 継承元と同じ値を外す。
    fileprivate mutating func unfill(from base: SlideCore.Element) {
        if fill == base.fill { fill = nil }; if stroke == base.stroke { stroke = nil }; if effects == base.effects { effects = nil }
        guard case .shape(var shape) = content, var text = shape.text, let other = base.text else { return }
        if text.insets == other.insets { text.insets = nil }; if text.verticalAlignment == other.verticalAlignment { text.verticalAlignment = nil }; if text.wrapsText == other.wrapsText { text.wrapsText = nil }
        if text.autofit == other.autofit { text.autofit = nil }; if text.direction == other.direction { text.direction = nil }
        if text.columnCount == other.columnCount, text.columnSpacing == other.columnSpacing { text.columnCount = nil; text.columnSpacing = nil }
        if text.levelStyles == other.levelStyles { text.levelStyles = [] }
        shape.text = text; content = .shape(shape)
    }
}
