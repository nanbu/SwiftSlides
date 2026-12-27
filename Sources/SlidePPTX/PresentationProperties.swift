import Foundation
import SlideCore

/// セクションと、発表・印刷の設定。
enum PresentationPropertiesXML {
    static let sectionNamespace = "http://schemas.microsoft.com/office/powerpoint/2010/main"
    static let sectionURI = "{521415D9-36F7-43E2-AB2F-B90AF26B5E84}"
    static let contentType = "application/vnd.openxmlformats-officedocument.presentationml.presProps+xml"
    static let order = ["htmlPubPr", "webPr", "prnPr", "showPr", "clrMru", "extLst"]
    static let showOrder = modes + ranges + ["penClr", "extLst"]
    static let modes = ["present", "browse", "kiosk"], ranges = ["sldAll", "sldRg", "custShow"]
    static let contents: [String: PrintSettings.Content] = ["slides": .slides, "handouts1": .handouts(slidesPerPage: 1), "handouts2": .handouts(slidesPerPage: 2), "handouts3": .handouts(slidesPerPage: 3), "handouts4": .handouts(slidesPerPage: 4),
                                                            "handouts6": .handouts(slidesPerPage: 6), "handouts9": .handouts(slidesPerPage: 9), "notes": .notes, "outline": .outline]
    static let colors: [String: PrintSettings.ColorMode] = ["clr": .color, "gray": .grayscale, "bw": .blackAndWhite]
}
extension PPTXReader {
    func sections(_ root: MarkupNode, slides: [String]) -> [SlideSection] {
        let known = Set(slides); var ids: Set<String> = []
        let list = root.descendants("sectionLst", ns: PresentationPropertiesXML.sectionNamespace).first?.children.filter { $0.name == "section" } ?? []
        return list.enumerated().map { index, node in
            var id = node.attr("id") ?? ""
            // 欠けた番号と重なった番号は、読むたびに同じ値で補う。
            if id.isEmpty || !ids.insert(id).inserted { let digits = String(index); id = "{00000000-0000-4000-8000-\(String(repeating: "0", count: max(0, 12 - digits.count)))\(digits)}"; ids.insert(id) }
            return .init(name: node.attr("name") ?? "", slideIDs: node.descendants("sldId", ns: PresentationPropertiesXML.sectionNamespace).compactMap { $0.attr("id") }.filter(known.contains), rawID: id)
        }
    }
    func showSettings(_ node: MarkupNode?, part: String) -> SlideShowSettings? {
        guard let node else { return nil }
        var result = SlideShowSettings(loops: on(node.attr("loop")), playsNarration: on(node.attr("showNarration")), playsAnimations: boolean(node.attr("showAnimation")) ?? true, usesTimings: boolean(node.attr("useTimings")) ?? true)
        if let browse = node.child("browse") { result.mode = .window(showsScrollbar: boolean(browse.attr("showScrollbar")) ?? true) }
        if let kiosk = node.child("kiosk") { result.mode = .kiosk(restartAfter: .milliseconds(kiosk.attr("restart").flatMap(UInt32.init) ?? 300_000)) }
        if let range = node.child("sldRg") {
            if let first = range.attr("st").flatMap(Int.init), let last = range.attr("end").flatMap(Int.init), first >= 1, last >= first { result.range = .slides(first - 1..<last) }
            else { warn(part, range, .uninterpretedFormatting, "範囲の番号を読めません", feature: "SHW-004") }
        }
        if let show = node.child("custShow") {
            if let id = show.attr("id").flatMap(Int.init) { result.range = .customShow(id: id) } else { warn(part, show, .uninterpretedFormatting, "目的別スライドショーの番号を読めません", feature: "SHW-004") }
        }
        result.penColor = color(node.child("penClr"), part: part)
        return result
    }
    func printSettings(_ node: MarkupNode?) -> PrintSettings? {
        guard let node else { return nil }
        return .init(content: PresentationPropertiesXML.contents[node.attr("prnWhat") ?? "slides"] ?? .slides, colorMode: PresentationPropertiesXML.colors[node.attr("clrMode") ?? "clr"] ?? .color,
                     includesHiddenSlides: on(node.attr("hiddenSlides")), scalesToFitPaper: on(node.attr("scaleToFitPaper")), framesSlides: on(node.attr("frameSlides")))
    }
}
extension PPTXWriter {
    /// セクションの一覧を、スライドの並びに合わせて書く。`numbers`はスライドのIDから引く、文書の中の番号。
    func writeSections(_ main: MarkupNode, numbers: [String: String], strict: Bool) throws {
        let ns = PresentationPropertiesXML.sectionNamespace, wanted = SlideSection.arrange(presentation.sections, slides: presentation.slides.map(\.id))
        guard Set(wanted.map(\.id)).count == wanted.count else { throw SlideError.invalidModel(detail: "セクションのIDが重複しています") }
        for section in wanted { try ModelValidation.string(section.name) }
        func node(_ name: String) -> MarkupNode { .init(name: name, namespace: ns, qualifiedName: "p14:" + name, namespaces: ["p14": ns]) }
        let existing = main.descendants("sectionLst", ns: ns).first
        guard existing != nil || !wanted.isEmpty else { return }
        if wanted.isEmpty {
            guard let extensions = main.child("extLst") else { return }
            extensions.content.removeAll { if case .node(let child) = $0 { child.children.contains { $0 === existing } } else { false } }
            if extensions.children.isEmpty { main.replace("extLst", with: nil) }
            return
        }
        let list: MarkupNode
        if let existing { list = existing } else {
            list = node("sectionLst")
            let item = PPTXXML(strict: strict).p("ext", ["uri": PresentationPropertiesXML.sectionURI], [list])
            if let extensions = main.child("extLst") { extensions.content.append(.node(item)) } else { main.insert(PPTXXML(strict: strict).p("extLst", [:], [item]), order: Self.presentationOrder) }
        }
        let old = Dictionary(list.children.compactMap { child in child.attr("id").map { ($0, child) } }, uniquingKeysWith: { first, _ in first })
        list.content = wanted.map { section in
            let item = old[section.id] ?? node("section")
            item.set("name", section.name); item.set("id", section.id)
            let holder = item.children.first { $0.name == "sldIdLst" } ?? node("sldIdLst"), entries = Dictionary(holder.children.compactMap { child in child.attr("id").map { ($0, child) } }, uniquingKeysWith: { first, _ in first })
            holder.content = section.slideIDs.compactMap { numbers[$0] }.map { number in
                let entry = entries[number] ?? node("sldId"); entry.set("id", number); return .node(entry)
            }
            if !item.children.contains(where: { $0 === holder }) { item.content.insert(.node(holder), at: 0) }
            return .node(item)
        }
    }
    /// 発表と印刷の設定を、変えた分だけ書く。
    func writePresentationProperties(main: MarkupNode, mainPart: String, rels: MarkupNode, strict: Bool) throws {
        let old = presentation.storage?.original, show = presentation.showSettings, print = presentation.printSettings
        guard show != old?.showSettings || print != old?.printSettings else { return }
        let xml = PPTXXML(strict: strict)
        let existing = try rels.children.first { $0.attr("Type")?.hasSuffix("/presProps") == true }.flatMap { $0.attr("Target") }.map { try OPCPackage.resolve($0, from: mainPart) }
        let path = existing ?? (parts["ppt/presProps.xml"] == nil ? "ppt/presProps.xml" : unique("ppt", "xml"))
        let root = try existing.map(parse) ?? MarkupNode.parse(Data(PPTXXML.envelope("presentationPr", "", strict: strict).utf8), part: path, limits: .init())
        if show != old?.showSettings {
            if let show {
                let node = root.child("showPr") ?? xml.p("showPr")
                try update(node, show, main: main, xml: xml)
                root.replace("showPr", with: nil); root.insert(node, order: PresentationPropertiesXML.order)
            } else { root.replace("showPr", with: nil) }
        }
        if print != old?.printSettings {
            if let print {
                guard let content = PresentationPropertiesXML.contents.first(where: { $0.value == print.content })?.key else { throw SlideError.invalidModel(detail: "配布資料の1ページのスライドの数は、1・2・3・4・6・9です") }
                let node = root.child("prnPr") ?? xml.p("prnPr")
                node.set("prnWhat", content == "slides" ? nil : content); node.set("clrMode", print.colorMode == .color ? nil : PresentationPropertiesXML.colors.first { $0.value == print.colorMode }!.key)
                for (name, value) in [("hiddenSlides", print.includesHiddenSlides), ("scaleToFitPaper", print.scalesToFitPaper), ("frameSlides", print.framesSlides)] { node.set(name, value ? "1" : nil) }
                root.replace("prnPr", with: nil); root.insert(node, order: PresentationPropertiesXML.order)
            } else { root.replace("prnPr", with: nil) }
        }
        put(path, root.xml, type: existing == nil ? PresentationPropertiesXML.contentType : nil)
        if existing == nil { try addRelationship(rels, type: "presProps", target: "/" + path, strict: strict) }
    }
    private func update(_ node: MarkupNode, _ show: SlideShowSettings, main: MarkupNode, xml: PPTXXML) throws {
        node.set("loop", show.loops ? "1" : nil); node.set("showNarration", show.playsNarration ? "1" : nil)
        node.set("showAnimation", show.playsAnimations ? nil : "0"); node.set("useTimings", show.usesTimings ? nil : "0")
        let mode: MarkupNode, range: MarkupNode
        switch show.mode {
        case .presenter: mode = xml.p("present")
        case .window(let scrollbar): mode = xml.p("browse", ["showScrollbar": scrollbar ? nil : "0"])
        case .kiosk(let time):
            mode = xml.p("kiosk", ["restart": time == .seconds(300) ? nil : String(try time.milliseconds("最初に戻るまでの時間"))])
        }
        switch show.range {
        case .all: range = xml.p("sldAll")
        case .slides(let positions):
            guard !positions.isEmpty, positions.lowerBound >= 0, positions.upperBound <= presentation.slides.count else { throw SlideError.invalidModel(detail: "発表するスライドの範囲が、文書の枚数に合いません") }
            range = xml.p("sldRg", ["st": String(positions.lowerBound + 1), "end": String(positions.upperBound)])
        case .customShow(let id):
            guard main.descendants("custShow").contains(where: { $0.attr("id") == String(id) }) else { throw SlideError.invalidModel(detail: "番号\(id)の目的別スライドショーがありません") }
            range = xml.p("custShow", ["id": String(id)])
        }
        let pen = try show.penColor.map { xml.p("penClr", [:], [try xml.color($0)]) }
        let kept = node.children.filter { !PresentationPropertiesXML.showOrder.contains($0.name) || $0.name == "extLst" }
        node.content = ([mode, range] + (pen.map { [$0] } ?? []) + kept).map(MarkupNode.Content.node)
    }
}
