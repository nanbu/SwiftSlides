import Foundation
import Testing
import SwiftSlides

private let templates = ["python-pptx.pptx", "strict.pptx", "advanced-reading.pptx", "reading-models-strict.pptx"]
private func rewritten(_ data: Data, _ edit: (inout [String: Data]) throws -> Void) throws -> Data { var p = try parts(data); try edit(&p); return try ZIPWriter.write(p, compress: true) }
private func table(_ rows: [[String]]) -> Table { .init(columnWidths: rows[0].map { _ in 40 }, rowHeights: rows.map { _ in 20 }, rows: rows.map { $0.map { .init($0) } }) }
private func png() throws -> Image { try Image(data: fixture("fixture.png")) }
private func element(_ p: Presentation, _ slide: Int, _ selector: PlaceholderSelector) throws -> Element {
    let id = try p.slides[slide].placeholderID(selector); return try #require(p.slides[slide].elements.first { $0.id == id })
}
/// IDを除いたマスターの内容。
private func design(_ p: Presentation) throws -> [SlideMaster] {
    try p.masters.map { master in
        func plain(_ elements: [Element], _ background: Fill?) throws -> [Slide] { var copy = p; copy.slides = [Slide(elements: elements, background: background)]; return try content(copy) }
        var result = master; result.elements = try plain(master.elements, nil)[0].elements
        result.layouts = try master.layouts.map { layout in
            var value = SlideLayout(name: layout.name, kind: layout.kind, elements: try plain(layout.elements, nil)[0].elements)
            value.background = layout.background; value.showsMasterShapes = layout.showsMasterShapes; return value
        }
        return result
    }
}
private func expectSameDesign(_ a: Presentation, _ b: Presentation) throws {
    let x = try design(a), y = try design(b)
    #expect(x.count == y.count)
    for (m, n) in zip(x, y) {
        #expect(m.name == n.name && m.theme == n.theme && m.background == n.background)
        #expect(m.elements.count == n.elements.count)
        for (e, f) in zip(m.elements, n.elements) { #expect(e == f) }
        #expect(m.titleStyles == n.titleStyles && m.bodyStyles == n.bodyStyles && m.otherStyles == n.otherStyles && m.layouts.count == n.layouts.count)
        for (i, j) in zip(m.layouts, n.layouts) { #expect(i.name == j.name && i.kind == j.kind && i.elements == j.elements && i.background == j.background && i.showsMasterShapes == j.showsMasterShapes) }
    }
}

// MARK: 新規作成

@Test func newPresentationHasTheSixStandardLayouts() throws {
    for size in [Size.widescreen, .init(width: 720, height: 540)] {
        let p = Presentation(size: size, slides: [Slide()]), q = try saved(p), layouts = q.masters[0].layouts
        #expect(layouts.map(\.kind) == [.title, .titleAndContent, .sectionHeader, .twoContent, .titleOnly, .blank])
        #expect(layouts.map(\.name) == ["Title Slide", "Title and Content", "Section Header", "Two Content", "Title Only", "Blank"])
        try expectSameDesign(p, q)
        for e in q.masters[0].elements + layouts.flatMap(\.elements) { if let f = e.frame { #expect(f.minX >= 0 && f.minY >= 0 && f.maxX <= size.width && f.maxY <= size.height) } }
        #expect(q.slides[0].layoutID == layouts[5].id && q.readWarnings.isEmpty)
        #expect(try q.write().data == p.write().data)
    }
}
@Test func addSlideFillsPlaceholdersAndInheritsPositions() throws {
    var p = Presentation()
    let cover = try p.addSlide(layout: .title) { slide in
        try slide.setText("年間計画", in: .title); try slide.setText("架空の会社", in: .subtitle)
    }
    let second = try p.addSlide(layout: .titleAndContent) { slide in
        try slide.setText("要点", in: .title); try slide.setText("一つめ\n二つめ", in: .content)
        try slide.setText("社外秘", in: .footer); try slide.setText("2", in: .slideNumber)
    }
    try p.addSlide(layout: .twoContent, at: 0) { slide in
        #expect(throws: SlideError.self) { try slide.setText("曖昧", in: .content) }
        try slide.setText("左", in: .index(1)); try slide.setContent(.image(png()), in: .index(2))
    }
    try p.addSlide()
    #expect(p.slides.map(\.id).firstIndex(of: cover) == 1 && p.slides.map(\.id).firstIndex(of: second) == 2)
    let q = try saved(p)
    #expect(try content(q)[1...] == content(p)[1...])
    #expect(q.slides.map { slide in q.masters[0].layouts.first { $0.id == slide.layoutID }?.kind } == [.twoContent, .title, .titleAndContent, .blank])
    // 使わなかった日付などの枠は残らない。空の題名は残る。
    #expect(q.slides.map { $0.elements.compactMap(\.placeholder?.kind) } == [[.title, .object, .object], [.centeredTitle, .subtitle], [.title, .object, .footer, .slideNumber], []])
    #expect(try element(q, 2, .title).frame == nil && element(q, 2, .content).text?.paragraphs.count == 2)
    #expect(try element(q, 2, .slideNumber).text?.paragraphs[0].runs[0].field == .init(.slideNumber, cachedText: "2"))
    // 書かなくても、継承で位置と書式が決まる。
    let title = try element(q, 2, .title), resolved = try q.resolveElement(slideID: q.slides[2].id, elementID: title.id)
    #expect(resolved.element.frame == q.masters[0].elements[0].frame && resolved.element.text?.paragraphs[0].runs[0].style.font.size == 44)
    let body = try q.resolveElement(slideID: q.slides[2].id, elementID: element(q, 2, .content).id).element
    #expect(body.frame == q.masters[0].elements[1].frame && body.text?.paragraphs[0].style.bullet == .character("•"))
    let xml = try shapeNodes(slideRoot(p.write().data, "ppt/slides/slide3.xml"))[0].xml
    #expect(xml.contains("noGrp=\"1\"") && !xml.contains("xfrm") && !xml.contains("prstGeom"))
}
@Test func contentPlaceholdersTakeImagesTablesAndCharts() throws {
    var p = Presentation()
    let image = try png(), ratio = Double(try #require(image.pixelWidth)) / Double(try #require(image.pixelHeight))
    try p.addSlide(layout: .titleAndContent) { try $0.setContent(.image(image), in: .content) }
    try p.addSlide(layout: .titleAndContent) { try $0.setContent(.table(table([["項目", "値"], ["A", "1"]])), in: .content) }
    try p.addSlide(layout: .titleAndContent) { slide in
        var chart = Chart(.column, categories: ["1月", "2月"]); chart.addSeries(values: [1, 2], name: "売上"); try slide.setContent(.chart(chart), in: .content)
    }
    var cropped = image; cropped.crop = .init(top: 0.1)
    try p.addSlide(layout: .titleAndContent) { slide in
        let id = try slide.setContent(.image(cropped), in: .content); try slide.editElement(id: id) { $0.frame = .init(x: 1, y: 2, width: 30, height: 40) }
    }
    let q = try saved(p), frame = try #require(p.masters[0].elements[1].frame)
    let picture = try element(q, 0, .content), crop = try #require(picture.image?.crop)
    #expect(picture.frame == nil && picture.placeholder == .init(.object, index: 1))
    // 縦横比を変えずに枠を埋める。
    #expect(abs(ratio * (1 - crop.left - crop.right) / (1 - crop.top - crop.bottom) - frame.width / frame.height) < 0.001)
    #expect(try element(q, 1, .content).frame == frame && element(q, 1, .content).table?.plainText.contains("項目") == true)
    #expect(try element(q, 2, .content).frame == frame && element(q, 2, .content).chart?.series.count == 1)
    #expect(try element(q, 3, .content).image?.crop.top == 0.1 && element(q, 3, .content).frame?.width == 30)
    #expect(try q.write().data == p.write().data)
}
@Test func placeholderMistakesAreRefusedWithoutChanges() throws {
    var p = Presentation(); let before = p.slides, image = try png()
    struct Stop: Error {}
    #expect(throws: Stop.self) { try p.addSlide(layout: .title) { try $0.setText("途中", in: .title); throw Stop() } }
    #expect(throws: SlideError.self) { try p.addSlide(at: 1) }
    #expect(throws: SlideError.self) { try p.addSlide(at: -1) }
    #expect(throws: SlideError.self) { try p.addSlide(layout: .named("ない")) }
    #expect(throws: SlideError.self) { try p.addSlide(layout: .title) { try $0.setText("本文", in: .content) } }
    for selector in [PlaceholderSelector.title, .footer] { #expect(throws: SlideError.self) { try p.addSlide(layout: .titleAndContent) { try $0.setContent(.image(image), in: selector) } } }
    #expect(throws: SlideError.self) { try p.addSlide(layout: .sectionHeader) { try $0.setContent(.image(image), in: .content) } }
    #expect(throws: SlideError.self) { try p.addSlide(layout: .titleAndContent) { try $0.setContent(.group(.init(children: [], childFrame: .init(x: 0, y: 0, width: 1, height: 1))), in: .content) } }
    #expect(throws: SlideError.self) { try p.addSlide(layout: .titleAndContent) { try $0.setContent(.image(image), in: .content); try $0.setText("文字", in: .content) } }
    #expect(throws: SlideError.self) { try p.addSlide { let id = $0.addText("A", frame: .init(x: 0, y: 0, width: 9, height: 9)); $0.elements.append(.init(id: id, content: .shape(.init()), frame: .init(x: 0, y: 0, width: 9, height: 9))) } }
    #expect(p.slides == before)
    // 同じ名前のレイアウトは、IDで選ぶ。
    p.masters[0].layouts[1].name = "Title Slide"
    #expect(throws: SlideError.self) { try p.layout(.named("Title Slide")) }
    #expect(try p.layout(.id("titleAndContent")).kind == .titleAndContent)
}
@Test func invalidPlaceholdersAndLayoutsAreNotSaved() throws {
    func holder(_ placeholder: Placeholder, _ content: Element.Content = .shape(.init()), frame: Rect? = .init(x: 0, y: 0, width: 10, height: 10)) -> Element {
        var e = Element(content: content, frame: frame); e.placeholder = placeholder; return e
    }
    let image = try png()
    let changes: [(String, (inout Presentation) throws -> Void)] = [
        ("no such placeholder", { $0.slides[0].elements.append(holder(.init(.object, index: 9))) }),
        ("wrong content", { $0.slides[0].elements = [holder(.init(.title), .image(image))] }),
        ("missing layout", { $0.slides[0].elements = [holder(.init(.title), frame: nil)]; $0.masters[0].layouts.remove(at: 1) }),
        ("used blank layout", { $0.slides[0].elements = []; try $0.changeLayout(ofSlide: $0.slides[0].id, to: .blank); $0.masters[0].layouts.removeAll { $0.kind == .blank } }),
        ("unknown kind", { $0.masters[0].layouts[1].addPlaceholder(.init(.init(rawValue: "notAKind"), index: 3), frame: .init(x: 0, y: 0, width: 1, height: 1)) }),
        ("negative index", { $0.masters[0].layouts[1].addPlaceholder(.init(.object, index: -1), frame: .init(x: 0, y: 0, width: 1, height: 1)) }),
        ("unknown layout kind", { $0.masters[0].layouts[1].kind = .init(rawValue: "notAKind") }),
        ("duplicate layout", { $0.masters[0].layouts.append($0.masters[0].layouts[0]) }),
        ("no master", { $0.masters.removeAll() }), ("two masters", { $0.masters.append($0.masters[0]) }),
        ("table without a position", { p in
            p.masters[0].elements[1].placeholder = .init(.footer, index: 1)
            p.slides[0].elements[1] = holder(.init(.object, index: 1), .table(table([["A"]])), frame: nil)
        }),
        ("ten levels", { $0.masters[0].bodyStyles.append(.init(text: .init(bold: true))) }), ("level in a level", { $0.masters[0].bodyStyles[0].paragraph.level = 1 }),
        ("level font", { $0.masters[0].titleStyles[0].text.font.size = 0 }), ("shape levels", { try $0.slides[0].elements[0].editText { $0.levelStyles = .init(repeating: .init(text: .init(bold: true)), count: 10) } }),
        ("theme reference", { $0.theme.colors.accent1 = .theme(.accent2) }), ("master element", { $0.masters[0].elements[0].frame?.width = .nan }), ("layout name", { $0.masters[0].layouts[0].name = "\u{1}" })
    ]
    for (name, change) in changes {
        var p = Presentation(); try p.addSlide(layout: .titleAndContent) { try $0.setText("A", in: .title) }
        #expect(throws: Never.self) { try p.write() }
        try change(&p)
        #expect(throws: SlideError.self, "\(name)") { try p.write(options: .init(losses: .report)) }
    }
}

// MARK: 既存の編集

@Test(arguments: templates)
func templatesAcceptNewSlides(_ name: String) throws {
    var p = try Presentation(data: fixture(name)); let original = try parts(fixture(name))
    p.slides.removeAll()
    let layout = try #require(p.masters[0].layouts.first { $0.elements.contains { [.title, .centeredTitle].contains($0.placeholder?.kind) } } ?? p.masters[0].layouts.first)
    try p.addSlide(layout: .id(layout.id)) { slide in
        if (try? slide.placeholderID(.title)) != nil { try slide.setText("2027年度の計画", in: .title) }
        slide.addText("本文", frame: .init(x: 10, y: 10, width: 100, height: 30)); slide.addImage(try png(), frame: .init(x: 10, y: 50, width: 30, height: 30))
    }
    p.slides.append(Slide(elements: [.init(content: .shape(.init()), frame: .init(x: 0, y: 0, width: 10, height: 10))]))
    let result = try p.write(), output = try parts(result.data), q = try Presentation(data: result.data)
    #expect(try content(q) == content(p))
    #expect(q.slides[0].layoutID == layout.id)
    for master in p.masters { #expect(output[master.id] == original[master.id]); for layout in master.layouts { #expect(output[layout.id] == original[layout.id]) } }
    let added = Set(output.keys).subtracting(original.keys).filter { $0.contains("slides/") && !$0.contains("_rels") }
    #expect(added.count == 2)
    for path in added { #expect(try slideRoot(result.data, path).namespace == slideRoot(fixture(name), try #require(original.keys.sorted().first { $0.hasSuffix("slides/slide1.xml") })).namespace) }
}
@Test func strictDocumentsAcceptSlidesWithNotesOnlyWithAMaster() throws {
    var p = try Presentation(data: fixture("strict.pptx"))
    let hasMaster = try parts(fixture("strict.pptx")).keys.contains { $0.contains("notesMasters/") }
    p.slides.append(Slide(notes: .init("発表者のメモ")))
    if hasMaster { #expect(try saved(p).slides.last?.notes?.plainText == "発表者のメモ") } else { #expect(throws: SlideError.self) { try p.write() } }
}
@Test(arguments: templates)
func themeChangesTouchOnlyTheTheme(_ name: String) throws {
    let data = try fixture(name), original = try parts(data); var p = try Presentation(data: data)
    p.theme.colors.accent1 = .rgb("1779C4"); p.theme.bodyFont.family = "Fictional Sans"; p.theme.titleFont.supplementalFamilies["Jpan"] = "架空明朝"; p.theme.name = "架空"
    let result = try p.write(), output = try parts(result.data), q = try Presentation(data: result.data)
    #expect(q.theme == p.theme && result.warnings.isEmpty)
    let changed = original.filter { output[$0.key] != $0.value }.map(\.key)
    #expect(changed.count == 1 && changed.allSatisfy { $0.contains("theme/") } && Set(output.keys) == Set(original.keys))
    let path = try #require(changed.first), before = try MarkupNode.parse(original[path]!, part: path, limits: .init()), after = try MarkupNode.parse(output[path]!, part: path, limits: .init())
    #expect(before.child("themeElements")?.child("fmtScheme")?.xml == after.child("themeElements")?.child("fmtScheme")?.xml)
    #expect(before.child("themeElements")?.child("clrScheme")?.child("accent2")?.xml == after.child("themeElements")?.child("clrScheme")?.child("accent2")?.xml)
    p.theme.bodyFont.size = 10; #expect(throws: SlideError.self) { try p.write() }
    p = try Presentation(data: data); p.theme.bodyFont.supplementalFamilies = [:]; #expect(try saved(p).theme.bodyFont.supplementalFamilies.isEmpty)
}
@Test(arguments: templates)
func layoutAndMasterEditsKeepEverythingElse(_ name: String) throws {
    let data = try fixture(name), original = try parts(data); var p = try Presentation(data: data)
    let id = p.masters[0].layouts[0].id
    var added = ""
    try p.editLayout(.id(id)) { layout in
        layout.name = "架空の表紙"; layout.background = .solid(.theme(.accent1)); layout.showsMasterShapes = false
        added = layout.addPlaceholder(.init(.picture, index: 40), frame: .init(x: 10, y: 20, width: 200, height: 100), prompt: "写真を入れる")
    }
    var result = try p.write(), output = try parts(result.data)
    #expect(original.filter { output[$0.key] != $0.value }.map(\.key) == [id] && Set(output.keys) == Set(original.keys))
    var q = try Presentation(data: result.data)
    try expectSameDesign(p, q)
    let nodes = try shapeNodes(slideRoot(result.data, id)), before = try shapeNodes(slideRoot(data, id))
    #expect(nodes.dropLast().map(\.xml) == before.map(\.xml) && nodes.last?.xml.contains("hasCustomPrompt=\"1\"") == true)
    // 加えた枠を取り除くと、元の要素に戻る。
    let last = try #require(q.masters[0].layouts[0].elements.last); #expect(!added.isEmpty && last.placeholder == .init(.picture, index: 40))
    q.masters[0].layouts[0].elements.removeLast(); #expect(try saved(q).masters[0].layouts[0].elements == Presentation(data: data).masters[0].layouts[0].elements)

    p = try Presentation(data: data); let master = p.masters[0].id
    p.masters[0].background = .solid(.rgb("EEEEEE")); p.masters[0].bodyStyles = [.init(paragraph: .init(alignment: .center), text: .init(bold: true)), .init(), .init(text: .init(font: .init(size: 9)))]
    p.masters[0].elements.append(.init(content: .shape(.init(text: .init("社外秘"))), frame: .init(x: 1, y: 2, width: 30, height: 10)))
    result = try p.write(); output = try parts(result.data)
    #expect(original.filter { output[$0.key] != $0.value }.map(\.key) == [master])
    try expectSameDesign(p, Presentation(data: result.data))
}
@Test func layoutsCanBeAddedReorderedAndRemoved() throws {
    let data = try fixture(); var p = try Presentation(data: data)
    let used = Set(p.slides.compactMap(\.layoutID)), unused = try #require(p.masters[0].layouts.first { !used.contains($0.id) })
    var custom = SlideLayout(name: "写真と説明", kind: nil)
    custom.addPlaceholder(.init(.title), frame: .init(x: 20, y: 20, width: 400, height: 60)); custom.addPlaceholder(.init(.picture, index: 13), frame: .init(x: 20, y: 100, width: 200, height: 200), prompt: "写真")
    p.masters[0].layouts.insert(custom, at: 0); p.masters[0].layouts.removeAll { $0.id == unused.id }
    try p.addSlide(layout: .named("写真と説明")) { try $0.setText("題名", in: .title); try $0.setContent(.image(png()), in: .index(13)) }
    let result = try p.write(), q = try Presentation(data: result.data), output = try parts(result.data)
    try expectSameDesign(p, q); #expect(try content(q).last == content(q).last && q.slides.last?.layoutID == q.masters[0].layouts[0].id)
    #expect(output[unused.id] == (try parts(data)[unused.id]) && result.warnings.contains { $0.code == .orphanedParts })
    // 番号は、マスターとレイアウトを合わせて重ならない。
    let ids = try (slideRoot(result.data, p.masters[0].id).descendants("sldLayoutId") + slideRoot(result.data, "ppt/presentation.xml").descendants("sldMasterId")).compactMap { $0.attr("id") }
    #expect(ids.count == p.masters[0].layouts.count + 1 && Set(ids).count == ids.count)
    p = try Presentation(data: data); p.masters[0].layouts.reverse(); #expect(try saved(p).masters[0].layouts.map(\.id) == p.masters[0].layouts.map(\.id))
    p = try Presentation(data: data); p.masters[0].layouts.removeAll { used.contains($0.id) }; #expect(throws: SlideError.self) { try p.write() }
    p = try Presentation(data: data); #expect(throws: SlideError.self) { try p.editLayout(.id(unused.id)) { $0 = SlideLayout(name: "別") } }
}
@Test func importedMastersCanBeEditedAndKeepUniqueNumbers() throws {
    let source = try Presentation(data: fixture()); var p = Presentation(size: source.size, slides: [Slide()])
    try p.importSlide(id: source.slides[0].id, from: source)
    #expect(p.masters.count == 2)
    p.masters[1].theme.colors.accent1 = .rgb("123456"); p.masters[1].layouts[0].name = "取り込んだレイアウト"; try p.addSlide(layout: .named("取り込んだレイアウト"))
    let data = try p.write().data, q = try Presentation(data: data)
    #expect(q.masters.count == 2 && q.masters[1].theme.colors.accent1 == .rgb("123456") && q.slides.last?.layoutID == q.masters[1].layouts[0].id)
    var ids = try slideRoot(data, "ppt/presentation.xml").descendants("sldMasterId").compactMap { $0.attr("id") }
    for master in q.masters { ids += try slideRoot(data, master.id).descendants("sldLayoutId").compactMap { $0.attr("id") } }
    #expect(ids.count > 8 && Set(ids).count == ids.count)
    var swapped = q; swapped.masters.swapAt(0, 1); #expect(throws: SlideError.self) { try swapped.write() }
    // マスターそのものは、加えることも取り除くこともできない。
    var fewer = q; fewer.slides.removeAll { slide in fewer.masters[1].layouts.contains { $0.id == slide.layoutID } }; fewer.masters.removeLast(); #expect(throws: SlideError.self) { try fewer.write() }
    var more = q; more.masters.append(.init(id: "新しいマスター", theme: .init(), layouts: [])); #expect(throws: SlideError.self) { try more.write() }
    // 別のマスターへレイアウトを移すと、継承元が変わるので保存しない。
    var moved = q; let layout = moved.masters[1].layouts.removeLast(); moved.masters[0].layouts.append(layout); #expect(throws: SlideError.self) { try moved.write() }
}
@Test func sharedThemesMustStayEqual() throws {
    let source = try Presentation(data: fixture()); var p = Presentation(size: source.size, slides: [Slide()])
    try p.importSlide(id: source.slides[0].id, from: source)
    let paths = try saved(p).masters.map(\.id), target = "/ppt/theme/theme1.xml"
    let shared = try rewritten(p.write().data) { parts in
        let path = OPCPackage.relationshipPart(for: paths[1]), rels = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        rels.children.first { $0.attr("Type")?.hasSuffix("/theme") == true }?.set("Target", target); parts[path] = Data(rels.xml.utf8)
    }
    var q = try Presentation(data: shared); #expect(q.masters[0].theme == q.masters[1].theme)
    q.masters[0].theme.colors.accent1 = .black; #expect(throws: SlideError.self) { try q.write() }
    q.masters[1].theme.colors.accent1 = .black; #expect(try saved(q).masters.allSatisfy { $0.theme.colors.accent1 == .black })
}

@Test func masterWithoutAThemePartKeepsTheThemeReadOnly() throws {
    let bare = try changedFixture { parts in
        let path = "ppt/slideMasters/_rels/slideMaster1.xml.rels", rels = try MarkupNode.parse(parts[path]!, part: path, limits: .init())
        rels.content.removeAll { if case .node(let node) = $0 { node.attr("Type")?.hasSuffix("/theme") == true } else { false } }; parts[path] = Data(rels.xml.utf8)
    }
    var p = try Presentation(data: bare); p.metadata.title = "題名"; #expect(throws: Never.self) { try p.write() }
    p.masters[0].theme.colors.accent1 = .rgb("123456"); #expect(throws: SlideError.self) { try p.write() }
}

// MARK: レイアウトの切り替え

@Test func changingTheLayoutMovesPlaceholdersAndFixesTheRest() throws {
    var p = Presentation()
    let id = try p.addSlide(layout: .twoContent) { slide in
        try slide.setText("題名", in: .title); try slide.setText("左", in: .index(1)); try slide.setText("右", in: .index(2)); try slide.setText("社外秘", in: .footer)
        slide.addText("自由な文字", frame: .init(x: 0, y: 0, width: 50, height: 20))
    }
    let empty = try p.addSlide(layout: .title)
    p = try saved(p); let slides = p.slides.map(\.id); #expect(slides.count == 2 && !id.isEmpty && !empty.isEmpty)
    let before = try p.resolveElement(slideID: slides[0], elementID: element(p, 0, .index(2)).id).element
    try p.changeLayout(ofSlide: slides[0], to: .titleAndContent); try p.changeLayout(ofSlide: slides[1], to: .titleOnly)
    let data = try p.write().data, q = try Presentation(data: data)
    #expect(try content(q) == content(p) && q.slides[0].layoutID == p.masters[0].layouts[1].id)
    #expect(try element(q, 0, .title).text?.plainText == "題名" && element(q, 0, .content).text?.plainText == "左" && element(q, 0, .footer).text?.plainText == "社外秘")
    #expect(q.slides[1].elements.map(\.placeholder) == [.init(.title)])
    // 移せない文字は、同じ位置と見た目のふつうの図形になる。
    let fixed = try #require(q.slides[0].elements.first { $0.plainText == "右" }), after = try q.resolveElement(slideID: slides[0], elementID: fixed.id).element
    #expect(fixed.placeholder == nil && fixed.frame == p.masters[0].layouts[3].elements[2].frame && after.frame == before.frame)
    var style = before.text?.paragraphs[0].style; style?.level = nil; #expect(after.text?.paragraphs[0].style == style)
    #expect(after.text?.paragraphs[0].runs[0].style.font == before.text?.paragraphs[0].runs[0].style.font && after.text?.paragraphs[0].runs[0].style.color == before.text?.paragraphs[0].runs[0].style.color)
    #expect(try !shapeNodes(slideRoot(data)).first { $0.xml.contains("右") }!.xml.contains("noGrp"))
    // 変えないスライドのbytesは残る。同じレイアウトへの変更は何もしない。
    var same = q; try same.changeLayout(ofSlide: slides[0], to: .titleAndContent); #expect(same.slides == q.slides)
    #expect(throws: SlideError.self) { try same.changeLayout(ofSlide: "ない", to: .blank) }
    #expect(throws: SlideError.self) { try same.changeLayout(ofSlide: slides[0], to: .named("ない")) }
    #expect(same.slides == q.slides)
    // 空の枠は、枠のないレイアウトへ移すと消える。画像は切り抜きと位置を固定する。
    var r = Presentation(); let photo = try r.addSlide(layout: .titleAndContent) { try $0.setContent(.image(png()), in: .content) }
    try r.changeLayout(ofSlide: photo, to: .blank)
    #expect(r.slides[0].elements.count == 1 && r.slides[0].elements[0].frame == r.masters[0].elements[1].frame && r.slides[0].elements[0].image?.crop != .zero)
    // 画像は、文字だけの枠へは移らない。
    try r.changeLayout(ofSlide: photo, to: .sectionHeader); #expect(r.slides[0].elements.count == 3 && r.slides[0].elements[0].placeholder == nil)
    #expect(try content(saved(r)) == content(r))
}
@Test func existingPlaceholdersChangeContentInPlace() throws {
    var p = Presentation(); try p.addSlide(layout: .titleAndContent) { try $0.setText("題名", in: .title); try $0.setText("本文", in: .content) }
    p = try saved(p); let id = try p.slides[0].placeholderID(.content), title = try shapeNodes(slideRoot(p.write().data))[0].xml
    try p.slides[0].setContent(.image(png()), in: .content)
    var data = try p.write().data; p = try Presentation(data: data)
    #expect(try p.slides[0].placeholderID(.content) == id && shapeNodes(slideRoot(data))[0].xml == title && p.slides[0].elements[1].image != nil)
    try p.slides[0].setContent(.table(table([["A"]])), in: .content)
    data = try p.write().data; p = try Presentation(data: data); #expect(p.slides[0].elements[1].frame == p.masters[0].elements[1].frame)
    try p.slides[0].setContent(.chart(.init(.pie, categories: ["A"])), in: .content); #expect(throws: SlideError.self) { try p.write() }
    // 位置を直接指定していた枠は、指定を消すと継承に戻る。
    p = try Presentation(data: data); try p.slides[0].editElement(id: p.slides[0].placeholderID(.title)) { $0.frame = .init(x: 1, y: 2, width: 3, height: 4) }
    p = try saved(p); #expect(p.slides[0].elements[0].frame?.x == 1); p.slides[0].elements[0].frame = nil; #expect(try saved(p).slides[0].elements[0].frame == nil)
}
@Test func setTextKeepsTheExistingStyle() throws {
    var slide = Slide(), first = Paragraph(runs: [.init("旧", style: .init(bold: true), link: .external("https://example.com")), .init("い")], style: .init(alignment: .center)); first.endTextStyle.italic = true
    var e = Element(content: .shape(.init(text: .init(paragraphs: [first, .init("次", textStyle: .init(italic: true))]))), frame: .init(x: 0, y: 0, width: 9, height: 9)); e.placeholder = .init(.body, index: 1); slide.elements = [e]
    try slide.editElement(id: e.id) { try $0.editText { $0.verticalAlignment = .bottom } }
    #expect(try slide.setText("一\n\n三", in: .content) == e.id)
    let text = try #require(slide.elements[0].text)
    #expect(text.verticalAlignment == .bottom && text.paragraphs.map(\.plainText) == ["一", "", "三"] && text.paragraphs[0].runs == [.init("一", style: .init(bold: true))] && text.paragraphs[0].style.alignment == .center && text.paragraphs[2].runs[0].style.italic == true)
}
@Test func levelStylesAndMasterShapesRoundTrip() throws {
    var shape = Element(content: .shape(.init(text: .init("段階"))), frame: .init(x: 0, y: 0, width: 100, height: 50))
    try shape.editText { $0.levelStyles = [.init(paragraph: .init(leftMargin: 9, bullet: .character("–")), text: .init(font: .init(size: 11), color: .theme(.accent2))), .init(), .init(text: .init(italic: true))] }
    var slide = Slide(elements: [shape]); slide.showsMasterShapes = false
    var p = Presentation(slides: [slide]), q = try saved(p); #expect(try content(q) == content(p))
    try q.slides[0].elements[0].editText { $0.levelStyles[0].text.bold = true; $0.levelStyles.removeLast(2) }; q.slides[0].showsMasterShapes = nil
    p = try saved(q); #expect(try content(p) == content(q) && p.slides[0].elements[0].text?.levelStyles.count == 1)
    let decoded = try JSONDecoder().decode(TextBody.self, from: JSONEncoder().encode(q.slides[0].elements[0].text)); #expect(decoded == q.slides[0].elements[0].text)
    // 0.4.0までのJSONには、段落レベルごとの書式がない。
    #expect(try JSONDecoder().decode(TextBody.self, from: Data(#"{"paragraphs":[]}"#.utf8)) == TextBody())
}

// MARK: 実際のひな型にある構造

/// presentation.xmlの拡張に、案内線と、スライドごとのセクションを加えた文書。
private func sectioned(_ extra: String = "") throws -> Data {
    try changedFixture { parts in
        let path = "ppt/presentation.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init()), ids = root.descendants("sldId").compactMap { $0.attr("id") }
        let p14 = "http://schemas.microsoft.com/office/powerpoint/2010/main", p15 = "http://schemas.microsoft.com/office/powerpoint/2012/main"
        let sections = ids.enumerated().map { "<p14:section name=\"節\($0)\" id=\"{00000000-0000-4000-8000-00000000000\($0)}\"><p14:sldIdLst><p14:sldId id=\"\($1)\"/></p14:sldIdLst></p14:section>" }.joined()
        root.content.append(.node(try MarkupNode.fragment("<p:extLst><p:ext uri=\"{521415D9-36F7-43E2-AB2F-B90AF26B5E84}\"><p14:sectionLst xmlns:p14=\"\(p14)\">\(sections)</p14:sectionLst></p:ext><p:ext uri=\"{EFAFB233-063F-42B5-8137-9DF3F51BA10A}\"><p15:sldGuideLst xmlns:p15=\"\(p15)\"><p15:guide id=\"1\" orient=\"horz\" pos=\"2160\"/></p15:sldGuideLst></p:ext><p:ext uri=\"{2D200454-40CA-4A62-9FC3-DE9A4176ACB9}\"><p15:notesGuideLst xmlns:p15=\"\(p15)\"/></p:ext>\(extra)</p:extLst>")))
        parts[path] = Data(root.xml.utf8)
        let layout = "ppt/slideLayouts/slideLayout1.xml", design = try MarkupNode.parse(parts[layout]!, part: layout, limits: .init())
        design.descendants("cNvPr").last?.content.append(.node(try MarkupNode.fragment("<a:extLst><a:ext uri=\"{FF2B5EF4-FFF2-40B4-BE49-F238E27FC236}\"><a16:creationId xmlns:a16=\"http://schemas.microsoft.com/office/drawing/2014/main\" id=\"{11111111-2222-4333-8444-555555555555}\"/></a:ext></a:extLst>")))
        parts[layout] = Data(design.xml.utf8)
    }
}
private func sections(_ data: Data) throws -> [[String]] {
    try slideRoot(data, "ppt/presentation.xml").descendants("section", ns: "http://schemas.microsoft.com/office/powerpoint/2010/main").map { $0.children.flatMap(\.children).compactMap { $0.attr("id") } }
}
@Test func sectionsFollowTheSlides() throws {
    let data = try sectioned(); var p = try Presentation(data: data); let ids = p.slides.map(\.id)
    #expect(try ids.count >= 2 && sections(data) == ids.map { [$0] })
    // 変えなければ、一覧も変わらない。
    p.metadata.title = "題名"; #expect(try sections(p.write().data) == ids.map { [$0] })
    p.slides.insert(Slide(), at: 1); p.slides.append(Slide())
    var q = try saved(p); var expected = ids.map { [$0] }; expected[0].append(q.slides[1].id); expected[ids.count - 1].append(q.slides.last!.id)
    #expect(try sections(p.write().data) == expected)
    q.slides.removeAll { ids.dropFirst().contains($0.id) }; let kept = q.slides.map(\.id)
    #expect(try sections(q.write().data).flatMap(\.self) == kept && sections(q.write().data).count == ids.count)
    // 並べ替えても、セクションの順とスライドの順が食い違わない。
    p = try Presentation(data: data); p.slides.reverse(); #expect(try sections(p.write().data).flatMap(\.self) == ids.reversed())
    p = try Presentation(data: data); p.slides.removeAll(); try p.addSlide(); q = try saved(p); #expect(try sections(p.write().data).flatMap(\.self) == q.slides.map(\.id))
    // 知らない拡張がスライドの番号を持つかもしれないときは、削除しない。
    p = try Presentation(data: sectioned("<p:ext uri=\"{X}\"><x:list xmlns:x=\"urn:example:unknown\" id=\"256\"/></p:ext>")); p.slides.removeAll(); #expect(throws: SlideError.self) { try p.write() }
}
@Test func labelsAndThemeVariantsDoNotBlockSlideRemoval() throws {
    func attach(_ path: String, _ type: String, _ xml: String) throws -> Data {
        try changedFixture { parts in
            parts[path] = Data(xml.utf8)
            for (part, node) in [("[Content_Types].xml", "<Override xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\" PartName=\"/\(path)\" ContentType=\"\(type)\"/>"), ("_rels/.rels", "<Relationship xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\" Id=\"extra\" Type=\"urn:example:extra\" Target=\"\(path)\"/>")] {
                let root = try MarkupNode.parse(parts[part]!, part: part, limits: .init()); root.content.append(.node(try MarkupNode.parse(Data(node.utf8), part: part, limits: .init()))); parts[part] = Data(root.xml.utf8)
            }
        }
    }
    let label = "<l:labelList xmlns:l=\"http://schemas.microsoft.com/office/2020/mipLabelMetadata\"><l:label id=\"{0}\"/></l:labelList>", variants = "<t:themeVariantManager xmlns:t=\"http://schemas.microsoft.com/office/thememl/2012/main\"><t:themeVariantLst/></t:themeVariantManager>"
    for (data, allowed) in [(try attach("docMetadata/LabelInfo.xml", "application/vnd.ms-office.classificationlabels+xml", label), true), (try attach("themeVariants/themeVariantManager.xml", "application/vnd.ms-office.themeVariantManager+xml", variants), true), (try attach("ppt/media/extra.svg", "image/svg+xml", "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"), true), (try attach("custom/unknown.xml", "application/xml", "<x:map xmlns:x=\"urn:example:unknown\" slide=\"256\"/>"), false)] {
        var p = try Presentation(data: data); p.slides.removeAll(); try p.addSlide()
        if allowed { #expect(throws: Never.self) { try p.write() } } else { #expect(throws: SlideError.self) { try p.write() } }
    }
}
@Test func layoutElementsWithCreationIDsCanBeRemoved() throws {
    let data = try sectioned(); var p = try Presentation(data: data); let id = "ppt/slideLayouts/slideLayout1.xml"
    try p.editLayout(.id(id)) { $0.elements.removeLast() }
    #expect(try saved(p).layout(.id(id)).elements == p.layout(.id(id)).elements)
    let unknown = try rewritten(data) { parts in
        let root = try MarkupNode.parse(parts[id]!, part: id, limits: .init()); root.content.append(.node(try MarkupNode.fragment("<p:extLst><p:ext uri=\"{X}\"><x:ref xmlns:x=\"urn:example:unknown\" shape=\"2\"/></p:ext></p:extLst>"))); parts[id] = Data(root.xml.utf8)
    }
    p = try Presentation(data: unknown); try p.editLayout(.id(id)) { $0.elements.removeLast() }; #expect(throws: SlideError.self) { try p.write() }
}
@Test func pictureWithOnlyAnSVGIsReadAndKept() throws {
    let data = try changedFixture { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(parts[path]!, part: path, limits: .init()), blip = try #require(root.descendants("blip").first), id = try #require(blip.rel("embed"))
        for key in blip.attributes.keys where key.hasSuffix("|embed") { blip.attributes[key] = nil; blip.attributeNames[key] = nil }
        blip.content.append(.node(try MarkupNode.fragment("<a:extLst><a:ext uri=\"{96DAC541-7B7A-43D3-8B79-37D633B846F1}\"><asvg:svgBlip xmlns:asvg=\"http://schemas.microsoft.com/office/drawing/2016/SVG/main\" r:embed=\"\(id)\"/></a:ext></a:extLst>")))
        parts[path] = Data(root.xml.utf8)
    }
    var p = try Presentation(data: data); let index = try #require(p.slides[0].elements.firstIndex { $0.image != nil })
    #expect(try p.slides[0].elements[index].image?.vector == nil && !p.data(for: #require(p.slides[0].elements[index].image).asset).isEmpty)
    #expect(try p.write().data == data)
    p.slides[0].elements[index].frame?.x += 1; #expect(try saved(p).slides[0].elements[index] == p.slides[0].elements[index])
}
