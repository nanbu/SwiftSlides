import Foundation
import SlideCore

/// `.keyx`（Keynote Interchange Format 1.0）を組み立てる。
struct KIFWriter {
    let presentation: Presentation
    let options: WriteOptions

    func write() throws -> WriteResult {
        try OperationCancellation.check()
        try ModelValidation.presentation(presentation)
        let source = try presentation.portable(for: .keyx), context = KIFContext(source.presentation)
        try ModelValidation.presentation(source.presentation)
        for warning in source.warnings { context.warnings.add(warning) }
        let main = try document(source, context)
        try options.checkLosses(context.warnings.result)
        var parts = context.parts
        parts["main.json"] = try main.data()
        parts["manifest.json"] = try KIFValue.object(["package_version": "1.0"]).data()
        parts["presets.json"] = try KIFValue.array([]).data()
        return .init(data: try ZIPWriter.write(parts, compress: options.compress, leading: "main.json"), warnings: context.warnings.result)
    }

    /// 同じレイアウトを使い、マスターの図形の表示も同じスライドの組。
    private struct Page { var layoutID: String; var showsShapes: Bool; var identifier: String; var slides: [Slide] = []; var templates: [(role: KIFRole, element: Element)] = [] }

    private func document(_ source: PortableDocument, _ context: KIFContext) throws -> KIFValue {
        let p = source.presentation
        guard !p.slides.isEmpty else { throw SlideError.invalidModel(detail: "Keynoteには、スライドが1枚以上必要です") }
        var info = p.metadata; info.customProperties = []
        if info != Metadata() { context.lose("MTA-001", "題名や作成者などの文書情報は残りません") }
        if !p.metadata.customProperties.isEmpty { context.lose("MTA-002", "独自のプロパティは残りません") }
        if let show = p.showSettings {
            if show.loops || show.mode != .presenter || !show.playsAnimations || !show.usesTimings { context.lose("SHW-003", "発表の進め方の設定は残りません") }
            if show.range != .all { context.lose("SHW-004", "発表に使うスライドの範囲は残りません") }
            if show.penColor != nil { context.lose("SHW-005", "ペンの色は残りません") }
        }
        if let first = p.firstSlideNumber, first != 1 { context.lose("DOC-008", "最初のスライドの番号は残りません") }
        for (index, slide) in p.slides.enumerated() { context.slideIdentifiers[slide.id] = "slide-\(index + 1)" }
        var pages: [Page] = [], pageOf: [String: Int] = [:]
        for slide in p.slides {
            let id = p.inheritance(of: slide).layout?.id ?? "", shows = slide.showsMasterShapes ?? true
            if !pages.contains(where: { $0.layoutID == id && $0.showsShapes == shows }) { pages.append(.init(layoutID: id, showsShapes: shows, identifier: "layout-\(pages.count + 1)")) }
            let index = pages.firstIndex { $0.layoutID == id && $0.showsShapes == shows }!
            pages[index].slides.append(slide); pageOf[slide.id] = index
        }
        func use(_ inheritance: SlideInheritance, _ id: String, slideID: String?) { context.theme = inheritance.master?.theme ?? p.theme; context.palette = source.palette(id); context.slideID = slideID }
        var names: Set<String> = [], layouts: [KIFValue] = []
        for index in pages.indices {
            let inheritance = p.inheritance(of: pages[index].slides[0])
            // 決まった役目の枠は、使うスライドがあるレイアウトにだけ置く。
            for role in KIFRole.allCases {
                guard let (slide, element) = pages[index].slides.lazy.compactMap({ slide in Self.element(of: role, in: slide).map { (slide, $0) } }).first else { continue }
                var template = try element.placeholder.flatMap { inheritance.inherited(by: $0) }.flatMap { $0.frame == nil ? nil : $0 } ?? KIFContext.resolved(element, in: p.inheritance(of: slide))
                template.id = "\(pages[index].identifier)-\(role.rawValue)"; template.placeholder = nil; template.link = nil; template.isHidden = false
                if case .shape(var shape) = template.content { shape.text?.paragraphs = [.init()]; shape.isTextBox = true; template.content = .shape(shape) }
                pages[index].templates.append((role, template))
            }
            use(inheritance, inheritance.layout?.id ?? "", slideID: nil)
            layouts.append(try layout(pages[index], inheritance, names: &names, context))
        }
        var slides: [KIFValue] = []
        for slide in p.slides {
            try OperationCancellation.check()
            let inheritance = p.inheritance(of: slide); use(inheritance, slide.id, slideID: slide.id)
            slides.append(try self.slide(slide, pages[pageOf[slide.id]!], inheritance, context))
        }
        context.slideID = nil
        return .object(["type_identifier": "com.apple.apps.content-language.presentation", "slide_size": .size(p.size), "slides": .array(slides),
                        "theme": .object(["name": "White", "locale": "en_US", "slide_layouts": .array(layouts)])])
    }
    private static func element(of role: KIFRole, in slide: Slide) -> Element? { slide.elements.first { KIFRole($0) == role } }
    private static func entry(_ object: KIFValue, role: KIFRole? = nil, isVisible: Bool = true, source: KIFValue = "user") -> KIFValue {
        var object = object
        // Keynoteのスライド番号の枠は題名と説明を持たない。表示しないと書いても、読み込みで警告が出る。
        if role == .slideNumber { object = .object(object.members.mapValues { .object($0.members.filter { !["title", "caption"].contains($0.key) }) }) }
        return .make(["object": object, "source_kind": role == nil ? source : "placeholder", "placeholder_info": role?.information(isVisible: isVisible)])
    }

    private func layout(_ page: Page, _ inheritance: SlideInheritance, names: inout Set<String>, _ context: KIFContext) throws -> KIFValue {
        let layout = inheritance.layout, master = inheritance.master
        let stem = layout.map { $0.name.isEmpty ? "Layout" : $0.name } ?? "Default"; var name = stem, n = 2
        while !names.insert(name).inserted { name = "\(stem) \(n)"; n += 1 }
        let shown = page.showsShapes ? ((layout?.showsMasterShapes ?? true ? master?.elements ?? [] : []) + (layout?.elements ?? [])).filter { $0.placeholder == nil } : []
        context.identifiers = [:]; context.identify(shown); context.identify(page.templates.map(\.element))
        var contents = try shown.compactMap { try context.object($0, siblings: shown, inheritance: nil).map { Self.entry($0) } }
        for (role, element) in page.templates { if let value = try context.object(element, siblings: [], inheritance: nil) { contents.append(Self.entry(value, role: role)) } }
        let background = layout?.background ?? master?.background ?? .solid(.theme(.background1))
        return .object(["name": .string(name), "identifier": .string(page.identifier), "contents": .array(contents), "slide_objects_layer_with_layout": false,
                        "background": .one("standard", try context.fill(background, size: presentation.size, element: ""))])
    }

    private func slide(_ slide: Slide, _ page: Page, _ inheritance: SlideInheritance, _ context: KIFContext) throws -> KIFValue {
        if slide.isHidden { context.lose("DOC-002", "非表示のスライドを、表示するスライドにします", substituted: true) }
        if !slide.name.isEmpty { context.note("スライドの名前は残りません", feature: "DOC-002") }
        if slide.transition != nil { context.lose("ANI-001", "画面切り替えは残りません") }
        if !slide.animations.isEmpty { context.lose("ANI-005", "アニメーションは残りません") }
        if !slide.comments.isEmpty { context.lose("REV-001", "コメントは残りません") }
        context.identifiers = [:]; context.identify(slide.elements)
        var contents: [KIFValue] = [], used: Set<KIFRole> = []
        for (role, template) in page.templates where Self.element(of: role, in: slide) == nil {
            // 列挙しない枠は、レイアウトから現れる。使わないスライドでは表示しないと書く。
            context.identify([template])
            if let value = try context.object(template, siblings: [], inheritance: nil) { contents.append(Self.entry(value, role: role, isVisible: false)) }
        }
        for element in slide.elements {
            var element = element, role = KIFRole(element)
            if let value = role, !used.insert(value).inserted { role = nil }
            let isVisible = !element.isHidden
            if let role {
                element.isHidden = false
                if case .shape(var shape) = element.content {
                    // レイアウトの枠と同じ種類の要素にする。
                    shape.isTextBox = true
                    if role == .slideNumber, var body = shape.text {
                        // 番号はKeynoteが更新する。表示中の番号は文字で書く。
                        for i in body.paragraphs.indices { for j in body.paragraphs[i].runs.indices { let run = body.paragraphs[i].runs[j]; body.paragraphs[i].runs[j] = TextRun(run.text, style: run.style) } }
                        shape.text = body
                    }
                    element.content = .shape(shape)
                }
            } else if let kind = element.placeholder?.kind { context.note("題名とスライド番号のほかの枠（\(kind.rawValue)など）は、普通の要素にします", feature: "STY-002") }
            guard let value = try context.object(element, siblings: slide.elements, inheritance: inheritance) else { continue }
            contents.append(Self.entry(value, role: role, isVisible: isVisible))
        }
        var note: KIFValue?
        if let body = slide.notes, !body.plainText.isEmpty {
            context.note("ノートの文字の書式は残りません", feature: "DOC-009")
            let lines = body.paragraphs.flatMap { $0.plainText.replacingOccurrences(of: "\u{0B}", with: "\n").components(separatedBy: "\n") }
            note = .one("paragraphs", .array(lines.enumerated().map { .make(["break_type": $0 == lines.count - 1 ? "none" : "para", "contents": $1.isEmpty ? nil : .array([.one("run", .object(["string": .string($1)]))])]) }))
        }
        let background: KIFValue? = switch slide.background { case nil: nil; case .some(.none): .null; case .some(let fill): .one("standard", try context.fill(fill, size: presentation.size, element: "")) }
        return .make(["identifier": .string(context.slideIdentifiers[slide.id]!), "layout": .string(page.identifier), "contents": .array(contents), "background": background, "note": note])
    }
}

/// 書き出し専用のcodec。
package struct KeynoteInterchangeCodec: PresentationCodec {
    package let format = PresentationFormat.keyx
    package init() {}
    package var capabilities: CodecCapabilities {
        .init(format: .keyx, operations: [.inspect: .unsupported, .read: .unsupported, .create: .partial, .edit: .unsupported, .preserve: .unsupported, .convert: .partial, .render: .unsupported, .play: .unsupported],
              notes: "Keynote Interchange Format 1.0の書き出し専用。画面切り替え・アニメーション・コメントなど、書式に置き場所のない内容は損失として報告します", features: KeynoteFeatureCapabilities.features(for: .keyx))
    }
    private var readingError: SlideError { .unsupportedContainer(detail: "Keynote Interchange Format（.keyx）は書き出し専用です。読み取りには対応していません") }
    package func inspect(_ data: Data, options: InspectOptions = .init()) throws -> PresentationSummary { throw readingError }
    package func read(_ data: Data, options: ReadOptions) throws -> ReadResult { throw readingError }
    package func write(_ presentation: Presentation, options: WriteOptions) throws -> WriteResult { try KIFWriter(presentation: presentation, options: options).write() }
}
extension Codec {
    /// Keynoteの交換用の形式（`.keyx`）。書き出し専用で、Keynote 16以降が開く。
    public static let keyx = Codec(KeynoteInterchangeCodec())
}
