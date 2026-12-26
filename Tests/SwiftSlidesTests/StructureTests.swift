import Foundation
import Testing
import SwiftSlides

private func shape(_ geometry: ShapeGeometry = .rectangle, _ frame: Rect, id: String = UUID().uuidString) -> Element { .init(id: id, content: .shape(.init(geometry)), frame: frame) }
private func ends(_ element: Element) throws -> (Point, Point) {
    let f = try #require(element.frame), center = Point(x: f.x + f.width / 2, y: f.y + f.height / 2), angle = element.rotation * .pi / 180
    func corner(_ x: Double, _ y: Double) -> Point {
        let dx = (element.isFlippedHorizontally ? -x : x) * f.width / 2, dy = (element.isFlippedVertically ? -y : y) * f.height / 2
        return .init(x: center.x + dx * cos(angle) - dy * sin(angle), y: center.y + dx * sin(angle) + dy * cos(angle))
    }
    return (corner(-1, -1), corner(1, 1))
}
private func isNear(_ a: Point, _ x: Double, _ y: Double) -> Bool { hypot(a.x - x, a.y - y) < 0.001 }
private func connection(_ root: MarkupNode, _ name: String) -> [String?] { let node = root.descendants(name).first; return [node?.attr("id"), node?.attr("idx")] }

// MARK: 接続線

@Test func connectorsFollowTheShapesTheyJoin() throws {
    var slide = Slide(elements: [shape(.rectangle, .init(x: 0, y: 0, width: 100, height: 40), id: "a"), shape(.ellipse, .init(x: 200, y: 100, width: 60, height: 60), id: "b")])
    let cases: [(Connector.Edge, Connector.Edge, Point, Point, Int, Int, String, Double)] = [
        (.right, .left, .init(x: 100, y: 20), .init(x: 200, y: 130), 3, 2, "bentConnector3", 0), (.bottom, .top, .init(x: 50, y: 40), .init(x: 230, y: 100), 2, 0, "bentConnector3", 90),
        (.right, .top, .init(x: 100, y: 20), .init(x: 230, y: 100), 3, 0, "bentConnector2", 0), (.bottom, .left, .init(x: 50, y: 40), .init(x: 200, y: 130), 2, 2, "bentConnector2", 90),
        (.left, .right, .init(x: 0, y: 20), .init(x: 260, y: 130), 1, 6, "bentConnector3", 0), (.top, .bottom, .init(x: 50, y: 0), .init(x: 230, y: 160), 0, 4, "bentConnector3", 90)
    ]
    for (from, to, start, end, first, last, preset, rotation) in cases {
        var s = slide; let id = try s.addConnector(from: .edge(from, of: "a"), to: .edge(to, of: "b"), stroke: .init(color: .blue, width: 2))
        let line = try #require(s.elements.last), points = try ends(line)
        #expect(line.id == id && isNear(points.0, start.x, start.y) && isNear(points.1, end.x, end.y), "\(from) \(to) \(points)")
        #expect(line.rotation == rotation)
        let result = try Presentation(slides: [s]).write(), root = try slideRoot(result.data)
        #expect(result.warnings.isEmpty && connection(root, "stCxn") == [root.descendants("cNvPr")[1].attr("id"), String(first)] && connection(root, "endCxn") == [root.descendants("cNvPr")[2].attr("id"), String(last)])
        let q = try Presentation(data: result.data), read = q.slides[0].elements[2]
        guard case .connector(let value) = read.content else { Issue.record("接続線ではありません"); continue }
        #expect(value.start == .site(first, of: q.slides[0].elements[0].id) && value.end == .site(last, of: q.slides[0].elements[1].id) && value.geometry.preset == preset)
        #expect(try q.write().data == result.data && isNear(ends(read).0, start.x, start.y))
    }
    // 直線と点、曲線
    try slide.addConnector(from: .point(.init(x: 300, y: 10)), to: .edge(.right, of: "b"), geometry: .straightConnector)
    try slide.addConnector(from: .edge(.right, of: "a"), to: .edge(.top, of: "b"), geometry: .curvedConnector)
    let straight = try ends(slide.elements[2])
    #expect(isNear(straight.0, 300, 10) && isNear(straight.1, 260, 130))
    guard case .connector(let curve) = slide.elements[3].content else { return }
    #expect(curve.geometry.preset == "curvedConnector2")
}
@Test func connectorsUseRotatedShapesGroupsAndTriangles() throws {
    var turned = shape(.rectangle, .init(x: 0, y: 0, width: 100, height: 40), id: "turned"); turned.rotation = 90
    var flipped = shape(.triangle, .init(x: 300, y: 0, width: 40, height: 40), id: "flipped"); flipped.isFlippedVertically = true
    let inner = shape(.rectangle, .init(x: 10, y: 10, width: 10, height: 10), id: "inner")
    let group = Element(id: "group", content: .group(.init(children: [inner], childFrame: .init(x: 0, y: 0, width: 100, height: 100))), frame: .init(x: 100, y: 200, width: 200, height: 100))
    var slide = Slide(elements: [turned, flipped, group])
    let id = try slide.addConnector(from: .edge(.right, of: "turned"), to: .edge(.top, of: "flipped"), geometry: .straightConnector)
    let points = try ends(try #require(slide.elements.first { $0.id == id }))
    #expect(isNear(points.0, 50, 70) && isNear(points.1, 320, 40))
    let other = try slide.addConnector(from: .edge(.bottom, of: "flipped"), to: .edge(.left, of: "inner"), geometry: .straightConnector)
    #expect(isNear(try ends(try #require(slide.elements.first { $0.id == other })).1, 120, 215))
    let result = try Presentation(slides: [slide]).write(); #expect(result.warnings.isEmpty)
    guard case .connector(let line) = try Presentation(data: result.data).slides[0].elements[4].content, case .site(let bottom, _) = line.start else { Issue.record("接続が読めません"); return }
    #expect(bottom == 3)
}
@Test func invalidConnectionsAreRefusedWithoutChangingTheSlide() throws {
    let line = Element(id: "line", content: .connector(.init(start: .point(.init(x: 0, y: 0)), end: .point(.init(x: 9, y: 9)))))
    let slide = Slide(elements: [shape(.rectangle, .init(x: 0, y: 0, width: 10, height: 10), id: "a"), shape("star5", .init(x: 50, y: 0, width: 10, height: 10), id: "star"), line, .init(id: "text", content: .shape(.init()))])
    let point = Connector.End.point(.init(x: 90, y: 90))
    for (name, start) in [("missing", Connector.End.edge(.top, of: "none")), ("unknown sites", .edge(.top, of: "star")), ("index", .site(4, of: "a")), ("negative", .site(-1, of: "star")), ("connector", .site(0, of: "line")), ("no frame", .edge(.top, of: "text")), ("nan", .point(.init(x: .nan, y: 0)))] {
        var s = slide; #expect(throws: SlideError.self, "\(name)") { try s.addConnector(from: start, to: point) }
        #expect(s == slide)
    }
    // モデルを直接作っても、保存で同じ検査をする。
    for (name, end) in [("missing", Connector.End.site(0, of: "none")), ("index", .site(4, of: "a")), ("unknown sites", .edge(.top, of: "star")), ("connector", .site(0, of: "line"))] {
        var s = slide; s.elements.removeLast(); s.elements.append(.init(content: .connector(.init(start: end, end: point)), frame: .init(x: 0, y: 0, width: 1, height: 1)))
        #expect(throws: SlideError.self, "\(name)") { try Presentation(slides: [s]).write() }
    }
    var s = slide; let id = try s.addConnector(from: .site(2, of: "star"), to: point)
    #expect(s.elements.last?.id == id)
}
@Test func connectionsOfExistingSlidesCanChange() throws {
    var slide = Slide(elements: [shape(.rectangle, .init(x: 0, y: 0, width: 10, height: 10), id: "a"), shape(.rectangle, .init(x: 90, y: 0, width: 10, height: 10), id: "b")])
    try slide.addConnector(from: .edge(.right, of: "a"), to: .edge(.left, of: "b"))
    let p = try saved(Presentation(slides: [slide])), ids = p.slides[0].elements.map(\.id)
    // 接続先を動かすと、離れたことだけを知らせる。
    var q = p; q.slides[0].elements[1].frame?.y = 40
    var result = try q.write()
    #expect(result.warnings.map(\.code) == [.connectorDetached] && result.warnings[0].location.elementID == ids[2] && result.warnings[0].feature == "GEO-005")
    // 元から離れている線は、ほかの編集のたびに知らせない。
    var r = try Presentation(data: result.data); r.slides[0].elements[0].name = "名前"
    #expect(try r.write().warnings.isEmpty)
    // 同じ保存で加えた図形へつなぎ替える。
    q = p; q.slides[0].elements.append(shape(.ellipse, .init(x: 90, y: 60, width: 10, height: 10), id: "new"))
    q.slides[0].elements[2].content = .connector(.init(start: .site(3, of: ids[0]), end: .edge(.top, of: "new"))); q.slides[0].elements[2].frame = .init(x: 10, y: 5, width: 85, height: 55)
    result = try q.write(); let root = try slideRoot(result.data)
    #expect(result.warnings.isEmpty && connection(root, "stCxn") == [ids[0], "3"] && connection(root, "endCxn")[1] == "0")
    r = try Presentation(data: result.data)
    guard case .connector(let line) = r.slides[0].elements[2].content else { return }
    #expect(line.end == .site(0, of: r.slides[0].elements[3].id))
    // 接続したまま接続先は消せない。外すか、線も消せば消せる。
    q = p; q.slides[0].elements.remove(at: 1); #expect(throws: SlideError.self) { try q.write() }
    q.slides[0].elements[1].content = .connector(.init(start: .site(3, of: ids[0]), end: .point(.init(x: 90, y: 5)))); q.slides[0].elements[1].frame = .init(x: 10, y: 5, width: 80, height: 0)
    #expect(try slideRoot(q.write().data).descendants("endCxn").isEmpty)
    q = p; q.slides[0].elements.removeLast(2); #expect(try saved(q).slides[0].elements.count == 1)
}

// MARK: 表

private func grid(_ rows: Int = 4, _ columns: Int = 4) -> Table {
    .init(columnWidths: (0..<columns).map { Double($0 + 1) * 10 }, rowHeights: (0..<rows).map { Double($0 + 1) * 5 }, rows: (0..<rows).map { r in (0..<columns).map { .init("\(r)\($0)", style: .init(bold: r == 0), fill: .solid(.theme(.accent1))) } })
}
@Test func tableRowsAndColumnsGrowShrinkAndMoveMerges() throws {
    var base = grid(); try base.merge(.init(rows: 1..<3, columns: 1..<3))
    let p = try saved(Presentation(slides: [Slide(elements: [.init(content: .table(base), frame: .init(x: 0, y: 0, width: 100, height: 50))])]))
    func check(_ rows: Range<Int>?, _ columns: Range<Int>?, _ text: String?, _ note: Comment, _ change: (inout Table) throws -> Void) throws {
        var q = p; try q.slides[0].elements[0].editTable(change)
        let table = try #require(q.slides[0].elements[0].table)
        #expect(table.merges == (rows.map { [TableRange(rows: $0, columns: columns!)] } ?? []), note)
        #expect(table.rowHeights.count == table.rows.count && table.rows.allSatisfy { $0.count == table.columnWidths.count }, note)
        if let rows, let columns { #expect(table[rows.lowerBound, columns.lowerBound].text.plainText == text, note) }
        #expect(try saved(q).slides[0].elements[0].table == table, note)
    }
    try check(2..<4, 1..<3, "11", "上へ挿入") { try $0.insertRows(at: 1); #expect($0[1, 0].text.plainText.isEmpty && $0[1, 0].text.paragraphs[0].runs[0].style.bold == true && $0[1, 0].fill == .solid(.theme(.accent1)) && $0.rowHeights[1] == 5) }
    try check(1..<5, 1..<3, "11", "途中へ挿入") { try $0.insertRows(at: 2, count: 2) }
    try check(1..<3, 1..<3, "11", "直後へ挿入") { try $0.insertRows(at: 3); #expect($0[3, 0].text.plainText.isEmpty && $0.rowHeights[3] == 15) }
    try check(2..<4, 1..<3, "11", "先頭へ挿入") { try $0.insertRows(at: 0) }
    try check(1..<3, 1..<4, "11", "列の途中へ挿入") { try $0.insertColumns(at: 2); #expect($0.columnWidths == [10, 20, 20, 30, 40]) }
    try check(1..<3, 1..<3, "11", "末尾へ挿入") { try $0.insertColumns(at: 4) }
    try check(0..<2, 1..<3, "11", "上を削除") { try $0.deleteRows(at: 0) }
    try check(1..<2, 1..<3, "11", "結合の先頭を削除") { try $0.deleteRows(at: 1); #expect($0[1, 0].text.plainText == "20") }
    try check(1..<3, 1..<2, "11", "結合の先頭列を削除") { try $0.deleteColumns(at: 0, count: 1); try $0.deleteColumns(at: 0); try $0.insertColumns(at: 0) }
    try check(nil, nil, nil, "1セルまで縮める") { try $0.deleteRows(at: 2); try $0.deleteColumns(at: 1); #expect($0[1, 1].text.plainText == "11") }
    try check(nil, nil, nil, "結合ごと削除") { try $0.deleteRows(at: 1, count: 2) }
    var table = base
    for change in [{ try $0.insertRows(at: 5) }, { try $0.insertRows(at: 0, count: 0) }, { try $0.insertColumns(at: -1) }, { try $0.deleteRows(at: 0, count: 4) }, { try $0.deleteColumns(at: 3, count: 2) }, { try $0.deleteColumns(at: 0, count: -1) }, { try $0.deleteRows(at: 1, count: .max) }] as [(inout Table) throws -> Void] {
        #expect(throws: SlideError.self) { try change(&table) }; #expect(table == base)
    }
}
@Test func mergesAreWrittenTheWayPowerPointWritesThem() throws {
    var table = grid(3, 3); try table.merge(.init(rows: 0..<2, columns: 0..<3))
    var p = try saved(Presentation(slides: [Slide(elements: [.init(content: .table(table), frame: .init(x: 0, y: 0, width: 60, height: 30))])]))
    func spans() throws -> [[String]] { try slideRoot(p.write().data).descendants("tr").map { $0.named("tc").map { cell in ["rowSpan", "gridSpan", "hMerge", "vMerge"].map { cell.attr($0) ?? "-" }.joined() } } }
    #expect(try spans() == [["23--", "2-1-", "2-1-"], ["-3-1", "--11", "--11"], ["----", "----", "----"]])
    try p.slides[0].elements[0].editTable { _ = $0.unmerge($0.merges[0]); try $0.merge(.init(rows: 1..<3, columns: 2..<3)) }
    #expect(try spans() == [["----", "----", "----"], ["----", "----", "2---"], ["----", "----", "---1"]])
}

// MARK: マクロ

private let project = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data("fictional project".utf8)
private let macros = Asset(data: project, contentType: "application/vnd.ms-office.vbaProject")
@Test func macrosCanBeAddedMovedAndRemoved() throws {
    var p = Presentation(slides: [Slide(name: "A")]); p.macroProject = macros
    #expect(throws: SlideError.self) { try p.write() }
    #expect(throws: SlideError.self) { try p.write(as: .pptx) }
    let created = try p.write(as: .pptm).data, q = try Presentation(data: created)
    #expect(q.sourceFormat == .pptm && q.macroProject == macros)
    #expect(try parts(created)["ppt/vbaProject.bin"] == project)
    #expect(try q.write().data == created)
    // 同じbytesを同じ値で置き換えても変更にならない。
    var same = q; same.macroProject = macros; #expect(try same.write().data == created)
    // PPTM→PPTX
    var plain = q; #expect(throws: SlideError.self) { try plain.write(as: .pptx) }
    plain.macroProject = nil
    let removed = try plain.write(as: .pptx).data, output = try parts(removed)
    #expect(try Presentation(data: removed).sourceFormat == .pptx && output.keys.allSatisfy { !$0.lowercased().contains("vba") })
    for name in ["[Content_Types].xml", "ppt/_rels/presentation.xml.rels"] { #expect(!String(decoding: try #require(output[name]), as: UTF8.self).lowercased().contains("vba")) }
    #expect(try Presentation(data: plain.write(as: .pptm).data).macroProject == nil)
    // 別の文書へ渡す。既存PPTXもPPTMにできる。
    var target = try Presentation(data: fixture()); target.macroProject = q.macroProject
    let moved = try target.write(as: .pptm).data, before = try parts(fixture()), after = try parts(moved)
    #expect(try Presentation(data: moved).macroProject == macros)
    for (part, bytes) in before where !["[Content_Types].xml", "ppt/_rels/presentation.xml.rels"].contains(part) { #expect(after[part] == bytes, "\(part)") }
    #expect(try Presentation(data: fixture("macro.pptm")).macroProject != nil)
}
@Test func removingMacrosRemovesTheirSignaturesAndInvalidProjectsAreRefused() throws {
    var p = Presentation(slides: [Slide()]); p.macroProject = macros
    var all = try parts(p.write(as: .pptm).data)
    all["ppt/vbaProjectSignature.bin"] = Data("signature".utf8)
    all["ppt/_rels/vbaProject.bin.rels"] = Data("<Relationships xmlns=\"\(NS.rels)\"><Relationship Id=\"rId1\" Type=\"http://schemas.microsoft.com/office/2006/relationships/vbaProjectSignature\" Target=\"vbaProjectSignature.bin\"/></Relationships>".utf8)
    all["[Content_Types].xml"] = Data(String(decoding: all["[Content_Types].xml"]!, as: UTF8.self).replacingOccurrences(of: "</Types>", with: "<Override PartName=\"/ppt/vbaProjectSignature.bin\" ContentType=\"application/vnd.ms-office.vbaProjectSignature\"/></Types>").utf8)
    let signed = try Presentation(data: ZIPWriter.write(all, compress: true))
    var q = signed; q.slides[0].name = "変更"; #expect(try parts(q.write().data).keys.contains("ppt/vbaProjectSignature.bin"))
    for value in [nil, Asset(data: project + Data([1]), contentType: macros.contentType)] {
        q = signed; q.macroProject = value; let output = try parts(q.write().data)
        #expect(!output.keys.contains("ppt/vbaProjectSignature.bin") && !output.keys.contains("ppt/_rels/vbaProject.bin.rels") && output["ppt/vbaProject.bin"]?.count == value.map { _ in project.count + 1 })
        #expect(!String(decoding: try #require(output["[Content_Types].xml"]), as: UTF8.self).contains("vbaProjectSignature"))
        #expect(try Presentation(data: q.write().data).macroProject == value)
    }
    for asset in [Asset(data: Data("text".utf8), contentType: macros.contentType), Asset(data: project, contentType: "application/octet-stream")] {
        p.macroProject = asset; #expect(throws: SlideError.self) { try p.write(as: .pptm) }
    }
}

// MARK: 署名

private func signedFixture() throws -> Data {
    try changedFixture { parts in
        parts["_xmlsignatures/origin.sigs"] = Data(); parts["_xmlsignatures/sig1.xml"] = Data("<Signature xmlns=\"http://www.w3.org/2000/09/xmldsig#\"/>".utf8)
        parts["_xmlsignatures/_rels/origin.sigs.rels"] = Data("<Relationships xmlns=\"\(NS.rels)\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/digital-signature/signature\" Target=\"sig1.xml\"/></Relationships>".utf8)
        parts["_rels/.rels"] = Data(String(decoding: parts["_rels/.rels"]!, as: UTF8.self).replacingOccurrences(of: "</Relationships>", with: "<Relationship Id=\"rIdSig\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/digital-signature/origin\" Target=\"_xmlsignatures/origin.sigs\"/></Relationships>").utf8)
        parts["[Content_Types].xml"] = Data(String(decoding: parts["[Content_Types].xml"]!, as: UTF8.self).replacingOccurrences(of: "</Types>", with: "<Default Extension=\"sigs\" ContentType=\"application/vnd.openxmlformats-package.digital-signature-origin\"/><Override PartName=\"/_xmlsignatures/sig1.xml\" ContentType=\"application/vnd.openxmlformats-package.digital-signature-xmlsignature+xml\"/></Types>").utf8)
    }
}
@Test func signaturesAreRemovedOnlyOnRequest() throws {
    let data = try signedFixture(), p = try Presentation(data: data)
    #expect(p.signatureStatus == .signed(count: 1))
    #expect(try p.write().data == data)
    var q = p; q.metadata.title = "変更"
    #expect(throws: SlideError.self) { try q.write() }
    #expect(throws: SlideError.self) { try p.write(as: .pptm) }
    q.removeSignatures(); #expect(q.signatureStatus == .unsigned)
    let output = try parts(q.write().data)
    #expect(output.keys.allSatisfy { !$0.hasPrefix("_xmlsignatures") })
    for name in ["_rels/.rels", "[Content_Types].xml"] { #expect(!String(decoding: try #require(output[name]), as: UTF8.self).contains("signature")) }
    #expect(try saved(q).metadata.title == "変更" && saved(q).signatureStatus == .unsigned)
    // ほかに何も変えなくても、取り除いた文書を保存できる。残りのパーツは変わらない。
    q = p; q.removeSignatures(); let only = try parts(q.write().data)
    for (part, bytes) in try parts(data) where !part.hasPrefix("_xmlsignatures") && !["_rels/.rels", "[Content_Types].xml"].contains(part) { #expect(only[part] == bytes) }
    // 署名のない文書では何もしない。
    let unsigned = try fixture(); q = try Presentation(data: unsigned); q.removeSignatures(); #expect(q.signatureStatus == .unsigned)
    #expect(try q.write().data == unsigned)
}
@Test func savePlansNoticeMacroAndSignatureChanges() throws {
    let p = try Presentation(data: signedFixture()); var q = p; q.removeSignatures()
    #expect(try p.modelFingerprint() != q.modelFingerprint())
    var r = q; r.macroProject = macros; #expect(try r.modelFingerprint() != q.modelFingerprint())
    var copied = q; let id = try copied.duplicateSlide(id: copied.slides[0].id); #expect(try saved(copied).slides.count == p.slides.count + 1 && !id.isEmpty)
    var refused = p; #expect(throws: SlideError.self) { try refused.duplicateSlide(id: refused.slides[0].id) }
    // 署名のほかに拒否する理由がない宛先で確かめる。
    var destination = Presentation(size: p.size, slides: [Slide()])
    #expect(throws: SlideError.self) { try destination.importSlide(id: p.slides[0].id, from: p) }
    #expect(throws: Never.self) { try destination.importSlide(id: q.slides[0].id, from: q) }
    r = try Presentation(data: fixture()); r.macroProject = macros; try r.duplicateSlide(id: r.slides[0].id)
    #expect(try Presentation(data: r.write(as: .pptm).data).macroProject == macros)
}
@Test func movingAnElementOutOfAGroupKeepsItsConnections() throws {
    let inner = shape(.rectangle, .init(x: 0, y: 0, width: 10, height: 10), id: "inner")
    var slide = Slide(elements: [.init(content: .group(.init(children: [inner, shape(.ellipse, .init(x: 20, y: 0, width: 10, height: 10))], childFrame: .init(x: 0, y: 0, width: 100, height: 100))), frame: .init(x: 0, y: 0, width: 100, height: 100))])
    try slide.addConnector(from: .edge(.right, of: "inner"), to: .point(.init(x: 80, y: 80)))
    var p = try saved(Presentation(slides: [slide]))
    guard case .group(var group) = p.slides[0].elements[0].content else { return }
    let moved = group.children.removeFirst(); p.slides[0].elements[0].content = .group(group); p.slides[0].elements.append(moved)
    let q = try saved(p)
    guard case .connector(let line) = q.slides[0].elements[1].content else { return }
    #expect(line.start == .site(3, of: moved.id) && q.slides[0].elements[2].id == moved.id)
}
@Test func transactionsCheckMacroEditsInTheMacroFormat() throws {
    var p = try Presentation(data: fixture())
    let result = try CodecSet.all.transaction(&p) { $0.macroProject = macros; $0.slides[0].name = "変更" }
    #expect(try Presentation(data: result.data).sourceFormat == .pptm && p.macroProject == macros)
}
