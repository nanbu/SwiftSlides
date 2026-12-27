import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private var theme: Theme { var theme = Theme(); theme.name = "架空の色"; theme.colors.accent1 = .rgb("336699"); return theme }
/// 一覧の番号・関連・レイアウトの所属がそろっているか。
private func expectConsistent(_ p: Presentation, _ data: Data) throws {
    var numbers = try slideRoot(data, "ppt/presentation.xml").descendants("sldMasterId").compactMap { $0.attr("id") }
    #expect(numbers.count == p.masters.count)
    for master in p.masters { numbers += try slideRoot(data, master.id).descendants("sldLayoutId").compactMap { $0.attr("id") } }
    #expect(Set(numbers).count == numbers.count && numbers.count == p.masters.count + p.masters.flatMap(\.layouts).count)
    let layouts = Set(p.masters.flatMap(\.layouts).map(\.id)); #expect(p.slides.allSatisfy { $0.layoutID.map(layouts.contains) == true })
}

@Test func mastersAreAddedToNewAndExistingDocuments() throws {
    var blank = Presentation(slides: [Slide()]); blank = try saved(blank)
    for start in [Presentation(slides: [Slide()]), blank, try Presentation(data: fixture())] {
        var p = start; let count = p.masters.count, id = p.addMaster(theme: theme, name: "二つ目"), layout = try #require(p.masters.last?.layouts.first { $0.kind == .titleAndContent })
        #expect(p.masters.last?.id == id)
        let slide = try p.addSlide(layout: .id(layout.id)) { try $0.setText("架空の題名", in: .title) }
        let data = try p.write().data, q = try Presentation(data: data); try expectConsistent(q, data)
        #expect(q.masters.count == count + 1 && q.masters.last?.name == "二つ目" && q.masters.last?.theme.name == "架空の色" && q.masters.last?.theme.colors.accent1 == .rgb("336699"))
        #expect(q.masters.last?.layouts.map(\.name) == p.masters.last?.layouts.map(\.name) && q.slides.last?.layoutID == q.masters.last?.layouts[1].id)
        #expect(q.masters.dropLast().map(\.theme) == start.masters.map(\.theme)); #expect(p.slide(id: slide) != nil); #expect(try q.write().data == data)
    }
}
@Test func mastersAreRemovedAndReordered() throws {
    var p = Presentation(slides: [Slide()]); let id = p.addMaster(theme: theme); try p.addSlide(layout: .id(p.masters[1].layouts[0].id))
    #expect(throws: SlideError.self) { try p.removeMaster(id: id) }; #expect(throws: SlideError.self) { try p.removeMaster(id: "ない") }
    var q = try saved(p); let first = q.masters[0], second = q.masters[1]
    q.masters.swapAt(0, 1); q = try saved(q); #expect(q.masters.map(\.id) == [second.id, first.id] && q.theme.name == "架空の色")
    #expect(throws: SlideError.self) { try q.removeMaster(id: first.id) }
    try q.changeLayout(ofSlide: q.slides[0].id, to: .id(second.layouts[5].id)); try q.removeMaster(id: first.id)
    let result = try q.write(), r = try Presentation(data: result.data); try expectConsistent(r, result.data)
    #expect(r.masters.map(\.id) == [second.id]); #expect(result.warnings.contains { $0.code == .orphanedParts })
    #expect(try !String(decoding: parts(result.data)["ppt/_rels/presentation.xml.rels"]!, as: UTF8.self).contains(String(first.id.dropFirst(4))))
    var last = r; #expect(throws: SlideError.self) { try last.removeMaster(id: second.id) }; last.masters = []; #expect(throws: SlideError.self) { try last.write() }
    // 配列から直接外しても、使っているスライドが残っていれば保存しない。
    var used = try saved(p); used.masters.removeLast(); #expect(throws: SlideError.self) { try used.write() }
    used.slides[1].layoutID = nil; #expect(throws: SlideError.self) { try used.write() }
    var twice = r; twice.masters.append(twice.masters[0]); #expect(throws: SlideError.self) { try twice.write() }
    // 新しい文書では、最初の標準マスターを取り換えられる。
    var fresh = Presentation(); let replacement = fresh.addMaster(theme: theme); try fresh.removeMaster(id: "master"); try fresh.addSlide(layout: .title)
    #expect(fresh.masters.map(\.id) == [replacement]); let data = try fresh.write().data; try expectConsistent(Presentation(data: data), data)
}
@Test func addedMastersWorkInStrictDocuments() throws {
    var p = try Presentation(data: fixture("strict.pptx")); p.addMaster(theme: theme); try p.addSlide(layout: .id(p.masters.last!.layouts[0].id))
    let data = try p.write().data, q = try Presentation(data: data); #expect(q.masters.last?.theme.name == "架空の色" && q.masters.count == p.masters.count)
    for path in [q.masters.last!.id] { #expect(try !String(decoding: #require(parts(data)[path]), as: UTF8.self).contains("schemas.openxmlformats.org")) }
}
@Test func duplicatesStayOnUnsavedLayouts() throws {
    var p = Presentation(slides: [Slide(elements: [.init(content: .shape(.init(text: TextBody("架空"))), frame: .init(x: 1, y: 1, width: 100, height: 50))])]); let id = p.addMaster(theme: theme)
    let added = try p.addSlide(layout: .id(p.masters[1].layouts[1].id)) { try $0.setText("題名", in: .title) }
    let plain = p.slides[0].id; var copies = [try p.duplicateSlide(id: plain)]; copies.append(try p.duplicateSlide(id: added)); #expect(p.masters.count == 2)
    #expect(p.slide(id: copies[1])?.layoutID == p.slide(id: added)?.layoutID)
    let data = try p.write().data, q = try Presentation(data: data); try expectConsistent(q, data); #expect(q.masters.count == 2 && q.slides[3].layoutID == q.slides[1].layoutID && q.slides[2].layoutID == q.slides[0].layoutID)
    // 複製も元も消してから、マスターを外せる。
    p.slides.removeAll { [added, copies[1]].contains($0.id) }; try p.removeMaster(id: id)
    let rest = try p.write().data; try expectConsistent(Presentation(data: rest), rest)
    // 既存の文書に加えたレイアウトでも同じ。
    var r = try saved(p); r.masters[0].layouts.append(.init(name: "加えた")); let slide = try r.addSlide(layout: .named("加えた")); try r.duplicateSlide(id: slide)
    let more = try r.write().data; try expectConsistent(Presentation(data: more), more)
}
@Test func addedMastersConvert() throws {
    var p = Presentation(slides: [Slide()]); p.addMaster(theme: theme)
    try p.addSlide(layout: .id(p.masters[1].layouts[1].id)) { try $0.setText("題名", in: .title) }
    #expect(try Presentation(data: p.write(as: .odp).data).slides.count == 2); #expect(throws: Never.self) { try p.write(as: .keyx) }
    var odp = try Presentation(data: p.write(as: .odp).data); odp.addMaster(theme: theme); #expect(throws: SlideError.self) { try odp.write() }
    #expect(try Presentation(data: saved(p).write(as: .potx).data).masters.count == 2)
}
