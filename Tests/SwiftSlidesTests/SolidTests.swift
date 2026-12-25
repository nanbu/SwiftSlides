import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 60, width: 200, height: 80)
private func shape(_ change: (inout Element) -> Void) -> Element { var e = Element(id: "a", content: .shape(.init(text: .init("本文"))), frame: frame); change(&e); return e }
private func solid(_ change: (inout Shape3D) -> Void = { _ in }) -> Shape3D { var value = Shape3D(topBevel: .init(.softRound, width: 8, height: 4.5), bottomBevel: .init(.angle), depth: 20, material: .metal); change(&value); return value }
private func scene(_ change: (inout Scene3D) -> Void = { _ in }) -> Scene3D { var value = Scene3D(camera: .perspectiveFront, rotation: .init(x: 10, y: 359.5, z: 0), lightRig: .soft); change(&value); return value }

@Test func solidsLinksAndDecorationRoundTrip() throws {
    var first = Slide(), second = Slide(); let picture = try Image(data: fixture("fixture.png"))
    first.elements = [shape { $0.shape3D = solid { $0.depthColor = .theme(.accent2); $0.contourWidth = 1.5; $0.contourColor = .rgb("112233") }; $0.scene3D = scene { $0.fieldOfView = 60 } },
        shape { $0 = Element(id: "b", content: .image(picture), frame: frame); $0.shape3D = Shape3D(material: .clear); $0.scene3D = .init(camera: .isometricTopUp, lightRig: .balanced); $0.isDecorative = true },
        shape { $0 = Element(id: "c", content: .group(.init(children: [shape { $0 = Element(id: "d", content: .shape(.init(.ellipse)), frame: frame); $0.link = .external("https://example.com/?a=1&b=2") }], childFrame: frame)), frame: frame); $0.scene3D = scene(); $0.link = .slide(second.id) },
        shape { $0 = Element(id: "e", content: .shape(.init()), frame: frame); $0.scene3D = scene { $0.rotation = nil } }]
    second.addText("戻る", frame: frame); second.elements[0].link = .slide(first.id); second.elements[0].isDecorative = true
    let p = Presentation(slides: [first, second]), result = try p.write(), q = try Presentation(data: result.data)
    #expect(result.warnings.isEmpty)
    for (a, b) in zip(p.slides[0].elements, q.slides[0].elements) { #expect(a.shape3D == b.shape3D && a.scene3D == b.scene3D && a.isDecorative == b.isDecorative) }
    #expect(q.slides[0].elements[2].link == .slide("ppt/slides/slide2.xml") && q.slides[0].elements[2].children[0].link == .external("https://example.com/?a=1&b=2"))
    #expect(q.slides[1].elements[0].link == .slide("ppt/slides/slide1.xml") && q.slides[1].elements[0].isDecorative)
    #expect(try q.write().data == result.data)
    // すべて取り除く。
    var cleared = q
    for i in cleared.slides[0].elements.indices { cleared.slides[0].elements[i].shape3D = nil; cleared.slides[0].elements[i].scene3D = nil; cleared.slides[0].elements[i].link = nil; cleared.slides[0].elements[i].isDecorative = false }
    let data = try cleared.write().data, xml = try slideRoot(data).xml
    #expect(!xml.contains("scene3d") && !xml.contains("sp3d") && !xml.contains("decorative") && xml.components(separatedBy: "hlinkClick").count == 3)
}
@Test func solidsGetACameraAndLight() throws {
    var p = Presentation(slides: [Slide(elements: [shape { $0.shape3D = Shape3D(topBevel: .init()) }])])
    p = try saved(p); #expect(p.slides[0].elements[0].scene3D == Scene3D() && p.slides[0].elements[0].shape3D == Shape3D(topBevel: .init()))
    p.slides[0].elements[0].scene3D = nil; #expect(try saved(p).slides[0].elements[0].scene3D == Scene3D())
    p.slides[0].elements[0].shape3D = nil; #expect(try saved(p).slides[0].elements[0].scene3D == nil)
}
@Test(arguments: ["math-3d.pptx", "math-3d-strict.pptx"]) func solidEditsKeepWhatIsNotModeled(_ name: String) throws {
    let source = try Presentation(data: fixture(name)), index = try #require(source.slides[0].elements.firstIndex { $0.shape3D != nil })
    let before = try shapeNodes(slideRoot(fixture(name)))[index].child("spPr")
    var p = source; p.slides[0].elements[index].shape3D?.depth = 33; p.slides[0].elements[index].shape3D?.topBevel?.preset = .slope; p.slides[0].elements[index].scene3D?.camera = .front; p.slides[0].elements[index].scene3D?.lightRig = .balanced
    let result = try p.write(), after = try shapeNodes(slideRoot(result.data))[index].child("spPr"), q = try Presentation(data: result.data)
    #expect(q.slides[0].elements[index].shape3D == p.slides[0].elements[index].shape3D && q.slides[0].elements[index].scene3D == p.slides[0].elements[index].scene3D)
    let old = try #require(before?.child("scene3d")), new = try #require(after?.child("scene3d")), solid = try #require(before?.child("sp3d")), edited = try #require(after?.child("sp3d"))
    #expect(old.child("camera")?.attr("zoom") == new.child("camera")?.attr("zoom") && old.child("lightRig")?.attr("dir") == new.child("lightRig")?.attr("dir") && old.child("lightRig")?.child("rot")?.xml == new.child("lightRig")?.child("rot")?.xml)
    #expect(solid.attr("z") == edited.attr("z") && solid.child("contourClr")?.xml == edited.child("contourClr")?.xml && solid.child("bevelB")?.xml == edited.child("bevelB")?.xml)
    #expect(new.xml.contains("urn:fictional:future") == old.xml.contains("urn:fictional:future"))
    // 要素のリンクは、文字のリンクやほかの属性に触れない。
    p = source; p.slides[0].elements[index].link = .external("https://example.com"); p.slides[0].elements[index].isDecorative = true
    #expect(try saved(p).slides[0].elements[index].link == .external("https://example.com")); #expect(try shapeNodes(slideRoot(p.write().data))[index].child("spPr")?.xml == before?.xml)
}
@Test func linksOfElementsAreEdited() throws {
    let made = try Presentation(slides: [Slide(elements: [shape { $0.link = .external("https://example.com/a") }]), Slide()]).write().data
    var files = try parts(made), text = String(decoding: files["ppt/slides/slide1.xml"]!, as: UTF8.self)
    text = text.replacingOccurrences(of: "<a:hlinkClick ", with: "<a:hlinkClick tooltip=\"架空\" "); files["ppt/slides/slide1.xml"] = Data(text.utf8)
    var p = try Presentation(data: ZIPWriter.write(files, compress: true)); p.slides[0].elements[0].link = .slide(p.slides[1].id)
    let data = try p.write().data, click = try #require(slideRoot(data).descendants("hlinkClick").first)
    // 絶対パスでは、LibreOfficeが外部のURLとして読む。
    #expect(String(decoding: try #require(parts(data)["ppt/slides/_rels/slide1.xml.rels"]), as: UTF8.self).contains("Target=\"slide2.xml\""))
    #expect(click.attr("tooltip") == "架空" && click.attr("action") == "ppaction://hlinksldjump"); #expect(try Presentation(data: data).slides[0].elements[0].link == .slide("ppt/slides/slide2.xml"))
    p = try Presentation(data: data); p.slides[0].elements[0].link = .external("https://example.com/b")
    #expect(try slideRoot(p.write().data).descendants("hlinkClick").first?.attr("action") == nil); #expect(try saved(p).slides[0].elements[0].link == .external("https://example.com/b"))
}
@Test func impossibleSolidsAreRefused() throws {
    let table = Element(content: .table(.init(columnWidths: [200], rowHeights: [80], rows: [[.init("a")]])), frame: frame)
    let group = Element(content: .group(.init(children: [shape { _ in }], childFrame: frame)), frame: frame)
    let media = Element(content: .media(.init(video: .init(data: Data("架空".utf8), contentType: "video/mp4"), poster: try Image(data: fixture("fixture.png")))), frame: frame)
    func solidShape(_ change: @escaping (inout Shape3D) -> Void) -> (inout Element) -> Void { { $0.shape3D = solid(change) } }
    func sceneShape(_ change: @escaping (inout Scene3D) -> Void) -> (inout Element) -> Void { { $0.scene3D = scene(change) } }
    let changes: [(String, Element, (inout Element) -> Void)] = [
        ("厚み", shape { _ in }, solidShape { $0.depth = -1 }), ("輪郭", shape { _ in }, solidShape { $0.contourWidth = .nan }), ("面取り", shape { _ in }, solidShape { $0.topBevel = .init(.init(rawValue: "zig")) }), ("面取りの幅", shape { _ in }, solidShape { $0.bottomBevel?.width = -1 }),
        ("素材", shape { _ in }, solidShape { $0.material = .init(rawValue: "wood") }), ("色", shape { _ in }, solidShape { $0.depthColor = .rgb("zz") }), ("カメラ", shape { _ in }, sceneShape { $0.camera = .init(rawValue: "back") }), ("照明", shape { _ in }, sceneShape { $0.lightRig = .init(rawValue: "sun") }),
        ("回転", shape { _ in }, sceneShape { $0.rotation = .init(x: -10) }), ("一周", shape { _ in }, sceneShape { $0.rotation = .init(z: 360) }), ("一周の手前", shape { _ in }, sceneShape { $0.rotation = .init(z: 359.9999999) }), ("視野角", shape { _ in }, sceneShape { $0.fieldOfView = 181 }),
        ("表", table, { $0.shape3D = solid() }), ("表の向き", table, { $0.scene3D = scene() }), ("グループ", group, { $0.shape3D = solid() }), ("動画のリンク", media, { $0.link = .external("https://example.com") }), ("ないスライド", shape { _ in }, { $0.link = .slide("missing") })
    ]
    for (name, element, change) in changes {
        let base = Presentation(slides: [Slide(elements: [element])]); #expect(throws: Never.self) { try base.write() }
        var made = base; change(&made.slides[0].elements[0]); #expect(throws: SlideError.self, "新規: \(name)") { try made.write(options: .init(losses: .report)) }
        var edited = try saved(base); change(&edited.slides[0].elements[0]); #expect(throws: SlideError.self, "既存: \(name)") { try edited.write(options: .init(losses: .report)) }
    }
}
