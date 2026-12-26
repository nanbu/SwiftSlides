import Foundation
import SlideCore

enum PPTXInventory {
    static let knownRelationships: Set<String> = ["officeDocument", "core-properties", "extended-properties", "custom-properties",
        "slide", "slideLayout", "slideMaster", "notesSlide", "notesMaster", "theme", "image", "hyperlink", "chart", "package",
        "audio", "video", "media", MediaXML.relationship, "tableStyles", "presProps", "viewProps", "vbaProject", "handoutMaster", "comments", "commentAuthors", CommentXML.threadedRelationship, CommentXML.authorsRelationship, Model3DXML.relationship]
    static let chartNamespaces: Set<String> = ["http://schemas.openxmlformats.org/drawingml/2006/chart", "http://purl.oclc.org/ooxml/drawingml/chart"]
    static func relationshipSource(_ path: String) -> String? {
        if path == "_rels/.rels" { return "" }
        let segments = path.split(separator: "/").map(String.init)
        guard segments.count >= 2, segments[segments.count - 2] == "_rels", let last = segments.last, last.hasSuffix(".rels") else { return nil }
        return (Array(segments.dropLast(2)) + [String(last.dropLast(5))]).joined(separator: "/")
    }
    static func knownNamespace(_ uri: String) -> Bool {
        [NS.p, NS.strictP, NS.a, NS.strictA, NS.core, NS.dc, NS.types, NS.rels,
         "http://purl.org/dc/terms/", "http://www.w3.org/2001/XMLSchema-instance",
         "http://schemas.openxmlformats.org/officeDocument/2006/extended-properties",
         "http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes"].contains(uri) || chartNamespaces.contains(uri)
    }
    // MS-PPTX 2.3.1.4 / 2.3.3.21: random creation metadata, not a shape/slide reference.
    static func metadataID(_ node: MarkupNode) -> Bool {
        node.namespace == "http://schemas.microsoft.com/office/powerpoint/2010/main" && ["creationId", "modId"].contains(node.name)
            && node.children.isEmpty && Set(node.attributes.keys) == ["val"] && node.attr("val").flatMap(UInt32.init) != nil
    }
    // MS-PPTX 2.3.1.5/6: scalar image-saving settings with no document references.
    static func imageSetting(_ node: MarkupNode) -> Bool {
        guard node.namespace == "http://schemas.microsoft.com/office/powerpoint/2010/main", node.children.isEmpty,
              Set(node.attributes.keys) == ["val"], let value = node.attr("val") else { return false }
        return node.name == "defaultImageDpi" && UInt32(value) != nil
            || node.name == "discardImageEditData" && ["0", "1", "false", "true"].contains(value)
    }
    // MS-ODRAWXML: random creation metadata of shapes and table rows/columns.
    static func drawingID(_ node: MarkupNode) -> Bool {
        node.namespace == "http://schemas.microsoft.com/office/drawing/2014/main" && node.children.isEmpty
            && (node.name == "creationId" && Set(node.attributes.keys) == ["id"] && node.attr("id").flatMap { UUID(uuidString: $0.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))) } != nil
                || ["rowId", "colId"].contains(node.name) && Set(node.attributes.keys) == ["val"] && node.attr("val").flatMap(UInt32.init) != nil)
    }
    /// 切り替えの効果と、音声・動画の再生範囲。値だけを持ち、図形やスライドを指さない。
    static func motionSetting(_ node: MarkupNode, in parent: MarkupNode?) -> Bool {
        if node.namespace == markupCompatibilityNamespace { return TransitionXML.isContainer(node) || parent.map(TransitionXML.isContainer) == true }
        if let parent, parent.isP, parent.name == "transition" { return node.children.isEmpty && !node.attributes.keys.contains { $0.contains("|") } }
        return node.namespace == MediaXML.namespace && ["media", "trim", "fade", "bmkLst", "bmk"].contains(node.name)
    }
    /// 書式の定めにより、スライドや、ほかのパーツの図形を指すことのないパーツ。relationshipは別に調べる。
    private static let independentTypes: Set<String> = Set(["slideLayout", "slideMaster", "notesMaster", "handoutMaster", "presProps", "viewProps", "tableStyles", "commentAuthors"].map { "application/vnd.openxmlformats-officedocument.presentationml.\($0)+xml" }
        + ["theme+xml", "themeOverride+xml", "drawingml.diagramData+xml", "drawingml.diagramLayout+xml", "drawingml.diagramStyle+xml", "drawingml.diagramColors+xml", "drawingml.chart+xml", "extended-properties+xml", "custom-properties+xml"].map { "application/vnd.openxmlformats-officedocument.\($0)" }
        + ["application/vnd.ms-office.drawingml.diagramDrawing+xml", "application/vnd.ms-office.chartstyle+xml", "application/vnd.ms-office.chartcolorstyle+xml", "application/vnd.ms-powerpoint.authors+xml", "application/vnd.ms-office.classificationlabels+xml", "image/svg+xml"])
    /// rootsからだけ参照されるパーツ。rootsを含む。
    static func owned(by roots: Set<String>, in graph: PackageGraph) -> Set<String> {
        var sources: [String: Set<String>] = [:], result = roots
        for reference in graph.references where reference.kind == .relationship { if let target = reference.targetPart { sources[target, default: []].insert(reference.sourcePart) } }
        while true {
            let found = sources.filter { !result.contains($0.key) && $0.value.isSubset(of: result) }.map(\.key)
            if found.isEmpty { return result }
            result.formUnion(found)
        }
    }
    /// 削除の判断を妨げる未知の箇所。partは要素を消すパーツで、スライドを消すときはnil。
    /// ownersからだけ参照されるパーツは調べない。
    static func ambiguousScopes(_ graph: PackageGraph, part: String?, owners: Set<String>) -> [ReferenceLocation] {
        let owned = owned(by: owners, in: graph)
        let types = Dictionary(graph.parts.map { ($0.path, $0.contentType ?? "") }, uniquingKeysWith: { first, _ in first })
        return graph.unresolvedScopes.filter { scope in
            if scope.part != part, independentTypes.contains(types[scope.part] ?? "") || scope.slideID == nil && owned.contains(scope.part) { return false }
            // 配色の別案の一覧は、別案の文書だけを指す。
            if scope.path.hasPrefix("{http://schemas.microsoft.com/office/thememl/2012/main}themeVariantManager[") { return false }
            // 案内線は位置だけを持つ。セクションは、スライドの並びに合わせて書き直す。
            return !["{http://schemas.microsoft.com/office/powerpoint/2012/main}sldGuideLst", "{http://schemas.microsoft.com/office/powerpoint/2012/main}notesGuideLst", "{http://schemas.microsoft.com/office/powerpoint/2010/main}sectionLst"].contains { scope.path.contains("/" + $0 + "[") }
        }
    }
    static func build(_ storage: Preservation) throws -> PackageGraph {
        let package = try OPCPackage(storage.data, limits: storage.limits)
        let slides = Dictionary(uniqueKeysWithValues: storage.slidePaths.map { ($0.value, $0.key) })
        let notes = Dictionary(storage.notesPaths.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        var references: [PackageReference] = [], scopes: [ReferenceLocation] = [], uninspected: [String] = [], identities: [SourceIdentity] = []
        func addIdentity(_ elements: [Element], slide: String, part: String) {
            for element in elements {
                identities.append(.init(slideID: slide, elementID: element.id, part: part, sourceID: UInt32(element.id) == nil ? nil : element.id))
                addIdentity(element.children, slide: slide, part: part)
            }
        }
        for slide in storage.originalSlides {
            guard let part = storage.slidePaths[slide.id] else { continue }
            identities.append(.init(slideID: slide.id, part: part, sourceID: slide.id))
            addIdentity(slide.elements, slide: slide.id, part: part)
        }
        let designs = Dictionary(storage.originalMasters.flatMap { master in [(master.id, master.elements)] + master.layouts.map { ($0.id, $0.elements) } }, uniquingKeysWith: { first, _ in first })
        for part in package.parts.sorted(by: { $0.path < $1.path }) {
            try OperationCancellation.check()
            if let source = relationshipSource(part.path) {
                for rel in try package.relationships(from: source).values.sorted(by: { $0.id < $1.id }) {
                    references.append(.init(kind: .relationship, knowledge: knownRelationships.contains(rel.type) ? .known : .unknown,
                        location: .init(part: part.path, path: "{\(NS.rels)}Relationships[1]/{\(NS.rels)}Relationship[@Id=\(rel.id)]", attribute: "Target", slideID: slides[source] ?? notes[source]),
                        value: rel.target, sourcePart: source, relationshipType: rel.type, targetPart: rel.path, isExternal: rel.isExternal))
                }
                continue
            }
            guard part.path.hasSuffix(".xml") || part.contentType?.hasSuffix("+xml") == true || part.contentType == "application/xml" else {
                uninspected.append(part.path); continue
            }
            let root = try MarkupNode.parse(package.archive.read(part.path), part: part.path, limits: storage.limits)
            let rels = try package.relationships(from: part.path)
            let slideID = slides[part.path] ?? notes[part.path]
            var owners: [ObjectIdentifier: String] = [:]
            func bind(_ elements: [Element], to parent: MarkupNode) throws {
                let nodes = parent.children.filter { !($0.isP && ["nvGrpSpPr", "grpSpPr"].contains($0.name)) }
                guard nodes.count == elements.count else { throw SlideError.unsafeEdit(detail: "原本要素の位置対応が不明です") }
                for (element, node) in zip(elements, nodes) {
                    owners[ObjectIdentifier(node)] = element.id
                    if case .group(let group) = element.content { try bind(group.children, to: node) }
                }
            }
            if let id = slides[part.path], let slide = storage.originalSlides.first(where: { $0.id == id }), let tree = root.child("cSld")?.child("spTree") {
                try bind(slide.elements, to: tree)
            } else if let elements = designs[part.path], let tree = root.child("cSld")?.child("spTree") { try bind(elements, to: tree) }
            func walk(_ node: MarkupNode, path: String, owner: String?, parent: MarkupNode? = nil) throws {
                try OperationCancellation.check()
                // Bind by the reader's node correspondence, including synthetic opaque IDs.
                // Structural spTree headers and notes IDs are not model element identities.
                let elementID = owners[ObjectIdentifier(node)] ?? owner
                let unknown = !knownNamespace(node.namespace) && !metadataID(node) && !imageSetting(node) && !drawingID(node) && !motionSetting(node, in: parent) && !CommentXML.isKnown(node) && !Model3DXML.isKnown(node, in: parent)
                let location = ReferenceLocation(part: part.path, path: path, slideID: slideID, elementID: elementID)
                if unknown { scopes.append(location) }
                for (key, value) in node.attributes.sorted(by: { $0.key < $1.key }) {
                    let attrLocation = ReferenceLocation(part: part.path, path: path, attribute: key, slideID: slideID, elementID: elementID)
                    if key.hasPrefix(NS.r + "|") || key.hasPrefix(NS.strictR + "|") {
                        // 動画や動作設定のリンクは、参照先を持たないことがある。
                        if value.isEmpty, node.isA, ["hlinkClick", "hlinkHover"].contains(node.name) { continue }
                        guard let rel = rels[value] else { throw SlideError.invalidRelationship(part: part.path, detail: "XML属性の参照がありません: \(value)") }
                        let recognized = node.isP && ["sldId", "sldMasterId", "notesMasterId", "sldLayoutId", "handoutMasterId", "snd"].contains(node.name)
                            || node.namespace == Model3DXML.namespace && ["model3d", "blip"].contains(node.name)
                            || node.isA && ["blip", "hlinkClick", "hlinkHover", "audioFile", "videoFile"].contains(node.name)
                            || node.namespace == MediaXML.namespace && node.name == "media" || node.namespace == CommentXML.threaded && node.name == "commentRel"
                            || chartNamespaces.contains(node.namespace) && ["chart", "externalData"].contains(node.name)
                        references.append(.init(kind: .relationshipAttribute, knowledge: !recognized || !knownRelationships.contains(rel.type) ? .unknown : .known,
                            location: attrLocation, value: value, relationshipType: rel.type, targetPart: rel.path, isExternal: rel.isExternal))
                    } else if node.isP && ["spTgt", "bldP", "bldDgm", "bldOleChart", "bldGraphic"].contains(node.name) && key == "spid" {
                        references.append(.init(kind: .timing, knowledge: .known, location: attrLocation, value: value, targetPart: part.path, targetElementID: value))
                    } else if node.isA && ["stCxn", "endCxn"].contains(node.name) && key == "id" {
                        references.append(.init(kind: .connector, knowledge: .known, location: attrLocation, value: value, targetPart: part.path, targetElementID: value))
                    // コメントの固定先は、モデルの値で調べる。
                    } else if CommentXML.isKnown(node), !key.contains("|") { continue
                    } else if key == "\(MediaXML.namespace)|dur", node.isP, node.name == "transition" { continue
                    } else if unknown || key.contains("|") && !knownNamespace(String(key.split(separator: "|")[0])) && !key.hasPrefix("http://www.w3.org/XML/1998/namespace|") || key == "spid"
                        || (key == "target" || key == "id" || key.hasSuffix("Id") || key.hasSuffix("ID") || key == "ref" || key.hasSuffix("Ref") || key.hasSuffix("Reference"))
                            && !(key == "id" && (node.isP && ["cNvPr", "cTn", "sldId", "sldMasterId", "sldLayoutId"].contains(node.name) || node.isA && node.name == "fld"))
                            && !(node.isP && (key == "presetID" && node.name == "cTn" || key == "grpId" && ["cTn", "bldP", "bldDgm", "bldOleChart", "bldGraphic"].contains(node.name))) {
                        references.append(.init(kind: .unknown, knowledge: .unknown, location: attrLocation, value: value))
                        if !unknown { scopes.append(attrLocation) }
                    }
                }
                var counts: [String: Int] = [:]
                for child in node.children {
                    let name = "{\(child.namespace)}\(child.name)"
                    counts[name, default: 0] += 1
                    try walk(child, path: path + "/" + name + "[\(counts[name]!)]", owner: elementID, parent: node)
                }
            }
            try walk(root, path: "{\(root.namespace)}\(root.name)[1]", owner: nil)
        }
        return .init(parts: package.parts, identities: identities, references: references, unresolvedScopes: scopes, uninspectedParts: uninspected)
    }

    static func validateDeletion(_ graph: PackageGraph, part: String, removed: Set<String>, released: Set<String> = [], rewritesTiming: Bool = false) throws {
        for reference in graph.references where reference.targetPart == part && reference.targetElementID.map(removed.contains) == true {
            if reference.kind == .connector, reference.location.elementID.map(released.contains) == true { continue }
            // 書き直す時間構造の参照は、書いた後に調べる。
            if reference.kind == .timing, rewritesTiming { continue }
            if reference.location.elementID.map(removed.contains) != true {
                throw SlideError.unsafeEdit(detail: "削除要素を参照しています: \(reference.location.path)")
            }
        }
        for reference in graph.references where reference.knowledge == .unknown && reference.targetPart == part {
            if reference.location.elementID.map(removed.contains) != true { throw SlideError.unsafeEdit(detail: "削除要素への未知参照を判断できません: \(reference.location.path)") }
        }
        for scope in ambiguousScopes(graph, part: part, owners: Set(graph.identities.filter { $0.elementID == nil }.map(\.part)).subtracting([part])) where (scope.part == part || scope.slideID == nil) && scope.elementID.map(removed.contains) != true {
            throw SlideError.unsafeEdit(detail: "削除要素への未知参照を判断できません: \(scope.path)")
        }
    }
}
