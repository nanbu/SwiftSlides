import Foundation
import SlideCore

/// テーマ・マスター・レイアウトの保存。
extension PPTXWriter {
    static let layoutType = "application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"
    static let masterType = "application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"
    static let presentationOrder = ["sldMasterIdLst", "notesMasterIdLst", "handoutMasterIdLst", "sldIdLst", "sldSz", "notesSz", "smartTags", "embeddedFontLst", "custShowLst", "photoAlbum", "custDataLst", "kinsoku", "defaultTextStyle", "modifyVerifier", "extLst"]
    private static let masterOrder = ["cSld", "clrMap", "sldLayoutIdLst", "transition", "timing", "hf", "txStyles", "extLst"]
    private static let levelOrder = ["defPPr"] + (1...9).map { "lvl\($0)pPr" } + ["extLst"]

    /// レイアウトの置き場所を決める。書くのは、スライドの置き場所が決まった後。
    func planMasters() throws {
        var expected = presentation.storage?.originalMasters ?? []
        for clone in presentation.slideClones.values { for master in clone.masters where !expected.contains(where: { $0.id == master.id }) { expected.append(master) } }
        baselines = Dictionary(expected.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(presentation.masters.map(\.id)), originals = Set(presentation.storage?.originalMasters.map(\.id) ?? [])
        guard kept.count == presentation.masters.count, !kept.contains("") else { throw SlideError.invalidModel(detail: "マスターのIDが空か、重複しています") }
        guard !kept.isEmpty || presentation.storage?.originalMasters.isEmpty == true else { throw SlideError.invalidModel(detail: "マスターは一つ以上必要です") }
        // 指定を外したスライドは元のレイアウトを使い続けるので、消えるものなら断る。
        let removed = Set(baselines.values.flatMap(\.layouts).map(\.id)).subtracting(presentation.masters.flatMap(\.layouts).map(\.id))
        if !removed.isEmpty {
            let before = Dictionary((presentation.storage?.originalSlides ?? []).map { ($0.id, $0.layoutID) }, uniquingKeysWith: { first, _ in first })
            for slide in presentation.slides where slide.layoutID == nil {
                if let id = before[slide.id] ?? presentation.slideClones[slide.id]?.baseline.layoutID, removed.contains(id) { throw SlideError.unsafeEdit(detail: "スライドが使うレイアウトは削除できません") }
            }
        }
        if baselines.keys.contains(where: { !kept.contains($0) }) {
            warnings.add(.orphanedParts, part: presentation.storage?.mainPart ?? "", element: "sldMasterIdLst", message: "削除マスターの未参照パーツを保全のため残します")
        }
        for master in presentation.masters {
            if baselines[master.id] != nil { masterPaths[master.id] = master.id; continue }
            guard !originals.contains(master.id) else { continue }
            let path = free("ppt/slideMasters", "slideMaster"); masterPaths[master.id] = path; parts[path] = Data(); unchanged.remove(path)
        }
        var ids: Set<String> = []
        for master in presentation.masters {
            let before = Set(baselines[master.id]?.layouts.map(\.id) ?? [])
            for layout in master.layouts {
                guard !layout.id.isEmpty, ids.insert(layout.id).inserted else { throw SlideError.invalidModel(detail: "レイアウトのIDが空か、重複しています") }
                if before.contains(layout.id) { layoutPaths[layout.id] = layout.id; continue }
                guard !baselines.values.contains(where: { $0.layouts.contains { $0.id == layout.id } }) else { throw SlideError.unsafeEdit(detail: "レイアウトをほかのマスターへ移すことは未対応です") }
                let path = presentation.storage == nil && baselines[master.id] == nil ? free("ppt/slideLayouts", "slideLayout") : unique("ppt/slideLayouts", "xml")
                layoutPaths[layout.id] = path; parts[path] = Data(); unchanged.remove(path)
            }
        }
        for slide in presentation.slides { _ = try presentation.resolvedLayoutID(of: slide) }
    }
    /// スライドが使うレイアウトのパーツ。
    func layoutPath(of slide: Slide) throws -> String {
        guard let id = try presentation.resolvedLayoutID(of: slide), let path = layoutPaths[id] ?? (parts[id] == nil ? nil : id) else { throw SlideError.unsafeEdit(detail: "スライドのレイアウトがありません") }
        return path
    }

    /// マスターとレイアウトの番号は、文書全体で重ならないようにする。
    func nextMasterID() throws -> String {
        if usedMasterIDs == nil {
            var used: Set<UInt32> = []
            let types = Dictionary(presentation.packageParts.map { ($0.path, $0.contentType ?? "") }, uniquingKeysWith: { first, _ in first }).merging(overrides) { $1 }
            for (path, type) in types where parts[path]?.isEmpty == false || unchanged.contains(path) {
                guard type == Self.masterType || PresentationFormat.allCases.contains(where: { $0.powerPointMainType == type }) else { continue }
                for node in try parse(path).children.flatMap(\.children) where ["sldLayoutId", "sldMasterId"].contains(node.name) { if let id = node.attr("id").flatMap(UInt32.init) { used.insert(id) } }
            }
            usedMasterIDs = used
        }
        var next: UInt32 = 2_147_483_648
        while usedMasterIDs!.contains(next), next < UInt32.max { next += 1 }
        guard usedMasterIDs!.insert(next).inserted else { throw SlideError.limitExceeded(detail: "slide master ID") }
        return String(next)
    }

    /// 使われていない連番のパーツ。
    private func free(_ directory: String, _ name: String) -> String {
        var number = 1; while parts["\(directory)/\(name)\(number).xml"] != nil { number += 1 }
        return "\(directory)/\(name)\(number).xml"
    }
    private func isStrict() throws -> Bool { try presentation.storage.map { try parse($0.mainPart).namespace == NS.strictP } ?? false }

    /// マスターの一覧を、文書の並びにそろえる。変わらなければ触れない。
    func writeMasterList(_ main: MarkupNode, rels: MarkupNode, mainPart: String, strict: Bool) throws {
        var entries: [String: MarkupNode] = [:], order: [String] = []
        for node in main.child("sldMasterIdLst")?.named("sldMasterId") ?? [] {
            guard let id = node.rel("id"), let target = rels.children.first(where: { $0.attr("Id") == id })?.attr("Target") else { throw SlideError.unsafeEdit(detail: "マスターの一覧と原本の対応が不明です") }
            let path = try OPCPackage.resolve(target, from: mainPart); entries[path] = node; order.append(path)
        }
        let paths = presentation.masters.compactMap { masterPaths[$0.id] }
        guard paths != order else { return }
        let list: MarkupNode
        if let existing = main.child("sldMasterIdLst") { list = existing } else { list = try MarkupNode.fragment("<p:sldMasterIdLst/>", strict: strict); main.insert(list, order: Self.presentationOrder) }
        list.remove(["sldMasterId"])
        for (index, path) in paths.enumerated() {
            if let node = entries[path] { list.content.append(.node(node)); continue }
            let rid = try addRelationship(rels, type: "slideMaster", target: "/" + path, strict: strict)
            // 新しい文書の最初の番号は、先に取ってある。
            let number = presentation.storage == nil && index == 0 ? "2147483648" : try nextMasterID()
            list.content.append(.node(try MarkupNode.fragment("<p:sldMasterId id=\"\(number)\" r:id=\"\(rid)\"/>", strict: strict)))
        }
        removeRelationships(mainPart, rels, to: Set(order).subtracting(paths))
    }
    func writeMasters() throws {
        var themes: [String: Theme] = [:]
        for master in presentation.masters {
            try OperationCancellation.check()
            guard let old = baselines[master.id] else { try createMaster(master); continue }
            // 一つのテーマを複数のマスターが使うことがある。
            let rels = try relationships(master.id)
            let theme = try rels.children.first { $0.attr("Type")?.hasSuffix("/theme") == true }?.attr("Target").map { try OPCPackage.resolve($0, from: master.id) }
            if let theme {
                if let other = themes[theme], other != master.theme { throw SlideError.unsafeEdit(detail: "複数のマスターが共有するテーマの変更は、同じ値にそろえてください") }
                if themes[theme] == nil, master.theme != old.theme { try patchTheme(theme, from: old.theme, to: master.theme) }
                themes[theme] = master.theme
            } else if master.theme != old.theme { throw SlideError.unsafeEdit(detail: "マスターにテーマのパーツがありません") }
            if master != old { try patchMaster(master, from: old) }
        }
    }

    // MARK: 作成

    /// 加えたマスター。
    private func createMaster(_ master: SlideMaster) throws {
        let path = masterPaths[master.id]!, theme = free("ppt/theme", "theme"), strict = try isStrict()
        put(theme, try PPTXXML(strict: strict).theme(master.theme), type: "application/vnd.openxmlformats-officedocument.theme+xml")
        put(path, PPTXXML.envelope("sldMaster", "<p:cSld><p:spTree>\(PPTXXML.groupHeader())</p:spTree></p:cSld>\(PPTXXML.colorMap)<p:sldLayoutIdLst/><p:txStyles><p:titleStyle/><p:bodyStyle/><p:otherStyle/></p:txStyles>", strict: strict), type: Self.masterType)
        let rels = try relationships(path); try addRelationship(rels, type: "theme", target: "/" + theme, strict: strict); try saveRelationships(path, rels)
        try patchMaster(master, from: .init(id: master.id, theme: master.theme, layouts: []), path: path)
    }
    private func createLayout(_ layout: SlideLayout, master: String, strict: Bool) throws {
        let path = layoutPaths[layout.id]!
        put(path, PPTXXML.envelope("sldLayout", "<p:cSld><p:spTree>\(PPTXXML.groupHeader())</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>", strict: strict), type: Self.layoutType)
        let rels = try relationships(path); try addRelationship(rels, type: "slideMaster", target: "/" + master, strict: strict); try saveRelationships(path, rels)
        let root = try parse(path); root.set("preserve", "1"); put(path, root.xml)
        try patchLayout(layout, from: .init(id: layout.id, name: "", kind: nil, elements: []))
    }

    // MARK: 編集

    /// スライド・レイアウト・マスターに共通の、名前・背景・要素。
    func patchCommon(_ root: MarkupNode, editor: PartEditor, name: (String, String), background: (Fill?, Fill?), elements: ([Element], [Element]), clone: SlideClone? = nil, rewritesTiming: Bool = false) throws {
        guard let common = root.child("cSld"), let tree = common.child("spTree") else { throw SlideError.corruptedContainer(detail: "スライド構造が不正です") }
        let path = editor.path
        if name.0 != name.1 { common.set("name", name.1.isEmpty ? nil : name.1) }
        if background.0 != background.1 {
            if let fill = background.1 {
                if let properties = common.child("bg")?.child("bgPr") { try editor.xml().patchFill(properties, from: background.0, to: fill, order: PPTXXML.shapeOrder) }
                else {
                    if common.child("bg") != nil { warning(path, "bg", "背景の継承参照を新しい塗りへ置換しました", feature: "DOC-007") }
                    common.replace("bg", with: try self.background(fill, xml: editor.xml()), first: true)
                }
            } else { common.remove(["bg"]) }
        }
        let (old, new) = elements
        guard old != new else { return }
        func ids(_ elements: [Element]) -> Set<String> { Set(elements.flatMap { [$0.id] + Array(ids($0.children)) }) }
        func all(_ elements: [Element]) -> [Element] { elements.flatMap { [$0] + all($0.children) } }
        let removed = ids(old).subtracting(ids(new))
        if !removed.isEmpty {
            // 同じ編集で接続を外した線は、消える要素をもう参照しない。
            let released = Set(all(new).filter { element in
                guard case .connector(let connector) = element.content else { return false }
                return [connector.start, connector.end].allSatisfy { end in switch end { case .point: true; case .edge(_, let id), .site(_, let id): !removed.contains(id) } }
            }.map(\.id))
            let source = clone ?? presentation.slideClones.values.first { $0.parts[path] != nil }
            if let source { try PPTXInventory.validateDeletion(source.graph, part: path, removed: removed, released: released, rewritesTiming: rewritesTiming) }
            else if let storage = presentation.storage { try PPTXInventory.validateDeletion(graph(storage), part: path, removed: removed, released: released, rewritesTiming: rewritesTiming) }
            else { throw SlideError.unsafeEdit(detail: "削除参照の原本がありません") }
        }
        editor.originalIDs = ids(old)
        try editor.patch(new, original: old, parent: tree); try editor.resolveConnections(in: new)
    }
    private func patchMaster(_ master: SlideMaster, from old: SlideMaster, path: String? = nil) throws {
        let path = path ?? master.id, root = try parse(path), editor = try PartEditor(self, path: path, root: root, slideID: nil), xml = editor.xml()
        try patchCommon(root, editor: editor, name: (old.name, master.name), background: (old.background, master.background), elements: (old.elements, master.elements))
        for (name, before, after) in [("titleStyle", old.titleStyles, master.titleStyles), ("bodyStyle", old.bodyStyles, master.bodyStyles), ("otherStyle", old.otherStyles, master.otherStyles)] where before != after {
            let styles: MarkupNode
            if let existing = root.child("txStyles") { styles = existing } else { styles = xml.p("txStyles"); root.insert(styles, order: Self.masterOrder) }
            if styles.child(name) == nil { styles.insert(xml.p(name), order: ["titleStyle", "bodyStyle", "otherStyle", "extLst"]) }
            try xml.patchLevels(styles.child(name)!, from: before, to: after)
        }
        // レイアウトのパーツは、マスターのパーツを参照する。
        let previous = Dictionary(uniqueKeysWithValues: old.layouts.map { ($0.id, $0) })
        for layout in master.layouts {
            try OperationCancellation.check()
            if let before = previous[layout.id] { if layout != before { try patchLayout(layout, from: before) } }
            else { try createLayout(layout, master: path, strict: editor.strict) }
        }
        if master.layouts.map(\.id) != old.layouts.map(\.id) {
            let list: MarkupNode
            if let existing = root.child("sldLayoutIdLst") { list = existing } else { list = xml.p("sldLayoutIdLst"); root.insert(list, order: Self.masterOrder) }
            let nodes = list.named("sldLayoutId")
            guard nodes.count == old.layouts.count else { throw SlideError.unsafeEdit(detail: "レイアウトの一覧と原本の対応が不明です") }
            let entries = Dictionary(uniqueKeysWithValues: zip(old.layouts.map(\.id), nodes))
            list.remove(["sldLayoutId"])
            for layout in master.layouts {
                if let entry = entries[layout.id] { list.content.append(.node(entry)); continue }
                let entry = xml.p("sldLayoutId", ["id": try nextMasterID()])
                entry.setRel("id", try addRelationship(editor.rels, type: "slideLayout", target: "/" + layoutPaths[layout.id]!, strict: editor.strict), strict: editor.strict)
                list.content.append(.node(entry))
            }
            let removed = Set(old.layouts.map(\.id)).subtracting(master.layouts.map(\.id))
            if !removed.isEmpty {
                removeRelationships(path, editor.rels, to: removed)
                warnings.add(.orphanedParts, part: path, element: "sldLayoutIdLst", message: "削除レイアウトの未参照パーツを保全のため残します")
            }
        }
        if try parse(path).xml != root.xml { put(path, root.xml) }
        try saveRelationships(path, editor.rels)
    }
    private func patchLayout(_ layout: SlideLayout, from old: SlideLayout) throws {
        let path = layoutPaths[layout.id]!, root = try parse(path), editor = try PartEditor(self, path: path, root: root, slideID: nil)
        editor.isLayout = true
        try patchCommon(root, editor: editor, name: (old.name, layout.name), background: (old.background, layout.background), elements: (old.elements, layout.elements))
        if layout.kind != old.kind {
            if let kind = layout.kind { guard Self.layoutKinds.contains(kind.rawValue) else { throw SlideError.invalidModel(detail: "未知のレイアウトの種類です") } }
            root.set("type", layout.kind?.rawValue)
        }
        if layout.showsMasterShapes != old.showsMasterShapes { root.set("showMasterSp", layout.showsMasterShapes.map(PPTXXML.flag)) }
        if try parse(path).xml != root.xml { put(path, root.xml) }
        try saveRelationships(path, editor.rels)
    }
    private static let layoutKinds: Set<String> = ["title", "tx", "twoColTx", "tbl", "txAndChart", "chartAndTx", "dgm", "chart", "txAndClipArt", "clipArtAndTx", "titleOnly", "blank", "txAndObj", "objAndTx", "objOnly", "obj", "txAndMedia", "mediaAndTx", "objOverTx", "txOverObj", "txAndTwoObj", "twoObjAndTx", "twoObjOverTx", "fourObj", "vertTx", "clipArtAndVertTx", "vertTitleAndTx", "vertTitleAndTxOverChart", "twoObj", "objAndTwoObj", "twoObjAndObj", "cust", "secHead", "twoTxTwoObj", "objTx", "picTx"]

    /// 色とフォントの変わったところだけを書く。効果や線の組には触れない。
    private func patchTheme(_ path: String, from old: Theme, to new: Theme) throws {
        let root = try parse(path), xml = PPTXXML(strict: root.namespace == NS.strictA)
        guard root.isA, root.name == "theme", let elements = root.child("themeElements") else { throw SlideError.unsafeEdit(detail: "テーマの構造が不正です") }
        if old.name != new.name { root.set("name", new.name) }
        for (name, slot) in ThemeColors.slots where old.colors[keyPath: slot] != new.colors[keyPath: slot] {
            guard let node = elements.child("clrScheme")?.child(name) else { throw SlideError.unsafeEdit(detail: "テーマの配色の構造が不正です") }
            node.content = [.node(try xml.themeColor(new.colors[keyPath: slot]))]
        }
        for (name, before, after) in [("majorFont", old.titleFont, new.titleFont), ("minorFont", old.bodyFont, new.bodyFont)] where before != after {
            guard let node = elements.child("fontScheme")?.child(name) else { throw SlideError.unsafeEdit(detail: "テーマのフォントの構造が不正です") }
            guard after.size == nil else { throw SlideError.invalidModel(detail: "テーマのフォントに大きさは指定できません") }
            for (tag, a, b) in [("latin", before.family, after.family), ("ea", before.eastAsianFamily, after.eastAsianFamily), ("cs", before.complexScriptFamily, after.complexScriptFamily)] where a != b {
                node.put(xml.a(tag, ["typeface": b ?? ""]), named: tag, order: ["latin", "ea", "cs", "font", "extLst"])
            }
            for (script, face) in after.supplementalFamilies.sorted(by: { $0.key < $1.key }) where before.supplementalFamilies[script] != face {
                if let font = node.named("font").first(where: { $0.attr("script") == script }) { font.set("typeface", face) }
                else { node.insert(xml.a("font", ["script": script, "typeface": face]), order: ["latin", "ea", "cs", "font", "extLst"]) }
            }
            node.content.removeAll { item in
                guard case .node(let font) = item, font.isA, font.name == "font", let script = font.attr("script") else { return false }
                return before.supplementalFamilies[script] != nil && after.supplementalFamilies[script] == nil
            }
        }
        if try parse(path).xml != root.xml { put(path, root.xml) }
    }
}

extension PPTXXML {
    /// テーマの定義からテーマの色を引くと循環する。
    func themeColor(_ value: Color) throws -> MarkupNode {
        if case .scheme = value.colorValue.base { throw SlideError.invalidModel(detail: "テーマの配色にテーマ参照は使えません") }
        return try color(value)
    }
    /// `lstStyle`とマスターの`titleStyle`など。変わったレベルの、変わった属性だけを書く。
    func patchLevels(_ node: MarkupNode, from old: [TextLevelStyle], to new: [TextLevelStyle]) throws {
        guard new.count <= 9 else { throw SlideError.invalidModel(detail: "段落レベルごとの書式は9つまでです") }
        for index in 0..<max(old.count, new.count) {
            let before = index < old.count ? old[index] : .init(), after = index < new.count ? new[index] : .init(), name = "lvl\(index + 1)pPr"
            guard before != after else { continue }
            guard after.paragraph.level == nil || after.paragraph.level == before.paragraph.level else { throw SlideError.invalidModel(detail: "段落レベルごとの書式にレベルは指定できません") }
            let level = node.child(name) ?? a(name)
            try patchParagraphStyle(level, from: before.paragraph, to: after.paragraph)
            if before.text != after.text {
                let text = level.child("defRPr") ?? a("defRPr")
                try patchStyle(text, from: before.text, to: after.text)
                if level.child("defRPr") == nil { level.insert(text, order: Self.paragraphOrder) }
                else if text.isBlank { level.remove(["defRPr"]) }
            }
            if node.child(name) == nil { node.insert(level, order: ["defPPr"] + (1...9).map { "lvl\($0)pPr" } + ["extLst"]) }
            else if index >= new.count, level.isBlank { node.remove([name]) }
        }
    }
}
