import Foundation
import SlideCore

let diagramNamespaces = ["http://schemas.openxmlformats.org/drawingml/2006/diagram", "http://purl.oclc.org/ooxml/drawingml/diagram"]
let diagramDrawingNamespace = "http://schemas.microsoft.com/office/drawing/2008/diagram"
extension PPTXReader {
    func diagram(_ graphic: MarkupNode?, rels: [String:Relationship], part: String) throws -> Diagram? {
        guard let node = graphic?.children.first(where:{ diagramNamespaces.contains($0.namespace) && $0.name == "relIds" }) else { return nil }
        func reference(_ key: String, _ expected: String) throws -> PartReference? {
            guard let id = node.rel(key) else { return nil }; return try partReference(id,rels:rels,part:part,expected:expected)
        }
        let data = try reference("dm","diagramData"), layout = try reference("lo","diagramLayout"), quickStyle = try reference("qs","diagramQuickStyle"), colors = try reference("cs","diagramColors")
        var nodes: [SlideCore.Diagram.Node] = []
        var drawing: PartReference?, texts: [String] = [], dataXML: String?, projected: [Element] = [], frame: Rect?, childFrame: Rect?
        if let path = data?.path {
            guard path != part else { throw SlideError.corruptedContainer(detail: "循環したdiagram参照") }
            let root = try tree(path)
            guard diagramNamespaces.contains(root.namespace), root.name == "dataModel" else { throw SlideError.corruptedContainer(detail: "不正なdiagram data: \(path)") }
            if collectsDetails { dataXML = root.xml }
            nodes = try diagramNodes(root,part:path); texts = root.descendants("t").map(\.text)
            let dataRels = try relationships(from:path)
            let extensions = root.descendants("dataModelExt",ns:diagramDrawingNamespace)
            if extensions.count > 1 { warn(path,root,.unsupportedContent,"複数のdiagram drawing参照を解決できません",feature:"OBJ-001") }
            else if let ext = extensions.first, let id = ext.attr("relId") ?? ext.rel("id") {
                // PowerPointは、表示用の図形への関連をスライドのパーツに置く。
                let isOnSlide = rels[id]?.type.hasSuffix("diagramDrawing") == true
                drawing = isOnSlide ? try partReference(id,rels:rels,part:part) : try partReference(id,rels:dataRels,part:path)
                if let target = drawing?.path {
                    guard target != path, target != part else { throw SlideError.corruptedContainer(detail: "循環したdiagram drawing参照") }
                    let saved = try tree(target)
                    guard saved.namespace == diagramDrawingNamespace, saved.name == "drawing", let tree = saved.child("spTree",ns:diagramDrawingNamespace) else { throw SlideError.corruptedContainer(detail: "不正なdiagram drawing: \(target)") }
                    // Office diagramのshape要素だけを共通parserへ投影。未知のgraphicFrame等はopaqueのまま。
                    let shapeNames: Set<String> = ["spTree","sp","grpSp","cxnSp","nvSpPr","nvGrpSpPr","nvCxnSpPr","cNvPr","cNvSpPr","cNvGrpSpPr","cNvCxnSpPr","nvPr","spPr","grpSpPr","txBody","style"]
                    func normalize(_ source: MarkupNode) throws -> MarkupNode {
                        try OperationCancellation.check()
                        let convert = source.namespace == diagramDrawingNamespace && shapeNames.contains(source.name)
                        let n = MarkupNode(name:source.name,namespace:convert ? NS.p : source.namespace,qualifiedName:convert ? "p:" + source.name : source.qualifiedName,attributes:source.attributes,attributeNames:source.attributeNames,namespaces:source.namespaces)
                        if convert { n.namespaces["p"] = NS.p }
                        n.content = try source.content.map { item in switch item { case .text(let text): return .text(text); case .node(let child): return .node(try normalize(child)) } }; return n
                    }
                    let normalized = try normalize(tree)
                    // 表示用の図形のIDはスライドの図形とは別で、0や重複がありうる。モデルでは区別できるように番号を付ける。
                    var used: Set<String> = [], serial = 0; let common = normalized.descendants("cNvPr"), known = Set(common.compactMap { $0.attr("id") })
                    for node in common { if let id = node.attr("id"), id == "0" || !used.insert(id).inserted { repeat { serial += 1 } while known.contains(String(serial)); node.set("id",String(serial)) } }
                    let transform = normalized.child("grpSpPr")?.child("xfrm")
                    frame = rect(transform); childFrame = rect(transform,offset:"chOff",extent:"chExt")
                    var ids: Set<String> = []
                    projected = try elements(normalized,rels:relationships(from:target),part:target,slideID:nil,ids:&ids)
                } else { warn(path,ext,.unsupportedContent,"外部diagram drawingを取得しません",feature:"OBJ-001") }
            }
        }
        if drawing?.path == nil { warn(part,node,.unsupportedContent,"保存済みdiagram drawingがありません。データ文字を保持し、自動配置はしません",feature:"OBJ-001") }
        var layoutName = ""
        if let path = layout?.path {
            let root = try tree(path)
            layoutName = root.children.first { $0.name == "title" }?.attr("val").flatMap { $0.isEmpty ? nil : $0 } ?? root.attr("uniqueId") ?? ""
        }
        var result = Diagram(data:data,layout:layout,quickStyle:quickStyle,colors:colors,drawing:drawing,drawingFrame:frame,drawingChildFrame:childFrame,elements:projected,dataTexts:texts,dataXML:dataXML)
        result.layoutName = layoutName; result.nodes = nodes; return result
    }
    /// 文書を根とする項目の木。接続の順番に並べ、循環は読み取りを拒否する。
    private func diagramNodes(_ root: MarkupNode, part: String) throws -> [SlideCore.Diagram.Node] {
        func children(_ list: String, _ name: String) -> [MarkupNode] { root.children.first { $0.name == list }?.children.filter { $0.name == name && diagramNamespaces.contains($0.namespace) } ?? [] }
        var points: [String: MarkupNode] = [:], document: String?
        for point in children("ptLst","pt") {
            guard let id = point.attr("modelId"), points.updateValue(point,forKey:id) == nil else { throw SlideError.corruptedContainer(detail: "図解の項目IDが不正または重複しています: \(part)") }
            if point.attr("type") == "doc" { document = id }
        }
        guard let document else { return [] }
        var links: [String: [(Int, String)]] = [:]
        for link in children("cxnLst","cxn") where ["parOf",nil].contains(link.attr("type")) {
            if let source = link.attr("srcId"), let target = link.attr("destId") { links[source,default:[]].append((link.attr("srcOrd").flatMap(Int.init) ?? 0,target)) }
        }
        var visited: Set<String> = [document]
        func node(_ id: String, depth: Int) throws -> SlideCore.Diagram.Node? {
            try OperationCancellation.check()
            guard depth < options.limits.maxXMLDepth, visited.insert(id).inserted else { throw SlideError.corruptedContainer(detail: "図解の項目が循環しています: \(part)") }
            guard let point = points[id], ["node","asst",nil].contains(point.attr("type")) else { return nil }
            let text = try point.children.first { $0.name == "t" && diagramNamespaces.contains($0.namespace) }.map { conversion.text(try self.text($0,rels:relationships(from:part),part:part)) } ?? .init()
            return .init(id:id,text:text,children:try items(id,depth:depth + 1))
        }
        func items(_ id: String, depth: Int) throws -> [SlideCore.Diagram.Node] { try (links[id] ?? []).enumerated().sorted { ($0.element.0,$0.offset) < ($1.element.0,$1.offset) }.compactMap { try node($0.element.1,depth:depth) } }
        return try items(document,depth:0)
    }
}
