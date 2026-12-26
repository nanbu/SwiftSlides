import Foundation
import SlideCore

/// ODPの文書を組み立てる。
struct ODPWriter {
    let presentation: Presentation
    let options: WriteOptions

    func write() throws -> WriteResult {
        try OperationCancellation.check()
        if presentation.sourceFormat == .odp, let storage = presentation.storage { return try ODPEditor(presentation, storage: storage, options: options).write() }
        try ModelValidation.presentation(presentation)
        let source = try presentation.portable(for: .odp), context = ODPWritingContext(source.presentation)
        // 変換で足した要素も確かめる。
        try ModelValidation.presentation(source.presentation)
        for warning in source.warnings { context.warnings.add(warning) }
        try create(source, context)
        try options.checkLosses(context.warnings.result)
        let data = try ZIPWriter.write(context.parts, compress: options.compress, leading: "mimetype")
        return .init(data: data, warnings: context.warnings.result)
    }

    private func create(_ source: PortableDocument, _ context: ODPWritingContext) throws {
        let p = source.presentation
        guard !p.slides.isEmpty else { throw SlideError.invalidModel(detail: "ODPには、スライドが1枚以上必要です") }
        context.namePages(p.slides)
        // マスター。使うレイアウトを一つずつマスターページにする。
        var pages: [String: ODPMasterPage] = [:], order: [ODPMasterPage] = [], masterNodes: [ODFNode] = [], names: Set<String> = []
        let slideStyles = context.automatic, masterStyles = ODFStyles(); context.automatic = masterStyles
        let pageLayout = masterStyles.name(try Self.pageLayout(p), prefix: "PM", attribute: "style:name")
        let notesLayout = masterStyles.name(ODFNode("style:page-layout", [:], [ODFNode("style:page-layout-properties", ["fo:page-width": "540pt", "fo:page-height": "720pt", "style:print-orientation": "portrait"])]), prefix: "PM")
        for slide in p.slides {
            let inheritance = p.inheritance(of: slide), id = inheritance.layout?.id ?? ""
            guard pages[id] == nil else { continue }
            var display = inheritance.layout.map { $0.name.isEmpty ? "Layout" : $0.name } ?? "Default"
            display = display.filter { $0.isLetter || $0.isNumber || $0 == " " }; if display.isEmpty { display = "Layout" }
            let stem = display; var n = 2; while !names.insert(display).inserted { display = "\(stem) \(n)"; n += 1 }
            var page = ODPMasterPage(name: "Master\(pages.count + 1)", displayName: display)
            context.theme = inheritance.master?.theme ?? p.theme; context.palette = source.palette(id); context.slideID = nil
            masterNodes.append(try master(inheritance, page: &page, layout: pageLayout, notes: notesLayout, context))
            pages[id] = page; order.append(page)
        }
        context.automatic = slideStyles
        var pageNodes: [ODFNode] = []
        for slide in p.slides {
            try OperationCancellation.check()
            let inheritance = p.inheritance(of: slide)
            context.theme = inheritance.master?.theme ?? p.theme; context.palette = source.palette(slide.id); context.slideID = slide.id
            pageNodes.append(try context.page(slide, inheritance: inheritance, base: .page(pages[inheritance.layout?.id ?? ""]!)))
        }
        context.slideID = nil; ODPShowSettings.losses(p.showSettings, context.warnings)
        let frames = order.flatMap { page in page.frames.sorted { $0.key < $1.key }.map { key, node in
            var node = node; node["style:name"] = "\(page.name)-\(key)"; node["style:display-name"] = "\(page.displayName)-\(key)"
            if key.hasPrefix("outline"), key != "outline1" { node["style:parent-style-name"] = "\(page.name)-outline1" }
            return node
        } }
        let defaults = ODFNode("style:default-style", ["style:family": "graphic"], [ODFNode("style:graphic-properties", ["draw:stroke": "none", "draw:fill": "none", "fo:wrap-option": "wrap"]), ODFNode("style:paragraph-properties", ["style:writing-mode": "lr-tb"]), ODFNode("style:text-properties", ["fo:font-size": "18pt", "style:font-size-asian": "18pt", "style:font-size-complex": "18pt"])])
        let standard = ODFNode("style:style", ["style:family": "graphic", "style:name": "standard"], [ODFNode("style:graphic-properties", ["draw:stroke": "none", "draw:fill": "none"])])
        let definitions = context.common.nodes, isStyle = { (node: ODFNode) in node.name == "style:style" }
        let version = "1.3"
        context.parts["styles.xml"] = ODFNode("office:document-styles", ["office:version": version], [
            ODFNode("office:styles", [:], definitions.filter { !isStyle($0) } + [defaults, standard] + definitions.filter(isStyle) + frames),
            ODFNode("office:automatic-styles", [:], masterStyles.nodes),
            ODFNode("office:master-styles", [:], [ODFNode("draw:layer-set", [:], ["layout", "background", "backgroundobjects", "controls", "measurelines"].map { ODFNode("draw:layer", ["draw:name": $0]) })] + masterNodes)]).document
        context.parts["content.xml"] = ODFNode("office:document-content", ["office:version": version], [ODFNode("office:automatic-styles", [:], context.automatic.nodes), ODFNode("office:body", [:], [ODFNode("office:presentation", [:], pageNodes + (ODPShowSettings.node(p.showSettings).map { [$0] } ?? []))])]).document
        context.parts["meta.xml"] = try ODFNode("office:document-meta", ["office:version": version], [ODFNode("office:meta", [:], [ODFNode("meta:generator", text: "SwiftSlides")] + Self.metadata(p.metadata, context.warnings))]).document
        context.parts["mimetype"] = Data(ODF.mime.utf8)
        var entries = ["/": ODF.mime].merging(context.types) { $1 }
        for name in ["content.xml", "styles.xml", "meta.xml"] { entries[name] = "text/xml" }
        context.parts["META-INF/manifest.xml"] = try Self.manifest(entries, version: version)
    }
    static func pageLayout(_ p: Presentation) throws -> ODFNode {
        ODFNode("style:page-layout", [:], [ODFNode("style:page-layout-properties", ["fo:page-width": try ODFValue.points(p.size.width), "fo:page-height": try ODFValue.points(p.size.height), "fo:margin-top": "0pt", "fo:margin-bottom": "0pt", "fo:margin-left": "0pt", "fo:margin-right": "0pt",
            "style:print-orientation": p.size.width >= p.size.height ? "landscape" : "portrait", "style:first-page-number": p.firstSlideNumber.map(String.init)])])
    }
    /// `meta.xml`の要素の名前と値。値がなければ書かない。
    static func properties(_ m: Metadata) throws -> [(name: String, value: String?)] {
        // 作った人が分からず、保存した人だけが分かるときは、空の値で区別する。
        [("dc:title", m.title), ("dc:subject", m.subject), ("meta:initial-creator", m.creator ?? m.lastModifiedBy.map { _ in "" }), ("dc:creator", m.lastModifiedBy),
         ("dc:description", m.description), ("meta:keyword", m.keywords), ("meta:creation-date", try m.created.map(DocumentDate.string)), ("dc:date", try m.modified.map(DocumentDate.string)),
         ("meta:print-date", try m.lastPrinted.map(DocumentDate.string)), ("meta:editing-cycles", isCount(m.revision) ? m.revision : nil), ("dc:language", m.language)]
    }
    private static func isCount(_ value: String?) -> Bool { value.map { !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } } ?? false }
    static func metadata(_ m: Metadata, _ warnings: WarningCollector) throws -> [ODFNode] {
        losses(m, warnings)
        return try properties(m).compactMap { name, value in value.map { ODFNode(name, text: $0) } } + m.customProperties.map(ODPCustomProperties.node)
    }
    static func losses(_ m: Metadata, since old: Metadata = .init(), _ warnings: WarningCollector) {
        let missing = [("category", "分類", m.category, old.category), ("contentStatus", "状態", m.contentStatus, old.contentStatus), ("version", "版", m.version, old.version),
                       ("identifier", "識別子", m.identifier, old.identifier), ("revision", "整数ではない改訂の番号", isCount(m.revision) ? nil : m.revision, old.revision)]
        for (name, label, value, old) in missing where value != old && value?.isEmpty == false {
            warnings.add(.droppedContent, part: "meta.xml", element: name, message: "文書情報の\(label)はODPに保存できません", feature: "MTA-001")
        }
    }
    static func manifest(_ entries: [String: String], version: String) throws -> Data {
        let ns = ODF.manifest
        var text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<manifest:manifest xmlns:manifest=\"\(ns)\" manifest:version=\"\(version)\">"
        for (path, type) in entries.sorted(by: { $0.key < $1.key }) { text += "<manifest:file-entry manifest:full-path=\"\(escapeXML(path))\"\(path == "/" ? " manifest:version=\"\(version)\"" : "") manifest:media-type=\"\(escapeXML(type))\"/>" }
        return Data((text + "</manifest:manifest>").utf8)
    }

    private func master(_ inheritance: SlideInheritance, page: inout ODPMasterPage, layout: String, notes: String, _ context: ODPWritingContext) throws -> ODFNode {
        let source = (inheritance.layout?.elements ?? []) + (inheritance.master?.elements ?? [])
        func inherited(_ kinds: [Placeholder.Kind]) -> Element? { source.first { $0.placeholder.map { kinds.contains($0.kind) } ?? false }.flatMap { inheritance.inherited(by: $0.placeholder!) } }
        let base = Array(repeating: TextLevelStyle(text: ODPWritingContext.defaultText), count: 9)
        var frames: [ODFNode] = []
        for (name, kinds) in [("title", [Placeholder.Kind.title, .centeredTitle]), ("subtitle", [.subtitle]), ("outline", [.body, .object])] {
            let element = inherited(kinds), levels = (element?.text?.levelStyles ?? []).overlaying(on: base)
            if name == "outline" {
                for index in 0..<9 {
                    var node = try context.inheritedStyle(element, levels: ODPWritingContext.outline(levels, from: index), family: "presentation", element: "")
                    if index == 0 {
                        // 箇条書きの記号と余白は、全段を一つ目の書式に持たせる。
                        var list = ODFNode("text:list-style"); list.children = try context.listLevels(levels, element: "")
                        if let i = node.children.firstIndex(where: { $0.name == "style:graphic-properties" }) { node.children[i].children.append(list) }
                    } else { node.children.removeAll { $0.name == "style:graphic-properties" } }
                    page.frames["outline\(index + 1)"] = node
                }
            } else { page.frames[name] = try context.inheritedStyle(element, levels: levels, family: "presentation", element: "") }
            guard let element, let placed = element.frame, inheritance.layout?.elements.contains(where: { $0.placeholder.map { kinds.contains($0.kind) } ?? false }) == true else { continue }
            var probe = Element(id: "", content: .shape(.init())); probe.frame = placed; probe.rotation = element.rotation
            frames.append(ODFNode("draw:frame", try context.placement(probe).merging(["draw:layer": "backgroundobjects", "presentation:class": name, "presentation:placeholder": "true", "presentation:style-name": "\(page.name)-\(name == "outline" ? "outline1" : name)"]) { $1 }.mapValues { $0 }, [ODFNode("draw:text-box")]))
        }
        page.frames["notes"] = try context.inheritedStyle(nil, levels: [TextLevelStyle(text: ODPWritingContext.defaultText.overlaying(.init(font: .init(size: 12))))], family: "presentation", element: "")
        let shown = (inheritance.layout?.showsMasterShapes ?? true ? inheritance.master?.elements ?? [] : []) + (inheritance.layout?.elements ?? [])
        // マスターに置く図形のリンクは、番号の付かない場所からは参照できない。
        context.identify(shown.filter { $0.placeholder == nil })
        var shapes = try shown.filter { $0.placeholder == nil }.map { try context.node($0, inheritance: nil, base: .page(page)) }
        for i in shapes.indices { shapes[i]["draw:layer"] = "backgroundobjects" }
        let background = try context.fill(inheritance.layout?.background ?? inheritance.master?.background ?? .solid(.theme(.background1)), element: "")
        let style = context.automatic.name(ODFNode("style:style", ["style:family": "drawing-page"], [ODFNode("style:drawing-page-properties", background.merging(["draw:background-size": "border"]) { $1 }.mapValues { $0 })]), prefix: "Mdp")
        return ODFNode("style:master-page", ["style:name": page.name, "style:display-name": page.displayName, "style:page-layout-name": layout, "draw:style-name": style], shapes + frames + [ODFNode("presentation:notes", ["style:page-layout-name": notes])])
    }
}

extension ODPWritingContext {
    /// 段ごとの箇条書きの書式。
    func listLevels(_ levels: [TextLevelStyle], element: String) throws -> [ODFNode] {
        try levels.enumerated().map { index, level in try self.level(index, level.paragraph.bullet ?? .none, margin: level.paragraph.leftMargin ?? 0, indent: level.paragraph.indent ?? 0, size: level.text.font.size ?? 18, element: element) }
    }
    /// リンク先になれるように、重ならない名前を割り当てる。
    func namePages(_ slides: [Slide]) {
        var used: Set<String> = []
        for (index, slide) in slides.enumerated() {
            var name = slide.name
            if name.isEmpty || used.contains(name) { name = "page\(index + 1)"; while used.contains(name) || slides.contains(where: { $0.name == name && $0.id != slide.id }) { name += "-1" } }
            used.insert(name); pageNames[slide.id] = name
        }
    }
    private func nextIdentifier() -> String {
        repeat { nextShape += 1 } while isTaken("shape\(nextShape)")
        return "shape\(nextShape)"
    }
    /// 接続線が指す要素に、文書の中で重ならない名前を付ける。
    func identify(_ elements: [Element]) {
        func visit(_ element: Element) {
            if case .connector(let connector) = element.content { for end in [connector.start, connector.end] {
                switch end { case .edge(_, let id), .site(_, let id): if shapeIDs[id] == nil { shapeIDs[id] = identifiers[id] ?? nextIdentifier() }; case .point: break }
            } }
            element.children.forEach(visit)
        }
        shapeIDs = [:]; elements.forEach(visit)
        func all(_ elements: [Element]) -> Set<String> { elements.reduce(into: []) { $0.insert($1.id); $0.formUnion(all($1.children)) } }
        let present = all(elements); shapeIDs = shapeIDs.filter { present.contains($0.key) }
        func collect(_ elements: [Element]) { for element in elements { if shapeIDs[element.id] != nil { connectionTargets[element.id] = element }; collect(element.children) } }
        connectionTargets = [:]; collect(elements)
    }

    // MARK: ページ

    /// ページの書式。切り替え・背景・表示の有無を持つ。
    func pageStyle(_ slide: Slide, isNew: Bool) throws -> ODFNode {
        var properties = try fill(slide.background, element: ""), children: [ODFNode] = []
        if slide.background != nil { properties["draw:background-size"] = "border" }
        if slide.isHidden { properties["presentation:visibility"] = "hidden" }
        if let shows = slide.showsMasterShapes { properties["presentation:background-objects-visible"] = shows ? "true" : "false" }
        if isNew {
            properties["presentation:background-visible"] = "true"; properties["presentation:background-objects-visible"] = properties["presentation:background-objects-visible"] ?? "true"
            for name in ["footer", "page-number", "date-time"] { properties["presentation:display-\(name)"] = "false" }
        }
        if let transition = slide.transition {
            let effect = transition.effect, direction = effect.options["dir"] ?? "l"
            let edges = ["l": "fromRight", "r": "fromLeft", "u": "fromBottom", "d": "fromTop"]
            switch effect.name {
            case "cut": properties["presentation:transition-style"] = "none"
            case "fade": properties["smil:type"] = "fade"; properties["smil:subtype"] = "crossfade"
            case "dissolve": properties["smil:type"] = "dissolve"
            case "push": properties["smil:type"] = "pushWipe"; properties["smil:subtype"] = edges[direction]
            case "cover": properties["smil:type"] = "slideWipe"; properties["smil:subtype"] = edges[direction]
            // 引くときは、終わる辺を始まりの向きとして逆に再生する。
            case "pull": properties["smil:type"] = "slideWipe"; properties["smil:subtype"] = ["l": "fromLeft", "r": "fromRight", "u": "fromTop", "d": "fromBottom"][direction]; properties["smil:direction"] = "reverse"
            case "wipe":
                properties["smil:type"] = "barWipe"; properties["smil:subtype"] = ["l", "r"].contains(direction) ? "leftToRight" : "topToBottom"
                if ["l", "u"].contains(direction) { properties["smil:direction"] = "reverse" }
            default: properties["smil:type"] = "fade"; properties["smil:subtype"] = "crossfade"; lose("ANI-001", "画面切り替え\(effect.name)を、フェードにします", substituted: true)
            }
            if let after = transition.advancesAfter {
                guard after >= .zero else { throw SlideError.invalidModel(detail: "画面切り替えの時間が負です") }
                properties["presentation:transition-type"] = "automatic"; properties["presentation:duration"] = "PT\(try ODFValue.duration(after))S"
            }
            if !transition.advancesOnClick { lose("ANI-002", "クリックで進まない指定は残りません", substituted: true) }
            if let duration = transition.duration {
                guard duration >= .zero else { throw SlideError.invalidModel(detail: "画面切り替えの時間が負です") }
                properties["presentation:transition-speed"] = duration < .seconds(1) ? "fast" : duration < .seconds(3) ? "medium" : "slow"
            }
            if let sound = transition.sound { children.append(ODFNode("presentation:sound", ["xlink:href": try reference(sound, folder: "Media"), "xlink:type": "simple", "xlink:show": "new", "xlink:actuate": "onRequest"])) }
        }
        return ODFNode("style:style", ["style:family": "drawing-page"], properties.isEmpty && children.isEmpty ? [] : [ODFNode("style:drawing-page-properties", properties.mapValues { $0 }, children)])
    }
    func transitionTiming(_ slide: Slide) throws -> [ODFNode] {
        guard let transition = slide.transition, let duration = transition.duration, transition.effect.name != "cut" else { return [] }
        let style = try pageStyle(slide, isNew: false).children.first?.attributes ?? [:]
        return [ODFNode("anim:transitionFilter", ["smil:dur": "\(try ODFValue.duration(duration))s", "smil:type": style["smil:type"], "smil:subtype": style["smil:subtype"], "smil:direction": style["smil:direction"]])]
    }
    func notes(_ body: TextBody, base: ODPBase) throws -> ODFNode {
        let paragraphs = try self.body(body, levels: [TextLevelStyle(text: Self.defaultText.overlaying(.init(font: .init(size: 12))))], element: "")
        let style = (base.page.map { "\($0.name)-notes" } ?? notesStyle).map { automatic.name(ODFNode("style:style", ["style:family": "presentation", "style:parent-style-name": $0]), prefix: "pr") }
        return ODFNode("presentation:notes", [:], [ODFNode("draw:page-thumbnail", ["draw:layer": "layout", "svg:x": "54pt", "svg:y": "54pt", "svg:width": "432pt", "svg:height": "243pt", "presentation:class": "page"]),
            ODFNode("draw:frame", ["presentation:style-name": style, "draw:layer": "layout", "svg:x": "54pt", "svg:y": "342pt", "svg:width": "432pt", "svg:height": "324pt", "presentation:class": "notes", "presentation:placeholder": body.plainText.isEmpty ? "true" : nil], [ODFNode("draw:text-box", [:], paragraphs)])])
    }
    func comment(_ comment: SlideComment) throws -> ODFNode {
        if comment.anchor != .slide { lose("REV-001", "コメントを付けた要素の指定は残りません", substituted: true) }
        if !comment.replies.isEmpty { lose("REV-002", "コメントの返信は残りません") }
        let position = comment.position ?? .init(x: 0, y: 0)
        var node = ODFNode("office:annotation", ["svg:x": try ODFValue.points(position.x), "svg:y": try ODFValue.points(position.y), "loext:resolved": comment.isResolved ? "true" : nil], [ODFNode("dc:creator", text: comment.author.name)])
        if let created = comment.created { node.children.append(ODFNode("dc:date", text: created.formatted(.iso8601))) }
        node.children.append(ODFNode("meta:creator-initials", text: comment.author.initials))
        node.children += comment.text.paragraphs.map { paragraph in var p = ODFNode("text:p"); p.content = Self.inline(paragraph.plainText); return p }
        return node
    }
    func page(_ slide: Slide, inheritance: SlideInheritance?, base: ODPBase, masterName: String? = nil) throws -> ODFNode {
        identify(slide.elements)
        if !slide.animations.isEmpty { lose("ANI-005", "アニメーションは残りません") }
        let style = try pageStyle(slide, isNew: true), name = pageNames[slide.id]
        var node = ODFNode("draw:page", ["draw:name": name, "draw:master-page-name": base.page?.name ?? masterName])
        if !style.children.isEmpty { node["draw:style-name"] = automatic.name(style, prefix: "dp") }
        let timing = try transitionTiming(slide)
        node.children = try slide.elements.map { try self.node($0, inheritance: inheritance, base: base) } + slide.comments.map(comment)
            + (timing.isEmpty ? [] : [ODFNode("anim:par", ["presentation:node-type": "timing-root"], [ODFNode("anim:par", ["smil:begin": "0s"], timing)])]) + (slide.notes.map { [try notes($0, base: base)] } ?? [])
        return node
    }
}
