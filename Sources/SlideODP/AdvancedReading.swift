import Foundation
import SlideCore

extension ODPPageParser {
    func reference(_ href: String) throws -> PartReference {
        if href.hasPrefix("#") { return .init(relationshipID:href) }
        if href.contains(":") || href.hasPrefix("//") { return .init(relationshipID:href,externalTarget:href) }
        let path=try OPCPackage.resolve(href,from:"content.xml")
        if archive.entries[path] != nil { return .init(relationshipID:href,path:path) }
        let object=path.hasSuffix("/") ? path+"content.xml" : path+"/content.xml"
        guard archive.entries[object] != nil else { throw SlideError.missingPart(path: path) }
        return .init(relationshipID:href,path:object)
    }
    func nativeFeature(_ node: MarkupNode) throws -> NativeFeatureDescriptor {
        var references:[PartReference]=[],seen=Set<String>()
        func visit(_ node: MarkupNode) throws {
            try OperationCancellation.check()
            if let href=node.odf(ODF.xlink,"href"),!href.isEmpty,seen.insert(href).inserted { references.append(try reference(href)) }
            for child in node.children { try visit(child) }
        }
        try visit(node)
        return .init(part:part,name:node.name,namespace:node.namespace,xml:node.xml,references:references)
    }
    func media(_ node: MarkupNode) throws -> [MediaReference]? {
        var values:[MediaReference]=[]
        func visit(_ node: MarkupNode) throws {
            try OperationCancellation.check()
            if (node.namespace == ODF.draw && node.name == "plugin") || (node.namespace == ODF.anim && node.name == "audio") || (node.namespace == ODF.presentation && node.name == "sound") {
                guard let href=node.odf(ODF.xlink,"href") else {
                    // 時間指定の音は、対象の要素が持つ資源を鳴らすことがある。
                    if node.namespace == ODF.anim { return }
                    throw SlideError.corruptedContainer(detail: "ODP media参照なし")
                }
                let ref=try reference(href),mime=node.odf(ODF.draw,"mime-type") ?? ref.path.flatMap { contentTypes[$0] }
                let kind:MediaReference.Kind = node.name == "audio" || node.name == "sound" || mime?.hasPrefix("audio/") == true ? .audio : mime?.hasPrefix("video/") == true ? .video : .media
                values.append(.init(kind:kind,reference:ref,contentType:mime,rawXML:node.xml))
            }
            for child in node.children { try visit(child) }
        }
        try visit(node);return values.isEmpty ? nil : values
    }
    func readAdvanced(_ node: MarkupNode, into slide: inout Slide) throws {
        slide.nativeFeatures = [try nativeFeature(node)]
        let timeNodes=node.children.filter { $0.namespace == ODF.anim || ($0.namespace == ODF.presentation && $0.name == "animations") }
        if !timeNodes.isEmpty {
            var targets:[String]=[]
            func time(_ n:MarkupNode) throws -> TimingNode {
                try OperationCancellation.check()
                if let target=n.odf(ODF.smil,"targetElement") ?? n.odf(ODF.draw,"shape-id") { targets.append(target) }
                let text=n.content.compactMap { if case .text(let s) = $0 { s } else { nil } }.joined()
                return try .init(name:n.name,namespace:n.namespace,attributes:n.attributes,text:text.isEmpty ? nil : text,children:n.children.map(time))
            }
            let children=try timeNodes.map(time)
            slide.timing = .init(root:.init(name:"pageTiming",namespace:ODF.anim,children:children),targetElementIDs:targets,rawXML:timeNodes.map(\.xml).joined())
            if !targets.isEmpty { for n in timeNodes { warn(n,"ODPの動きは名前だけを共通モデルに入れます",code:.uninterpretedFormatting,feature:"ANI-005") } }
        }
        let annotations = node.children(ODF.office, "annotation")
        if !annotations.isEmpty {
            slide.comments = try annotations.enumerated().map { index, n in
                if flag(n.odf(ODF.loext, "resolved")) == true { resolvedComments.insert(index) }
                let paragraphs = try n.children.filter { $0.namespace == ODF.text && ["p", "h", "list"].contains($0.name) }.flatMap { try $0.name == "list" ? $0.descendants("p", ns: ODF.text).map { try paragraph($0) } : [paragraph($0)] }
                return .init(id: n.odf(ODF.office, "name"), authorName: n.child("creator", ns: NS.dc)?.text, authorInitials: n.child("creator-initials", ns: ODF.meta)?.text ?? n.child("sender-initials", ns: ODF.loext)?.text, dateTime: n.child("date", ns: NS.dc)?.text,
                    x: try points(n.odf(ODF.svg, "x")), y: try points(n.odf(ODF.svg, "y")), text: paragraphs.map(\.plainText).joined(separator: "\n"), part: part, rawXML: n.xml)
            }
        }
        // ページ時間構造の音を、図形のpluginと重複させず返す。
        var sounds:[MediaReference]=[]
        for n in timeNodes { sounds += try media(n) ?? [] }
        slide.media=sounds.isEmpty ? nil : sounds
    }
}
