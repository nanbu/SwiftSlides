import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 60, width: 200, height: 80)
private let noon = Date(timeIntervalSince1970: 1_767_268_800.25)
private let threadNS = "http://schemas.microsoft.com/office/powerpoint/2018/8/main"
func rewritten(_ data: Data, _ edit: (inout [String: Data]) throws -> Void) throws -> Data { var p = try parts(data); try edit(&p); return try ZIPWriter.write(p, compress: true) }
private func commentParts(_ data: Data) throws -> [String] { try parts(data).keys.filter { $0.hasPrefix("ppt/comments/") }.sorted() }
private func xml(_ data: Data, _ path: String) throws -> String { String(decoding: try #require(parts(data)[path]), as: UTF8.self) }
private func at(_ paragraph: Int, _ offset: Int) -> TextPosition { .init(paragraph: paragraph, offset: offset) }

/// 二つの形式で保存できる値を広く使う文書。
private func reviewed(classic: Bool = false) -> Presentation {
    var first = Slide(), second = Slide()
    let shape = first.addShape(frame: frame, text: .init(paragraphs: [Paragraph("売上は👨‍👩‍👧増"), Paragraph("二行目")]))
    let line = first.addLine(from: .init(x: 0, y: 0), to: .init(x: 50, y: 50)), table = first.addTable(.init(columnWidths: [100, 100], rowHeights: [40], rows: [[.init("a"), .init("b")]]), frame: .init(x: 60, y: 200, width: 200, height: 40))
    first.addComment("出典を足してください", author: "佐藤", created: noon)
    if classic { first.comments[0].position = .init(x: 12.5, y: 40) }
    else {
        for (text, anchor) in [("図形", .element(shape)), ("線", .element(line)), ("表", .element(table)), ("一文字", .text(at(0, 3)..<at(0, 4), of: shape)), ("段落をまたぐ", .text(at(0, 1)..<at(1, 2), of: shape))] as [(String, SlideComment.Anchor)] {
            first.addComment(text, author: .init("田中", initials: "TN"), created: noon.addingTimeInterval(60), on: anchor)
        }
        first.comments[1].isResolved = true; first.comments[1].position = .init(x: 3, y: -4)
        first.comments[1].replies = [.init("追記しました", author: "佐藤", created: noon.addingTimeInterval(120)), .init("確認しました", author: "鈴木", created: noon.addingTimeInterval(180))]
        first.comments[2].text.paragraphs[0].runs[0].style.bold = true
    }
    second.addComment("二枚目 <&>", author: "佐藤", created: noon); second.addComment("続き", author: "佐藤", created: noon)
    return .init(slides: [first, second, Slide()])
}
private let styles: [CommentStyle] = [.threaded, .classic]

@Test(arguments: styles) func newCommentsRoundTrip(_ style: CommentStyle) throws {
    let p = reviewed(classic: style == .classic), result = try p.write(options: .init(commentStyle: style)), q = try Presentation(data: result.data)
    #expect(result.warnings.isEmpty); #expect(try content(p).map(\.comments) == content(q).map(\.comments)); #expect(q.readWarnings.isEmpty)
    #expect(try q.write().data == result.data); #expect(try p.write(options: .init(commentStyle: style)).data == result.data)
    let names = try commentParts(result.data); #expect(names.count == 2)
    let types = try xml(result.data, "[Content_Types].xml"); #expect(types.contains("application/vnd.ms-powerpoint.comments+xml") == (style == .threaded) && types.contains("presentationml.comments+xml") == (style == .classic))
    #expect(try slideRoot(result.data).descendants("commentRel", ns: threadNS).count == (style == .threaded ? 1 : 0))
    if style == .threaded {
        // 番号は重複せず、スライドの番号と、実在する図形を指す。
        var ids: [String] = []
        for (number, name) in names.enumerated() {
            let root = try MarkupNode.parse(#require(parts(result.data)[name]), part: name, limits: .init())
            for node in root.children { ids.append(node.attr("id") ?? ""); ids += (node.child("replyLst", ns: threadNS)?.children ?? []).map { $0.attr("id") ?? "" } }
            #expect(Set(root.descendants("sldMk", ns: "http://schemas.microsoft.com/office/powerpoint/2013/main/command").map { $0.attr("sldId") }) == [String(256 + number)])
        }
        #expect(ids.count == 10 && Set(ids).count == ids.count && ids.allSatisfy { UUID(uuidString: String($0.dropFirst().dropLast())) != nil })
    }
}
@Test(arguments: styles) func editingOneCommentKeepsTheOthers(_ style: CommentStyle) throws {
    // ほかのコメントと、解釈しない属性・拡張を残す。
    let made = try reviewed(classic: style == .classic).write(options: .init(commentStyle: style)).data, name = try #require(commentParts(made).last)
    let source = try rewritten(made) { parts in
        let root = try MarkupNode.parse(parts[name]!, part: name, limits: .init())
        for node in root.children {
            node.set("custom", "keep"); let ns = node.namespace
            node.content.append(.node(try MarkupNode.parse(Data("<x:extLst xmlns:x=\"\(ns)\"><x:ext uri=\"{架空}\"><y:mark xmlns:y=\"urn:fictional\"/></x:ext></x:extLst>".utf8), part: name, limits: .init())))
        }
        parts[name] = Data(root.xml.utf8)
    }
    var p = try Presentation(data: source); let before = try MarkupNode.parse(#require(parts(source)[name]), part: name, limits: .init()).children
    let slide = try #require(p.slides.firstIndex { $0.comments.count == 2 }), id = p.slides[slide].comments[1].id
    let answer = try p.slides[slide].editComment(id: id) { $0.text = .init("直しました"); $0.author = "鈴木"; $0.created = noon.addingTimeInterval(3600); return 7 }
    #expect(answer == 7)
    let result = try p.write(), q = try Presentation(data: result.data), after = try MarkupNode.parse(#require(parts(result.data)[name]), part: name, limits: .init()).children
    #expect(result.warnings.isEmpty); #expect(after[0].xml == before[0].xml); #expect(after[1].attr("custom") == "keep" && after[1].xml.contains("urn:fictional"))
    #expect(try content(q).map(\.comments) == content(p).map(\.comments))
    let old = try parts(source), new = try parts(result.data)
    #expect(Set(old.keys).symmetricDifference(new.keys).isEmpty)
    #expect(old.keys.filter { old[$0] != new[$0] }.allSatisfy { $0 == name || $0.contains("uthors") || $0.hasPrefix("ppt/swiftslides") })
    // 順番の入れ替えと、途中への追加。
    p = q; p.slides[slide].comments.swapAt(0, 1); p.slides[slide].comments.insert(.init("間", author: "佐藤", created: noon), at: 1)
    #expect(try content(saved(p)).map(\.comments) == content(p).map(\.comments))
}
@Test func threadsAreEditedInPlace() throws {
    var p = try saved(reviewed()); let id = p.slides[0].comments[1].id, shape = p.slides[0].elements[0].id
    try p.slides[0].editComment(id: id) { comment in
        #expect(comment.anchor == .element(shape))
        comment.isResolved = false; comment.position = nil; comment.replies.removeFirst(); comment.replies[0].text = .init("再確認"); comment.replies.append(.init("了解", author: "田中", created: noon))
    }
    try p.slides[0].editComment(id: p.slides[0].comments[0].id) { $0.anchor = .text(at(1, 0)..<at(1, 1), of: shape); $0.isResolved = true }
    p.slides[0].comments[2].anchor = .slide
    var q = try saved(p); #expect(try content(q).map(\.comments) == content(p).map(\.comments))
    q.slides[0].comments[1].replies = []; let data = try q.write().data
    #expect(try !xml(data, commentParts(data)[0]).contains("replyLst")); #expect(try Presentation(data: data).slides[0].comments[1].replies.isEmpty)
}
@Test func commentsFollowTheirTextAndElements() throws {
    var p = try saved(reviewed()); let shape = p.slides[0].elements[0].id
    // 前の段落が伸びても、段落と文字の番号で指す。
    try p.slides[0].editElement(id: shape) { try $0.editText { $0.paragraphs[0] = Paragraph("売上は👨‍👩‍👧大きく増えた") } }
    var q = try saved(p); #expect(q.slides[0].comments[4].anchor == .text(at(0, 3)..<at(0, 4), of: shape) && q.slides[0].comments[5].anchor == .text(at(0, 1)..<at(1, 2), of: shape))
    // 指した文字がなくなったら、図形へ固定する。
    try q.slides[0].editElement(id: shape) { try $0.editText { $0.paragraphs = [Paragraph("短")] } }
    let result = try q.write(); #expect(result.warnings.map(\.code) == [.rewrittenContent] && result.warnings[0].count == 2)
    q = try Presentation(data: result.data); #expect(q.slides[0].comments[4].anchor == .element(shape) && q.slides[0].comments[5].anchor == .element(shape))
    // 要素と一緒に取り除く。ほかのコメントは残る。
    try q.slides[0].removeElement(id: shape); q = try saved(q)
    #expect(q.slides[0].comments.map(\.text.plainText) == ["出典を足してください", "線", "表"])
    // 要素だけを消すと、固定先がなくなる。
    q.slides[0].elements.removeFirst(); #expect(throws: SlideError.self) { try q.write() }
}
/// 照合用の値を持つ範囲は、文字が変わったときだけ値を外す。
@Test func textFingerprintsAreDroppedOnlyWhenTextChanges() throws {
    let made = try reviewed().write().data, name = try commentParts(made)[0]
    let source = try rewritten(made) { $0[name] = Data(String(decoding: $0[name]!, as: UTF8.self).replacingOccurrences(of: "></ac:txMk>", with: "><ac:context len=\"9\" hash=\"1\"/></ac:txMk>").utf8) }
    var p = try Presentation(data: source); let shape = p.slides[0].elements[0].id
    p.slides[0].elements[0].frame?.x = 90; #expect(try xml(p.write().data, name).components(separatedBy: "hash=").count == 3)
    try p.slides[0].editElement(id: shape) { try $0.editText { $0.paragraphs[1] = Paragraph("二行目と") } }
    #expect(try !xml(p.write().data, name).contains("hash="))
}
@Test(arguments: styles) func removingTheLastCommentRemovesItsPart(_ style: CommentStyle) throws {
    let source = try reviewed(classic: style == .classic).write(options: .init(commentStyle: style)).data; var p = try Presentation(data: source)
    p.slides[1].comments = []; let data = try p.write().data, gone = Set(try commentParts(source)).subtracting(try commentParts(data))
    #expect(gone.count == 1); #expect(try !xml(data, "[Content_Types].xml").contains(try #require(gone.first))); #expect(try !xml(data, "ppt/slides/_rels/slide2.xml.rels").contains("comments"))
    #expect(try !xml(data, "ppt/slides/slide2.xml").contains("commentRel") && !xml(data, "ppt/slides/slide2.xml").contains("extLst"))
    let q = try Presentation(data: data); #expect(try content(q).map(\.comments) == content(p).map(\.comments)); #expect(q.readWarnings.isEmpty)
}
@Test(arguments: styles) func existingCommentsDecideTheFormat(_ style: CommentStyle) throws {
    var p = try Presentation(data: reviewed(classic: style == .classic).write(options: .init(commentStyle: style)).data)
    p.slides[2].addComment("後から", author: "佐藤", created: noon); try p.addSlide { $0.addComment("新しいスライド", author: "高橋", created: noon) }
    let data = try p.write(options: .init(commentStyle: style == .classic ? .threaded : .classic)).data, types = try xml(data, "[Content_Types].xml")
    #expect(try commentParts(data).count == 4); #expect(types.contains("ms-powerpoint.comments") == (style == .threaded) && types.contains("presentationml.comments+xml") == (style == .classic))
    let q = try Presentation(data: data); #expect(try content(q).map(\.comments) == content(p).map(\.comments))
    if style == .threaded { #expect(try xml(data, commentParts(data).first { try! xml(data, $0).contains("新しいスライド") }!).contains("sldId=\"259\"")) }
}
@Test func classicCommentsReportWhatTheyCannotHold() throws {
    let anchored = Slide(elements: [Element(id: "a", content: .shape(.init(text: .init("本文"))), frame: frame)])
    let changes: [(String, (inout SlideComment) -> Void)] = [
        ("固定", { $0.anchor = .element("a") }), ("範囲", { $0.anchor = .text(at(0, 0)..<at(0, 1), of: "a") }), ("返信", { $0.replies = [.init("返信", author: "田中", created: noon)] }),
        ("解決", { $0.isResolved = true }), ("書式", { $0.text.paragraphs[0].runs[0].style.italic = true })
    ]
    var base = anchored; base.addComment("確認", author: "佐藤", created: noon)
    let existing = try Presentation(data: Presentation(slides: [base]).write(options: .init(commentStyle: .classic)).data)
    for (name, change) in changes {
        var created = Presentation(slides: [base]); change(&created.slides[0].comments[0])
        #expect(throws: SlideError.self, "\(name)") { try created.write(options: .init(commentStyle: .classic)) }
        #expect(throws: Never.self, "\(name)") { try created.write() }
        var edited = existing; change(&edited.slides[0].comments[0])
        if case .element = edited.slides[0].comments[0].anchor { edited.slides[0].comments[0].anchor = .element(edited.slides[0].elements[0].id) }
        for p in [created, edited] {
            let result = try p.write(options: .init(losses: .report, commentStyle: .classic)), q = try Presentation(data: result.data)
            #expect(result.warnings.map(\.code) == [.droppedContent], "\(name)"); #expect(result.warnings.first?.feature == "REV-001")
            #expect(q.slides[0].comments.map(\.text.plainText) == ["確認"] && q.slides[0].comments[0].anchor == .slide)
        }
    }
    var undated = existing; undated.slides[0].comments[0].created = nil; #expect(try saved(undated).slides[0].comments[0].created == nil)
}
@Test func impossibleCommentsAreRefused() throws {
    var base = Slide(); let shape = base.addShape(frame: frame, text: .init("本文")), table = base.addTable(.init(columnWidths: [200], rowHeights: [80], rows: [[.init("a")]]), frame: frame)
    var field = Slide(); let number = field.addShape(frame: frame, text: .init(paragraphs: [Paragraph(runs: [.init("p"), .init(field: .init(.slideNumber, cachedText: "1"))])]))
    base.addComment("確認", author: "佐藤", created: noon); field.addComment("確認", author: "佐藤", created: noon)
    let changes: [(String, Slide, (inout SlideComment) -> Void)] = [
        ("固定先がない", base, { $0.anchor = .element("missing") }), ("表の文字", base, { $0.anchor = .text(at(0, 0)..<at(0, 1), of: table) }), ("範囲の外", base, { $0.anchor = .text(at(0, 0)..<at(0, 3), of: shape) }),
        ("段落の外", base, { $0.anchor = .text(at(0, 0)..<at(1, 0), of: shape) }), ("空の範囲", base, { $0.anchor = .text(at(0, 1)..<at(0, 1), of: shape) }), ("フィールド", field, { $0.anchor = .text(at(0, 0)..<at(0, 1), of: number) }),
        ("名前", base, { $0.author = "" }), ("制御文字", base, { $0.author.name = "\u{1}" }), ("本文の制御文字", base, { $0.text = .init("\u{1}") }), ("日時", base, { $0.created = nil }), ("遠い日時", base, { $0.created = Date(timeIntervalSince1970: 1e12) }),
        ("一万年より前の遠い日時", base, { $0.created = Date(timeIntervalSince1970: 1.5e11) }), ("昔の日時", base, { $0.created = Date(timeIntervalSince1970: -1e11) }), ("無限の日時", base, { $0.created = Date(timeIntervalSince1970: .infinity) }), ("位置", base, { $0.position = .init(x: .nan, y: 0) }), ("遠い位置", base, { $0.position = .init(x: 1e9, y: 0) }),
        ("返信の日時", base, { var reply = SlideComment.Reply("a", author: "田中", created: noon); reply.created = nil; $0.replies = [reply] })
    ]
    for (name, slide, change) in changes {
        #expect(throws: Never.self) { try Presentation(slides: [slide]).write() }
        var made = Presentation(slides: [slide]); change(&made.slides[0].comments[0]); #expect(throws: SlideError.self, "\(name)") { try made.write(options: .init(losses: .report)) }
    }
    var twice = Presentation(slides: [base]); twice.slides[0].comments.append(twice.slides[0].comments[0]); #expect(throws: SlideError.self) { try twice.write() }
    #expect(throws: SlideError.self) { try base.editComment(id: "missing") { _ in } }
    #expect(throws: CancellationError.self) { try base.editComment(id: base.comments[0].id) { $0.text = .init("途中"); throw CancellationError() } }; #expect(base.comments[0].text.plainText == "確認")
    // Strictでは、従来形式だけを加えられる。
    var strict = try Presentation(data: fixture("strict.pptx")); strict.slides[0].addComment("確認", author: "佐藤", created: noon)
    #expect(throws: SlideError.self) { try strict.write() }
    let data = try strict.write(options: .init(commentStyle: .classic)).data; #expect(try Presentation(data: data).slides[0].comments.map(\.text.plainText) == ["確認"])
    #expect(try xml(data, commentParts(data)[0]).contains(NS.strictP))
}
@Test(arguments: styles, styles) func commentsTravelWithSlides(_ style: CommentStyle, _ other: CommentStyle) throws {
    var p = try Presentation(data: reviewed(classic: style == .classic).write(options: .init(commentStyle: style)).data), codec = PPTXCodec()
    // 同じ文書の複製。番号は重複しない。
    let copy = try codec.duplicateSlide(id: p.slides[0].id, in: &p, at: 1); #expect(p.slides[1].id == copy)
    var data = try p.write().data, q = try Presentation(data: data); #expect(try content(q).map(\.comments) == content(p).map(\.comments))
    if style == .threaded {
        let ids = try commentParts(data).flatMap { try xml(data, $0).matches(of: /p188:(cm|reply)[^>]* id="([^"]+)"/).map { String($0.2) } }; #expect(ids.count == 18 && Set(ids).count == 18)
        let name = try #require(commentParts(data).first { $0.contains("ssclone") }); #expect(try xml(data, name).contains("sldId=\"259\"") && !xml(data, name).contains("sldId=\"256\""))
    }
    p.slides[1].comments[0].text = .init("複製だけ変える"); q = try saved(p); #expect(q.slides[0].comments[0].text.plainText == "出典を足してください" && q.slides[1].comments[0].text.plainText == "複製だけ変える")
    // 作者も形式も違う文書へ取り込む。
    var target = Slide(); target.addComment("先客", author: "先客", created: noon)
    var destination = try Presentation(data: Presentation(slides: [target]).write(options: .init(commentStyle: other)).data)
    if style == .threaded, other == .classic { #expect(throws: SlideError.self) { try codec.importSlide(id: q.slides[0].id, from: q, into: &destination, at: 1, options: .init()) }; #expect(destination.slides.count == 1); return }
    try codec.importSlide(id: q.slides[0].id, from: q, into: &destination, at: 1, options: .init())
    data = try destination.write().data; let r = try Presentation(data: data)
    #expect(try content(r).map(\.comments) == content(destination).map(\.comments)); #expect(r.slides[1].comments.map(\.author) == q.slides[0].comments.map(\.author)); #expect(r.readWarnings.isEmpty)
    #expect(try xml(data, "[Content_Types].xml").contains("ms-powerpoint.comments") == (other == .threaded))
    // コメントを持つスライドは削除できる。
    q.slides.remove(at: 1); #expect(try saved(q).slides.count == 3)
}
/// アプリの作者の属性を、取り込み先でも保つ。
@Test func importedThreadsKeepTheirAuthorAccounts() throws {
    let made = try reviewed().write().data, name = try #require(parts(made).keys.first { try! String(decoding: parts(made)[$0]!, as: UTF8.self).contains("authorLst") && $0.hasSuffix(".xml") })
    let source = try Presentation(data: rewritten(made) { $0[name] = Data(String(decoding: $0[name]!, as: UTF8.self).replacingOccurrences(of: "userId=\"佐藤\" ", with: "").replacingOccurrences(of: "providerId=\"None\"", with: "providerId=\"AD\"").utf8) })
    var destination = Presentation(); try PPTXCodec().importSlide(id: source.slides[1].id, from: source, into: &destination, at: 0, options: .init())
    let data = try destination.write().data, authors = try parts(data).filter { String(decoding: $0.value, as: UTF8.self).contains("authorLst") && $0.key.hasSuffix(".xml") }
    #expect(authors.count == 1 && String(decoding: authors.first!.value, as: UTF8.self).components(separatedBy: "providerId=\"AD\"").count == 2)
}
/// 実在しない図形を指すコメントと、規則に合わない番号のコメントも、変えなければそのまま残る。
@Test func unusualThreadsArePreserved() throws {
    let made = try reviewed().write().data, name = try commentParts(made)[0]
    let source = try rewritten(made) { $0[name] = Data(String(decoding: $0[name]!, as: UTF8.self).replacingOccurrences(of: "<ac:cxnSpMk id=\"3\"", with: "<ac:cxnSpMk id=\"99\"").replacingOccurrences(of: "status=\"resolved\"", with: "status=\"closed\"").utf8) }
    var p = try Presentation(data: source); #expect(p.slides[0].comments[2].anchor == .slide && p.slides[0].comments[1].isResolved); #expect(try p.write().data == source)
    p.slides[0].comments[0].text = .init("変更"); let data = try p.write().data; #expect(try xml(data, name).contains("id=\"99\"") && xml(data, name).contains("status=\"closed\""))
    p.slides[0].elements[0].name = "別名"; #expect(throws: Never.self) { try p.write() }
}
@Test func commentsOfUnclearStructureAreNotEdited() throws {
    func source(_ style: CommentStyle, _ edit: (String) -> String) throws -> Presentation {
        let made = try reviewed(classic: style == .classic).write(options: .init(commentStyle: style)).data, name = try commentParts(made)[0]
        return try Presentation(data: rewritten(made) { $0[name] = Data(edit(String(decoding: $0[name]!, as: UTF8.self)).utf8) })
    }
    // 知らないrootのパーツは、読み飛ばして残す。
    var p = try source(.threaded) { $0.replacingOccurrences(of: threadNS, with: "urn:fictional") }; #expect(p.slides[0].comments.isEmpty)
    p.slides[0].addComment("追加", author: "佐藤", created: noon); #expect(throws: SlideError.self) { try p.write() }
    // 固定先を持たないコメントは、固定先だけを変えられない。
    p = try source(.threaded) { $0.replacingOccurrences(of: "sldMkLst", with: "otherMkLst") }; p.slides[0].comments[0].isResolved = true; #expect(try saved(p).slides[0].comments[0].isResolved)
    p.slides[0].comments[0].anchor = .element(p.slides[0].elements[0].id); #expect(throws: SlideError.self) { try p.write() }
    // 番号を使い切った作者。
    let full = try reviewed(classic: true).write(options: .init(commentStyle: .classic)).data
    p = try Presentation(data: rewritten(full) { parts in for (name, data) in parts where String(decoding: data, as: UTF8.self).contains("lastIdx") { parts[name] = Data(String(decoding: data, as: UTF8.self).replacing(/lastIdx="\d+"/, with: "lastIdx=\"4294967295\"").utf8) } })
    p.slides[0].addComment("追加", author: "佐藤", created: noon); #expect(throws: SlideError.self) { try p.write() }
}
