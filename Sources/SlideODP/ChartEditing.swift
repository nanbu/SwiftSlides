import Foundation
import SlideCore

extension ODPPageEditor {
    /// 埋め込みグラフの文書に、違いだけを当てる。書き直したらtrue。
    func chart(_ frame: MarkupNode, old: Chart, new: Chart, _ a: Element, _ b: Element) throws -> Bool {
        guard let href = frame.child("object", ns: ODF.draw)?.odf(ODF.xlink, "href") else { throw unsafe("グラフの位置を特定できません", b.id) }
        let folder = (href.hasPrefix("./") ? String(href.dropFirst(2)) : href).removingPercentEncoding ?? href, path = folder + "/content.xml", archive = session.storage.archive
        guard archive.entries[path] != nil, session.patched[path] == nil else { throw unsafe("ほかの要素と共有しているグラフは変えられません", b.id) }
        let size = Size(width: 400, height: 300)
        let documents = try pair({ try ODPChartWriter(context: context, element: a.id).document(old, size: a.frame?.size ?? size) }, { try ODPChartWriter(context: context, element: b.id).document(new, size: b.frame?.size ?? size) })
        guard documents.old != documents.new else { return false }
        let root = try XMLPatch(archive.read(path), part: path, limits: session.storage.limits).root
        guard let chart = root.child("body", ns: ODF.office)?.child("chart", ns: ODF.office)?.children.first(where: { $0.matches("chart:chart") }),
              let before = documents.old.child("office:body")?.child("office:chart")?.children.first, let after = documents.new.child("office:body")?.child("office:chart")?.children.first else { throw unsafe("グラフの内容を特定できません", b.id) }
        let editor = ODPChartEditor(root, old: documents.old, new: documents.new, hasNewData: before.child("table:table") != after.child("table:table"))
        editor.merge(chart, from: before, to: after)
        let created = editor.definitions
        if !created.isEmpty {
            let container = root.child("automatic-styles", ns: ODF.office) ?? { let node = ODFNode("office:automatic-styles").markup; root.insert([node]) { $0.matches("office:body") }; return node }()
            container.content += created.map(MarkupNode.Content.node)
        }
        session.patched[path] = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + root.xml).utf8)
        let shared = ODPEditSession.definitions(usedBy: created, in: context.common)
        guard !shared.isEmpty else { return true }
        let stylePath = folder + "/styles.xml"
        if archive.entries[stylePath] != nil {
            var patch = try XMLPatch(archive.read(stylePath), part: stylePath, limits: session.storage.limits)
            try ODPEditSession.append(shared.map(\.markup), to: "styles", before: ["automatic-styles", "master-styles"], in: &patch); session.patched[stylePath] = patch.data
        } else { context.parts[stylePath] = ODFNode("office:document-styles", ["office:version": session.version], [ODFNode("office:styles", [:], shared)]).document; context.types[stylePath] = "text/xml" }
        return true
    }
}

/// グラフの文書どうしの三者比較。
private final class ODPChartEditor {
    private let old: [String: ODFNode], new: [String: ODFNode], hasNewData: Bool, names = ODFStyles(), styles: ODPStyleEditor
    private var formats: [ODFNode: String] = [:]
    private var added: [MarkupNode] = []
    var definitions: [MarkupNode] { added + styles.styles.map(\.node) }
    /// データの表を作り直すと変わる、セルの範囲。
    private static let ranges = ["chart:values-cell-range-address", "chart:label-cell-address", "table:cell-range-address", "chart:data-source-has-labels", "table:cell-range"]

    init(_ root: MarkupNode, old: ODFNode, new: ODFNode, hasNewData: Bool) {
        func index(_ document: ODFNode) -> [String: ODFNode] { Dictionary((document.child("office:automatic-styles")?.children ?? []).compactMap { node in node["style:name"].map { ($0, node) } }, uniquingKeysWith: { a, _ in a }) }
        self.old = index(old); self.new = index(new); self.hasNewData = hasNewData
        let container = root.child("automatic-styles", ns: ODF.office)
        names.taken = Set((container?.children ?? []).compactMap { $0.value("style:name") }); styles = ODPStyleEditor(container, names: names)
    }
    /// 名前を外した定義と、数値の書式。
    private func definition(_ name: String?, in index: [String: ODFNode]) -> (style: ODFNode, format: ODFNode?)? {
        guard let name, var style = index[name] else { return nil }
        var format = style["style:data-style-name"].flatMap { index[$0] }; format?["style:name"] = nil; style["style:name"] = nil; style["style:data-style-name"] = nil
        return (style, format)
    }
    private func register(_ format: ODFNode) -> String {
        if let name = formats[format] { return name }
        let name = names.reserve("N"); var node = format; node["style:name"] = name; formats[format] = name; added.append(node.markup); return name
    }
    private func restyle(_ node: MarkupNode, from old: String?, to new: String?, isWhole: Bool) {
        let a = definition(old, in: self.old), b = definition(new, in: self.new)
        guard a?.style != b?.style || a?.format != b?.format || isWhole else { return }
        let style = styles.base(node.value("chart:style-name"), family: "chart")
        ODPStyleEditor.apply(from: a?.style, to: b?.style, on: style)
        // 題名は段落にも書式を持つので、段落を作り直すときは全部の値を書く。
        if isWhole { ODPStyleEditor.apply(from: nil, to: b?.style, on: style) }
        if a?.format != b?.format { style.setODF("style:data-style-name", b?.format.map(register)) }
        node.setODF("chart:style-name", styles.register(style, family: "chart"))
    }
    /// 作り直した要素と、その書式。
    private func adopt(_ source: ODFNode) -> MarkupNode {
        let node = source.markup
        node.walk { node in
            guard let value = definition(node.value("chart:style-name"), in: new) else { return }
            let style = value.style.markup; if let format = value.format { style.setODF("style:data-style-name", register(format)) }
            node.setODF("chart:style-name", styles.register(style, family: "chart"))
        }
        return node
    }
    private static func key(_ node: ODFNode) -> String { node.name == "chart:axis" ? "chart:axis|\(node["chart:dimension"] ?? "")" : node.name }
    private static func key(_ node: MarkupNode) -> String { node.matches("chart:axis") ? "chart:axis|\(node.value("chart:dimension") ?? "")" : node.standardName }

    func merge(_ node: MarkupNode, from old: ODFNode, to new: ODFNode) {
        // 書式の名前は文書ごとの連番なので、定義どうしを比べる。
        let hasNewStyle = definition(old["chart:style-name"], in: self.old)?.style != definition(new["chart:style-name"], in: self.new)?.style
        let isTitle = new.name == "chart:title" && (hasNewStyle || old.children != new.children), hasNewTitleStyle = isTitle && hasNewStyle
        for key in Set(old.attributes.keys).union(new.attributes.keys).sorted() where key != "chart:style-name" && (old[key] != new[key] || hasNewData && Self.ranges.contains(key)) { node.setODF(key, new[key]) }
        restyle(node, from: old["chart:style-name"], to: new["chart:style-name"], isWhole: hasNewTitleStyle)
        if isTitle {
            // 文字だけが変わったときは、元の段落とspanの書式を使う。
            let first = hasNewTitleStyle ? nil : node.children.first { $0.matches("text:p") }, span = first?.children.first { $0.matches("text:span") }
            node.remove { $0.namespace == ODF.text }
            node.content += new.children.map { source in
                guard let first else { return .node(source.markup) }
                let paragraph = first.shallow(), text = source.markup.content
                if let span { let copy = span.shallow(); copy.content = text; paragraph.content = [.node(copy)] } else { paragraph.content = text }
                return .node(paragraph)
            }
            return
        }
        func grouped<T>(_ nodes: [T], _ key: (T) -> String) -> [String: [T]] { Dictionary(grouping: nodes, by: key) }
        let before = grouped(old.children, Self.key), after = grouped(new.children, Self.key), present = grouped(node.children, Self.key), order = new.children.map(Self.key)
        for name in Set(before.keys).union(after.keys).sorted(by: { (order.firstIndex(of: $0) ?? .max, $0) < (order.firstIndex(of: $1) ?? .max, $1) }) {
            let a = before[name] ?? [], b = after[name] ?? [], own = present[name] ?? []
            /// 並びの中の位置を選んで足す。
            func add(_ created: MarkupNode, after last: MarkupNode?) {
                if let last, let i = node.index(where: { $0 === last }) { node.content.insert(.node(created), at: i + 1); return }
                let following = Set(order[((order.lastIndex(of: name) ?? order.count - 1) + 1)...])
                node.insert([created]) { following.contains(Self.key($0)) }
            }
            if name == "table:table" || name == "chart:data-point" {
                // 表と点の並びは反復をまとめているので、変わったら全部を書き直す。
                guard a != b || a.map({ definition($0["chart:style-name"], in: self.old)?.style }) != b.map({ definition($0["chart:style-name"], in: self.new)?.style }) else { continue }
                let position = own.first.flatMap { first in node.index { $0 === first } }; let created = b.map(adopt)
                for item in own { node.remove { $0 === item } }
                if let position { node.content.insert(contentsOf: created.map(MarkupNode.Content.node), at: min(position, node.content.count)) } else { for (i, item) in created.enumerated() { add(item, after: i > 0 ? created[i - 1] : nil) } }
                continue
            }
            var last: MarkupNode?
            for i in 0..<max(a.count, b.count) {
                let current = own.indices.contains(i) ? own[i] : nil
                switch (a.indices.contains(i), b.indices.contains(i)) {
                case (true, true): if let current { merge(current, from: a[i], to: b[i]); last = current } else if a[i] != b[i] { let created = adopt(b[i]); add(created, after: last); last = created }
                case (false, true): if let current { node.remove { $0 === current } }; let created = adopt(b[i]); add(created, after: last ?? own.last); last = created
                case (true, false): if let current { node.remove { $0 === current } }
                default: break
                }
            }
        }
        if old.children.isEmpty, new.children.isEmpty, old.text != new.text { node.content = [.text(new.text)] }
    }
}
