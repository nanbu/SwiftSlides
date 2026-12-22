import Foundation
import SlideCore

/// 一つのパーツの中で、要素を作り、元のノードを編集する。
final class PartEditor {
    let writer: PPTXWriter
    let path: String
    let slideID: String?
    let xml: PPTXXML
    let rels: MarkupNode
    private var ids: Set<String>
    private var fieldIDs: Set<String>
    private var fieldSerial = 0

    /// rootは編集する既存のパーツ。新しいパーツではnil。
    init(_ writer: PPTXWriter, path: String, root: MarkupNode?, slideID: String?) throws {
        self.writer = writer; self.path = path; self.slideID = slideID
        xml = .init(strict: root?.namespace == NS.strictP); rels = try writer.relationships(path)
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
    func text(elementID: String? = nil) -> TextPatcher {
        .init(xml: xml, link: { try self.writer.linkID($0, rels: self.rels, strict: self.xml.strict) }, fieldID: fieldID) { element in
            self.lose(element, "未対応の行内要素が、段落と一緒に出力から消えます", feature: "TXT-002", elementID: elementID)
        }
    }
    func lose(_ element: String, _ message: String, feature: FeatureID, elementID: String?) {
        writer.warnings.add(.droppedContent, part: path, element: element, message: message, feature: feature, slideID: slideID, elementID: elementID)
    }

    // MARK: 作成

    func make(_ e: Element) throws -> MarkupNode {
        try Task.checkCancellation()
        try refuseUnsaved(e, comparedTo: nil)
        guard e.placeholder == nil else { throw SlideError.unsafeEdit("新規プレースホルダーの作成は未対応です") }
        guard e.frame != nil else { throw SlideError.invalidModel("新規要素にはframeが必要です") }
        let common = xml.p("cNvPr", ["id": nextID(), "name": e.name, "descr": e.alternativeText, "hidden": e.isHidden ? "1" : nil])
        func properties(_ geometry: ShapeGeometry) throws -> MarkupNode {
            let node = xml.p("spPr", [:], [xml.transform(e), try xml.geometry(geometry)])
            try xml.patchFill(node, to: e.fill, order: PPTXXML.shapeOrder)
            try xml.patchStroke(in: node, named: "ln", from: nil, to: e.stroke, order: PPTXXML.shapeOrder); return node
        }
        switch e.content {
        case .shape(let shape):
            let node = xml.p("sp", [:], [xml.p("nvSpPr", [:], [common, xml.p("cNvSpPr", ["txBox": shape.isTextBox ? "1" : nil]), xml.p("nvPr")]), try properties(shape.geometry)])
            if let body = shape.text { node.content.append(.node(try text(elementID: e.id).make(body, p: true))) }
            return node
        case .connector(let connector):
            guard case .point = connector.start, case .point = connector.end else { throw SlideError.unsafeEdit("図形への接続の保存は未対応です") }
            return xml.p("cxnSp", [:], [xml.p("nvCxnSpPr", [:], [common, xml.p("cNvCxnSpPr"), xml.p("nvPr")]), try properties(connector.geometry)])
        case .image(let image):
            guard image.crop == .zero, image.mask == .rectangle, image.adjustments == .init() else { throw SlideError.unsafeEdit("画像の切り抜き・形・補正の保存は未対応です") }
            let blip = xml.a("blip"); blip.setRel("embed", try writer.imageID(image, rels: rels, strict: xml.strict), strict: xml.strict)
            return xml.p("pic", [:], [xml.p("nvPicPr", [:], [common, xml.p("cNvPicPr", [:], [xml.a("picLocks", ["noChangeAspect": "1"])]), xml.p("nvPr")]),
                xml.p("blipFill", [:], [blip, xml.a("stretch", [:], [xml.a("fillRect")])]), try properties(.rectangle)])
        case .table(let table):
            guard e.fill == nil, e.stroke == nil else { throw SlideError.unsafeEdit("表の塗りと線はセルに指定します") }
            let data = xml.a("graphicData", ["uri": xml.strict ? "http://purl.oclc.org/ooxml/drawingml/table" : "http://schemas.openxmlformats.org/drawingml/2006/table"], [try text(elementID: e.id).make(table)])
            return xml.p("graphicFrame", [:], [xml.p("nvGraphicFramePr", [:], [common, xml.p("cNvGraphicFramePr"), xml.p("nvPr")]), xml.transform(e, p: true), xml.a("graphic", [:], [data])])
        case .group(let group):
            guard group.childFrame.width > 0, group.childFrame.height > 0 else { throw SlideError.invalidModel("新規グループには正のchildFrameが必要です") }
            guard e.stroke == nil else { throw SlideError.unsafeEdit("グループには線を指定できません") }
            let properties = xml.p("grpSpPr", [:], [xml.transform(e, childFrame: group.childFrame)])
            try xml.patchFill(properties, to: e.fill, order: PPTXXML.shapeOrder)
            return xml.p("grpSp", [:], [xml.p("nvGrpSpPr", [:], [common, xml.p("cNvGrpSpPr"), xml.p("nvPr")]), properties] + (try group.children.map(make)))
        case .opaque: throw SlideError.unsafeEdit("未解釈の要素は別の場所へコピーできません")
        case .chart, .diagram, .media, .model3D: throw SlideError.unsafeEdit("\(e.content.name)の作成は未対応です")
        }
    }
    /// 型はあるが、まだ保存できない属性。元の値のままなら通す。
    private func refuseUnsaved(_ e: Element, comparedTo o: Element?) throws {
        guard e.effects == o?.effects else { throw SlideError.unsafeEdit("要素の効果の保存は未対応です") }
        guard e.scene3D == o?.scene3D, e.shape3D == o?.shape3D else { throw SlideError.unsafeEdit("図形の立体の保存は未対応です") }
        guard e.link == o?.link else { throw SlideError.unsafeEdit("要素のリンクの保存は未対応です") }
        guard e.isDecorative == (o?.isDecorative ?? false) else { throw SlideError.unsafeEdit("装飾の指定の保存は未対応です") }
    }

    // MARK: 編集

    func patch(_ elements: [Element], original: [Element], parent: MarkupNode) throws {
        let isHeader = { (node: MarkupNode) in node.isP && ["nvGrpSpPr", "grpSpPr"].contains(node.name) }
        let nodes = parent.children.filter { !isHeader($0) }
        guard nodes.count == original.count else { throw SlideError.unsafeEdit("図形と原本ノードの対応が不明です") }
        let old = Dictionary(uniqueKeysWithValues: zip(original, nodes).map { ($0.id, ($0, $1)) })
        var result: [MarkupNode] = []
        for e in elements {
            try Task.checkCancellation()
            guard let (before, node) = old[e.id] else { result.append(try make(e)); continue }
            if e != before { try patch(e, original: before, node: node) }
            result.append(node)
        }
        let kept = Set(elements.map(\.id))
        for (element, node) in zip(original, nodes) where !kept.contains(element.id) { for body in node.descendants("txBody") { text(elementID: element.id).reportRemoval(body) } }
        parent.content = (parent.children.filter(isHeader) + result).map(MarkupNode.Content.node)
    }
    private func patch(_ e: Element, original o: Element, node: MarkupNode) throws {
        guard e.content.name == o.content.name, e.placeholder == o.placeholder else { throw SlideError.unsafeEdit("要素の種類・プレースホルダーの変更は未対応です") }
        try refuseUnsaved(e, comparedTo: o)
        if e.name != o.name || e.alternativeText != o.alternativeText || e.isHidden != o.isHidden {
            guard let common = node.children.first(where: { $0.isP && $0.name.hasPrefix("nv") })?.child("cNvPr") else { throw SlideError.unsafeEdit("この要素の名前・代替文・表示の変更は未対応です") }
            if e.name != o.name { common.set("name", e.name) }
            if e.alternativeText != o.alternativeText { common.set("descr", e.alternativeText) }
            if e.isHidden != o.isHidden { common.set("hidden", e.isHidden ? "1" : nil) }
        }
        try patchPlacement(e, original: o, node: node)
        if e.fill != o.fill || e.stroke != o.stroke {
            let properties = try properties(of: node, e)
            if e.fill != o.fill { try xml.patchFill(properties, to: e.fill, order: PPTXXML.shapeOrder) }
            if e.stroke != o.stroke {
                if case .group = e.content { throw SlideError.unsafeEdit("グループには線を指定できません") }
                try xml.patchStroke(in: properties, named: "ln", from: o.stroke, to: e.stroke, order: PPTXXML.shapeOrder)
            }
        }
        switch (e.content, o.content) {
        case (.shape(let new), .shape(let old)):
            guard new.isTextBox == old.isTextBox else { throw SlideError.unsafeEdit("図形とテキストボックスの変換は未対応です") }
            if new.geometry != old.geometry { try xml.patchGeometry(properties(of: node, e), from: old.geometry, to: new.geometry) }
            guard new.text != old.text else { break }
            let patcher = text(elementID: e.id), existing = node.child("txBody")
            if let body = new.text {
                if let existing { try patcher.patch(existing, from: old.text ?? .init(), to: body) }
                else { node.insert(try patcher.make(body, p: true), order: ["nvSpPr", "spPr", "style", "txBody", "extLst"]) }
            } else if let existing { patcher.reportRemoval(existing); node.remove(["txBody"]) }
        case (.connector(let new), .connector(let old)):
            func isSame(_ a: Connector.End, _ b: Connector.End) -> Bool { if case .point = a, case .point = b { true } else { a == b } }
            guard isSame(new.start, old.start), isSame(new.end, old.end) else { throw SlideError.unsafeEdit("接続先の変更は未対応です") }
            if new.geometry != old.geometry { try xml.patchGeometry(properties(of: node, e), from: old.geometry, to: new.geometry) }
        case (.image(let new), .image(let old)): if new != old { try patchImage(node, from: old, to: new, elementID: e.id) }
        case (.table(let new), .table(let old)):
            guard new != old else { break }
            guard let table = node.child("graphic")?.child("graphicData")?.child("tbl") else { throw SlideError.unsafeEdit("表構造がありません") }
            try text(elementID: e.id).patch(table, from: old, to: new)
        case (.group(let new), .group(let old)): if new.children != old.children { try patch(new.children, original: old.children, parent: node) }
        default: guard e.content == o.content else { throw SlideError.unsafeEdit("\(e.content.name)の内容の変更は未対応です") }
        }
    }
    private func properties(of node: MarkupNode, _ e: Element) throws -> MarkupNode {
        let name: String
        switch e.content { case .shape, .connector, .image, .media: name = "spPr"; case .group: name = "grpSpPr"; default: throw SlideError.unsafeEdit("\(e.content.name)の塗りと線の変更は未対応です") }
        if let existing = node.child(name) { return existing }
        let made = xml.p(name)
        node.insert(made, order: ["nvSpPr", "nvCxnSpPr", "nvPicPr", "nvGrpSpPr", "blipFill", name, "style", "txBody", "sp", "grpSp", "graphicFrame", "cxnSp", "pic", "extLst"]); return made
    }
    private func patchPlacement(_ e: Element, original o: Element, node: MarkupNode) throws {
        func childFrame(_ e: Element) -> Rect? { if case .group(let group) = e.content { group.childFrame } else { nil } }
        guard e.frame != o.frame || e.rotation != o.rotation || e.isFlippedHorizontally != o.isFlippedHorizontally || e.isFlippedVertically != o.isFlippedVertically || childFrame(e) != childFrame(o) else { return }
        switch e.content {
        case .shape, .connector, .image, .media, .group:
            let properties = try properties(of: node, e)
            properties.put(e.frame == nil ? nil : xml.transform(e, childFrame: childFrame(e)), named: "xfrm", order: PPTXXML.shapeOrder)
        case .table, .chart, .diagram:
            guard node.isP, node.name == "graphicFrame", e.frame != nil else { throw SlideError.unsafeEdit("この要素の配置の変更は未対応です") }
            // 図解の保存済みの図は、大きさを変えると合わなくなる。
            if case .diagram = e.content, e.frame?.size != o.frame?.size { throw SlideError.unsafeEdit("図解の大きさの変更は未対応です") }
            node.put(xml.transform(e, p: true), named: "xfrm", order: ["nvGraphicFramePr", "xfrm", "graphic", "extLst"])
        case .opaque, .model3D: throw SlideError.unsafeEdit("未解釈の要素の配置の変更は未対応です")
        }
    }
    private func patchImage(_ node: MarkupNode, from old: Image, to new: Image, elementID: String) throws {
        guard new.crop == old.crop, new.mask == old.mask, new.adjustments == old.adjustments else { throw SlideError.unsafeEdit("画像の切り抜き・形・補正の変更は未対応です") }
        guard let blip = node.child("blipFill")?.child("blip") else { throw SlideError.unsafeEdit("画像の原本構造がありません") }
        let id = try writer.imageID(new, rels: rels, strict: xml.strict)
        // 元の画像から作った加工情報とSVGは、新しい画像には使えない。
        if let list = blip.child("extLst") {
            func hasReference(_ node: MarkupNode) -> Bool { node.attributes.keys.contains { $0.hasPrefix(NS.r + "|") || $0.hasPrefix(NS.strictR + "|") } || node.children.contains(where: hasReference) }
            list.content.removeAll { item in
                guard case .node(let ext) = item, hasReference(ext) else { return false }
                if let name = ext.children.first?.name, name != "svgBlip" { lose(name, "元の画像の加工情報が出力から消えます", feature: "IMG-005", elementID: elementID) }
                return true
            }
            if list.children.isEmpty { blip.remove(["extLst"]) }
        }
        for namespace in [NS.r, NS.strictR] { blip.attributes["\(namespace)|link"] = nil; blip.attributeNames["\(namespace)|link"] = nil }
        blip.setRel("embed", id, strict: xml.strict)
    }
}
