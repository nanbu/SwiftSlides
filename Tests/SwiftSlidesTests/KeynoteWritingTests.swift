import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

/// 書き出したJSONを、`slides.0.contents`のような道筋で読む。
private struct JSON: CustomStringConvertible {
    let value: Any?
    subscript(_ path: String) -> JSON {
        JSON(value: path.split(separator: ".").reduce(value) { value, key in
            if let index = Int(key) { let list = value as? [Any] ?? []; return list.indices.contains(index) ? list[index] : nil }
            return (value as? [String: Any])?[String(key)]
        })
    }
    var text: String? { value as? String }
    var number: Double? { (value as? NSNumber)?.doubleValue }
    var flag: Bool? { value as? Bool }
    var items: [JSON] { (value as? [Any] ?? []).map(JSON.init) }
    var keys: Set<String> { Set((value as? [String: Any] ?? [:]).keys) }
    var isNull: Bool { value is NSNull }
    var description: String { "\(value ?? "なし")" }
    /// 左上のx・y・幅・高さ・角度。
    var place: [Double] { ["position.x", "position.y", "size.width", "size.height", "angle"].map { ((self[$0].number ?? .nan) * 1000).rounded() / 1000 } }
    /// 入れ子の中にある、この名前の値のすべて。
    func all(_ name: String) -> [JSON] {
        if let object = value as? [String: Any] { return object.sorted { $0.key < $1.key }.flatMap { ($0.key == name ? [JSON(value: $0.value)] : []) + JSON(value: $0.value).all(name) } }
        return items.flatMap { $0.all(name) }
    }
}
private struct Written { var main: JSON; var archive: PackageArchive; var warnings: [SlideDiagnostic]
    /// 奥から手前の順の、スライドの要素。
    func objects(_ slide: Int = 0) -> [JSON] { main["slides.\(slide).contents"].items.map { $0["object"] } }
}
private func written(_ deck: Presentation, _ options: WriteOptions = .init(losses: .report)) throws -> Written {
    let result = try deck.write(as: .keyx, options: options), archive = try PackageArchive(result.data)
    return .init(main: JSON(value: try JSONSerialization.jsonObject(with: archive.read("main.json"))), archive: archive, warnings: result.warnings)
}
private func shape(_ id: String, _ geometry: ShapeGeometry = .rectangle, _ text: TextBody? = nil, frame: Rect = .init(x: 100, y: 50, width: 200, height: 80), change: (inout Element) -> Void = { _ in }) -> Element {
    var element = Element(id: id, content: .shape(.init(geometry, text: text)), frame: frame); change(&element); return element
}
private func deck(_ elements: Element...) -> Presentation { Presentation(slides: [Slide(elements: elements)]) }
private func picture() throws -> Image { try Image(data: fixture("fixture.png")) }
/// 1×1のGIF。コマの数を変えられる。
private func gif(frames: Int) -> Data {
    Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0, 0x80, 0, 0, 0, 0, 0, 255, 255, 255] + (0..<frames).flatMap { _ in [0x21, 0xF9, 4, 0, 10, 0, 0, 0, 0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 1, 0] as [UInt8] } + [0x3B])
}
private func losses(_ warnings: [SlideDiagnostic]) -> [SlideDiagnostic] { warnings.filter { [.droppedContent, .substitutedContent].contains($0.code) } }

// MARK: パッケージ

@Test func keyxWritesTheSameBytesAsynchronously() async throws {
    let source = try fixture("python-pptx.pptx"), deck = try Presentation(data: source), result = try await deck.write(as: .keyx, options: .init(losses: .report))
    func synchronous() throws -> Data { try Presentation(data: source).write(as: .keyx, options: .init(losses: .report)).data }
    #expect(try synchronous() == result.data)
}
@Test func keyxPackageIsDeterministicAndCanNotBeRead() throws {
    var source = try Presentation(data: fixture("python-pptx.pptx")); source.slides[0].addImage(try picture(), frame: .init(x: 1, y: 2, width: 30, height: 20))
    let options = WriteOptions(losses: .report), result = try source.write(as: .keyx, options: options)
    #expect(try source.write(as: .keyx, options: options).data == result.data)
    // 読み直してから書いても、同じbytesになる。
    var again = try Presentation(data: fixture("python-pptx.pptx")); again.slides[0].addImage(try picture(), frame: .init(x: 1, y: 2, width: 30, height: 20))
    #expect(try again.write(as: .keyx, options: options).data == result.data)

    let archive = try PackageArchive(result.data)
    #expect(archive.entries.keys.sorted() == ["Data/asset-1.png", "main.json", "manifest.json", "presets.json"])
    #expect(result.data.range(of: Data("main.json".utf8))?.lowerBound == 30)
    #expect(try String(decoding: archive.read("manifest.json"), as: UTF8.self) == #"{"package_version":"1.0"}"#)
    let main = JSON(value: try JSONSerialization.jsonObject(with: archive.read("main.json")))
    #expect(main["type_identifier"].text == "com.apple.apps.content-language.presentation" && main["theme.name"].text == "White" && main["theme.locale"].text == "en_US")

    #expect(PresentationFormat(fileExtension: "KEYX") == .keyx && PresentationFormat.keyx.fileExtension == "keyx")
    #expect(throws: SlideError.unsupportedContainer(detail: "Keynote Interchange Format（.keyx）は書き出し専用です。読み取りには対応していません")) { try Presentation(data: result.data) }
    #expect(throws: SlideError.self) { try CodecSet.all.inspect(result.data) }
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "Fictional.keyx")
    _ = try source.write(to: url, as: .keyx, options: options); #expect(try Data(contentsOf: url) == result.data)
    #expect(throws: SlideError.unsupportedContainer(detail: "Keynote Interchange Format（.keyx）は書き出し専用です。読み取りには対応していません")) { try Presentation(contentsOf: url) }
    #expect(throws: SlideError.self) { try source.write(to: directory.appending(path: "Fictional.key"), as: .keyx, options: options) }
    #expect(throws: SlideError.self) { try source.write(as: .keynote, options: options) }

    // 似た名前のファイルを持つだけのZIPは、この形式として扱わない。
    for text in [#"{"slides":1}"#, #"{"type_identifier":"com.example","slides":[]}"#, "[]", "x"] {
        let other = try ZIPWriter.write(["main.json": Data(text.utf8)], compress: true, leading: "main.json")
        #expect(throws: SlideError.unrecognizedFormat, "\(text)") { try Presentation(data: other) }
    }
}

@Test func keyxPlanAndCapabilitiesTellThatItOnlyCreates() throws {
    let source = try Presentation(data: fixture("python-pptx.pptx")), plan = try source.planWrite(as: .keyx, options: .init(losses: .report))
    #expect(plan.format == .keyx && plan.canSave && plan.actions.contains(where: { $0.part == "main.json" }) && plan.actions.allSatisfy { $0.kind == .create })
    let capabilities = try CodecSet.all.capabilities(for: .keyx)
    #expect(capabilities.operations[.read] == .unsupported && capabilities.operations[.create] == .partial && capabilities.operations[.convert] == .partial)
    #expect(capabilities.capability(for: "GEO-001", operation: .create, profile: .keynoteInterchange).status == .partial)
}

// MARK: スライドとレイアウト

@Test func keyxSlidesUseLayoutsAndNamedRoles() throws {
    var p = Presentation(size: .init(width: 960, height: 540))
    try p.addSlide(layout: .titleAndContent) { try $0.setText("題名", in: .title); try $0.setText("本文", in: .content); try $0.setText("1", in: .slideNumber); $0.notes = .init(paragraphs: [.init("一行め\n二行め"), .init("")]) }
    try p.addSlide(layout: .titleAndContent) { try $0.setText("本文だけ", in: .content); $0.elements.removeAll { $0.placeholder?.kind == .title } }
    try p.addSlide(layout: .blank) { try $0.setText("3", in: .slideNumber); $0.background = .solid(.rgb("112233")); $0.showsMasterShapes = false }
    let result = try written(p), main = result.main
    #expect(main["slide_size.width"].number == 960 && main["slides"].items.map { $0["identifier"].text } == ["slide-1", "slide-2", "slide-3"])
    let layouts = main["theme.slide_layouts"].items
    #expect(layouts.map { $0["identifier"].text } == ["layout-1", "layout-2"] && main["slides"].items.map { $0["layout"].text } == ["layout-1", "layout-1", "layout-2"])
    #expect(Set(layouts.map { $0["name"].text }).count == 2 && layouts.allSatisfy { $0["background.standard.color.rgba.red"].number == 1 })
    #expect(main["slides.2.background.standard.color.rgba.blue"].number == 0.2 && main["slides.0"].keys.contains("background") == false)
    func roles(_ page: JSON) -> [String] { page["contents"].items.compactMap { item in item["placeholder_info.defined.kind"].text.map { "\($0) \(item["placeholder_info.defined.is_visible"].flag!)" } }.sorted() }
    #expect(roles(layouts[0]) == ["slide_number true", "title true"] && roles(layouts[1]) == ["slide_number true"])
    // 使わない枠も、表示しないと書く。書かなければレイアウトの枠が現れる。
    #expect(roles(main["slides.0"]) == ["slide_number true", "title true"] && roles(main["slides.1"]) == ["slide_number false", "title false"] && roles(main["slides.2"]) == ["slide_number true"])
    let title = main["slides.0.contents"].items.first { $0["placeholder_info.defined.kind"].text == "title" }!
    #expect(title["source_kind"].text == "placeholder" && title["object.textbox.text"].all("string").map(\.text) == ["題名"] && (title["object.textbox.geometry.size.width"].number ?? 0) > 100)
    let numbers = [main["slides.0"], main["slides.2"]].map { $0["contents"].items.first { $0["placeholder_info.defined.kind"].text == "slide_number" }!["object"].all("string").compactMap(\.text).joined() }
    #expect(numbers == ["1", "3"])
    #expect(!losses(result.warnings).contains { $0.feature == "TXT-020" })
    #expect(main["slides.0.note.paragraphs"].items.map { $0.all("string").first?.text } == ["一行め", "二行め", nil] && main["slides.0.note.paragraphs"].items.map { $0["break_type"].text } == ["para", "para", "none"])
    // 識別子は、文書全体で重ならない。
    let identifiers = main.all("contents").flatMap { $0.items }.flatMap { $0["object"].all("identifier") }.compactMap(\.text)
    #expect(Set(identifiers).count == identifiers.count && identifiers.count >= 9)
}

@Test func keyxKeepsMasterShapesInTheLayout() throws {
    var p = Presentation(); try p.addSlide(layout: .blank); try p.addSlide(layout: .blank) { $0.showsMasterShapes = false }
    try p.editLayout(.blank) { $0.elements.append(shape("mark") { $0.fill = .solid(.rgb("FF0000")) }) }
    let layouts = try written(p).main["theme.slide_layouts"].items
    #expect(layouts.count == 2 && layouts[0]["contents"].items.count == 1 && layouts[1]["contents"].items.isEmpty)
    #expect(layouts[0]["contents.0.object.shape.fill.color.rgba.red"].number == 1 && layouts[0]["name"].text != layouts[1]["name"].text)
}

// MARK: 位置と図形

@Test func keyxGeometryIsTheRotatedBoundsAndCounterclockwise() throws {
    let result = try written(deck(shape("a"), shape("b") { $0.rotation = 90 }, shape("c") { $0.rotation = 30 }, shape("d") { $0.isFlippedVertically = true }, shape("e") { $0.rotation = 30; $0.isFlippedHorizontally = true; $0.isFlippedVertically = true }, shape("f") { $0.isFlippedHorizontally = true }))
    let places = result.objects().map { $0["shape.geometry"] }
    #expect(places[0].place == [100, 50, 200, 80, 0])
    #expect(places[1].place == [160, -10, 200, 80, 270])
    let width = 200 * cos(Double.pi / 6) + 40, height = 100 + 80 * cos(Double.pi / 6)
    #expect(places[2].place == [200 - width / 2, 90 - height / 2, 200, 80, 330].map { ($0 * 1000).rounded() / 1000 })
    #expect(places[3].place == [100, 50, 200, 80, 180] && places[3]["flip_horizontally"].flag == true)
    #expect(places[4]["angle"].number == 150 && places[4]["flip_horizontally"].flag == false)
    #expect(places[5]["angle"].number == 0 && places[5]["flip_horizontally"].flag == true)
}

@Test func keyxGroupsPlaceTheirChildrenOnTheSlide() throws {
    let children = [shape("x", frame: .init(x: 0, y: 0, width: 50, height: 25)), shape("y", .ellipse, frame: .init(x: 50, y: 25, width: 50, height: 25))]
    var group = Element(id: "g", content: .group(.init(children: children, childFrame: .init(x: 0, y: 0, width: 100, height: 50))), frame: .init(x: 100, y: 100, width: 200, height: 100))
    var objects = try written(deck(group)).objects()
    #expect(objects[0]["group.children"].items.map { $0["shape.geometry"].place } == [[100, 100, 100, 50, 0], [200, 150, 100, 50, 0]])
    group.rotation = 90; objects = try written(deck(group)).objects()
    #expect(objects[0]["group.children"].items.map { $0["shape.geometry"].place } == [[200, 50, 100, 50, 270], [150, 150, 100, 50, 270]])
    #expect(objects[0]["group.identifier"].text != objects[0]["group.children.0.shape.identifier"].text)
}

@Test func keyxPathsFitTheirBounds() throws {
    var path = ShapePath(size: .init(width: 100, height: 100)); path.move(to: .init(x: 0, y: 50)); path.addCurve(to: .init(x: 100, y: 50), control1: .init(x: 0, y: -50), control2: .init(x: 100, y: 150))
    var open = shape("open", .init(path), frame: .init(x: 10, y: 20, width: 200, height: 100)); open.stroke = Stroke(color: .black, width: 1); open.stroke?.endArrow = .triangle
    let result = try written(deck(open, shape("arrow", .init("rightArrow"), frame: .init(x: 0, y: 0, width: 100, height: 50)), shape("cube", .init("cube"), .init("面"), frame: .init(x: 0, y: 0, width: 100, height: 100)))), objects = result.objects()
    let curve = objects[0]["shape"], space = curve["path.bezier.space"]
    // 曲線の範囲は、制御点ではなく曲線の端で決まる。
    #expect(abs(space["size.height"].number! - 100 / 3 * sqrt(3)) < 0.01 && space["size.width"].number == 200)
    #expect(abs(curve["geometry.position.y"].number! - 20 - space["position.y"].number!) < 1e-5 && curve["geometry.size.height"].number == space["size.height"].number)
    #expect(curve["head"].text == "filled_arrow" && curve["tail"].text == "none")
    #expect(objects[1]["shape.path.bezier.path"].text?.hasSuffix(" Z") == true && objects[1]["shape"].keys.contains("head") == false)
    // 塗りと線の範囲が違う図形は、重ねた図形になる。文字は一つにだけ付く。
    let cube = objects[2]["group.children"].items
    #expect(cube.count > 1 && cube.filter { $0["shape"].keys.contains("text") }.count == 1)
}

@Test func keyxNumbersNeverUseExponents() throws {
    let result = try written(deck(shape("a", frame: .init(x: 0.00001, y: -0.0000001, width: 1_234_567.125, height: 80)))), text = try String(decoding: result.archive.read("main.json"), as: UTF8.self)
    #expect(text.contains("\"width\":1234567.125") && text.contains("\"x\":0.00001") && text.range(of: #"\d[eE][-+]?\d"#, options: .regularExpression) == nil && !text.contains("-0,") && !text.contains("-0}"))
}

@Test func keyxLinesAnchorOnlyToShapesBesideThem() throws {
    var slide = Slide(elements: [shape("a", frame: .init(x: 0, y: 0, width: 100, height: 50)), shape("b", .ellipse, frame: .init(x: 200, y: 200, width: 100, height: 50))])
    slide.elements.append(Element(id: "g", content: .group(.init(children: [shape("c")], childFrame: .init(x: 0, y: 0, width: 100, height: 100))), frame: .init(x: 400, y: 0, width: 100, height: 100)))
    try slide.addConnector(from: .edge(.bottom, of: "a"), to: .edge(.left, of: "b"), stroke: .init(color: .black, width: 2, endArrow: .triangle))
    try slide.addConnector(from: .edge(.right, of: "a"), to: .edge(.left, of: "c"))
    slide.addLine(from: .init(x: 300, y: 20), to: .init(x: 10, y: 60), stroke: .init(color: .black, width: 0.1))
    let result = try written(.init(slides: [slide])), objects = result.objects(), first = objects[3]["connectionLine"], second = objects[4]["connectionLine"], third = objects[5]["connectionLine"]
    #expect(first["tail.anchor.object_id"].text == objects[0]["shape.identifier"].text && first["head.anchor.object_id"].text == objects[1]["shape.identifier"].text && first["head.line_end"].text == "filled_arrow")
    #expect(first["head.end_point.x"].number == 250 && first["head.end_point.y"].number == 225)
    #expect(second["tail"].keys.contains("anchor") && !second["head"].keys.contains("anchor"))
    #expect(third["tail.end_point.x"].number == 300 && third["head.end_point.x"].number == 10 && third["head.end_point.y"].number == 60 && third["line_type"].text == "straight" && third["stroke.line.width"].number == 0.25)
}

@Test func keyxPaintsAndEffects() throws {
    let result = try written(deck(shape("none"), shape("solid") { $0.fill = .solid(.theme(.accent1).opacity(0.5)); $0.stroke = Stroke(color: .rgb("00FF00"), width: 3, dash: .dash) },
        shape("linear") { $0.fill = .gradient(.init(kind: .linear(angle: 90), stops: [.init(1, .black), .init(0, .white)])) }, shape("radial") { $0.fill = .gradient(.radial(from: .white, to: .black)) },
        shape("effects") { var e = Effects(); e.shadow = Shadow(color: .black.opacity(0.4), blurRadius: 4, distance: 5, angle: 45); e.reflection = .init(); $0.effects = e },
        shape("tile") { $0.fill = .image(.init(try! picture(), mode: .tile(scaleX: 0.5, scaleY: 0.5))) })), shapes = result.objects().map { $0["shape"] }
    // 図形の塗りには「なし」がない。
    #expect(shapes[0]["fill.color.rgba.alpha"].number == 0 && shapes[0]["stroke"].text == "empty" && shapes[0]["shadow"].text == "none")
    #expect(shapes[1]["fill.color.rgba.alpha"].number == 0.5 && shapes[1]["stroke.line.width"].number == 3 && shapes[1]["stroke.line.pattern"].text == "medium_dash")
    #expect(shapes[2]["fill.gradient.flavor.linear.angle"].number == 270 && shapes[2]["fill.gradient.stops"].items.map { $0["fraction"].number } == [0, 1] && shapes[2]["fill.gradient.stops.0.color.rgba.red"].number == 1)
    #expect(shapes[3]["fill.gradient.flavor.radial.start_point.x"].number == 100 && shapes[3]["fill.gradient.flavor.radial.base_natural_size.height"].number == 80)
    #expect(shapes[4]["shadow.dropShadow.angle"].number == 315 && shapes[4]["shadow.dropShadow.offset"].number == 5 && shapes[4]["shadow.dropShadow.opacity"].number == 0.4 && shapes[4]["shadow.dropShadow.color.rgba.alpha"].number == 1 && shapes[4].keys.contains("reflection"))
    #expect(shapes[5]["fill.image.technique"].text == "tile" && shapes[5]["fill.image.scale_percent"].number == 50 && shapes[5]["fill.image.resource.indirect.identifier"].text == "asset-1.png")
}

// MARK: 文字

@Test func keyxTextKeepsStylesListsAndLinks() throws {
    let numbered = ParagraphStyle(leftMargin: 36, indent: -18, bullet: .numbered("arabicPeriod", start: 3)), strong = TextStyle(font: .init(family: "Helvetica", size: 24, eastAsianFamily: "Hiragino Sans"), bold: true)
    var body = TextBody(paragraphs: [
        .init(runs: [.init("太字AB 漢字", style: strong), .init("通常"), .init("外", link: .external("https://example.com/a")), .init("内", link: .slide("second"))], style: .init(alignment: .center, lineSpacing: .percentage(1.5), spaceBefore: .points(6), spaceAfter: .points(3))),
        .init(runs: [.init("三")], style: numbered), .init(runs: [.init("四")], style: numbered), .init(runs: [.init("間")]), .init(runs: [.init("また三")], style: numbered),
        .init(runs: [.init("点\n続き")], style: .init(leftMargin: 18, indent: -18, bullet: .character("•"))), .init(runs: [.init("字下げ")], style: .init(leftMargin: 20, indent: 10))
    ])
    body.insets = .init(top: 1, left: 2, bottom: 3, right: 4); body.verticalAlignment = .bottom; body.columnCount = 2; body.columnSpacing = 19.4; body.autofit = .shrinkText()
    var p = deck(shape("a", .rectangle, body)); p.slides.append(Slide(id: "second"))
    let result = try written(p), value = result.objects()[0]["shape"], paragraphs = value["text.paragraphs"].items
    #expect(paragraphs.count == 8 && paragraphs.map { $0["break_type"].text } == Array(repeating: "para", count: 7) + ["none"])
    let first = paragraphs[0]; #expect(first["style.alignment"].text == "center" && first["style.line_spacing.value"].number == 1.5 && first["style.space_before"].number == 6 && first["style.space_after"].number == 3)
    // 欧文と和文は、それぞれのフォントに分ける。
    #expect(first["contents"].items.prefix(3).map { $0["run.string"].text } == ["太字", "AB ", "漢字"] && first["contents"].items.prefix(3).map { $0["run.style.font_name"].text } == ["Hiragino Sans", "Helvetica", "Hiragino Sans"])
    #expect(first["contents.0.run.style.bold"].flag == true && first["contents.0.run.style.font_size"].number == 24)
    let links = first["contents"].items.compactMap { $0["hyperlink"].value.map(JSON.init) }
    #expect(links[0]["target.url"].text == "https://example.com/a" && links[1]["target.slide_jump.by_identifier"].text == "slide-2" && links[0]["run.style.underline"].text == "single")
    // 番号は、始まりにだけ書く。普通の段落を挟むと、始めから数え直す。
    #expect(paragraphs.map { $0["list_start"].number } == [nil, 3, nil, nil, 3, nil, nil, nil])
    #expect(paragraphs[1]["list_style.levels.0.label.number.number_format.format"].text == "decimal" && paragraphs[1]["list_style.levels.0.label_indent"].number == 18 && paragraphs[1]["list_style.levels.0.text_indent"].number == 1)
    // 段落の中の改行は、記号のない段落になる。
    #expect(paragraphs[5]["list_style.levels.0.label.string.string"].text == "•" && paragraphs[6]["list_style.levels.0.label"].text == "none" && paragraphs[6]["style.left_indent"].number == 18 && paragraphs[6].all("string").first?.text == "続き")
    #expect(paragraphs[7]["style.left_indent"].number == 20 && paragraphs[7]["style.first_line_indent"].number == 30)
    let layout = value["layout_properties"]
    #expect(["top", "left", "bottom", "right"].map { layout["padding.\($0)"].number } == [1, 2, 3, 4] && layout["vertical_alignment"].text == "bottom" && layout["shrink_to_fit"].flag == true && layout["columns.equal.count"].number == 2 && layout["columns.equal.gutter_width"].number == 10)
}

@Test func keyxCharacterStyles() throws {
    func character(_ change: (inout TextStyle) -> Void) throws -> JSON {
        var style = TextStyle(font: .init(size: 20)); change(&style); let p = try written(deck(shape("a", .rectangle, .init(paragraphs: [.init(runs: [.init("x", style: style)])]))))
        return p.objects()[0]["shape.text.paragraphs.0.contents.0.run.style"]
    }
    #expect(try character { $0.spacing = 2 }["tracking"].number == 0.1)
    #expect(try character { $0.baselineOffset = 0.3 }["baseline"].text == "superscript"); #expect(try character { $0.baselineOffset = -0.3 }["baseline"].text == "subscript")
    #expect(try character { $0.capitalization = .small }["capitalization"].text == "small_caps"); #expect(try character { $0.strikethrough = .double }["strikethrough"].text == "double")
    #expect(try character { $0.highlight = .rgb("FFFF00") }["background_color.rgba.blue"].number == 0); #expect(try character { $0.outline = Stroke(color: .black, width: 1) }["stroke.stroke.line.width"].number == 1)
    #expect(try character { $0.language = "ja-JP" }["language"].text == "ja-JP")
}

// MARK: 表・画像・メディア

@Test func keyxTablesShareEdgesAndKeepNumbers() throws {
    var table = Table(columnWidths: [100, 140, 60], rowHeights: [30, 40, 30], rows: [[.init("見出し"), .init("B"), .init("C")], [.init("1.5"), .init("x"), .init("y")], [.init("結合"), .init(), .init("z")]]); table.showsHeaderRow = true; table.showsFirstColumn = false
    table.rows[1][0].value = .init(type: "float", lexicalValue: "1.5"); table.rows[0][0].borders.right = .init(color: .rgb("FF0000"), width: 3); table.rows[1][1].borders.left = .init(color: .rgb("0000FF"), width: 2); try table.merge(.init(rows: 2..<3, columns: 0..<2))
    table.rows[0][1].fill = .solid(.rgb("00FF00"))
    var slide = Slide(); slide.addTable(table, frame: .init(x: 40, y: 50, width: 300, height: 100))
    let result = try written(.init(slides: [slide])), value = result.objects()[0]["table"]
    #expect(value["geometry"].place == [40, 50, 300, 100, 0] && value["number_of_rows"].number == 3 && value["number_of_columns"].number == 3 && value["number_of_header_rows"].number == 1 && value["number_of_header_columns"].number == 0)
    #expect(value["column_headers"].items.map { $0["column_width"].number } == [100, 140, 60] && value["content"].items.map { $0["row_height"].number } == [30, 40, 30])
    func cell(_ r: Int, _ c: Int) -> JSON { value["content.\(r).cells.\(c)"] }
    #expect(cell(0, 0)["strokes.right.line.width"].number == 3 && cell(0, 1)["strokes.left.line.width"].number == 3 && cell(1, 0)["strokes.right.line.width"].number == 2)
    #expect(cell(2, 0)["strokes.right"].text == "empty" && cell(0, 1)["cell_properties.fill.color.rgba.green"].number == 1 && cell(0, 0)["cell_properties.fill"].isNull)
    #expect(cell(1, 0)["unformatted_value.number"].number == 1.5 && cell(1, 1)["unformatted_value.rich_text"].all("string").first?.text == "x" && !cell(2, 1).keys.contains("unformatted_value"))
    let range = value["merges.0.row_column_id_range"]; #expect(range["top_left_row_identifier"].text == "r3" && range["bottom_right_row_identifier"].text == "r3" && range["bottom_right_column_identifier"].text == "c2")
    #expect(losses(result.warnings).isEmpty)
}

@Test func keyxPicturesMasksAndMedia() throws {
    var cropped = try picture(); cropped.crop = .init(top: 0.25, left: 0.1, bottom: 0.25, right: 0.4)
    var round = try picture(); round.mask = .ellipse
    let animated = try Image(data: gif(frames: 2)), still = try Image(data: gif(frames: 1)), frame = Rect(x: 100, y: 100, width: 100, height: 100)
    var turned = Element(id: "t", content: .image(cropped), frame: frame); turned.rotation = 90
    var slide = Slide(elements: [.init(id: "c", content: .image(cropped), frame: frame), .init(id: "r", content: .image(round), frame: frame), .init(id: "a", content: .image(animated), frame: frame), .init(id: "s", content: .image(still), frame: frame), turned])
    var playback = Media.Playback(loops: true, volume: 0.5); playback.trimStart = .milliseconds(1500)
    slide.addMedia(.init(video: .init(data: Data([1, 2, 3]), contentType: "video/mp4"), poster: try picture(), playback: playback), frame: frame)
    slide.addMedia(.init(audio: .init(data: Data([4, 5]), contentType: "audio/mpeg")), frame: frame)
    let result = try written(.init(slides: [slide])), objects = result.objects()
    #expect(objects[0]["image.geometry"].place == [80, 50, 200, 200, 0] && objects[0]["image.mask.geometry"].place == [100, 100, 100, 100, 0])
    #expect(objects[1]["image.mask.path.bezier.path"].text?.contains("C ") == true && objects[1]["image.geometry"].place == [100, 100, 100, 100, 0])
    #expect(objects[2]["movie.playback_options.loop_option"].text == "repeating" && objects[2]["movie.resource.indirect.identifier"].text?.hasSuffix(".gif") == true && objects[3].keys == ["image"])
    // 切り抜きのずれも、回転の向きに従う。
    #expect(objects[4]["image.geometry"].place == [50, 80, 200, 200, 270])
    let movie = objects[5]["movie"]; #expect(movie["playback_options.volume"].number == 0.5 && movie["playback_options.start_time.seconds"].number == 1.5 && movie["poster_time.seconds"].number == 1.5 && movie["poster_image.indirect.identifier"].text == "asset-1.png")
    #expect(objects[6]["audio"].keys.contains("title") == false && objects[6]["audio.resource.indirect.identifier"].text?.hasSuffix(".mp3") == true)
    #expect(result.warnings.contains { $0.code == .posterSubstituted } && losses(result.warnings).isEmpty)
    // Keynoteはスライドを開くと再生を始める。クリックを待つ指定だけを知らせる。
    #expect(result.warnings.filter { $0.feature == "MED-004" }.map(\.code) == [.rewrittenContent, .rewrittenContent])
    var automatic = Slide(); automatic.addMedia(.init(audio: .init(data: Data([4]), contentType: "audio/mpeg"), playback: .init(start: .automatically)), frame: frame)
    #expect(try !written(.init(slides: [automatic])).warnings.contains { $0.feature == "MED-004" })
    // 同じ画像は一度だけ格納する。
    #expect(result.archive.entries.keys.filter { $0.hasPrefix("Data/") }.count == 5)
    for (path, data) in ["Data/asset-1.png": try fixture("fixture.png"), "Data/asset-2.gif": gif(frames: 2)] { #expect(try result.archive.read(path) == data) }
}

// MARK: グラフ

private func chart(_ chart: Chart) throws -> (kind: String, value: JSON, warnings: [SlideDiagnostic]) {
    var slide = Slide(); slide.addChart(chart, frame: .init(x: 40, y: 50, width: 400, height: 300)); let result = try written(.init(slides: [slide])), object = result.objects()[0]["chart"]
    return (object.keys.first ?? "", object[object.keys.first ?? ""], result.warnings)
}
@Test func keyxChartsKeepTheirData() throws {
    let two: [Chart.Series] = [.init(.values([1, nil, 3]), name: "甲"), .init(.values([4, 5, 6]), name: "乙")]
    func make(_ kind: Chart.Kind, _ grouping: Chart.Grouping = .clustered, _ series: [Chart.Series]) -> Chart { var c = Chart(kind, grouping: grouping, categories: ["A", "B", "C"]); c.series = series; return c }
    for (kind, grouping, name) in [(Chart.Kind.column, Chart.Grouping.clustered, "column"), (.column, .stacked, "stacked_column"), (.bar, .clustered, "bar"), (.bar, .percentStacked, "stacked_bar"), (.line, .clustered, "line"), (.area, .stacked, "stacked_area"), (.radar, .clustered, "radar")] {
        let result = try chart(make(kind, grouping, two)); #expect(result.kind == name)
        let data = result.value["data"]; #expect(data["plot_direction"].text == "rows_as_series" && data["row_labels"].items.map(\.text) == ["甲", "乙"] && data["column_labels"].items.map(\.text) == ["A", "B", "C"])
        #expect(data["rows.0.values.0.number"].number == 1 && data["rows.0.values.1"].text == "empty" && data["rows.1.values.2.number"].number == 6, "\(name)")
        #expect(result.value["value_axis.scale"].text == (grouping == .percentStacked ? "percent" : "linear") && result.value["series"].items.map { $0["series_index"].number } == [0, 1])
    }
    let pie = try chart(make(.pie, .clustered, [two[1]])); #expect(pie.kind == "pie" && pie.value["data.row_labels"].items.map(\.text) == ["A", "B", "C"] && pie.value["data.column_labels"].items.map(\.text) == ["乙"])
    #expect(pie.value["data.rows"].items.map { $0["values.0.number"].number } == [4, 5, 6] && pie.value["series"].items.count == 3 && !pie.value.keys.contains("value_axis"))
    var zero = make(.column, .clustered, two); zero.blankDisplay = .zero; #expect(try chart(zero).value["data.rows.0.values.1.number"].number == 0)

    // 散布図は、最初の列に横の値を置く。
    var points = Chart(.scatter); points.series = [.init(.points([.init(x: 1, y: 2), .init(x: 3, y: nil)]), name: "甲"), .init(.points([.init(x: 1, y: 5), .init(x: 3, y: 6)]), name: "乙")]
    var data = try chart(points).value["data"]; #expect(data["plot_direction"].text == "columns_as_series" && data["shared_xvalues"].flag == true && data["column_labels"].items.map(\.text) == ["X", "甲", "乙"])
    #expect(data["rows.0.values"].items.map { $0["number"].number } == [1, 2, 5] && data["rows.1.values.1"].text == "empty")
    points.series[1].data = .points([.init(x: 2, y: 5)]); data = try chart(points).value["data"]
    #expect(data["rows"].items.count == 3 && data["rows.2.values"].items.map { $0["number"].number } == [2, nil, 5] && data["rows.0.values.2"].text == "empty")
    var bubble = Chart(.bubble); bubble.series = [.init(.points([.init(x: 1, y: 2, size: 9)]), name: "甲")]; let bubbles = try chart(bubble)
    #expect(bubbles.kind == "bubble" && bubbles.value["data.rows.0.values"].items.map { $0["number"].number } == [1, 2, 9] && bubbles.value["data.column_labels"].items.count == 3)
}

@Test func keyxChartsKeepTheirLook() throws {
    var c = Chart(.column, title: "売上\n2027", categories: ["A", "B"]); c.series = [.init(.values([10, 20]), name: "棒"), .init(.values([0.1, 0.2]), name: "線", kind: .line, axis: .secondary)]
    c.valueAxis.minimum = 0; c.valueAxis.maximum = 100; c.valueAxis.majorUnit = 25; c.valueAxis.minorUnit = 5; c.valueAxis.numberFormat = "#,##0.0"; c.valueAxis.title = "円"; c.valueAxis.majorGridlines = Stroke(fill: .solid(.theme(.text1)))
    c.secondaryValueAxis.numberFormat = "0%"; c.categoryAxis.isVisible = false; c.legend = .init(); c.labels = .init(showsValue: true); c.labels?.position = .insideEnd
    c.series[0].fill = .solid(.rgb("FF0000")); c.series[1].marker = .init(.diamond, size: 9); c.series[1].isSmoothed = true
    let (kind, value, warnings) = try chart(c); #expect(kind == "two_axis")
    let bar = value["series.0"], line = value["series.1"]
    #expect(bar["mixed_series_type"].text == "column" && bar["y_axis_selection"].number == 0 && line["mixed_series_type"].text == "line" && line["y_axis_selection"].number == 1)
    #expect(bar["fill.color.rgba.red"].number == 1 && line["connection_line_type"].text == "curved" && line["symbol_type"].text == "diamond" && line["symbol_size"].number == 9 && line["stroke.line.width"].number == 2.25)
    #expect(bar["show_value_labels"].flag == true && bar["value_label_position"].text == "inside_top")
    let axis = value["value_axis"]
    #expect(axis["min.number"].number == 0 && axis["max.number"].number == 100 && axis["number_of_major_gridlines"].number == 4 && axis["number_of_minor_gridlines"].number == 5 && axis["show_major_gridlines"].flag == true && axis["title"].text == "円" && axis["show_title"].flag == true)
    #expect(axis["label_number_format.decimal_places"].number == 1 && axis["label_number_format.use_thousands_separator"].flag == true && value["value_axis_secondary.label_format_type"].text == "percentage")
    #expect(value["category_axis.show_labels"].flag == false && value["category_axis.show_axis"].flag == false && value["show_legend"].flag == true && value["title"].all("string").map(\.text) == ["売上", "2027"])
    #expect(losses(warnings).isEmpty)
    var mixed = c; mixed.series[1].axis = .primary; #expect(try chart(mixed).kind == "mixed")
    var log = Chart(.column, categories: ["A"]); log.series = [.init(.values([1]))]; log.valueAxis.logarithmBase = 10; log.valueAxis.numberFormat = "yyyy"
    let result = try chart(log); #expect(result.value["value_axis.scale"].text == "log" && losses(result.warnings).map(\.feature) == ["CHT-007"] && result.value["value_axis.label_number_format.decimal_places"].number == 253)
}

/// Keynoteのグラフの枠は目盛の内側だけを指し、題名・凡例・軸の文字はその外に描かれる。
@Test func keyxChartsFitTheirFrame() throws {
    func make(_ kind: Chart.Kind = .column) -> Chart { var c = Chart(kind, categories: ["A", "B"]); c.series = [.init(.values([10, 20]), name: "棒")]; return c }
    // 左は「20.0」の4文字ぶん24と6、下は文字の高さ12と6、上は目盛の文字の半分。
    #expect(try chart(make()).value["geometry"].place == [70, 55, 370, 277, 0])
    var hidden = make(); hidden.valueAxis.isVisible = false; hidden.categoryAxis.isVisible = false
    #expect(try chart(hidden).value["geometry"].place == [40, 50, 400, 300, 0] && chart(make(.pie)).value["geometry"].place == [40, 50, 400, 300, 0])
    // 題名は18ポイントの1行ぶん21.6と、上下の6ずつ。
    var titled = hidden; titled.title = "題名"; #expect(try chart(titled).value["geometry"].place == [40, 83.6, 400, 266.4, 0])
    // 横棒では、左に分類の名前、下に値が並ぶ。
    #expect(try chart(make(.bar)).value["geometry"].place == [52, 50, 378, 282, 0])

    // 割合の軸の文字は24ポイントで見積もる。4文字ぶん57.6と6。
    var percent = make(); percent.grouping = .percentStacked; #expect(try chart(percent).value["geometry"].place == [103.6, 55, 336.4, 277, 0])

    // レーダーは四方に分類の名前18ずつ。軸の題名は、左と下に18ずつ加わる。
    #expect(try chart(make(.radar)).value["geometry"].place == [58, 68, 364, 264, 0])
    var named = make(); named.valueAxis.title = "円"; named.categoryAxis.title = "月"; #expect(try chart(named).value["geometry"].place == [88, 55, 352, 259, 0])
    // 第2軸の目盛は右側に並ぶ。
    var two = make(); two.series.append(.init(.values([0.1, 0.2]), name: "線", kind: .line, axis: .secondary)); two.secondaryValueAxis.numberFormat = "0%"
    let both = try chart(two); #expect(both.kind == "two_axis" && both.value["geometry"].place == [70, 55, 340, 277, 0])

    let frame = Rect(x: 40, y: 50, width: 400, height: 300)
    for position in [Chart.Legend.Position.right, .left, .top, .bottom, .topRight] { for overlaps in [false, true] {
        var c = titled; c.legend = .init(position, overlapsPlot: overlaps); let value = try chart(c).value, plot = value["geometry"].place, own = value["legend.geometry"].place
        // 凡例の位置は、目盛の内側の中心から左上までの距離。
        let x = plot[0] + plot[2] / 2 + own[0], y = plot[1] + plot[3] / 2 + own[1], name = Comment("\(position) \(overlaps)")
        #expect(own[2] == 50 && own[3] == 15 && x >= frame.x - 0.01 && y >= frame.y - 0.01 && x + own[2] <= frame.maxX + 0.01 && y + own[3] <= frame.maxY + 0.01, name)
        let isApart = x >= plot[0] + plot[2] || x + own[2] <= plot[0] || y >= plot[1] + plot[3] || y + own[3] <= plot[1]
        #expect(isApart != overlaps, name)
        switch position {
        case .right, .topRight: #expect(abs(x + own[2] - frame.maxX) < 0.01, name)
        case .left: #expect(abs(x - frame.x) < 0.01, name)
        case .top: #expect(overlaps ? abs(y - plot[1]) < 0.01 : abs(y - frame.y) < 0.01, name)
        case .bottom: #expect(abs(y + own[3] - frame.maxY) < 0.01, name)
        }
    } }
    // 文字が大きすぎる枠でも、目盛の内側は残る。
    var large = titled; large.legend = .init(.bottom); large.titleStyle = .init(font: .init(size: 400)); let left = try chart(large).value["geometry"].place
    #expect(abs(left[3] - 120) < 0.01 && left[1] >= 50)
    // 回したグラフでも、縮めた枠は元の枠の中にある。
    var slide = Slide(); slide.addChart(titled, frame: frame); slide.elements[0].rotation = 180
    #expect(try written(.init(slides: [slide])).objects()[0]["chart.column.geometry"].place == [40, 50, 400, 266.4, 180])
}
/// Keynote 16で開いたときに、見えないか警告が出た書き方。
@Test func keyxAvoidsWhatKeynoteIgnores() throws {
    var bubble = Chart(.bubble); bubble.series = [.init(.points([.init(x: 1, y: 2, size: 9)]), name: "甲")]; bubble.series[0].fill = .solid(.rgb("FF0000"))
    let bubbles = try chart(bubble).value["series.0"]; #expect(bubbles["symbol_fill.color.rgba.red"].number == 1 && !bubbles.keys.contains("fill"))
    var stock = Chart(.stock, categories: ["A", "B"]); for name in ["高値", "安値", "終値"] { stock.addSeries(values: [1, 2], name: name) }
    #expect(stock.series.allSatisfy { $0.stroke == Stroke.none })
    let lines = try chart(stock).value["series"].items; #expect(lines.count == 3 && lines.allSatisfy { $0["connection_line_type"].text == "straight" && $0["stroke.line.width"].number == 1.5 })
    var p = Presentation(); try p.addSlide(layout: .titleAndContent) { try $0.setText("題名", in: .title); try $0.setText("1", in: .slideNumber) }
    let main = try written(p).main
    for part in [main["theme.slide_layouts.0"], main["slides.0"]] {
        let boxes = Dictionary(uniqueKeysWithValues: part["contents"].items.map { ($0["placeholder_info.defined.kind"].text ?? "", $0["object.textbox"].keys) })
        #expect(boxes["slide_number"]?.isDisjoint(with: ["title", "caption"]) == true && boxes["title"]?.isSuperset(of: ["title", "caption"]) == true)
    }
}

// MARK: 損失と拒否

@Test func keyxReportsWhatItCanNotKeep() throws {
    typealias Change = (inout Presentation) throws -> Void
    func element(_ change: @escaping (inout Element) throws -> Void) -> Change { { try change(&$0.slides[0].elements[0]) } }
    func text(_ change: @escaping (inout TextBody) -> Void) -> Change { { p in var body = TextBody("文字"); change(&body); p.slides[0].elements[0] = shape("a", .rectangle, body) } }
    func style(_ change: @escaping (inout TextStyle) -> Void) -> Change { text { change(&$0.paragraphs[0].runs[0].style) } }
    func graph(_ kind: Chart.Kind = .column, _ change: @escaping (inout Chart) -> Void) -> Change {
        { p in var c = Chart(kind, categories: ["A", "B"]); c.series = [.scatter, .bubble].contains(kind) ? [.init(.points([.init(x: 1, y: 2, size: 1)]))] : [.init(.values([1, 2])), .init(.values([3, 4]))]; change(&c); p.slides[0].addChart(c, frame: .init(x: 0, y: 0, width: 200, height: 200)) }
    }
    func image(_ change: @escaping (inout Image) -> Void) -> Change { { var i = try picture(); change(&i); $0.slides[0].addImage(i, frame: .init(x: 0, y: 0, width: 50, height: 50)) } }
    func cell(_ change: @escaping (inout Table) -> Void) -> Change { { var t = Table(columnWidths: [50], rowHeights: [20], rows: [[.init("1")]]); change(&t); $0.slides[0].addTable(t, frame: .init(x: 0, y: 0, width: 50, height: 20)) } }
    func media(_ change: @escaping (inout Media.Playback) -> Void) -> Change { { var p = Media.Playback(); change(&p); $0.slides[0].addMedia(.init(audio: .init(data: Data([1]), contentType: "audio/mpeg"), playback: p), frame: .init(x: 0, y: 0, width: 50, height: 50)) } }
    let line = Stroke(color: .rgb("FF0000"), width: 2)
    let cases: [(String, FeatureID, Change)] = [
        ("文書情報", "MTA-001", { $0.metadata.title = "題" }), ("最初の番号", "DOC-008", { $0.firstSlideNumber = 5 }), ("非表示のスライド", "DOC-002", { $0.slides[0].isHidden = true }), ("切り替え", "ANI-001", { $0.slides[0].transition = .init(.fade) }),
        ("動き", "ANI-005", { $0.slides[0].addAnimation(.entrance(.fade), to: "a") }), ("コメント", "REV-001", { $0.slides[0].comments = [.init("確認", author: "架空", created: .init(timeIntervalSince1970: 0))] }),
        ("非表示の要素", "GEO-008", element { $0.isHidden = true }), ("リンク", "SHW-001", element { $0.link = .external("https://example.com") }), ("装飾", "REV-004", element { $0.isDecorative = true }), ("立体", "GEO-012", element { $0.shape3D = .init() }),
        ("模様", "PNT-005", element { $0.fill = .pattern(.init(.percent50, foreground: .black, background: .white)) }), ("長方形のグラデーション", "PNT-004", element { $0.fill = .gradient(.init(kind: .path(.rectangle, focus: .init(0.5)), stops: [.init(0, .black), .init(1, .white)])) }),
        ("一点鎖線", "PNT-007", element { $0.stroke = Stroke(color: .black, width: 1, dash: .dashDot) }), ("太い線", "PNT-007", element { $0.stroke = Stroke(color: .black, width: 101) }), ("線のグラデーション", "PNT-007", element { $0.stroke = Stroke(fill: .gradient(.radial(from: .black, to: .white)), width: 1) }),
        ("遠い影", "PNT-009", element { $0.effects = .init(); $0.effects?.shadow = .init(color: .black, distance: 51) }), ("光彩", "PNT-009", element { $0.effects = .init(); $0.effects?.glow = .init(color: .black, radius: 3) }), ("ぼかし", "PNT-011", element { $0.effects = .init(); $0.effects?.blurRadius = 3 }), ("反射", "PNT-010", element { $0.effects = .init(); $0.effects?.reflection = .init() }),
        ("塗りの画像の縮尺", "PNT-006", element { $0.fill = .image(.init(try picture(), mode: .tile(scaleX: 3, scaleY: 3))) }), ("塗りの画像の範囲", "PNT-006", element { $0.fill = .image(.init(try picture(), mode: .stretch(.init(0.1)))) }), ("動く塗り", "PNT-006", element { $0.fill = .image(.init(try Image(data: gif(frames: 2)))) }),
        ("折り返し", "TXT-014", text { $0.wrapsText = false }), ("段組み", "TXT-017", text { $0.columnCount = 11 }), ("段の間隔", "TXT-017", text { $0.columnCount = 3; $0.columnSpacing = 100 }), ("一文字ずつ", "TXT-015", text { $0.direction = .vertical }), ("文字の回転", "TXT-015", text { $0.direction = .rotated90 }),
        ("番号の書式", "TXT-010", text { $0.paragraphs[0].style.bullet = .numbered("thaiAlphaPeriod", start: 1) }), ("フィールド", "TXT-020", text { $0.paragraphs[0].runs = [.init(field: .init(.slideNumber, cachedText: "1"))] }), ("数式", "OBJ-005", { p in let e = try Equation(latex: "x^2"); p.slides[0].addEquation(e, frame: .init(x: 0, y: 0, width: 50, height: 50)) }),
        ("点線の下線", "TXT-005", style { $0.underline = .init(rawValue: "dotted") }), ("文字の光彩", "TXT-007", style { $0.effects = .init(); $0.effects?.glow = .init(color: .black, radius: 2) }), ("ファイルへのリンク", "SHW-001", text { $0.paragraphs[0].runs[0].link = .external("file:///tmp/a") }),
        ("消えたスライドへのリンク", "SHW-001", text { $0.paragraphs[0].runs[0].link = .slide("missing") }),
        ("グループの効果", "PNT-007", { $0.slides[0].elements[0] = Element(id: "a", content: .group(.init(children: [shape("c")], childFrame: .init(x: 0, y: 0, width: 9, height: 9))), frame: .init(x: 0, y: 0, width: 9, height: 9)); $0.slides[0].elements[0].effects = .init(); $0.slides[0].elements[0].effects?.shadow = .init(color: .black) }),
        ("グループの塗り", "PNT-003", element { $0.fill = .group }), ("知らない図形", "GEO-003", element { $0.content = .shape(.init(.init("fictionalShape"))) }), ("直線の文字", "TXT-001", element { $0.content = .shape(.init(.init("line"), text: .init("文字"))) }),
        ("独自の接続線", "GEO-005", { var path = ShapePath(size: .init(width: 1, height: 1)); path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: 1, y: 1)); $0.slides[0].elements.append(Element(id: "k", content: .connector(.init(.init(path), start: .point(.init(x: 0, y: 0)), end: .point(.init(x: 9, y: 9)))))) }),
        ("塗りの画像の切り抜き", "PNT-006", element { var i = try picture(); i.crop = .init(0.1); $0.fill = .image(.init(i)) }), ("外の画像", "IMG-006", { $0.slides[0].addImage(Image(asset: .init(link: URL(string: "https://example.com/a.png")!, contentType: "image/png")), frame: .init(x: 0, y: 0, width: 9, height: 9)) }), ("画像の背景", "PNT-003", { $0.slides[0].addImage(try picture(), frame: .init(x: 0, y: 0, width: 9, height: 9)); $0.slides[0].elements[1].fill = .solid(.black) }),
        ("表の式", "TBL-010", cell { $0.rows[0][0].formula = "=1" }), ("系列の種類", "CHT-003", graph(.radar) { $0.series[1].kind = .line }), ("レーダーの第2軸", "CHT-006", graph(.radar) { $0.series[1].axis = .secondary }), ("組み合わせの積み上げ", "CHT-003", graph { $0.grouping = .stacked; $0.series[1].kind = .line }), ("系列の積み上げ", "CHT-003", graph { $0.series[1].grouping = .stacked }), ("目盛の文字の位置", "CHT-006", graph { $0.valueAxis.labelPosition = .high }), ("分類の軸の間隔", "CHT-006", graph { $0.categoryAxis.majorUnit = 2 }),
        ("画像の色調", "IMG-005", image { $0.adjustments.isGrayscale = true }), ("動く画像の切り抜き", "IMG-003", { p in var i = try Image(data: gif(frames: 2)); i.mask = .ellipse; p.slides[0].addImage(i, frame: .init(x: 0, y: 0, width: 50, height: 50)) }),
        ("外の動画", "MED-001", { $0.slides[0].addMedia(.init(video: .init(link: URL(string: "https://example.com/a.mp4")!, contentType: "video/mp4"), poster: try picture()), frame: .init(x: 0, y: 0, width: 50, height: 50)) }),
        ("末尾の切り出し", "MED-003", media { $0.trimEnd = .seconds(1) }), ("直前の動きの後", "MED-004", media { $0.start = .afterPrevious }), ("ブックマーク", "MED-005", media { $0.bookmarks = [.init("印", at: .seconds(1))] }),
        ("表のスタイル", "STY-009", cell { $0.style = .init(rawValue: "{073A0DAA-6AF3-43AB-8588-CEC1D06C72B9}") }), ("斜めの罫線", "TBL-004", cell { $0.rows[0][0].borders.diagonalUp = line }), ("表の値", "TBL-009", cell { $0.rows[0][0].value = .init(type: "date", lexicalValue: "2027-01-01") }), ("表の縦書き", "TXT-015", cell { $0.rows[0][0].textDirection = .rotated90 }), ("表の回転", "GEO-001", { p in p.slides[0].addTable(.init(columnWidths: [50], rowHeights: [20], rows: [[.init("1")]]), frame: .init(x: 0, y: 0, width: 50, height: 20)); p.slides[0].elements[1].rotation = 5 }),
        ("株価", "CHT-002", graph(.stock) { $0.series.append(.init(.values([1, 1]))) }), ("積み上げの折れ線", "CHT-003", graph(.line) { $0.grouping = .stacked }), ("組み合わせの横棒", "CHT-003", graph(.bar) { $0.series[1].kind = .line }), ("ドーナツの2系列", "CHT-001", graph(.doughnut) { _ in }), ("階層の分類", "CHT-004", graph { $0.categories = .nested([["1", "a"], ["1", "b"]]) }),
        ("棒の間隔", "CHT-009", graph { $0.columnGap = 0.5 }), ("棒の重なり", "CHT-009", graph { $0.columnOverlap = 0.3 }), ("背景", "CHT-009", graph { $0.plotFill = .solid(.black) }), ("点の書式", "CHT-009", graph { $0.series[0].pointStyles[0] = .init(fill: .solid(.black)) }), ("離した扇", "CHT-009", graph(.pie) { $0.series.removeLast(); $0.series[0].pointStyles[0] = .init(explosion: 0.2) }), ("穴", "CHT-009", graph(.doughnut) { $0.series.removeLast(); $0.holeSize = 0.7 }), ("開始の角度", "CHT-009", graph(.pie) { $0.series.removeLast(); $0.startAngle = 90 }), ("線の色", "CHT-009", graph { $0.valueAxis.stroke = line }), ("欠けた値", "CHT-009", graph(.line) { $0.series[0].data = .values([1, nil]); $0.blankDisplay = .connect }),
        ("近似線", "CHT-008", graph { $0.series[0].trendlines = [.init(.linear)] }), ("星の記号", "CHT-008", graph(.line) { $0.series[0].marker = .init(.star) }), ("逆の軸", "CHT-006", graph { $0.valueAxis.isReversed = true }), ("対数の底", "CHT-006", graph { $0.valueAxis.logarithmBase = 2 }), ("目盛の間隔", "CHT-006", graph { $0.valueAxis.majorUnit = 1 }), ("割り切れない間隔", "CHT-006", graph { $0.valueAxis.minimum = 0; $0.valueAxis.maximum = 10; $0.valueAxis.majorUnit = 3 }), ("補助目盛", "CHT-006", graph { $0.valueAxis.minimum = 0; $0.valueAxis.maximum = 10; $0.valueAxis.majorUnit = 5; $0.valueAxis.minorUnit = 2 }), ("分類の目盛線", "CHT-006", graph { $0.categoryAxis.minorGridlines = line }),
        ("分類のラベル", "CHT-007", graph { $0.labels = .init(showsCategory: true) }), ("割合のラベル", "CHT-007", graph(.pie) { $0.series.removeLast(); $0.labels = .init(showsPercentage: true) }), ("書式", "CHT-007", graph { $0.valueAxis.numberFormat = "[Red]0" })
    ]
    for (name, feature, change) in cases {
        var p = deck(shape("a")); #expect(try losses(written(p).warnings).isEmpty); try change(&p)
        let found = losses(try written(p).warnings); #expect(found.contains { $0.feature == feature }, "\(name): \(found.map(\.message))")
        #expect(throws: SlideError.self, "\(name)") { try p.write(as: .keyx) }
        _ = try p.write(as: .keyx, options: .init(losses: .allow(Set(found.compactMap { $0.feature }))))
    }
}

@Test func keyxClampsValuesTheFormatLimits() throws {
    let result = try written(deck(shape("a", .rectangle, { var b = TextBody("文字"); b.columnCount = 16; b.columnSpacing = 500; return b }()) {
        $0.stroke = Stroke(color: .black, width: 500); $0.effects = .init(); $0.effects?.shadow = .init(color: .black, blurRadius: 900, distance: 900, angle: -30)
    })), value = result.objects()[0]["shape"]
    #expect(value["stroke.line.width"].number == 100 && value["shadow.dropShadow.radius"].number == 100 && value["shadow.dropShadow.offset"].number == 50 && value["shadow.dropShadow.angle"].number == 30)
    #expect(value["layout_properties.columns.equal.count"].number == 10 && abs(value["layout_properties.columns.equal.gutter_width"].number! - 75.0 / 9) < 1e-5)
}

@Test func keyxRejectsWhatIsNotAValidDocument() throws {
    func reject(_ name: String, _ change: (inout Presentation) throws -> Void) throws { var p = deck(shape("a", .rectangle, .init("文字"))); try change(&p); #expect(throws: SlideError.self, "\(name)") { try p.write(as: .keyx, options: .init(losses: .report)) } }
    try reject("スライドなし") { $0.slides = [] }
    try reject("大きさ0") { $0.size.width = 0 }
    try reject("位置なし") { $0.slides[0].elements[0].frame = nil }
    try reject("非数の位置") { $0.slides[0].elements[0].frame?.x = .nan }
    try reject("負の大きさ") { $0.slides[0].elements[0].frame?.width = -1 }
    try reject("無限の角度") { $0.slides[0].elements[0].rotation = .infinity }
    try reject("負の線") { $0.slides[0].elements[0].stroke = Stroke(color: .black, width: -1) }
    try reject("負の影") { $0.slides[0].elements[0].effects = .init(); $0.slides[0].elements[0].effects?.shadow = .init(color: .black, distance: -1) }
    try reject("色が一つ") { $0.slides[0].elements[0].fill = .gradient(.init(kind: .linear(angle: 0), stops: [.init(0, .black)])) }
    try reject("段が多すぎる") { p in guard case .shape(var s) = p.slides[0].elements[0].content else { return }; s.text?.columnCount = 17; p.slides[0].elements[0].content = .shape(s) }
    try reject("大きさ0の文字") { p in guard case .shape(var s) = p.slides[0].elements[0].content else { return }; s.text?.paragraphs[0].runs[0].style.font.size = 0; p.slides[0].elements[0].content = .shape(s) }
    try reject("空のパス") { $0.slides[0].elements[0].content = .shape(.init(.init(ShapePath(size: .init(width: 10, height: 10))))) }
    try reject("接続先なし") { $0.slides[0].elements.append(Element(id: "c", content: .connector(.init(start: .edge(.top, of: "missing"), end: .point(.init(x: 0, y: 0)))))) }
    try reject("大きさのないパス") { $0.slides[0].elements[0].content = .shape(.init(.init(ShapePath(size: .init(width: 0, height: 0))))) }
    try reject("負の大きさのパス") { var path = ShapePath(size: .init(width: -10, height: 20)); path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: 5, y: 5)); path.addLine(to: .init(x: 0, y: 5)); $0.slides[0].elements[0].content = .shape(.init(.init(path))) }
    try reject("線だけの切り抜き") { var i = try picture(); i.mask = .init("line"); $0.slides[0].addImage(i, frame: .init(x: 0, y: 0, width: 9, height: 9)) }
    try reject("空のリンク") { p in guard case .shape(var s) = p.slides[0].elements[0].content else { return }; s.text?.paragraphs[0].runs[0].link = .external(" "); p.slides[0].elements[0].content = .shape(s) }
    try reject("無限の字間") { p in guard case .shape(var s) = p.slides[0].elements[0].content else { return }; s.text?.paragraphs[0].runs[0].style.spacing = .infinity; p.slides[0].elements[0].content = .shape(s) }
    try reject("無限のグラデーション") { $0.slides[0].elements[0].fill = .gradient(.init(kind: .linear(angle: .infinity), stops: [.init(0, .black), .init(1, .white)])) }
    try reject("負の罫線") { var t = Table(columnWidths: [50], rowHeights: [20], rows: [[.init("1")]]); t.rows[0][0].borders.top = .init(color: .black, width: -1); $0.slides[0].addTable(t, frame: .init(x: 0, y: 0, width: 50, height: 20)) }
    try reject("負の記号") { var c = Chart(.line, categories: ["A"]); c.series = [.init(.values([1]))]; c.series[0].marker = .init(.circle, size: -1); $0.slides[0].addChart(c, frame: .init(x: 0, y: 0, width: 50, height: 20)) }
    try reject("切り抜きすぎ") { var i = try picture(); i.crop = .init(top: 0, left: 0.6, bottom: 0, right: 0.6); $0.slides[0].addImage(i, frame: .init(x: 0, y: 0, width: 9, height: 9)) }
    try reject("負の音量") { var play = Media.Playback(); play.volume = -1; $0.slides[0].addMedia(.init(audio: .init(data: Data([1]), contentType: "audio/mpeg"), playback: play), frame: .init(x: 0, y: 0, width: 9, height: 9)) }
}

@Test func keyxRewritesWithoutLosing() throws {
    var c = Chart(.column, categories: .dates([.init(year: 2027, month: 1, day: 5)])); c.series = [.init(.values([1]))]
    var play = Media.Playback(); play.isMuted = true; play.slideCount = 2
    var p = deck(shape("a", .rectangle, .init(paragraphs: [.init(runs: [.init("x", style: .init(font: .init(size: 20)))], style: .init(spaceBefore: .percentage(0.5)))]))); p.slides[0].addChart(c, frame: .init(x: 0, y: 0, width: 50, height: 50)); p.slides.append(Slide())
    p.slides[0].addMedia(.init(audio: .init(data: Data([1]), contentType: "audio/mpeg"), playback: play), frame: .init(x: 0, y: 0, width: 50, height: 50))
    // 隠れた図形には、線をつながない。
    p.slides[0].elements.append(shape("hidden") { $0.isHidden = true }); try p.slides[0].addConnector(from: .edge(.top, of: "a"), to: .edge(.top, of: "hidden"))
    let result = try written(p), objects = result.objects()
    #expect(objects[0]["shape.text.paragraphs.0.style.space_before"].number == 12 && objects[1]["chart.column.data.column_labels.0"].text == "2027/01/05")
    #expect(objects[2]["audio.playback_options.volume"].number == 0 && objects[2]["audio.playback_options.plays_across_slides"].flag == true)
    #expect(objects.count == 4 && objects[3]["connectionLine.tail"].keys.contains("anchor") && !objects[3]["connectionLine.head"].keys.contains("anchor"))
    #expect(Set(losses(result.warnings).map(\.feature)) == ["GEO-008", "GEO-005"])
}
@Test func keyxChecksShortGIFData() throws {
    var p = deck(); p.slides[0].addImage(try Image(data: Data(gif(frames: 1).prefix(10))), frame: .init(x: 0, y: 0, width: 9, height: 9)); #expect(try written(p).objects()[0].keys == ["image"])
}

// MARK: 変換

@Test(arguments: ["python-pptx.pptx", "libreoffice.pptx", "libreoffice-advanced.pptx", "smartart.pptx", "strict.pptx", "macro.pptm", "styles.odp", "libreoffice.odp", "semantic-reading.odp", "native-synthetic.keynote.zip",
                  "native-advanced.keynote.zip", "remaining-native.keynote.zip", "keynote-formula-15.4.key.zip", "libreoffice-legacy.ppt", "legacy-impress.sxi", "legacy-xml.key.zip"])
func keyxConversionKeepsTheContents(_ name: String) throws {
    let source = try Presentation(data: fixture(name)), result = try written(source)
    #expect(result.main["slides"].items.count == source.slides.count)
    func clean(_ text: String) -> String { text.filter { !$0.isWhitespace } }
    func flat(_ elements: [Element]) -> [Element] { elements.flatMap { [$0] + flat($0.children) } }
    func paragraphs(_ value: JSON) -> String { clean(value["paragraphs"].items.flatMap { $0["contents"].items }.compactMap { $0["run.string"].text ?? $0["hyperlink.run.string"].text }.joined()) }
    for (index, slide) in source.slides.enumerated() {
        let page = result.main["slides.\(index)"], elements = flat(slide.elements).filter { !$0.isHidden }
        let expected = elements.compactMap { if case .shape(let shape) = $0.content { clean(shape.text?.plainText ?? "") } else { nil } }.filter { !$0.isEmpty }.sorted()
        let found = page["contents"].items.filter { $0["placeholder_info.defined.is_visible"].flag != false }.flatMap { $0.all("text") }.map(paragraphs).filter { !$0.isEmpty }.sorted()
        // 図解は、表示用の図形の集まりになる。
        if name == "smartart.pptx", index == 0 { #expect(found.contains("審査信用上限")) } else { #expect(expected.allSatisfy(found.contains), "\(index): \(expected) \(found)") }
        for case .table(let table) in elements.map(\.content) {
            let values = table.rows.flatMap { $0 }.map { clean($0.text.plainText) }.filter { !$0.isEmpty }, cells = page.all("cells").flatMap(\.items).compactMap { $0["value"].text.map(clean) }
            #expect(values.allSatisfy(cells.contains))
        }
        for case .chart(let chart) in elements.map(\.content) where ![.pie, .doughnut].contains(chart.kind) {
            let numbers = page.all("rows").flatMap(\.items).flatMap { $0["values"].items }.compactMap { $0["number"].number }
            for case .values(let values) in chart.series.map(\.data) { #expect(values.compactMap { $0 }.allSatisfy(numbers.contains)) }
        }
        #expect(clean(slide.notes?.plainText ?? "") == paragraphs(page["note"]))
    }
    #expect(losses(result.warnings).allSatisfy { $0.feature != nil })
}
@Test func keyxShowsModelsAndVectorsAsPictures() throws {
    let svg = try Image(svg: Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>".utf8), fallback: fixture("fixture.png"))
    let model = Model3D(.init(data: try box([-1, -1, -1], [1, 1, 1]), contentType: "model/gltf-binary"), poster: try picture()), frame = Rect(x: 10, y: 10, width: 100, height: 100)
    for (feature, content) in [("OBJ-007", Element.Content.model3D(model)), ("IMG-006", .image(svg))] {
        let result = try written(deck(Element(id: "e", content: content, frame: frame)))
        #expect(losses(result.warnings).map(\.code) == [.substitutedContent] && losses(result.warnings).map(\.feature) == [FeatureID(rawValue: feature)], "\(result.warnings)")
        #expect(result.archive.entries["Data/asset-1.png"] != nil)
    }
}
