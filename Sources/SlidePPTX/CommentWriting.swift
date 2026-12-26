import Foundation
import SlideCore

/// 二つのコメント形式の名前とパーツの種類。
enum CommentXML {
    static let threaded = "http://schemas.microsoft.com/office/powerpoint/2018/8/main"
    static let slideMoniker = "http://schemas.microsoft.com/office/powerpoint/2013/main/command"
    static let drawingMoniker = "http://schemas.microsoft.com/office/drawing/2013/main/command"
    static let threadedRelationship = "http://schemas.microsoft.com/office/2018/10/relationships/comments"
    static let authorsRelationship = "http://schemas.microsoft.com/office/2018/10/relationships/authors"
    static let threadedType = "application/vnd.ms-powerpoint.comments+xml"
    static let authorsType = "application/vnd.ms-powerpoint.authors+xml"
    static let classicType = "application/vnd.openxmlformats-officedocument.presentationml.comments+xml"
    static let classicAuthorsType = "application/vnd.openxmlformats-officedocument.presentationml.commentAuthors+xml"
    static let extensionID = "{6950BFC3-D8DA-4A85-94F7-54DA5524770B}"
    static let anchors: Set<String> = ["sldMkLst", "deMkLst", "txMkLst", "unknownAnchor"]
    private static let order = ["anchor", "pos", "replyLst", "txBody", "extLst"]

    /// 意味の分かるコメントの要素。図形への参照は、モデルの固定先として扱う。
    static func isKnown(_ node: MarkupNode) -> Bool { [threaded, slideMoniker, drawingMoniker].contains(node.namespace) || node.isP && ["cm", "cmAuthor"].contains(node.name) }
    /// コメントのパーツへの参照だけを持つ拡張の一覧。
    static func isReferenceList(_ node: MarkupNode) -> Bool { node.name == "extLst" && !node.children.isEmpty && node.children.allSatisfy { !$0.children.isEmpty && $0.children.allSatisfy { $0.namespace == threaded && $0.name == "commentRel" } } }
    static func node(_ name: String, _ namespace: String = threaded, _ attributes: KeyValuePairs<String, String?> = [:], _ children: [MarkupNode] = []) -> MarkupNode {
        let prefix = [threaded: "p188", slideMoniker: "pc", drawingMoniker: "ac"][namespace]!
        let node = MarkupNode(name: name, namespace: namespace, qualifiedName: prefix + ":" + name, namespaces: [prefix: namespace, "a": NS.a, "r": NS.r])
        for (key, value) in attributes where value != nil { node.set(key, value) }
        node.content = children.map(MarkupNode.Content.node); return node
    }
    static func put(_ child: MarkupNode?, named name: String, in parent: MarkupNode) {
        func rank(_ node: MarkupNode) -> Int { anchors.contains(node.name) ? 0 : order.firstIndex(of: node.name) ?? order.count }
        let slot = order.firstIndex(of: name)!
        parent.content.removeAll { if case .node(let node) = $0 { rank(node) == slot } else { false } }
        guard let child else { return }
        let index = parent.content.firstIndex { if case .node(let node) = $0 { rank(node) > slot } else { false } }
        parent.content.insert(.node(child), at: index ?? parent.content.count)
    }
    /// 協定世界時の日時。ミリ秒より細かい値は丸める。
    static func time(_ date: Date) throws -> String {
        let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
        guard milliseconds.isFinite, abs(milliseconds) < 1e14 else { throw SlideError.invalidModel(detail: "コメントの日時が範囲外です") }
        let seconds = (milliseconds / 1000).rounded(.down)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: seconds))
        guard parts.era == 1, let year = parts.year, year <= 9999 else { throw SlideError.invalidModel(detail: "コメントの日時が範囲外です") }
        func pad(_ value: Int?, _ width: Int = 2) -> String { let text = String(value ?? 0); return String(repeating: "0", count: max(0, width - text.count)) + text }
        return "\(pad(year, 4))-\(pad(parts.month))-\(pad(parts.day))T\(pad(parts.hour)):\(pad(parts.minute)):\(pad(parts.second)).\(pad(Int(milliseconds - seconds * 1000), 3))"
    }
    /// 値から決めるGUID。同じ入力からは同じ番号になる。
    static func guid(_ values: [String]) throws -> String {
        let hash = Array(try Fingerprint.hash(Data(values.joined(separator: "\u{0}").utf8)).uppercased())
        return "{" + [String(hash[0..<8]), String(hash[8..<12]), "8" + String(hash[13..<16]), "8" + String(hash[17..<20]), String(hash[20..<32])].joined(separator: "-") + "}"
    }
}

/// 文書に一つの、コメントの作者の一覧。
final class CommentAuthors {
    let style: CommentStyle
    let path: String
    let root: MarkupNode
    let isNew: Bool
    private(set) var isChanged = false
    init(style: CommentStyle, path: String, root: MarkupNode, isNew: Bool) { self.style = style; self.path = path; self.root = root; self.isNew = isNew }

    private var nodes: [MarkupNode] { root.children.filter { style == .threaded ? $0.namespace == CommentXML.threaded && $0.name == "author" : $0.isP && $0.name == "cmAuthor" } }
    static func value(_ node: MarkupNode) -> SlideComment.Author { .init(node.attr("name") ?? node.attr("id") ?? "", initials: node.attr("initials")) }
    func contains(_ id: String?) -> Bool { nodes.contains { $0.attr("id") == id } }
    /// 名前と頭文字が同じ作者の番号。いなければ加える。
    func id(of author: SlideComment.Author) throws -> String {
        guard !author.name.isEmpty else { throw SlideError.invalidModel(detail: "コメントの作者には名前が必要です") }
        if let node = nodes.first(where: { Self.value($0) == author }), let id = node.attr("id") { return id }
        let used = Set(nodes.compactMap { $0.attr("id") }), id: String
        if style == .threaded {
            var serial = 0, made = ""
            repeat { serial += 1; made = try CommentXML.guid(["author", author.name, author.initials, String(serial)]) } while used.contains(made)
            id = made
            add(["id": id, "name": author.name, "initials": author.initials, "userId": author.name, "providerId": "None"])
        } else {
            let numbers = used.compactMap(UInt32.init); id = String((numbers.max() ?? 0) + (numbers.isEmpty ? 0 : 1))
            let node = PPTXXML(strict: root.namespace == NS.strictP).p("cmAuthor", ["id": id, "name": author.name, "initials": author.initials, "lastIdx": "0", "clrIdx": id])
            root.content.append(.node(node)); isChanged = true
        }
        return id
    }
    /// 新形式の作者を、取り込み元の属性のまま加える。
    func add(_ attributes: [String: String]) {
        let node = CommentXML.node("author"); for (key, value) in attributes where !key.contains("|") { node.set(key, value) }
        root.content.append(.node(node)); isChanged = true
    }
    /// 従来形式の、作者ごとの次の番号。
    func nextIndex(_ author: String, after used: Set<UInt32>) throws -> String {
        guard let node = nodes.first(where: { $0.attr("id") == author }) else { throw SlideError.unsafeEdit(detail: "コメントの作者がありません") }
        let last = max(node.attr("lastIdx").flatMap(UInt32.init) ?? 0, used.max() ?? 0)
        guard last < UInt32.max else { throw SlideError.limitExceeded(detail: "コメントの番号") }
        node.set("lastIdx", String(last + 1)); isChanged = true; return String(last + 1)
    }
}

extension PPTXWriter {
    /// 文書のコメントの形式。既存のコメントに合わせ、なければ保存の設定に従う。
    func commentStyle() -> CommentStyle {
        var types = Set(presentation.packageParts.compactMap(\.contentType))
        if types.isDisjoint(with: [CommentXML.threadedType, CommentXML.classicType]) {
            types = presentation.slides.lazy.compactMap { self.presentation.slideClones[$0.id] }.map { Set($0.contentTypes.values) }.first { !$0.isDisjoint(with: [CommentXML.threadedType, CommentXML.classicType]) } ?? []
        }
        return types.contains(CommentXML.threadedType) ? .threaded : types.contains(CommentXML.classicType) ? .classic : options.commentStyle
    }
    func commentAuthors(_ style: CommentStyle, strict: Bool) throws -> CommentAuthors {
        if let existing = commentAuthorLists[style] { return existing }
        let main = presentation.storage?.mainPart ?? "ppt/presentation.xml"
        let result: CommentAuthors
        if let node = try relationships(main).children.first(where: { style == .threaded ? $0.attr("Type") == CommentXML.authorsRelationship : $0.attr("Type")?.hasSuffix("/relationships/commentAuthors") == true }) {
            guard node.attr("TargetMode") != "External", let target = node.attr("Target") else { throw SlideError.unsafeEdit(detail: "コメントの作者の参照が不正です") }
            let path = try OPCPackage.resolve(target, from: main); result = .init(style: style, path: path, root: try parse(path), isNew: false)
        } else if style == .threaded { result = .init(style: style, path: unique("ppt", "xml"), root: CommentXML.node("authorLst"), isNew: true) }
        else { result = .init(style: style, path: unique("ppt", "xml"), root: PPTXXML(strict: strict).p("cmAuthorLst"), isNew: true) }
        commentAuthorLists[style] = result; return result
    }
    func saveCommentAuthors(_ mainRels: MarkupNode, strict: Bool) throws {
        for (style, authors) in commentAuthorLists.sorted(by: { $0.key.rawValue < $1.key.rawValue }) where authors.isChanged {
            put(authors.path, authors.root.xml, type: authors.isNew ? (style == .threaded ? CommentXML.authorsType : CommentXML.classicAuthorsType) : nil)
            if authors.isNew { try addRelationship(mainRels, type: style == .threaded ? CommentXML.authorsRelationship : "commentAuthors", target: "/" + authors.path, strict: strict) }
        }
    }
    /// スライドのパーツとスライド番号が決まった後に呼ぶ。
    func writeComments(_ slide: Slide, original: Slide?, number: String, strict: Bool) throws {
        let clone = presentation.slideClones[slide.id], before = clone?.baseline ?? original
        guard !slide.comments.isEmpty || before?.comments.isEmpty == false else { return }
        guard clone != nil || before == nil || slide.comments != before?.comments || slide.elements != before?.elements else { return }
        try SlideComments(self, slide: slide, before: before, clone: clone, number: number, strict: strict).write()
    }
}

/// 一枚のスライドのコメント。変わったコメントだけを書き直す。
private final class SlideComments {
    final class Part {
        let path: String, style: CommentStyle, root: MarkupNode, isNew: Bool, editor: PartEditor
        var kept: [MarkupNode] = []
        init(_ path: String, _ style: CommentStyle, _ root: MarkupNode, isNew: Bool, editor: PartEditor) { self.path = path; self.style = style; self.root = root; self.isNew = isNew; self.editor = editor }
        func isComment(_ node: MarkupNode) -> Bool { node.name == "cm" && (style == .threaded ? node.namespace == CommentXML.threaded : node.isP) }
    }
    let writer: PPTXWriter, slide: Slide, before: Slide?, clone: SlideClone?, number: String, strict: Bool, path: String
    let slideRoot: MarkupNode, slideRels: MarkupNode
    private var parts: [Part] = []
    private var elements: [String: Element] = [:]
    /// 図形の番号から、固定先としての要素名と作成IDを引く。
    private var shapes: [String: (name: String, creation: String?)] = [:]
    private var usedIDs: Set<String> = []

    init(_ writer: PPTXWriter, slide: Slide, before: Slide?, clone: SlideClone?, number: String, strict: Bool) throws {
        self.writer = writer; self.slide = slide; self.before = before; self.clone = clone; self.number = number; self.strict = strict
        path = writer.slidePaths[slide.id]!; slideRoot = try writer.parse(path); slideRels = try writer.relationships(path)
        func collect(_ list: [Element]) { for element in list { elements[element.id] = elements[element.id] ?? element; collect(element.children) } }
        collect(slide.elements)
        let names = ["sp": "spMk", "pic": "picMk", "graphicFrame": "graphicFrameMk", "grpSp": "grpSpMk", "cxnSp": "cxnSpMk"]
        func visit(_ parent: MarkupNode) {
            for node in parent.children where node.isP {
                guard let name = names[node.name] else { continue }
                if let common = node.children.first(where: { $0.isP && $0.name.hasPrefix("nv") })?.child("cNvPr"), let id = common.attr("id"), shapes[id] == nil {
                    shapes[id] = (name, common.descendants("creationId", ns: "http://schemas.microsoft.com/office/drawing/2014/main").first?.attr("id"))
                }
                visit(node)
            }
        }
        if let tree = slideRoot.child("cSld")?.child("spTree") { visit(tree) }
        try load()
    }
    /// 読み取りと同じ順番で、原本のパーツを並べる。
    private func load() throws {
        func found(_ style: CommentStyle) -> [MarkupNode] {
            slideRels.children.filter { style == .threaded ? $0.attr("Type") == CommentXML.threadedRelationship : $0.attr("Type")?.hasSuffix("/officeDocument/2006/relationships/comments") == true || $0.attr("Type") == NS.strictR + "/comments" }
                .sorted { ($0.attr("Id") ?? "") < ($1.attr("Id") ?? "") }
        }
        for (style, nodes) in [(CommentStyle.classic, found(.classic)), (.threaded, found(.threaded))] {
            for node in nodes {
                guard node.attr("TargetMode") != "External", let target = node.attr("Target") else { throw SlideError.unsafeEdit(detail: "外部のコメントは編集できません") }
                let part = try OPCPackage.resolve(target, from: path), root = try writer.parse(part)
                guard root.name == "cmLst", style == .threaded ? root.namespace == CommentXML.threaded : root.isP else { throw SlideError.unsafeEdit(detail: "このコメント形式は編集できません") }
                parts.append(.init(part, style, root, isNew: false, editor: try PartEditor(writer, path: part, root: root, slideID: slide.id)))
            }
        }
    }
    private func lose(_ message: String, _ part: Part) { writer.warnings.add(.droppedContent, part: part.path, element: "cm", message: message, feature: "REV-001", slideID: slide.id) }

    func write() throws {
        var originals = before?.comments ?? []
        // 取り込み先と形式が違うときは、取り込み先の形式で作り直す。
        let target = writer.commentStyle()
        var discarded: [Part] = []
        if clone != nil, parts.contains(where: { $0.style != target }) { discarded = parts; parts = []; originals = [] }
        let slots = parts.flatMap { part in part.root.children.filter(part.isComment).map { (part, $0) } }
        guard slots.count == originals.count else { throw SlideError.unsafeEdit(detail: "コメントと原本の対応が不明です") }
        for (part, node) in slots where part.style == .threaded { for item in [node] + replies(of: node) { if let id = item.attr("id") { usedIDs.insert(id) } } }
        let old = Dictionary(zip(originals.map(\.id), zip(originals, slots)).map { ($0, ($1.0, $1.1.0, $1.1.1)) }, uniquingKeysWith: { first, _ in first })
        guard Set(slide.comments.map(\.id)).count == slide.comments.count else { throw SlideError.invalidModel(detail: "コメントのIDが重複しています") }
        if clone != nil { for (index, slot) in slots.enumerated() { try adopt(slot.1, originals[index], in: slot.0) } }
        for comment in slide.comments {
            try OperationCancellation.check()
            if let (previous, part, node) = old[comment.id] {
                if part.style == .threaded { try patch(node, comment, from: previous, in: part) } else { try patchClassic(node, comment, from: previous, in: part) }
                part.kept.append(node)
            } else {
                let part = try parts.last(where: { $0.style == target }) ?? parts.last ?? addPart(target)
                part.kept.append(try part.style == .threaded ? make(comment, in: part) : makeClassic(comment, in: part))
            }
        }
        for part in parts { try save(part) }
        for part in discarded { try detach(part) }
        if try writer.parse(path).xml != slideRoot.xml { writer.put(path, slideRoot.xml) }
        try writer.saveRelationships(path, slideRels)
    }
    private func addPart(_ style: CommentStyle) throws -> Part {
        guard style == .classic || !strict else { throw SlideError.unsafeEdit(detail: "Strict文書への新形式のコメントの追加は未対応です。commentStyleに.classicを指定してください") }
        let path = writer.unique("ppt/comments", "xml"), root = style == .threaded ? CommentXML.node("cmLst") : PPTXXML(strict: strict).p("cmLst")
        writer.put(path, root.xml, type: style == .threaded ? CommentXML.threadedType : CommentXML.classicType)
        let part = Part(path, style, root, isNew: true, editor: try PartEditor(writer, path: path, root: root, slideID: slide.id)); parts.append(part); return part
    }
    private func save(_ part: Part) throws {
        let first = part.root.content.firstIndex { if case .node(let node) = $0 { part.isComment(node) } else { false } } ?? part.root.content.count
        part.root.content.removeAll { if case .node(let node) = $0 { part.isComment(node) } else { false } }
        part.root.content.insert(contentsOf: part.kept.map(MarkupNode.Content.node), at: min(first, part.root.content.count))
        guard !part.root.children.isEmpty else { try detach(part); return }
        if try writer.parse(part.path).xml != part.root.xml { writer.put(part.path, part.root.xml) }
        try writer.saveRelationships(part.path, part.editor.rels)
        guard part.isNew else { return }
        let id = try writer.addRelationship(slideRels, type: part.style == .threaded ? CommentXML.threadedRelationship : "comments", target: "/" + part.path, strict: strict)
        guard part.style == .threaded else { return }
        let reference = CommentXML.node("commentRel"); reference.setRel("id", id)
        let xml = PPTXXML(strict: strict), list: MarkupNode
        if let existing = slideRoot.child("extLst") { list = existing } else { list = xml.p("extLst"); slideRoot.content.append(.node(list)) }
        list.content.append(.node(xml.p("ext", ["uri": CommentXML.extensionID], [reference])))
    }
    /// コメントのなくなったパーツと、スライドからの参照を取り除く。
    private func detach(_ part: Part) throws {
        let ids = Set(slideRels.children.filter { $0.attr("TargetMode") != "External" && $0.attr("Target").flatMap { try? OPCPackage.resolve($0, from: path) } == part.path }.compactMap { $0.attr("Id") })
        writer.removeRelationships(path, slideRels, to: [part.path]); writer.removePart(part.path)
        guard let list = slideRoot.child("extLst") else { return }
        list.content.removeAll { if case .node(let item) = $0 { item.descendants("commentRel", ns: CommentXML.threaded).contains { $0.rel("id").map(ids.contains) == true } } else { false } }
        if list.children.isEmpty { slideRoot.remove(["extLst"]) }
    }

    // MARK: 新形式

    private func replies(of node: MarkupNode) -> [MarkupNode] { node.child("replyLst", ns: CommentXML.threaded)?.children.filter { $0.namespace == CommentXML.threaded && $0.name == "reply" } ?? [] }
    private func authorID(_ author: SlideComment.Author, _ part: Part) throws -> String { try writer.commentAuthors(part.style, strict: strict).id(of: author) }
    private func created(_ date: Date?) throws -> String {
        guard let date else { throw SlideError.invalidModel(detail: "新形式のコメントには日時が必要です") }
        return try CommentXML.time(date)
    }
    private func newID(_ values: [String]) throws -> String {
        var serial = 0, id = ""
        repeat { serial += 1; id = try CommentXML.guid([path, String(serial)] + values) } while !usedIDs.insert(id).inserted
        return id
    }
    private func body(_ text: TextBody, in part: Part) throws -> MarkupNode {
        let made = try part.editor.text().make(text, p: true), node = CommentXML.node("txBody"); node.content = made.content; return node
    }
    private func make(_ comment: SlideComment, in part: Part) throws -> MarkupNode {
        let time = try created(comment.created)
        let node = CommentXML.node("cm", CommentXML.threaded, ["id": try newID([comment.author.name, time, comment.text.plainText]), "authorId": try authorID(comment.author, part),
            "status": comment.isResolved ? "resolved" : nil, "created": time], [try anchor(comment.anchor)])
        if let position = comment.position { node.content.append(.node(try point(position, scale: 12_700, CommentXML.node("pos")))) }
        if !comment.replies.isEmpty { node.content.append(.node(CommentXML.node("replyLst", CommentXML.threaded, [:], try comment.replies.map { try make($0, in: part) }))) }
        node.content.append(.node(try body(comment.text, in: part))); return node
    }
    private func make(_ reply: SlideComment.Reply, in part: Part) throws -> MarkupNode {
        let time = try created(reply.created)
        return CommentXML.node("reply", CommentXML.threaded, ["id": try newID([reply.author.name, time, reply.text.plainText]), "authorId": try authorID(reply.author, part), "created": time], [try body(reply.text, in: part)])
    }
    private func patch(_ node: MarkupNode, _ comment: SlideComment, from old: SlideComment, in part: Part) throws {
        try patchCommon(node, author: (old.author, comment.author), created: (old.created, comment.created), text: (old.text, comment.text), in: part)
        if comment.isResolved != old.isResolved { node.set("status", comment.isResolved ? "resolved" : nil) }
        if comment.position != old.position { CommentXML.put(try comment.position.map { try point($0, scale: 12_700, CommentXML.node("pos")) }, named: "pos", in: node) }
        try refreshAnchor(node, comment, from: old)
        guard comment.replies != old.replies else { return }
        let nodes = replies(of: node)
        guard nodes.count == old.replies.count else { throw SlideError.unsafeEdit(detail: "返信と原本の対応が不明です") }
        let known = Dictionary(zip(old.replies.map(\.id), zip(old.replies, nodes)), uniquingKeysWith: { first, _ in first })
        let updated = try comment.replies.map { reply -> MarkupNode in
            guard let (previous, node) = known[reply.id] else { return try make(reply, in: part) }
            try patchCommon(node, author: (previous.author, reply.author), created: (previous.created, reply.created), text: (previous.text, reply.text), in: part); return node
        }
        if updated.isEmpty { CommentXML.put(nil, named: "replyLst", in: node); return }
        let list = node.child("replyLst", ns: CommentXML.threaded) ?? CommentXML.node("replyLst")
        list.content = updated.map(MarkupNode.Content.node); CommentXML.put(list, named: "replyLst", in: node)
    }
    private func patchCommon(_ node: MarkupNode, author: (SlideComment.Author, SlideComment.Author), created: (Date?, Date?), text: (TextBody, TextBody), in part: Part) throws {
        if author.0 != author.1 { node.set("authorId", try authorID(author.1, part)) }
        if created.0 != created.1 { node.set("created", try self.created(created.1)) }
        guard text.0 != text.1 else { return }
        guard let body = node.child("txBody", ns: CommentXML.threaded) else { throw SlideError.unsafeEdit(detail: "コメントの本文がありません") }
        try part.editor.text().patch(body, from: text.0, to: text.1)
    }
    private func point(_ point: Point, scale: Double, _ node: MarkupNode) throws -> MarkupNode {
        for (key, value) in [("x", point.x), ("y", point.y)] {
            guard value.isFinite, abs(value * scale) < Double(Int32.max) else { throw SlideError.invalidModel(detail: "コメントの位置が範囲外です") }
            node.set(key, String(Int64((value * scale).rounded())))
        }
        return node
    }

    // MARK: 固定先

    private func anchor(_ value: SlideComment.Anchor) throws -> MarkupNode {
        let creation = slideRoot.child("cSld")?.descendants("creationId", ns: "http://schemas.microsoft.com/office/powerpoint/2010/main").first?.attr("val")
        let head = [CommentXML.node("docMk", CommentXML.slideMoniker), CommentXML.node("sldMk", CommentXML.slideMoniker, ["cId": creation, "sldId": number])]
        func shape(_ id: String) throws -> MarkupNode {
            guard elements[id] != nil else { throw SlideError.invalidModel(detail: "コメントの固定先の要素がスライドにありません") }
            guard let number = writer.shapeNumbers[slide.id]?[id] ?? (UInt32(id) == nil ? nil : id), let shape = shapes[number] else { throw SlideError.unsafeEdit(detail: "この要素にはコメントを固定できません") }
            return CommentXML.node(shape.name, CommentXML.drawingMoniker, ["id": number, "creationId": shape.creation])
        }
        switch value {
        case .slide: return CommentXML.node("sldMkLst", CommentXML.slideMoniker, [:], head)
        case .element(let id): return CommentXML.node("deMkLst", CommentXML.drawingMoniker, [:], head + [try shape(id)])
        case .text(let range, let id):
            let node = try shape(id)
            guard let text = elements[id]?.text else { throw SlideError.invalidModel(detail: "文字の範囲へのコメントは、文字のある図形だけに付けられます") }
            let units = try text.utf16Range(of: range)
            return CommentXML.node("txMkLst", CommentXML.drawingMoniker, [:], head + [node, CommentXML.node("txMk", CommentXML.drawingMoniker, ["cp": String(units.lowerBound), "len": String(units.count)])])
        }
    }
    private func previousText(_ id: String) -> TextBody? {
        func find(_ list: [Element]) -> Element? { list.lazy.compactMap { $0.id == id ? $0 : find($0.children) }.first }
        return before.flatMap { find($0.elements) }?.text
    }
    /// 固定先が変わったか、固定先の図形や文字が変わったときだけ書き直す。
    private func refreshAnchor(_ node: MarkupNode, _ comment: SlideComment, from old: SlideComment) throws {
        guard let existing = node.children.first(where: { CommentXML.anchors.contains($0.name) }) else {
            if comment.anchor != old.anchor { throw SlideError.unsafeEdit(detail: "このコメントの固定先は変更できません") }
            return
        }
        var value = comment.anchor
        if value == old.anchor {
            // 指した文字がなくなったら、図形へ固定し直す。
            if case .text(let range, let id) = value, let element = elements[id], element.text != previousText(id), (try? element.text?.utf16Range(of: range)) ?? nil == nil {
                value = .element(id)
                writer.warnings.add(.rewrittenContent, part: path, element: "txMk", message: "指していた文字がなくなったため、コメントを図形へ固定し直しました", feature: "REV-001", slideID: slide.id, elementID: id)
            }
            switch value { case .slide: if clone == nil { return }; case .element(let id), .text(_, let id): if elements[id] == nil { _ = try anchor(value) } }
        }
        let made = try anchor(value)
        func signature(_ node: MarkupNode) -> [String] {
            node.children.flatMap { child -> [String] in
                let keys = ["sldMk": ["sldId", "cId"], "txMk": ["cp", "len"], "context": [], "docMk": []][child.name] ?? ["id", "creationId"]
                return child.name == "docMk" ? [] : [child.name] + keys.map { child.attr($0) ?? "" }
            }
        }
        if existing.name == made.name, signature(existing) == signature(made) {
            // 文字の内容から作った照合用の値は、文字が変わると合わなくなる。
            if value == old.anchor, case .text(_, let id) = value, previousText(id)?.plainText != elements[id]?.text?.plainText { CommentXML.put(made, named: "anchor", in: node) }
            return
        }
        CommentXML.put(made, named: "anchor", in: node)
    }

    // MARK: 従来形式

    private func classicIndices(_ author: String) -> Set<UInt32> {
        Set(parts.flatMap { part in (part.root.children.filter(part.isComment) + part.kept).filter { $0.attr("authorId") == author }.compactMap { $0.attr("idx").flatMap(UInt32.init) } })
    }
    private func setClassicAuthor(_ node: MarkupNode, _ author: SlideComment.Author, _ part: Part) throws {
        let id = try authorID(author, part)
        node.set("authorId", id); node.set("idx", try writer.commentAuthors(.classic, strict: strict).nextIndex(id, after: classicIndices(id)))
    }
    private func reportClassic(_ comment: SlideComment, from old: SlideComment?, in part: Part) {
        if comment.anchor != old?.anchor, comment.anchor != .slide { lose("従来形式のコメントは、要素や文字に固定できません", part) }
        if comment.replies != old?.replies ?? [], !comment.replies.isEmpty { lose("従来形式のコメントには、返信を保存できません", part) }
        if comment.isResolved { lose("従来形式のコメントには、解決を保存できません", part) }
        if comment.text != old?.text, comment.text != TextBody(comment.text.plainText) { lose("従来形式のコメントには、文字の書式を保存できません", part) }
    }
    private func classicPosition(_ comment: SlideComment) -> Point {
        if let position = comment.position { return position }
        switch comment.anchor { case .slide: return .init(x: 0, y: 0); case .element(let id), .text(_, let id): return elements[id]?.frame.map { Point(x: $0.x, y: $0.y) } ?? .init(x: 0, y: 0) }
    }
    private func makeClassic(_ comment: SlideComment, in part: Part) throws -> MarkupNode {
        reportClassic(comment, from: nil, in: part)
        let xml = PPTXXML(strict: strict), text = xml.p("text"); text.content = [.text(comment.text.plainText)]
        let node = xml.p("cm", ["dt": try comment.created.map(CommentXML.time)], [try point(classicPosition(comment), scale: 8, xml.p("pos")), text])
        try setClassicAuthor(node, comment.author, part); return node
    }
    private func patchClassic(_ node: MarkupNode, _ comment: SlideComment, from old: SlideComment, in part: Part) throws {
        guard comment != old else { return }
        reportClassic(comment, from: old, in: part)
        if comment.author != old.author { try setClassicAuthor(node, comment.author, part) }
        if comment.created != old.created { node.set("dt", try comment.created.map(CommentXML.time)) }
        if comment.text != old.text {
            guard let text = node.child("text") else { throw SlideError.unsafeEdit(detail: "コメントの本文がありません") }
            text.content = [.text(comment.text.plainText)]
        }
        if comment.position != old.position { node.put(try point(comment.position ?? .init(x: 0, y: 0), scale: 8, PPTXXML(strict: strict).p("pos")), named: "pos", order: ["pos", "text", "extLst"]) }
    }

    // MARK: 取り込み

    /// 取り込んだコメントを、取り込み先の作者と番号に合わせる。
    private func adopt(_ node: MarkupNode, _ comment: SlideComment, in part: Part) throws {
        let authors = try writer.commentAuthors(part.style, strict: strict)
        guard part.style == .threaded else { try setClassicAuthor(node, comment.author, part); return }
        let items = [(node, comment.author)] + zip(replies(of: node), comment.replies.map(\.author))
        for (item, author) in items where !authors.contains(item.attr("authorId")) {
            if let source = item.attr("authorId").flatMap({ clone?.commentAuthors?[$0] }), source["id"] != nil, source["name"] != nil { authors.add(source) } else { item.set("authorId", try authors.id(of: author)) }
        }
    }
}
