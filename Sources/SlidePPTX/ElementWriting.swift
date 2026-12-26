import Foundation
import SlideCore

/// 一つのパーツの中で、要素を作り、元のノードを編集する。
final class PartEditor {
    let writer: PPTXWriter
    let path: String
    let slideID: String?
    let strict: Bool
    let rels: MarkupNode
    private var ids: Set<String>
    private var fieldIDs: Set<String>
    private var fieldSerial = 0
    /// 編集前のスライドにあった要素のID。別のグループへ移しても、接続やアニメーションからの参照が切れないように番号を保つ。
    var originalIDs: Set<String> = []
    /// スライドが継承するレイアウトとマスター。レイアウトとマスターのパーツではnil。
    var inheritance: SlideInheritance?
    var isLayout = false
    /// モデルのIDから、書いた図形のIDを引く。
    private(set) var written: [String: String] = [:]
    /// 接続先のIDは、全要素を書いた後に決まる。
    private var connections: [(node: MarkupNode, name: String, end: Connector.End)] = []

    /// rootは編集する既存のパーツ。新しいパーツではnil。
    init(_ writer: PPTXWriter, path: String, root: MarkupNode?, slideID: String?, strict: Bool = false) throws {
        self.writer = writer; self.path = path; self.slideID = slideID
        self.strict = root.map { $0.namespace == NS.strictP } ?? strict; rels = try writer.relationships(path)
        ids = Set(root?.descendants("cNvPr").compactMap { $0.attr("id") } ?? []); ids.insert("1")
        fieldIDs = Set(root?.descendants("fld").compactMap { $0.attr("id") } ?? [])
    }
    private func nextID() -> String { var n = 2; while !ids.insert(String(n)).inserted { n += 1 }; return String(n) }
    /// パーツのパスと連番から決める。同じ入力からは同じIDになる。
    private func fieldID() throws -> String {
        while true {
            fieldSerial += 1
            let hash = Array(try Fingerprint.hash(Data("\(path)#\(fieldSerial)".utf8)).uppercased())
            let id = "{" + String(hash[0..<8]) + "-" + String(hash[8..<12]) + "-8" + String(hash[13..<16]) + "-8" + String(hash[17..<20]) + "-" + String(hash[20..<32]) + "}"
            if fieldIDs.insert(id).inserted { return id }
        }
    }
    func xml(elementID: String? = nil) -> PPTXXML {
        .init(strict: strict, assetID: { try self.writer.assetID($0, rels: self.rels, strict: self.strict) }) { self.lose($0, $1, feature: $2, elementID: elementID) }
    }
    func text(elementID: String? = nil) -> TextPatcher {
        .init(xml: xml(elementID: elementID), link: { try self.writer.linkID($0, from: self.path, rels: self.rels, strict: self.strict) }, fieldID: fieldID) { element in
            self.lose(element, "未対応の行内要素が、段落と一緒に出力から消えます", feature: "TXT-002", elementID: elementID)
        }
    }
    func lose(_ element: String, _ message: String, feature: FeatureID, elementID: String?) {
        writer.warnings.add(.droppedContent, part: path, element: element, message: message, feature: feature, slideID: slideID, elementID: elementID)
    }

    // MARK: 作成

    func make(_ e: Element) throws -> MarkupNode {
        try OperationCancellation.check()
        try checkSolid(e, comparedTo: nil)
        try checkPlaceholder(e)
        let e = try inheritance.map { try e.placed(in: $0) } ?? e
        guard e.frame != nil || e.placeholder != nil else { throw SlideError.invalidModel(detail: "新規要素にはframeが必要です") }
        let xml = xml(elementID: e.id), id = originalIDs.contains(e.id) && UInt32(e.id) != nil ? e.id : nextID(); written[e.id] = id
        let common = xml.p("cNvPr", ["id": id, "name": e.name, "descr": e.alternativeText, "hidden": e.isHidden ? "1" : nil])
        try patchCommon(common, e, from: nil)
        func properties(_ geometry: ShapeGeometry) throws -> MarkupNode {
            let node = xml.p("spPr")
            if e.frame != nil { node.content.append(.node(xml.transform(e))) }
            if e.placeholder == nil || geometry != .inherited { node.content.append(.node(try xml.geometry(geometry))) }
            try xml.patchFill(node, from: nil, to: e.fill, order: PPTXXML.shapeOrder)
            try xml.patchStroke(in: node, named: "ln", from: nil, to: e.stroke, order: PPTXXML.shapeOrder)
            try xml.patchEffects(in: node, from: nil, to: e.effects, order: PPTXXML.shapeOrder)
            try xml.patchSolid(in: node, scene: (nil, e.scene3D), shape: (nil, e.shape3D), order: PPTXXML.shapeOrder); return node
        }
        let holder = xml.p("nvPr"); patchPlaceholder(holder, to: e, xml: xml)
        /// 枠はグループに入れられない。
        func locks(_ name: String) -> [MarkupNode] { e.placeholder == nil ? [] : [xml.a(name, ["noGrp": "1"])] }
        switch e.content {
        case .shape(let shape):
            let node = xml.p("sp", [:], [xml.p("nvSpPr", [:], [common, xml.p("cNvSpPr", ["txBox": shape.isTextBox ? "1" : nil], locks("spLocks")), holder]), try properties(shape.geometry)])
            if let body = shape.text { node.content.append(.node(try text(elementID: e.id).make(body, p: true))) }
            return node
        case .connector(let connector):
            let ends = xml.p("cNvCxnSpPr"); connect(ends, "stCxn", connector.start); connect(ends, "endCxn", connector.end)
            return xml.p("cxnSp", [:], [xml.p("nvCxnSpPr", [:], [common, ends, xml.p("nvPr")]), try properties(connector.geometry)])
        case .image(let image):
            let picture = xml.p("blipFill", [:], [xml.a("stretch", [:], [xml.a("fillRect")])]); try xml.patchPicture(picture, from: nil, to: image)
            return xml.p("pic", [:], [xml.p("nvPicPr", [:], [common, xml.p("cNvPicPr", [:], [xml.a("picLocks", ["noGrp": e.placeholder == nil ? nil : "1", "noChangeAspect": "1"])]), holder]),
                picture, try properties(image.mask)])
        case .table(let table):
            guard e.effects == nil else { throw SlideError.unsafeEdit(detail: "表の効果の保存は未対応です") }
            guard e.fill == nil, e.stroke == nil else { throw SlideError.unsafeEdit(detail: "表の塗りと線はセルに指定します") }
            let data = xml.a("graphicData", ["uri": xml.strict ? "http://purl.oclc.org/ooxml/drawingml/table" : "http://schemas.openxmlformats.org/drawingml/2006/table"], [try text(elementID: e.id).make(table)])
            return xml.p("graphicFrame", [:], [xml.p("nvGraphicFramePr", [:], [common, xml.p("cNvGraphicFramePr", [:], locks("graphicFrameLocks")), holder]), xml.transform(e, p: true), xml.a("graphic", [:], [data])])
        case .group(let group):
            guard group.childFrame.width > 0, group.childFrame.height > 0 else { throw SlideError.invalidModel(detail: "新規グループには正のchildFrameが必要です") }
            guard e.stroke == nil else { throw SlideError.unsafeEdit(detail: "グループには線を指定できません") }
            let properties = xml.p("grpSpPr", [:], [xml.transform(e, childFrame: group.childFrame)])
            try xml.patchFill(properties, from: nil, to: e.fill, order: PPTXXML.shapeOrder)
            try xml.patchEffects(in: properties, from: nil, to: e.effects, order: PPTXXML.shapeOrder)
            try xml.patchSolid(in: properties, scene: (nil, e.scene3D), shape: (nil, nil), order: PPTXXML.shapeOrder)
            return xml.p("grpSp", [:], [xml.p("nvGrpSpPr", [:], [common, xml.p("cNvGrpSpPr"), xml.p("nvPr")]), properties] + (try group.children.map(make)))
        case .opaque: throw SlideError.unsafeEdit(detail: "未解釈の要素は別の場所へコピーできません")
        case .chart(let chart):
            guard e.fill == nil, e.stroke == nil, e.effects == nil else { throw SlideError.unsafeEdit(detail: "チャートの要素の塗り・線・効果の保存は未対応です") }
            let reference = xml.c("chart"); reference.setRel("id", try ChartEditor.create(chart, for: self, elementID: e.id), strict: strict)
            let data = xml.a("graphicData", ["uri": reference.namespace], [reference])
            return xml.p("graphicFrame", [:], [xml.p("nvGraphicFramePr", [:], [common, xml.p("cNvGraphicFramePr", [:], locks("graphicFrameLocks")), holder]), xml.transform(e, p: true), xml.a("graphic", [:], [data])])
        case .media(let media): return try makeMedia(media, e, common: common, holder: holder, xml: xml, properties: properties)
        case .model3D(let model): return try makeModel3D(model, e, common: common, xml: xml)
        case .diagram: throw SlideError.unsafeEdit(detail: "\(e.content.name)の作成は未対応です")
        }
    }
    /// 立体を持てるのは、図形・線・画像・音声と動画の表紙。グループは見る向きだけを持つ。
    private func checkSolid(_ e: Element, comparedTo o: Element?) throws {
        guard e.scene3D != o?.scene3D || e.shape3D != o?.shape3D else { return }
        switch e.content {
        case .shape, .connector, .image, .media: break
        case .group: guard e.shape3D == o?.shape3D else { throw SlideError.unsafeEdit(detail: "グループには厚みと素材を指定できません") }
        default: throw SlideError.unsafeEdit(detail: "\(e.content.name)には立体を指定できません")
        }
    }

    // MARK: プレースホルダー

    private func checkPlaceholder(_ e: Element) throws {
        guard let placeholder = e.placeholder else { return }
        guard placeholder.kind.rawValue.wholeMatch(of: /[A-Za-z]+/) != nil, Self.placeholderKinds.contains(placeholder.kind.rawValue) else { throw SlideError.invalidModel(detail: "未知の種類のプレースホルダーです") }
        guard placeholder.index.map({ UInt32(exactly: $0) != nil }) ?? true else { throw SlideError.invalidModel(detail: "プレースホルダーの番号が範囲外です") }
        guard placeholder.accepts(e.content) else { throw SlideError.invalidModel(detail: "この種類のプレースホルダーに\(e.content.name)は入れられません") }
        if let inheritance { guard !inheritance.sources(of: placeholder).isEmpty else { throw SlideError.invalidModel(detail: "レイアウトに対応するプレースホルダーがありません") } }
    }
    private static let placeholderKinds: Set<String> = ["title", "body", "ctrTitle", "subTitle", "dt", "sldNum", "ftr", "hdr", "obj", "chart", "tbl", "clipArt", "dgm", "media", "sldImg", "pic"]
    private func patchPlaceholder(_ parent: MarkupNode, to e: Element, xml: PPTXXML) {
        guard let placeholder = e.placeholder else { parent.remove(["ph"]); return }
        let node = parent.child("ph") ?? xml.p("ph")
        node.set("type", placeholder.kind == .object ? nil : placeholder.kind.rawValue); node.set("idx", placeholder.index.map(String.init))
        if isLayout, parent.child("ph") == nil, !placeholder.isFurniture, !e.plainText.isEmpty { node.set("hasCustomPrompt", "1") }
        if parent.child("ph") == nil { parent.insert(node, order: ["ph", "audioCd", "wavAudioFile", "audioFile", "videoFile", "quickTimeFile", "custDataLst", "extLst"]) }
    }

    // MARK: 接続

    /// 書いた図形の番号。
    func shapeID(of element: String) -> String? { written[element] ?? (UInt32(element) == nil ? nil : element) }
    private func connect(_ node: MarkupNode, _ name: String, _ end: Connector.End) {
        if case .point = end { node.remove([name]) } else { connections.append((node, name, end)) }
    }
    /// 全要素を書いた後に呼ぶ。elementsはスライドの全要素。
    func resolveConnections(in elements: [Element]) throws {
        guard !connections.isEmpty else { return }
        func all(_ elements: [Element]) -> [Element] { elements.flatMap { [$0] + all($0.children) } }
        let targets = Dictionary(all(elements).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), xml = xml()
        for (node, name, end) in connections {
            let id: String
            switch end { case .point: continue; case .edge(_, let target), .site(_, let target): id = target }
            guard let target = targets[id], let index = try target.siteIndex(end) else { throw SlideError.invalidModel(detail: "接続先の要素がスライドにありません") }
            if case .connector = target.content { throw SlideError.invalidModel(detail: "接続線には接続できません") }
            guard let number = shapeID(of: id) else { throw SlideError.unsafeEdit(detail: "接続先の要素に図形のIDがありません") }
            node.put(xml.a(name, ["id": number, "idx": String(index)]), named: name, order: ["cxnSpLocks", "stCxn", "endCxn", "extLst"])
        }
        connections = []
    }

    // MARK: 編集

    func patch(_ elements: [Element], original: [Element], parent: MarkupNode) throws {
        let isHeader = { (node: MarkupNode) in node.isP && ["nvGrpSpPr", "grpSpPr"].contains(node.name) }
        let nodes = parent.children.filter { !isHeader($0) }
        guard nodes.count == original.count else { throw SlideError.unsafeEdit(detail: "図形と原本ノードの対応が不明です") }
        let old = Dictionary(uniqueKeysWithValues: zip(original, nodes).map { ($0.id, ($0, $1)) })
        var result: [MarkupNode] = []
        for e in elements {
            try OperationCancellation.check()
            guard let (before, node) = old[e.id] else { result.append(try make(e)); continue }
            // 枠の中身を入れ替えるときは、番号を保って作り直す。
            if e.content.name != before.content.name, before.placeholder != nil {
                switch before.content { case .shape, .image, .table: break; default: throw SlideError.unsafeEdit(detail: "\(before.content.name)の入ったプレースホルダーの内容の種類は変更できません") }
                for body in node.descendants("txBody") { text(elementID: e.id).reportRemoval(body) }
                result.append(try make(e)); continue
            }
            if e != before { try patch(e, original: before, node: node) }
            result.append(node)
        }
        let kept = Set(elements.map(\.id))
        for (element, node) in zip(original, nodes) where !kept.contains(element.id) { for body in node.descendants("txBody") { text(elementID: element.id).reportRemoval(body) } }
        parent.content = (parent.children.filter(isHeader) + result).map(MarkupNode.Content.node)
    }
    private func patch(_ e: Element, original o: Element, node outer: MarkupNode) throws {
        // 3Dモデルは、互換用の包みの中の枠を編集する。
        let node = Model3DXML.frame(in: outer) ?? outer, picture = node === outer ? nil : Model3DXML.fallback(in: outer)
        guard e.content.name == o.content.name else { throw SlideError.unsafeEdit(detail: "要素の種類の変更は未対応です") }
        try checkSolid(e, comparedTo: o)
        let xml = xml(elementID: e.id)
        if e.placeholder != o.placeholder {
            try checkPlaceholder(e)
            guard let head = node.children.first(where: { $0.isP && $0.name.hasPrefix("nv") }), let holder = head.child("nvPr") else { throw SlideError.unsafeEdit(detail: "この要素のプレースホルダーの変更は未対応です") }
            patchPlaceholder(holder, to: e, xml: xml)
            for lock in head.children.flatMap(\.children) where lock.isA && ["spLocks", "picLocks", "graphicFrameLocks"].contains(lock.name) { lock.set("noGrp", e.placeholder == nil ? nil : "1") }
        }
        if e.name != o.name || e.alternativeText != o.alternativeText || e.isHidden != o.isHidden || e.link != o.link || e.isDecorative != o.isDecorative {
            guard let common = node.children.first(where: { $0.isP && $0.name.hasPrefix("nv") })?.child("cNvPr") else { throw SlideError.unsafeEdit(detail: "この要素の名前・代替文・表示・リンク・装飾の変更は未対応です") }
            if e.name != o.name { common.set("name", e.name) }
            if e.alternativeText != o.alternativeText { common.set("descr", e.alternativeText) }
            if e.isHidden != o.isHidden { common.set("hidden", e.isHidden ? "1" : nil) }
            try patchCommon(common, e, from: o)
            if let picture { try syncFallback(picture, from: node) }
        }
        try patchPlacement(e, original: o, node: node)
        if e.fill != o.fill || e.stroke != o.stroke || e.effects != o.effects || e.scene3D != o.scene3D || e.shape3D != o.shape3D {
            let properties = try properties(of: node, e)
            if e.fill != o.fill { try xml.patchFill(properties, from: o.fill, to: e.fill, order: PPTXXML.shapeOrder) }
            if e.stroke != o.stroke {
                if case .group = e.content { throw SlideError.unsafeEdit(detail: "グループには線を指定できません") }
                try xml.patchStroke(in: properties, named: "ln", from: o.stroke, to: e.stroke, order: PPTXXML.shapeOrder)
            }
            try xml.patchEffects(in: properties, from: o.effects, to: e.effects, order: PPTXXML.shapeOrder)
            try xml.patchSolid(in: properties, scene: (o.scene3D, e.scene3D), shape: (o.shape3D, e.shape3D), order: PPTXXML.shapeOrder)
        }
        switch (e.content, o.content) {
        case (.shape(let new), .shape(let old)):
            guard new.isTextBox == old.isTextBox else { throw SlideError.unsafeEdit(detail: "図形とテキストボックスの変換は未対応です") }
            if new.geometry != old.geometry { try xml.patchGeometry(properties(of: node, e), from: old.geometry, to: new.geometry) }
            guard new.text != old.text else { break }
            // 案内文を変えると、アプリの標準の文の代わりに表示される。
            if isLayout, let placeholder = e.placeholder, !placeholder.isFurniture, new.text?.plainText != old.text?.plainText { node.child("nvSpPr")?.child("nvPr")?.child("ph")?.set("hasCustomPrompt", new.text?.plainText.isEmpty == false ? "1" : nil) }
            let patcher = text(elementID: e.id), existing = node.child("txBody")
            if let body = new.text {
                if let existing { try patcher.patch(existing, from: old.text ?? .init(), to: body) }
                else { node.insert(try patcher.make(body, p: true), order: ["nvSpPr", "spPr", "style", "txBody", "extLst"]) }
            } else if let existing { patcher.reportRemoval(existing); node.remove(["txBody"]) }
        case (.connector(let new), .connector(let old)):
            func isSame(_ a: Connector.End, _ b: Connector.End) -> Bool { if case .point = a, case .point = b { true } else { a == b } }
            for (name, before, after) in [("stCxn", old.start, new.start), ("endCxn", old.end, new.end)] where !isSame(before, after) {
                guard let ends = node.child("nvCxnSpPr")?.child("cNvCxnSpPr") else { throw SlideError.unsafeEdit(detail: "接続線の原本構造がありません") }
                connect(ends, name, after)
            }
            if new.geometry != old.geometry { try xml.patchGeometry(properties(of: node, e), from: old.geometry, to: new.geometry) }
        case (.image(let new), .image(let old)):
            guard new != old else { break }
            guard let picture = node.child("blipFill"), picture.child("blip") != nil else { throw SlideError.unsafeEdit(detail: "画像の原本構造がありません") }
            try xml.patchPicture(picture, from: old, to: new)
            if new.mask != old.mask {
                guard new.mask != .inherited else { throw SlideError.invalidModel(detail: "画像には切り抜く形が必要です") }
                try xml.patchGeometry(properties(of: node, e), from: old.mask, to: new.mask)
            }
        case (.table(let new), .table(let old)):
            guard new != old else { break }
            guard let table = node.child("graphic")?.child("graphicData")?.child("tbl") else { throw SlideError.unsafeEdit(detail: "表構造がありません") }
            try text(elementID: e.id).patch(table, from: old, to: new)
        case (.chart(let new), .chart(let old)):
            guard new != old else { break }
            guard let id = node.child("graphic")?.child("graphicData")?.children.first(where: { chartNamespaces.contains($0.namespace) && $0.name == "chart" })?.rel("id") else { throw SlideError.unsafeEdit(detail: "チャートの原本構造がありません") }
            try ChartEditor.patch(relationship: id, from: old, to: new, for: self, elementID: e.id)
        case (.diagram(let new), .diagram(let old)):
            guard new != old else { break }
            guard let id = node.child("graphic")?.child("graphicData")?.children.first(where: { diagramNamespaces.contains($0.namespace) && $0.name == "relIds" })?.rel("dm") else { throw SlideError.unsafeEdit(detail: "図解の原本構造がありません") }
            try DiagramEditor.patch(relationship: id, from: old, to: new, for: self)
        case (.media(let new), .media(let old)): if new != old { try patchMedia(new, from: old, e, node: node) }
        case (.model3D(let new), .model3D(let old)): try patchModel3D(new, from: old, e, original: o, node: node, picture: picture)
        case (.group(let new), .group(let old)): if new.children != old.children { try patch(new.children, original: old.children, parent: node) }
        default: guard e.content == o.content else { throw SlideError.unsafeEdit(detail: "\(e.content.name)の内容の変更は未対応です") }
        }
    }
    private func properties(of node: MarkupNode, _ e: Element) throws -> MarkupNode {
        let name: String
        switch e.content { case .shape, .connector, .image, .media: name = "spPr"; case .group: name = "grpSpPr"; default: throw SlideError.unsafeEdit(detail: "\(e.content.name)の塗り・線・効果の変更は未対応です") }
        if let existing = node.child(name) { return existing }
        let made = xml().p(name)
        node.insert(made, order: ["nvSpPr", "nvCxnSpPr", "nvPicPr", "nvGrpSpPr", "blipFill", name, "style", "txBody", "sp", "grpSp", "graphicFrame", "cxnSp", "pic", "extLst"]); return made
    }
    private func patchPlacement(_ e: Element, original o: Element, node: MarkupNode) throws {
        func childFrame(_ e: Element) -> Rect? { if case .group(let group) = e.content { group.childFrame } else { nil } }
        guard e.frame != o.frame || e.rotation != o.rotation || e.isFlippedHorizontally != o.isFlippedHorizontally || e.isFlippedVertically != o.isFlippedVertically || childFrame(e) != childFrame(o) else { return }
        let xml = xml()
        switch e.content {
        case .shape, .connector, .image, .media, .group:
            let properties = try properties(of: node, e)
            properties.put(e.frame == nil ? nil : xml.transform(e, childFrame: childFrame(e)), named: "xfrm", order: PPTXXML.shapeOrder)
        case .table, .chart, .diagram:
            guard node.isP, node.name == "graphicFrame", e.frame != nil else { throw SlideError.unsafeEdit(detail: "この要素の配置の変更は未対応です") }
            // 図解の保存済みの図は、大きさを変えると合わなくなる。
            if case .diagram = e.content, e.frame?.size != o.frame?.size { throw SlideError.unsafeEdit(detail: "図解の大きさの変更は未対応です") }
            node.put(xml.transform(e, p: true), named: "xfrm", order: ["nvGraphicFramePr", "xfrm", "graphic", "extLst"])
        case .model3D:
            // 枠の大きさは、モデルの見える範囲と一緒に変える。
            guard e.rotation == o.rotation, e.isFlippedHorizontally == o.isFlippedHorizontally, e.isFlippedVertically == o.isFlippedVertically else { throw SlideError.unsafeEdit(detail: "3Dモデルの向きは、要素ではなくモデルの回転で指定します") }
        case .opaque: throw SlideError.unsafeEdit(detail: "未解釈の要素の配置の変更は未対応です")
        }
    }
}
