import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 10, y: 20, width: 120, height: 80)
private func shape(_ geometry: ShapeGeometry = .rectangle, frame: Rect = frame) -> Element { .init(content: .shape(.init(geometry)), frame: frame) }
private func document(_ elements: [Element]) -> Presentation { .init(slides: [Slide(elements: elements)]) }
private func picture() throws -> Image { try .init(data: fixture("fixture.png")) }
/// 最初のスライドのXMLを書き換えた文書。
private func edited(_ p: Presentation, _ change: (MarkupNode) throws -> Void) throws -> Presentation {
    var all = try parts(p.write().data); let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(all[path]!, part: path, limits: .init())
    try change(root); all[path] = Data(root.xml.utf8)
    return try Presentation(data: ZIPWriter.write(all, compress: true))
}
private func expectRoundTrip(_ p: Presentation, _ note: Comment? = nil) throws {
    let result = try p.write(), q = try Presentation(data: result.data)
    let before = try content(p), after = try content(q)
    for (a, b) in zip(before.flatMap(\.elements), after.flatMap(\.elements)) { #expect(a == b, note) }
    #expect(before == after, note)
    #expect(try q.write().data == result.data, note)
}
private func insert(_ node: MarkupNode, after name: String, in parent: MarkupNode) {
    let index = parent.content.firstIndex { if case .node(let child) = $0 { child.name == name } else { false } }
    parent.content.insert(.node(node), at: index.map { $0 + 1 } ?? 0)
}
private func losses(_ p: Presentation) throws -> [SlideDiagnostic] {
    guard case .lossyWrite(let losses)? = #expect(throws: SlideError.self, performing: { try p.write() }) else { return [] }
    return losses
}
private let gradients: [Fill] = [
    .gradient(.init(from: .theme(.accent1), to: .theme(.accent2).opacity(0.25), angle: 45)),
    .gradient(.init(kind: .linear(angle: 359.5, isScaled: true), stops: [.init(0, .white), .init(0.33333, .rgb("123456")), .init(1, .black)], rotatesWithShape: true)),
    .gradient(.radial(from: .white, to: .blue)), .gradient(.init(kind: .path(.rectangle, focus: .init(top: 0.1, left: 0.2, bottom: 0.9, right: 0.8)), stops: [.init(0, .white), .init(1, .black)], rotatesWithShape: false)),
    .gradient(.init(kind: .path(.shape, focus: .init(0.5)), stops: [.init(0, .white), .init(1, .black)]))
]
private let pattern = Fill.pattern(.init(.percent50, foreground: .theme(.accent1), background: .rgb("FFEEDD").opacity(0.5)))
private func imageFills() throws -> [Fill] {
    var image = try picture(); image.crop = .init(top: 0.1, left: -0.2, bottom: 0.3, right: 0); image.adjustments = .init(opacity: 0.4)
    var tiled = ImageFill(try picture(), mode: .tile(scaleX: 0.5, scaleY: 2, offset: .init(x: -3, y: 4.5))); tiled.rotatesWithShape = true
    return [.image(.init(try picture())), .image(.init(image, mode: .stretch(.init(top: 0.1, left: 0, bottom: -0.25, right: 0)))), .image(tiled)]
}
private func allEffects() -> Effects {
    var shadow = Shadow(color: .theme(.accent2).opacity(0.3), blurRadius: 6, distance: 2.5, angle: 200); shadow.scaleX = 1.1; shadow.scaleY = 0.9; shadow.rotatesWithShape = false
    return .init(shadow: shadow, innerShadow: .init(color: .black, blurRadius: 1, distance: 2, angle: 3), glow: .init(color: .blue, radius: 7), reflection: .init(opacity: 0.4, length: 0.6, distance: 3, blurRadius: 1), softEdgeRadius: 2, blurRadius: 1.5)
}
/// 段階2の見た目を使った要素。どれも単独で保存できる。
private func appearances() throws -> [(String, Element)] {
    var result: [(String, Element)] = []
    for (index, fill) in try (gradients + [pattern] + imageFills()).enumerated() {
        var element = shape(); element.fill = fill; result.append(("塗り\(index)", element))
        element = shape(); element.content = .shape(.init(text: .init(paragraphs: [.init(runs: [.init("文字", style: .init(color: nil))])])))
        try element.editText { $0.paragraphs[0].runs[0].style.fill = fill }; result.append(("文字の塗り\(index)", element))
        result.append(("セルの塗り\(index)", .init(content: .table(.init(columnWidths: [50], rowHeights: [20], rows: [[.init("A", fill: fill)]])), frame: .init(x: 0, y: 0, width: 50, height: 20))))
        element = .init(content: .group(.init(children: [shape()], childFrame: frame)), frame: frame); element.fill = fill; result.append(("グループの塗り\(index)", element))
        if case .image = fill { continue }
        element = shape(); element.stroke = .init(fill: fill, width: 3); result.append(("線の塗り\(index)", element))
        element = shape(); element.content = .shape(.init(text: .init("輪郭"))); try element.editText { $0.paragraphs[0].runs[0].style.outline = .init(fill: fill, width: 1) }; result.append(("輪郭の塗り\(index)", element))
    }
    for (index, effects) in [allEffects(), .none, .init(reflection: .init()), .init(shadow: .init())].enumerated() {
        var element = shape(); element.effects = effects; result.append(("効果\(index)", element))
        element = shape(); element.content = .shape(.init(text: .init("効果"))); try element.editText { $0.paragraphs[0].runs[0].style.effects = effects }; result.append(("文字の効果\(index)", element))
        element = .init(content: .group(.init(children: [shape()], childFrame: frame)), frame: frame); element.effects = effects; result.append(("グループの効果\(index)", element))
    }
    for mask in [ShapeGeometry.ellipse, .roundedRectangle(cornerRadius: 0.25), .init(path())] {
        var image = try picture(); image.mask = mask; image.crop = .init(top: 0, left: 0.25, bottom: 0.125, right: -0.5)
        image.adjustments = .init(opacity: 0.5, brightness: 0.2, contrast: -0.4, isGrayscale: true, duotone: [.black, .theme(.accent1)])
        var element = Element(content: .image(image), frame: frame); element.stroke = .init(color: .blue, width: 2); element.effects = .init(softEdgeRadius: 3); result.append(("画像 \(mask)", element))
    }
    var image = try picture(); image.adjustments.brightness = 0.1; result.append(("明るさだけ", .init(content: .image(image), frame: frame)))
    result.append(("自由曲線", shape(.init(path()))))
    return result
}
private func path() -> ShapePath {
    var path = ShapePath(size: .init(width: 100, height: 50))
    path.move(to: .init(x: 0, y: 25)); path.addLine(to: .init(x: 20, y: 0)); path.addQuadCurve(to: .init(x: 60, y: 0), control: .init(x: 40, y: -10))
    path.addCurve(to: .init(x: 100, y: 25), control1: .init(x: 80, y: 0), control2: .init(x: 100, y: 10)); path.addArc(radiusX: 50, radiusY: 25, startAngle: 0, sweepAngle: 180.5); path.close()
    return path
}

// MARK: 作成と編集

@Test func newAppearancesReadBackAndCanReplaceEachOther() throws {
    let all = try appearances()
    try expectRoundTrip(document(all.map(\.1)))
    let plain = try saved(document(all.map { name, element in
        var element = element; element.fill = nil; element.stroke = nil; element.effects = nil
        switch element.content {
        case .shape(let value): element.content = .shape(.init(text: value.text.map { .init($0.plainText) }))
        case .image: element.content = .image(try picture())
        case .table: element.content = .table(.init(columnWidths: [50], rowHeights: [20], rows: [[.init("A")]]))
        default: break
        }
        return element
    }))
    // 何もない要素へ加え、同じ値へ戻す。
    let full = try saved(document(all.map(\.1)))
    for (index, (name, _)) in all.enumerated() {
        for (from, to) in [(plain, full), (full, plain)] {
            var p = from; let target = to.slides[0].elements[index]
            p.slides[0].elements[index].fill = nil; p.slides[0].elements[index].stroke = target.stroke; p.slides[0].elements[index].effects = target.effects
            if case .image(var image)? = target.fill { image.image = try bytes(image.image, to); p.slides[0].elements[index].fill = .image(image) } else { p.slides[0].elements[index].fill = target.fill }
            switch target.content {
            case .image(let image): try p.slides[0].elements[index].editImage { $0.crop = image.crop; $0.mask = image.mask; $0.adjustments = image.adjustments }
            case .shape(let value) where !name.contains("文字の塗り"): p.slides[0].elements[index].content = .shape(value)
            default: break
            }
            try expectRoundTrip(p, "\(name)")
        }
    }
}
private func bytes(_ image: Image, _ p: Presentation) throws -> Image { var result = try Image(data: p.data(for: image.asset)); result.crop = image.crop; result.adjustments = image.adjustments; return result }
@Test(arguments: editable)
func appearanceEditsOnFixturesReadBackAndKeepOtherParts(_ name: String) throws {
    let data = try fixture(name), original = try parts(data), p = try Presentation(data: data)
    for (index, element) in p.slides[0].elements.enumerated() {
        switch element.content { case .shape, .image: break; default: continue }
        for fill in try [gradients[1], pattern, imageFills()[1]] {
            var q = p; q.slides[0].elements[index].fill = fill
            var effects = allEffects(); effects.shadow = .init(); q.slides[0].elements[index].effects = effects
            let result = try q.write(options: .init(losses: .report)), output = try parts(result.data)
            #expect(try content(Presentation(data: result.data)) == content(q), "\(name) \(index)")
            for (part, bytes) in original where !part.hasSuffix("slides/slide1.xml") && !part.hasSuffix("slide1.xml.rels") && part != "[Content_Types].xml" { #expect(output[part] == bytes, "\(part)") }
        }
    }
    var q = p; q.slides[0].background = gradients[0]; try expectRoundTrip(q)
    q.slides[0].background = try imageFills()[2]; try expectRoundTrip(q)
}

// MARK: 未対応の属性と損失

@Test func fillEditsKeepAttributesTheModelDoesNotShow() throws {
    var first = shape(), second = shape(), third = shape()
    first.fill = gradients[0]; second.fill = gradients[2]; third.fill = try imageFills()[2]
    let p = try edited(document([first, second, third])) { root in
        let gradients = root.descendants("gradFill"); gradients[0].set("flip", "x")
        gradients[1].content.append(.node(try MarkupNode.fragment("<a:tileRect l=\"-100000\" t=\"-100000\"/>")))
        try #require(root.descendants("tile").first).set("algn", "ctr")
    }
    var q = p
    q.slides[0].elements[0].fill = .gradient(.init(kind: .linear(angle: 90), stops: [.init(0, .white), .init(0.5, .blue), .init(1, .black)]))
    q.slides[0].elements[1].fill = .gradient(.init(kind: .path(.circle, focus: .init(0.25)), stops: [.init(0, .white), .init(1, .blue)]))
    guard case .image(var image)? = q.slides[0].elements[2].fill else { Issue.record("画像の塗りがありません"); return }
    image.mode = .tile(scaleX: 1, scaleY: 1, offset: .init(x: 0, y: 0)); image.image.crop.left = 0.5; q.slides[0].elements[2].fill = .image(image)
    try expectRoundTrip(q)
    let root = try slideRoot(q.write().data)
    #expect(root.descendants("gradFill")[0].attr("flip") == "x" && root.descendants("tileRect").first?.attr("l") == "-100000" && root.descendants("tile").first?.attr("algn") == "ctr")
    // 直線へ変えると、中心から広がる範囲の指定は意味を失う。
    q.slides[0].elements[1].fill = gradients[0]
    #expect(try slideRoot(q.write().data).descendants("tileRect").isEmpty)
}
@Test func effectEditsKeepUnmodeledPartsAndReportTheirRemoval() throws {
    var first = shape(), second = shape(); first.effects = allEffects(); second.effects = .init(shadow: .init())
    let p = try edited(document([first, second, shape()])) { root in
        let lists = root.descendants("effectLst")
        try #require(lists[0].child("outerShdw")).set("kx", "60000")
        insert(try MarkupNode.fragment("<a:prstShdw prst=\"shdw1\"><a:srgbClr val=\"000000\"/></a:prstShdw>"), after: "outerShdw", in: lists[0])
        let parent = try #require(shapeNodes(root).last?.child("spPr"))
        insert(try MarkupNode.fragment("<a:effectDag><a:blur rad=\"12700\"/></a:effectDag>"), after: "prstGeom", in: parent)
    }
    let before = p.slides[0].elements.map(\.effects)
    #expect(before[0]?.hasUnmodeledEffects == true && before[1]?.hasUnmodeledEffects == false && before[2]?.hasUnmodeledEffects == true)
    var q = p; q.slides[0].elements[0].effects?.glow?.radius = 12; q.slides[0].elements[0].effects?.shadow?.distance = 9; q.slides[0].elements[0].effects?.softEdgeRadius = nil
    try expectRoundTrip(q)
    let list = try #require(slideRoot(q.write().data).descendants("effectLst").first)
    #expect(list.child("outerShdw")?.attr("kx") == "60000" && list.child("prstShdw") != nil && list.child("softEdge") == nil && list.child("outerShdw")?.attr("dist") == "114300")
    for (index, name) in [(0, "prstShdw"), (2, "effectDag")] {
        for effects in [nil, Effects.none, .init(glow: .init(color: .blue, radius: 1))] {
            q = p; q.slides[0].elements[index].effects = effects
            let lost = try losses(q)
            #expect(lost.map(\.location.sourceElement) == [name] && lost.allSatisfy { $0.feature == "PNT-009" && $0.location.elementID == p.slides[0].elements[index].id })
            #expect(try content(Presentation(data: q.write(options: .init(losses: .allow(["PNT-009"]))).data)) == content(q))
        }
    }
    // 型で表せない効果を、値だけ写して保存したことにはしない。
    q = p; q.slides[0].elements[1].effects = before[0]; #expect(throws: SlideError.self) { try q.write(options: .init(losses: .report)) }
    q = p; q.slides[0].elements[2].effects?.blurRadius = 3; #expect(throws: SlideError.self) { try q.write(options: .init(losses: .report)) }
    // 影のない要素から外すときは、損失にならない。
    q = p; q.slides[0].elements[1].effects = nil; #expect(try q.write().warnings.isEmpty && slideRoot(q.write().data).descendants("effectLst").count == 1)
}

// MARK: 画像

@Test func pictureEditsKeepTheOriginalBytesAndProcessingData() throws {
    let element = Element(content: .image(try picture()), frame: frame)
    let p = try edited(document([element])) { root in
        let blip = try #require(root.descendants("blip").first)
        let id = try #require(blip.rel("embed"))
        blip.content = [.node(try MarkupNode.fragment("<a:clrChange><a:clrFrom><a:srgbClr val=\"FFFFFF\"/></a:clrFrom><a:clrTo><a:srgbClr val=\"000000\"/></a:clrTo></a:clrChange>")),
                        .node(try MarkupNode.fragment("<a:extLst><a:ext uri=\"urn:fictional:processing\"><u:processed xmlns:u=\"urn:fictional:processing\" r:embed=\"\(id)\"/></a:ext></a:extLst>"))]
    }
    var q = p
    try q.slides[0].elements[0].editImage { $0.crop = .init(top: 0, left: 0.1, bottom: 0, right: 0.2); $0.mask = .ellipse; $0.adjustments = .init(opacity: 0.5, contrast: 0.3) }
    try expectRoundTrip(q)
    let output = try q.write(), blip = try #require(slideRoot(output.data).descendants("blip").first)
    #expect(blip.child("clrChange") != nil && !blip.descendants("processed", ns: "urn:fictional:processing").isEmpty)
    #expect(try parts(output.data).filter { $0.key.hasPrefix("ppt/media/") } == parts(p.write().data).filter { $0.key.hasPrefix("ppt/media/") })
    q = p; q.slides[0].elements[0].content = .image(try picture())
    #expect(try losses(q).map(\.feature) == ["IMG-005"])
    #expect(try slideRoot(q.write(options: .init(losses: .report)).data).descendants("extLst").isEmpty)
}
@Test func vectorImagesKeepTheirFallbackAndEqualImagesShareOnePart() throws {
    let vector = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"8\" height=\"8\"/>".utf8), svg = try Image(svg: vector, fallback: fixture("fixture.png"))
    var filled = shape(); filled.fill = .image(.init(svg))
    let data = try document([.init(content: .image(svg), frame: frame), .init(content: .image(try picture()), frame: frame), filled]).write().data
    let media = try parts(data).filter { $0.key.hasPrefix("ppt/media/") }
    let bytes = try fixture("fixture.png")
    #expect(media.count == 2 && Set(media.values) == [vector, bytes])
    #expect(try slideRoot(data).descendants("svgBlip", ns: "http://schemas.microsoft.com/office/drawing/2016/SVG/main").count == 2)
    var p = try Presentation(data: data)
    #expect(try p.write().data == data)
    // SVGだけの差し替えと、画像への差し替え。
    p.slides[0].elements[1].content = .image(svg); p.slides[0].elements[0].content = .image(try picture())
    let output = try p.write()
    let counts = try shapeNodes(slideRoot(output.data)).map { $0.descendants("svgBlip", ns: "http://schemas.microsoft.com/office/drawing/2016/SVG/main").count }
    #expect(output.warnings.isEmpty && counts == [0, 1, 1])
}

// MARK: 自由曲線

@Test func pathsReadBackAndFractionsKeepTheirShape() throws {
    var line = ShapePath(size: .init(width: 1, height: 1)); line.move(to: .init(x: 0, y: 0.5)); line.addLine(to: .init(x: 1, y: 0.25)); line.addArc(radiusX: 0.5, radiusY: 0.125, startAngle: 10, sweepAngle: -20)
    let node = try #require(slideRoot(document([shape(.init(line))]).write().data).descendants("path").first)
    #expect(node.attr("w") == "12700" && node.child("moveTo")?.child("pt")?.attr("y") == "6350" && node.child("lnTo")?.child("pt")?.attr("y") == "3175" && node.child("arcTo")?.attr("hR") == "1588")
    #expect(node.child("arcTo")?.attr("swAng") == "-1200000")
    // ほかの定義を残して形だけを変える。型で表せない形は、置き換えだけできる。
    let p = try edited(document([shape(.init(path())), shape(.init(path())), shape()])) { root in
        let nodes = root.descendants("custGeom")
        try #require(nodes[0].child("cxnLst")).content.append(.node(try MarkupNode.fragment("<a:cxn ang=\"0\"><a:pos x=\"l\" y=\"t\"/></a:cxn>")))
        try #require(nodes[1].descendants("path").first).set("fill", "none")
    }
    var q = p; var changed = path(); changed.move(to: .init(x: 5, y: 5)); changed.addLine(to: .init(x: 9, y: 9))
    q.slides[0].elements[0].content = .shape(.init(.init(changed)))
    try expectRoundTrip(q); #expect(try !slideRoot(q.write().data).descendants("cxn").isEmpty)
    guard case .shape(let source) = p.slides[0].elements[1].content else { return }
    q = p; q.slides[0].elements[2].content = .shape(source); #expect(throws: SlideError.self) { try q.write() }
    for geometry in [ShapeGeometry.init(changed), "star5"] {
        q = p; q.slides[0].elements[1].content = .shape(.init(geometry)); try expectRoundTrip(q)
        #expect(try shapeNodes(slideRoot(q.write().data))[1].child("spPr")?.children.filter { $0.name.hasSuffix("Geom") }.count == 1)
    }
}

// MARK: 拒否

@Test func invalidAppearanceValuesAreRefused() throws {
    let image = try picture(), stops: [GradientFill.Stop] = [.init(0, .white), .init(1, .black)]
    func effects(_ change: (inout Effects) -> Void) -> (inout Element) throws -> Void { var value = allEffects(); change(&value); return { $0.effects = value } }
    func curve(_ change: (inout ShapePath) -> Void, size: Size = .init(width: 10, height: 10)) -> (inout Element) throws -> Void { var value = ShapePath(size: size); change(&value); return { $0.content = .shape(.init(.init(value))) } }
    func pictureFill(_ change: (inout ImageFill) -> Void) -> (inout Element) throws -> Void { var value = ImageFill(image); change(&value); return { $0.fill = .image(value) } }
    func content(_ change: (inout Image) -> Void) -> (inout Element) throws -> Void { var value = image; change(&value); return { $0.content = .image(value) } }
    let start = Point(x: 0, y: 0)
    let changes: [(String, (inout Element) throws -> Void)] = [
        ("one stop", { $0.fill = .gradient(.init(stops: [stops[0]])) }), ("stop position", { $0.fill = .gradient(.init(stops: [stops[0], .init(1.01, .black)])) }), ("negative stop", { $0.fill = .gradient(.init(stops: [.init(-0.01, .black), stops[1]])) }),
        ("angle", { $0.fill = .gradient(.init(from: .white, to: .black, angle: 360)) }), ("negative angle", { $0.fill = .gradient(.init(from: .white, to: .black, angle: -1)) }), ("focus", { $0.fill = .gradient(.init(kind: .path(.circle, focus: .init(1.5)), stops: stops)) }),
        ("stop color", { $0.fill = .gradient(.init(from: .rgb("zz"), to: .black)) }), ("pattern", { $0.fill = .pattern(.init(.init(rawValue: "zigzag"), foreground: .white, background: .black)) }),
        ("image line", { $0.stroke = .init(fill: .image(.init(image))) }), ("image fill mask", pictureFill { $0.image.mask = .ellipse }), ("tile scale", pictureFill { $0.mode = .tile(scaleX: 0, scaleY: 1, offset: start) }),
        ("tile offset", pictureFill { $0.mode = .tile(scaleX: 1, scaleY: 1, offset: .init(x: .nan, y: 0)) }), ("stretch", pictureFill { $0.mode = .stretch(.init(.infinity)) }), ("image fill crop", pictureFill { $0.image.crop.left = 1 }),
        ("shadow blur", effects { $0.shadow?.blurRadius = -1 }), ("shadow angle", effects { $0.shadow?.angle = 361 }), ("shadow scale", effects { $0.shadow?.scaleX = .nan }), ("inner distance", effects { $0.innerShadow?.distance = -1 }), ("glow", effects { $0.glow?.radius = .infinity }),
        ("reflection", effects { $0.reflection?.opacity = 1.1 }), ("reflection length", effects { $0.reflection?.length = -0.1 }), ("soft edge", effects { $0.softEdgeRadius = -1 }), ("blur", effects { $0.blurRadius = .nan }),
        ("crop", content { $0.crop = .init(top: 0, left: 0.5, bottom: 0, right: 0.5) }), ("vertical crop", content { $0.crop = .init(top: 0.7, left: 0, bottom: 0.4, right: 0) }), ("crop nan", content { $0.crop.left = -.infinity }),
        ("opacity", content { $0.adjustments.opacity = 1.5 }), ("brightness", content { $0.adjustments.brightness = -1.5 }), ("contrast", content { $0.adjustments.contrast = 2 }), ("duotone", content { $0.adjustments.duotone = [.black] }), ("mask", content { $0.mask = .inherited }),
        ("empty path", curve { _ in }), ("path start", curve { $0.addLine(to: start) }), ("path number", curve { $0.move(to: .init(x: .nan, y: 0)) }), ("path size", curve({ $0.move(to: start) }, size: .init(width: 0, height: 0))), ("negative path size", curve({ $0.move(to: start) }, size: .init(width: -1, height: 5))),
        ("arc radius", curve { $0.move(to: start); $0.addArc(radiusX: -1, radiusY: 1, startAngle: 0, sweepAngle: 90) }), ("arc sweep", curve { $0.move(to: start); $0.addArc(radiusX: 1, radiusY: 1, startAngle: 0, sweepAngle: 361) }), ("path range", curve { $0.move(to: .init(x: 1e12, y: 0)) }),
        ("table effects", { $0 = .init(content: .table(.init(columnWidths: [10], rowHeights: [10], rows: [[.init()]])), frame: frame); $0.effects = .init() }),
        ("external image", content { $0 = Image(asset: .init(link: URL(string: "https://example.com/a.png")!, contentType: "image/png")) }), ("image type", content { $0 = Image(asset: .init(data: Data([1]), contentType: "image/unknown")) })
    ]
    let base = try saved(document([shape()]))
    for (name, change) in changes {
        var element = shape(); try change(&element)
        #expect(throws: SlideError.self, "新規: \(name)") { try document([element]).write(options: .init(losses: .report)) }
        var p = base; try change(&p.slides[0].elements[0])
        if name == "table effects" { p.slides[0].elements.append(p.slides[0].elements.removeFirst()) }
        #expect(throws: SlideError.self, "既存: \(name)") { try p.write(options: .init(losses: .report)) }
    }
}
@Test func invalidPictureValuesAreRefusedInExistingPictures() throws {
    let base = try saved(document([.init(content: .image(try picture()), frame: frame)]))
    let changes: [(String, (inout Image) -> Void)] = [("mask", { $0.mask = .inherited }), ("unknown mask", { $0.mask = "zigzag" }), ("crop", { $0.crop.left = 1 }), ("opacity", { $0.adjustments.opacity = 2 }), ("duotone", { $0.adjustments.duotone = [] })]
    for (name, change) in changes {
        var p = base; try p.slides[0].elements[0].editImage(change)
        #expect(throws: SlideError.self, "\(name)") { try p.write(options: .init(losses: .report)) }
    }
}
@Test(arguments: ["python-pptx.pptx", "strict.pptx"])
func newStructuresCanBeAddedToTransitionalAndStrictSlides(_ name: String) throws {
    var p = try Presentation(data: fixture(name)); let count = p.slides[0].elements.count
    let left = p.slides[0].addShape(.init(path()), frame: frame), right = p.slides[0].addShape(.ellipse, frame: .init(x: 300, y: 200, width: 60, height: 40))
    var image = try Image(svg: Data("<svg xmlns=\"http://www.w3.org/2000/svg\"/>".utf8), fallback: fixture("fixture.png")); image.mask = .ellipse; image.crop.left = 0.25
    p.slides[0].addImage(image, frame: frame)
    var table = Table(columnWidths: [50, 50], rowHeights: [20, 20], rows: [[.init("A"), .init()], [.init("B"), .init("C")]]); try table.merge(.init(rows: 0..<1, columns: 0..<2)); p.slides[0].addTable(table, frame: .init(x: 0, y: 0, width: 100, height: 40))
    try p.slides[0].addConnector(from: .point(.init(x: 5, y: 5)), to: .edge(.left, of: right)); #expect(!left.isEmpty)
    let result = try p.write(), q = try Presentation(data: result.data)
    #expect(result.warnings.isEmpty && q.slides[0].elements.count == count + 5)
    #expect(try content(q).first?.elements.dropLast() == content(p).first?.elements.dropLast())
    guard case .connector(let line) = q.slides[0].elements[count + 4].content else { Issue.record("接続線ではありません"); return }
    #expect(line.end == .site(2, of: q.slides[0].elements[count + 1].id) && line.start == .point(.init(x: 5, y: 5)))
    #expect(try q.write().data == result.data)
}
@Test func scaledShadowsDropTheHiddenAlignment() throws {
    var element = shape(); element.effects = .init(shadow: .init())
    let p = try edited(document([element])) { try #require($0.descendants("outerShdw").first).set("algn", "tl") }
    #expect(p.slides[0].elements[0].effects?.hasUnmodeledEffects == false)
    var q = p; q.slides[0].elements[0].effects?.shadow?.distance = 8; #expect(try slideRoot(q.write().data).descendants("outerShdw").first?.attr("algn") == "tl")
    q.slides[0].elements[0].effects?.shadow?.scaleX = 1.5; try expectRoundTrip(q)
}
