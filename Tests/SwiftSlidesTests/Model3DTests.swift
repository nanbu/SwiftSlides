import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 60, width: 240, height: 180)
private let namespace = "http://schemas.microsoft.com/office/drawing/2017/model3d"
/// 頂点の範囲だけを持つ、架空の箱のGLB。
private func box(_ low: [Double], _ high: [Double], node: [String: Any] = [:], change: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
    var binary = Data(); let corners = (0..<8).map { i in (0..<3).map { i >> $0 & 1 == 0 ? low[$0] : high[$0] } }
    for value in [corners[0], corners[1], corners[3], corners[7]].joined() { withUnsafeBytes(of: Float(value).bitPattern.littleEndian) { binary.append(contentsOf: $0) } }
    var root: [String: Any] = ["asset": ["version": "2.0"], "scene": 0, "scenes": [["nodes": [0]]], "nodes": [node.merging(["mesh": 0]) { a, _ in a }],
        "meshes": [["primitives": [["attributes": ["POSITION": 0]]]]], "buffers": [["byteLength": binary.count]], "bufferViews": [["buffer": 0, "byteLength": binary.count]],
        "accessors": [["bufferView": 0, "componentType": 5126, "count": 4, "type": "VEC3", "min": low, "max": high]]]
    change(&root)
    var json = try JSONSerialization.data(withJSONObject: root, options: .sortedKeys); while json.count % 4 != 0 { json.append(0x20) }
    func word(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
    return word(0x46546c67) + word(2) + word(28 + json.count + binary.count) + word(json.count) + word(0x4e4f534a) + json + word(binary.count) + word(0x004e4942) + binary
}
private let otherPoster = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mNwcHAAAAGEAMG9oro4AAAAAElFTkSuQmCC")!
private func cube() throws -> Data { try box([-1, -1, -1], [1, 1, 1]) }
private func model(_ data: Data, rotation: Scene3D.Rotation = .init()) throws -> Model3D { .init(.init(data: data, contentType: "model/gltf-binary"), poster: try Image(data: fixture("fixture.png")), rotation: rotation) }
private func deck(_ value: Model3D) -> Presentation { var slide = Slide(); slide.addModel3D(value, frame: frame, alternativeText: "架空の箱"); return .init(slides: [slide]) }
private func node(_ data: Data) throws -> MarkupNode { try #require(slideRoot(data).descendants("model3d", ns: namespace).first) }
private func number(_ data: Data, _ path: [String], _ key: String) throws -> Double {
    var value = try node(data); for name in path { value = try #require(value.child(name, ns: namespace)) }
    return try #require(value.attr(key).flatMap(Double.init))
}
private func edit(_ p: inout Presentation, _ change: (inout Model3D) -> Void) throws {
    guard case .model3D(var value) = p.slides[0].elements[0].content else { throw SlideError.invalidModel("3Dモデルではありません") }
    change(&value); p.slides[0].elements[0].content = .model3D(value)
}

@Test func modelsAreCreatedWithTheirView() throws {
    let value = try model(cube(), rotation: .init(x: 20, y: -30, z: 5)); var p = deck(value); p.slides[0].elements[0].link = .external("https://example.com")
    let result = try p.write(), q = try Presentation(data: result.data), element = q.slides[0].elements[0]
    guard case .model3D(let read) = element.content else { Issue.record("3Dモデルとして読めません"); return }
    #expect(result.warnings.isEmpty && element.frame == frame && element.alternativeText == "架空の箱" && element.link == .external("https://example.com") && read.rotation == value.rotation)
    #expect(try q.asset(at: #require(read.asset.partPath)) == cube()); #expect(try q.asset(at: #require(read.poster.asset.partPath)) == fixture("fixture.png")); #expect(try q.write().data == result.data)
    // 表示できないアプリに見せる画像も、同じ番号・名前・位置を持つ。
    let picture = try #require(slideRoot(result.data).descendants("pic").first), shape = try #require(slideRoot(result.data).descendants("graphicFrame").first)
    let names = [picture.child("nvPicPr"), shape.child("nvGraphicFramePr")].map { $0?.child("cNvPr") }
    #expect(names[0] != nil && names[0]?.attributes == names[1]?.attributes && names[0]?.child("hlinkClick")?.attributes == names[1]?.child("hlinkClick")?.attributes && picture.child("spPr")?.child("xfrm")?.child("off")?.attributes == shape.child("xfrm")?.child("off")?.attributes)
    #expect(String(decoding: try #require(parts(result.data)["[Content_Types].xml"]), as: UTF8.self).contains("model/gltf.binary"))
}
@Test func viewsFollowTheSizeOfTheModel() throws {
    // PowerPointが保存した値として第三者が公開しているもの（一辺2の立方体、240×180ptの枠）と同じ値になる。
    let data = try deck(model(cube())).write().data
    #expect(try abs(number(data, ["objViewport"], "viewportSz") - 3_338_805) <= 1); #expect(try abs(number(data, ["camera", "pos"], "z") - 81_469_204) <= 1); #expect(try number(data, ["trans", "meterPerModelUnit"], "n") == 500_000)
    // 節の移動と拡大を含めた中心を、原点へ移す。
    let moved = try deck(model(box([0, 0, 0], [1, 1, 1], node: ["translation": [10, 0, 0], "scale": [2, 4, 1]]))).write().data
    #expect(try number(moved, ["trans", "preTrans"], "dx") == -99_000_000); #expect(try number(moved, ["trans", "preTrans"], "dy") == -18_000_000); #expect(try number(moved, ["trans", "preTrans"], "dz") == -4_500_000)
    #expect(try number(moved, ["trans", "meterPerModelUnit"], "n") == 250_000)
    // 親子の行列、minとmaxのない頂点、大きなモデル。
    let nested = try deck(model(box([0, 0, 0], [1, 1, 1]) { root in
        root["nodes"] = [["children": [1], "translation": [5, 0, 0]], ["mesh": 0, "rotation": [0, 0, 0.5.squareRoot(), 0.5.squareRoot()]]]
        root["accessors"] = [["bufferView": 0, "componentType": 5126, "count": 4, "type": "VEC3"]]
    })).write().data
    #expect(try number(nested, ["trans", "preTrans"], "dx") == -162_000_000); #expect(try number(nested, ["trans", "preTrans"], "dy") == -18_000_000)
    let large = try deck(model(box([0, 0, 0], [3e6, 3e6, 3e6]))).write().data
    #expect(try abs(number(large, ["trans", "meterPerModelUnit"], "n") / number(large, ["trans", "meterPerModelUnit"], "d") * 3e6 - 1) < 1e-4)
}
@Test func modelEditsKeepWhatIsNotModeled() throws {
    let base = try deck(model(box([-1, -0.5, -0.25], [1, 0.5, 0.25]))).write().data
    let source = try rewritten(base) { files in
        let path = "ppt/slides/slide1.xml", text = String(decoding: files[path]!, as: UTF8.self)
        files[path] = Data(text.replacingOccurrences(of: "<am3d:postTrans dx=\"0\"", with: "<am3d:postTrans dx=\"7\"").replacingOccurrences(of: "<am3d:raster ", with: "<am3d:raster u:k=\"架空\" xmlns:u=\"urn:fictional\" ").utf8)
    }
    let before = try number(source, ["objViewport"], "viewportSz"); #expect(try Presentation(data: source).write().data == source)
    var p = try Presentation(data: source); p.slides[0].elements[0].frame = .init(x: 10, y: 20, width: 480, height: 360); p.slides[0].elements[0].name = "箱"
    var data = try p.write().data; #expect(try abs(number(data, ["objViewport"], "viewportSz") - before * 2) <= 2)
    #expect(try node(data).child("spPr", ns: namespace)?.child("xfrm")?.child("ext")?.attr("cx") == "6096000"); #expect(try number(data, ["trans", "postTrans"], "dx") == 7); #expect(try node(data).xml.contains("urn:fictional"))
    let picture = try #require(slideRoot(data).descendants("pic").first); #expect(picture.child("nvPicPr")?.child("cNvPr")?.attr("name") == "箱" && picture.child("spPr")?.child("xfrm")?.child("ext")?.attr("cx") == "6096000")
    #expect(try parts(data).filter { $0.key != "ppt/slides/slide1.xml" } == parts(source).filter { $0.key != "ppt/slides/slide1.xml" })
    // 横長の箱を立てると、枠に収まるように小さく見せる。画像は両方を差し替える。
    let other = try Image(data: otherPoster); p = try Presentation(data: source); try edit(&p) { $0.rotation.z = 90; $0.poster = other }
    let result = try p.write(options: .init(losses: .report)); data = result.data
    #expect(try number(data, ["objViewport"], "viewportSz") == (before * 0.75).rounded()); #expect(try number(data, ["trans", "rot"], "az") == 5_400_000); #expect(result.warnings.map(\.code) == [.orphanedParts])
    #expect(try node(data).child("raster", ns: namespace)?.child("blip", ns: namespace)?.rel("embed") == slideRoot(data).descendants("blip").first?.rel("embed"))
    guard case .model3D(let read) = try Presentation(data: data).slides[0].elements[0].content else { Issue.record("3Dモデルとして読めません"); return }
    #expect(read.rotation.z == 90); #expect(try Presentation(data: data).asset(at: #require(read.poster.asset.partPath)) == otherPoster)
    // 別のスライドへの複製は、同じ資源を指す。削除もできる。
    p = try Presentation(data: source); p.slides.append(Slide(elements: p.slides[0].elements)); let copied = try saved(p)
    guard case .model3D(let first) = copied.slides[0].elements[0].content, case .model3D(let second) = copied.slides[1].elements[0].content else { Issue.record("3Dモデルとして読めません"); return }
    #expect(first == second)
    p = try Presentation(data: source); try p.slides[0].removeElement(id: p.slides[0].elements[0].id); #expect(try saved(p).slides[0].elements.isEmpty)
}
@Test func impossibleModelsAreRefused() throws {
    let cases: [(String, () throws -> Model3D)] = [
        ("種類", { try Model3D(.init(data: cube(), contentType: "video/mp4"), poster: Image(data: fixture("fixture.png"))) }), ("回転", { try model(cube(), rotation: .init(x: 360)) }), ("非数", { try model(cube(), rotation: .init(y: .nan)) }),
        ("GLBでない形", { try model(JSONSerialization.data(withJSONObject: ["asset": ["version": "2.0"], "scenes": [["nodes": [0]]], "nodes": [["mesh": 0]], "meshes": [["primitives": [["attributes": ["POSITION": 0]]]]],
            "accessors": [["componentType": 5126, "count": 1, "type": "VEC3", "min": [0, 0, 0], "max": [1, 1, 1]]]] as [String: Any])) }),
        ("頂点の型", { try model(box([0, 0, 0], [1, 1, 1]) { $0["accessors"] = [["bufferView": 0, "componentType": 5126, "count": 12, "type": "SCALAR"]] }) }), ("小さすぎる形", { try model(box([0, 0, 0], [1e-20, 1e-20, 1e-20])) }),
        ("GLBでない", { try model(Data("{\"asset\":{\"version\":\"2.0\"}}".utf8)) }), ("形がない", { try model(box([0, 0, 0], [0, 0, 0])) }), ("節がない", { try model(box([0, 0, 0], [1, 1, 1]) { $0["scenes"] = [[String: Any]()] }) }),
        ("外部のバッファ", { try model(box([0, 0, 0], [1, 1, 1]) { $0["buffers"] = [["byteLength": 48], ["byteLength": 4, "uri": "other.bin"]] }) }), ("遠い位置", { try model(box([1e9, 0, 0], [1e9 + 128, 1, 1])) }),
        ("外部の資源", { try Model3D(.init(link: #require(URL(string: "https://example.com/a.glb")), contentType: "model/gltf-binary"), poster: Image(data: fixture("fixture.png"))) }),
        ("画像の切り抜き", { var value = try model(cube()); value.poster.crop.left = 0.1; return value }), ("画像の形", { var value = try model(cube()); value.poster.mask = .ellipse; return value })
    ]
    for (name, make) in cases { let p = try deck(make()); #expect(throws: SlideError.self, "\(name)") { try p.write(options: .init(losses: .report)) } }
    let changes: [(String, (inout Element) -> Void)] = [("塗り", { $0.fill = .solid(.rgb("112233")) }), ("回転", { $0.rotation = 10 }), ("反転", { $0.isFlippedHorizontally = true }), ("枠", { $0.frame?.width = 0 }), ("大きすぎる枠", { $0.frame?.width = 2e5; $0.frame?.height = 2e5 }), ("立体", { $0.scene3D = .init() })]
    for (name, change) in changes {
        var made = try deck(model(cube())); change(&made.slides[0].elements[0]); #expect(throws: SlideError.self, "新規: \(name)") { try made.write(options: .init(losses: .report)) }
        var edited = try saved(deck(model(cube()))); change(&edited.slides[0].elements[0]); #expect(throws: SlideError.self, "既存: \(name)") { try edited.write(options: .init(losses: .report)) }
    }
    var p = try saved(deck(model(cube()))); try edit(&p) { $0.rotation.x = 400 }; #expect(throws: SlideError.self) { try p.write() }
    p = try saved(deck(model(cube()))); let other = try model(box([0, 0, 0], [1, 2, 3])); p.slides[0].elements[0].content = .model3D(other); #expect(throws: SlideError.self) { try p.write() }
}
/// 複製と取り込みは、形と代わりの画像を運ぶ。アニメーションの対象にはできるが、コメントは固定できない。
@Test func modelsTravelWithTheirSlide() throws {
    let source = try saved(deck(model(cube(), rotation: .init(x: 20)))); var twice = source
    try CodecSet([.pptx]).duplicateSlide(id: source.slides[0].id, in: &twice); let copied = try twice.write().data
    #expect(try parts(copied).keys.filter { $0.hasSuffix(".glb") }.count == 1)
    var other = try saved(Presentation(slides: [Slide()])); try CodecSet([.pptx]).importSlide(id: source.slides[0].id, from: source, into: &other)
    for data in [copied, try other.write().data] {
        let q = try Presentation(data: data); guard case .model3D(let read) = q.slides[1].elements[0].content else { Issue.record("3Dモデルとして読めません"); continue }
        #expect(read.rotation.x == 20); #expect(try q.asset(at: #require(read.asset.partPath)) == cube()); #expect(try q.asset(at: #require(read.poster.asset.partPath)) == fixture("fixture.png")); #expect(try q.write().data == data)
    }
    var p = source; p.slides[0].addAnimation(.entrance(.fade), to: p.slides[0].elements[0].id); let animated = try saved(p); #expect(animated.slides[0].animations.first?.target == .element(animated.slides[0].elements[0].id))
    p = source; p.slides[0].addComment("確認", author: "佐藤", created: .init(timeIntervalSince1970: 1_750_000_000), on: .element(p.slides[0].elements[0].id)); #expect(throws: SlideError.self) { try p.write() }
}
