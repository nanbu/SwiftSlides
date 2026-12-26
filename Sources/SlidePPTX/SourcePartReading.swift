import Foundation
import SlideCore

extension PPTXReader {
    func relationships(from source: String) throws -> [String: Relationship] {
        let path = OPCPackage.relationshipPart(for: source)
        guard let bytes = extraParts[path] else { return try package.relationships(from: source) }
        let root = try MarkupNode.parse(bytes, part: path, limits: options.limits)
        guard root.name == "Relationships", root.namespace == NS.rels else { throw SlideError.invalidRelationship(part: path, detail: "不正なrelationship root") }
        var result: [String: Relationship] = [:]
        for child in root.children {
            guard child.namespace == NS.rels, child.name == "Relationship", let id = child.attr("Id"), !id.isEmpty,
                  result[id] == nil, let uri = child.attr("Type"), let target = child.attr("Target"), !target.isEmpty else { throw SlideError.invalidRelationship(part:path,detail:"不正または重複したrelationship") }
            let mode = child.attr("TargetMode")
            guard mode == nil || mode == "Internal" || mode == "External" else { throw SlideError.invalidRelationship(part:path,detail:"不正なTargetMode") }
            let targetPath = mode == "External" ? nil : try OPCPackage.resolve(target, from: source)
            if let targetPath, extraParts[targetPath] == nil, package.archive.entries[targetPath] == nil { throw SlideError.missingPart(path: targetPath) }
            let known = uri.hasPrefix(NS.r + "/") || uri.hasPrefix(NS.strictR + "/") || uri.hasPrefix(NS.rels + "/")
            result[id] = .init(id:id,type:known ? String(uri.split(separator:"/").last!) : uri,target:target,path:targetPath)
        }
        return result
    }
    func layout(at path: String) throws -> SlideLayoutPart {
        let root = try tree(path)
        guard root.isP, root.name == "sldLayout", let c = root.child("cSld"), let sp = c.child("spTree") else { throw SlideError.corruptedContainer(detail: "不正なlayout: \(path)") }
        let rels = try relationships(from: path); var ids: Set<String> = []
        for child in root.children where !["cSld","clrMapOvr"].contains(child.name) { warn(path,child) }
        return .init(path:path,name:c.attr("name") ?? "",masterPath:rels.values.first { $0.type == "slideMaster" }?.path,
            themeOverridePath:rels.values.first { $0.type == "themeOverride" }?.path,
            elements:try elements(sp,rels:rels,part:path,slideID:nil,ids:&ids),background:try fill(c.child("bg")?.child("bgPr"),part:path),
            backgroundReference:styleReference(c.child("bg")?.child("bgRef"),part:path),colorMapOverride:root.child("clrMapOvr")?.child("overrideClrMapping")?.attributes,
            usesMasterColorMapping:root.child("clrMapOvr").map { $0.child("masterClrMapping") != nil },showsMasterShapes:boolean(root.attr("showMasterSp")),layoutType:root.attr("type"))
    }
    func master(at path: String) throws -> SlideMasterPart {
        let root = try tree(path)
        guard root.isP, root.name == "sldMaster", let c = root.child("cSld"), let sp = c.child("spTree") else { throw SlideError.corruptedContainer(detail: "不正なmaster: \(path)") }
        let rels = try relationships(from:path); var ids: Set<String> = [], textStyles: [String:TextListStyle] = [:]
        for name in ["titleStyle","bodyStyle","otherStyle"] { if let value = listStyle(root.child("txStyles")?.child(name),part:path) { textStyles[name] = value } }
        var layouts: [String] = []
        for entry in root.child("sldLayoutIdLst")?.named("sldLayoutId") ?? [] {
            guard let rid = entry.rel("id"), let rel = rels[rid], rel.type == "slideLayout", let target = rel.path else { throw SlideError.invalidRelationship(part:path,detail:"masterのlayout参照が不正です") }; layouts.append(target)
        }
        for child in root.children where !["cSld","clrMap","txStyles","sldLayoutIdLst"].contains(child.name) { warn(path,child) }
        return .init(path:path,name:c.attr("name") ?? "",themePath:rels.values.first { $0.type == "theme" }?.path,
            elements:try elements(sp,rels:rels,part:path,slideID:nil,ids:&ids),background:try fill(c.child("bg")?.child("bgPr"),part:path),
            backgroundReference:styleReference(c.child("bg")?.child("bgRef"),part:path),colorMap:root.child("clrMap")?.attributes,textStyles:textStyles,layoutPaths:layouts)
    }
}

extension Presentation {
    func sourcePartReader(collectsDetails: Bool = false) throws -> PPTXReader {
        try OperationCancellation.check()
        guard sourceFormat == nil || sourceFormat == .pptx || sourceFormat == .pptm else { throw SlideError.unsafeEdit(detail: "この形式のmaster/layout読取は未対応です") }
        if let storage {
            var extra: [String:Data] = [:], types: [String:String] = [:]
            for clone in slideClones.values { extra.merge(clone.parts,uniquingKeysWith:{ a,_ in a }); types.merge(clone.contentTypes,uniquingKeysWith:{ a,_ in a }) }
            return try PPTXReader(storage.data,options:.init(limits:storage.limits,workbookProvider:storage.workbookProvider),extraParts:extra,extraTypes:types,collectsDetails:collectsDetails)
        }
        guard !slideClones.isEmpty else { throw SlideError.missingPart(path: "原本master/layout") }
        return try PPTXReader(CodecSet([.pptx]).write(self).data,options:.init(),collectsDetails:collectsDetails)
    }
}

extension NativeDetailSource {
    /// 原本と取り込んだパーツから、求められたスライドだけを読む。
    static let pptx: NativeDetailSource = {
        var source = reading; source.appearance = { try PPTXAppearance.collect($0) }; return source
    }()
    private static let reading = NativeDetailSource(document: { presentation in
        let reader = try presentation.sourcePartReader(collectsDetails: true)
        let root = try reader.tree(reader.package.mainPart)
        return try .init(defaultTextStyle: reader.listStyle(root.child("defaultTextStyle"), part: reader.package.mainPart), themes: reader.themes())
    }, slide: { presentation, id in
        guard let path = presentation.slideClones[id]?.slidePath ?? presentation.storage?.slidePaths[id] else { return nil }
        return try presentation.sourcePartReader(collectsDetails: true).readSlide(id: id, path: path)
    }, layout: { presentation, id in
        guard presentation.hasSourcePart(id) else { return nil }
        return try presentation.sourcePartReader(collectsDetails: true).layout(at: id)
    }, master: { presentation, id in
        guard presentation.hasSourcePart(id) else { return nil }
        return try presentation.sourcePartReader(collectsDetails: true).master(at: id)
    })
}
extension Presentation {
    func hasSourcePart(_ path: String) -> Bool {
        storage?.archive.entries[path] != nil || slideClones.values.contains { $0.parts[path] != nil }
    }
}
