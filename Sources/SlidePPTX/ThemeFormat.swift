import Foundation
import SlideCore

extension PPTXReader {
    /// スライドに効くテーマの定義と、図形の`p:style`が指す塗り・線・効果。
    struct ThemeFormat {
        struct Unresolved: Error, CustomStringConvertible { let description: String }
        let reader: PPTXReader
        let theme: ThemePart?
        let elements: MarkupNode?

        static func recolor(_ color:Color,_ placeholder:Color?) -> Color {
            guard let placeholder else { return color }
            let value:ColorValue
            switch color { case .theme("phClr"): return placeholder;case .value(let v): value=v;default:return color }
            guard case .scheme("phClr") = value.base else { return color }
            switch placeholder {
            case .rgb(let rgb): return .value(.init(base:.sRGB(rgb),transforms:value.transforms))
            case .theme(let name): return .value(.init(base:.scheme(name.rawValue),transforms:value.transforms))
            case .value(var v): v.transforms += value.transforms;return .value(v)
            }
        }
        static func recolor(_ fill:Fill,_ placeholder:Color?) -> Fill {
            switch fill {
            case .solid(let c): return .solid(recolor(c,placeholder))
            case .gradient(var g): for i in g.stops.indices { g.stops[i].color=recolor(g.stops[i].color,placeholder) };return .gradient(g)
            case .pattern(var p): p.foreground=p.foreground.map { recolor($0,placeholder) };p.background=p.background.map { recolor($0,placeholder) };return .pattern(p)
            default:return fill
            }
        }
        static func recolor(_ effect: DrawingEffect, _ placeholder: Color?) -> DrawingEffect {
            .init(kind: effect.kind, values: effect.values, attributes: effect.attributes, colors: effect.colors.map { recolor($0, placeholder) }, fill: effect.fill.map { recolor($0, placeholder) }, children: effect.children.map { recolor($0, placeholder) }, source: effect.source)
        }
        func matrix(_ kind:String,_ index:Int?) throws -> MarkupNode? {
            guard let index else { throw Unresolved(description:"theme styleのindexがありません") }
            if index == 0 { return nil }
            let list=elements?.child("fmtScheme")?.child(index >= 1001 && kind == "fillStyleLst" ? "bgFillStyleLst" : kind)
            let offset=index >= 1001 && kind == "fillStyleLst" ? index-1001 : index-1
            guard let list,list.children.indices.contains(offset) else { throw Unresolved(description:"theme styleのindexが範囲外です: \(index)") }
            return list.children[offset]
        }
        static func style(_ e:Element) throws -> MarkupNode? {
            func node(_ source:SourceXMLNode) throws -> MarkupNode {
                try OperationCancellation.check()
                let result=MarkupNode(name:source.name,namespace:source.namespace,qualifiedName:source.qualifiedName,attributes:source.attributes,attributeNames:source.attributeNames,namespaces:source.namespaceBindings)
                result.content=try source.content.map { switch $0 { case .text(let s): .text(s);case .element(let n): .node(try node(n)) } };return result
            }
            guard let source=e.sourceProperties?.children.first(where:{ $0.name == "style" && [NS.p,NS.strictP].contains($0.namespace) }) else { return nil }
            return try node(source)
        }
        func fill(_ ref:StyleReference) throws -> Fill? {
            if ref.index == 0 { return Fill.none }
            guard let node=try matrix("fillStyleLst",ref.index) else { return nil }
            let parent=MarkupNode(name:"spPr",namespace:NS.a,qualifiedName:"a:spPr");parent.content=[.node(node)]
            return try reader.fill(parent,part:theme?.path ?? "").map { Self.recolor($0,ref.color) }
        }
        func stroke(_ ref:StyleReference) throws -> Stroke? {
            if ref.index == 0 { return Stroke.none }
            guard let node=try matrix("lnStyleLst",ref.index),var value=try reader.stroke(node,part:theme?.path ?? "") else { return nil }
            if case .solid(let color)=value.fill { value.fill = .solid(Self.recolor(color,ref.color)) }
            return value
        }
    }
}
extension PPTXReader {
    /// マスターのテーマに、レイアウトとスライドの上書きを重ねる。
    func themeFormat(master:SlideMasterPart?,overrides:[String?]) throws -> ThemeFormat {
        var theme:ThemePart?,themeElements:MarkupNode?
        let reader=self
        if let path=master?.themePath {
            let root=try reader.tree(path);themeElements=root.child("themeElements")
            theme=try reader.themes().first { $0.path == path }
        }
        for path in overrides.compactMap({ $0 }) {
            let root=try reader.tree(path)
            if let override=try reader.themes().first(where:{ $0.path == path }), var merged=theme {
                merged.colors.merge(override.colors) { _,v in v }
                if root.child("fontScheme") != nil { merged.titleFont=override.titleFont;merged.bodyFont=override.bodyFont }
                if root.child("fmtScheme") != nil { merged.effectStyles=override.effectStyles }
                theme=merged
            }
            if let base=themeElements {
                for child in root.children { if let i=base.content.firstIndex(where:{ if case .node(let n) = $0 { n.name == child.name && n.isA } else { false } }) { base.content[i] = .node(child) } else { base.content.append(.node(child)) } }
            }
        }
        return .init(reader:self,theme:theme,elements:themeElements)
    }
}
