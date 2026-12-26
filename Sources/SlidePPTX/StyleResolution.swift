import Foundation
import SlideCore

extension Presentation {
    /// placeholderの位置・塗り・段落/文字既定の継承を、出典つきで読む。編集後の値も使う。
    public func resolveElement(id elementID: String, onSlide slideID: String) throws -> ElementStyleResolution {
        try OperationCancellation.check()
        let matches = slides.indices.filter { slides[$0].id == slideID }
        guard matches.count == 1 else { throw SlideError.slideNotFound(id: slideID) }
        let slide = slides[matches[0]]
        /// グループをたどる添字の列。元形式の要素も同じ並びを持つ。
        func locate(_ elements: [SlideCore.Element]) -> [[Int]] {
            elements.enumerated().flatMap { index, element in (element.id == elementID ? [[index]] : []) + locate(element.children).map { [index] + $0 } }
        }
        let locations = locate(slide.elements)
        guard locations.count == 1 else { throw SlideError.elementNotFound(id: elementID) }
        let source = slideClones[slideID].map { ($0.baseline, $0.slidePath) } ?? storage.flatMap { storage in
            storage.originalSlides.first { $0.id == slideID }.flatMap { slide in storage.slidePaths[slideID].map { (slide, $0) } }
        }
        if let (original, path) = source, original == slide {
            return try sourcePartReader(collectsDetails: true).resolve(slideID: slideID, path: path, location: locations[0], elementID: elementID)
        }
        // 編集した内容は、保存したときの構造で解決する。元の文書は変えない。
        let data = try PPTXWriter(self, format: sourceFormat ?? .pptx, options: .init(losses: .report)).write().data
        let reader = try PPTXReader(data, options: .init(limits: storage?.limits ?? .init()), collectsDetails: true)
        return try reader.resolve(slideID: slideID, path: reader.header().2[matches[0]].1, location: locations[0], elementID: elementID)
    }
    @concurrent public func resolveElement(id elementID: String, onSlide slideID: String) async throws -> ElementStyleResolution { try OperationCancellation.observing { try resolveElementSync(id: elementID, onSlide: slideID) } }
    private func resolveElementSync(id elementID: String, onSlide slideID: String) throws -> ElementStyleResolution { try resolveElement(id: elementID, onSlide: slideID) }
}

extension PPTXReader {
    fileprivate func resolve(slideID: String, path slidePart: String, location: [Int], elementID: String) throws -> ElementStyleResolution {
        let reader=self,slide=try readSlide(id:slideID,path:slidePart)
        func all(_ elements:[Element]) -> [Element] { elements.flatMap { [$0]+all($0.children) } }
        var siblings=slide.elements,found:Element?
        for index in location { guard siblings.indices.contains(index) else { throw SlideError.elementNotFound(id:elementID) };found=siblings[index];siblings=siblings[index].children }
        guard let direct=found else { throw SlideError.elementNotFound(id:elementID) }
        let layout=try slide.layoutPath.map { try reader.layout(at:$0) },master=try layout?.masterPath.map { try reader.master(at:$0) }
        var issues:[SlideDiagnostic]=[],origins:[String:StyleOrigin]=[:]
        func issue(_ message:String) { issues.append(.init(code:"styleUnresolved",feature:"STY-003",stage:.read,action:.unresolved,location:.init(part:slidePart,sourceElement:"ph",slideID:slideID,elementID:elementID),message:message)) }
        func unique(_ values:[Element],stage:String) -> Element? { if values.count > 1 { issue("\(stage)のplaceholder照合があいまいです");return nil };return values.first }
        let lp:Element?
        if let ph=direct.placeholder { lp=unique(all(layout?.elements ?? []).filter { $0.placeholder != nil && ($0.placeholder?.index ?? 0) == (ph.index ?? 0) },stage:"layout") }
        else { lp=nil }
        /// マスターの枠は題名・本文・日付・フッター・番号だけ。内容・字幕・画像などの枠は本文を継承する。
        func normalized(_ kind:String?) -> String { switch kind { case "title","ctrTitle": "title";case "dt","ftr","sldNum","hdr": kind!;default: "body" } }
        let mp:Element?
        if let ph=lp?.placeholder ?? direct.placeholder { mp=unique(all(master?.elements ?? []).filter { normalized($0.placeholder?.kind) == normalized(ph.kind) && $0.placeholder != nil },stage:"master") }
        else { mp=nil }
        if direct.placeholder != nil && lp == nil { issue("layoutのplaceholderが未解決です") }
        let format=try themeFormat(master:master,overrides:[layout?.themeOverridePath,slide.themeOverridePath]),theme=format.theme
        func matrix(_ kind:String,_ index:Int?) -> MarkupNode? { do { return try format.matrix(kind,index) } catch { issue("\(error)");return nil } }
        func styleFill(_ ref:StyleReference) throws -> Fill? { do { return try format.fill(ref) } catch let error as ThemeFormat.Unresolved { issue("\(error)");return nil } }
        func style(_ e:Element) throws -> MarkupNode? { try ThemeFormat.style(e) }
        var result=direct
        var inheritedScene: Scene3D?, inheritedShape: Shape3D?
        let layers:[(Element?,StyleOrigin)]=[(mp,.init(kind:.master,part:master?.path ?? "",elementID:mp?.id)),(lp,.init(kind:.layout,part:layout?.path ?? "",elementID:lp?.id)),(direct,.init(kind:.direct,part:slidePart,elementID:direct.id))]
        var frame:Rect?,fill:Fill?,stroke:Stroke?,geometry:ShapeGeometry?,custom:CustomGeometry?
        var rotation=0.0,flipH=false,flipV=false,childFrame:Rect?,resolvedEffects:ElementEffects?
        for (element,origin) in layers {
            guard let element else { continue }
            let effectStyleNode = element.effects?.reference.flatMap { matrix("effectStyleLst", $0.index) }
            if let node = effectStyleNode {
                inheritedScene = try reader.scene3D(node.child("scene3d"), part: theme?.path ?? "") ?? inheritedScene
                inheritedShape = try reader.shape3D(node.child("sp3d"), part: theme?.path ?? "") ?? inheritedShape
                if inheritedScene != nil { origins["scene3D"] = .init(kind: .theme, part: theme?.path ?? "") }; if inheritedShape != nil { origins["shape3D"] = .init(kind: .theme, part: theme?.path ?? "") }
            }
            if let scene = element.scene3D { inheritedScene = scene; origins["scene3D"] = origin }; if let shape = element.shape3D { inheritedShape = shape; origins["shape3D"] = origin }
            if let value=element.frame { frame=value;origins["frame"]=origin }
            if element.sourceProperties?.children.contains(where:{ ["spPr","grpSpPr","xfrm"].contains($0.name) && ($0.name == "xfrm" || $0.children.contains { $0.name == "xfrm" }) }) == true {
                rotation=element.rotation;flipH=element.isFlippedHorizontally;flipV=element.isFlippedVertically;childFrame=element.childFrame
                origins["transform"]=origin
            }
            if let reference=reader.styleReference(try style(element)?.child("fillRef"),part:origin.part) {
                fill=try styleFill(reference)
                origins["fill"] = fill == nil ? nil : .init(kind:.theme,part:theme?.path ?? "")
            }
            if let reference=reader.styleReference(try style(element)?.child("lnRef"),part:origin.part) {
                stroke=nil;origins["stroke"]=nil
                if reference.index == 0 { stroke=Stroke.none;origins["stroke"] = .init(kind:.theme,part:theme?.path ?? "") }
                else if let node=matrix("lnStyleLst",reference.index) {
                    if var value=try reader.stroke(node,part:theme?.path ?? "") { if case .solid(let color)=value.fill { value.fill = .solid(PPTXReader.ThemeFormat.recolor(color,reference.color)) };stroke=value }
                    origins["stroke"] = .init(kind:.theme,part:theme?.path ?? "")
                }
            }
            if let value=element.fill { fill=value;origins["fill"]=origin }
            if let value=element.stroke { stroke=value;origins["stroke"]=origin }
            if let value=element.geometry { geometry=value;custom=nil;origins["geometry"]=origin }
            if let value=element.customGeometry { custom=value;geometry=nil;origins["customGeometry"]=origin }
            if let effects=element.effects {
                if let reference=effects.reference {
                    resolvedEffects=nil;origins["effects"]=nil
                    if reference.index == 0 { resolvedEffects = .init(direct:[],reference:reference);origins["effects"] = .init(kind:.theme,part:theme?.path ?? "") }
                    else if let node=effectStyleNode,var value=reader.effects(node,style:nil,part:theme?.path ?? "") {
                        if var direct=value.direct {
                            for i in direct.indices { if case .outerShadow(var shadow)=direct[i] { shadow.color=shadow.color.map { PPTXReader.ThemeFormat.recolor($0,reference.color) };direct[i] = .outerShadow(shadow) } else if case .drawing(let effect) = direct[i] { direct[i] = .drawing(PPTXReader.ThemeFormat.recolor(effect, reference.color)) } };value.direct=direct
                        }
                        value.reference=reference;resolvedEffects=value;origins["effects"] = .init(kind:.theme,part:theme?.path ?? "")
                    }
                }
                if effects.direct != nil { resolvedEffects=effects;origins["effects"]=origin }
            }
        }
        result.frame=frame;result.fill=fill;result.stroke=stroke;result.geometry=geometry;result.customGeometry=custom
        result.rotation=rotation;result.isFlippedHorizontally=flipH;result.isFlippedVertically=flipV;result.childFrame=childFrame
        result.effects=resolvedEffects
        result.scene3D=inheritedScene; result.shape3D=inheritedShape
        if let body=direct.text {
            var resolved=body
            let styleKey=direct.placeholder == nil ? "otherStyle" : ["title":"titleStyle","body":"bodyStyle"][normalized((lp?.placeholder ?? direct.placeholder)?.kind)] ?? "otherStyle"
            func placeholderStyles(_ body:TextBody?) -> TextListStyle? {
                guard let body else { return nil };var levels:[Int:TextStyleLevel]=[:]
                for paragraph in body.paragraphs where levels[paragraph.style.level ?? 0] == nil { levels[paragraph.style.level ?? 0] = .init(paragraph:paragraph.style,text:paragraph.defaultTextStyle) }
                return .init(levels:levels)
            }
            let styleLayers:[(TextListStyle?,StyleOrigin)]=[(try reader.listStyle(reader.tree(package.mainPart).child("defaultTextStyle"),part:package.mainPart),.init(kind:.presentation,part:package.mainPart)),(master?.textStyles[styleKey],.init(kind:.master,part:master?.path ?? "")),(mp?.text?.listStyle,.init(kind:.master,part:master?.path ?? "",elementID:mp?.id)),(placeholderStyles(mp?.text),.init(kind:.master,part:master?.path ?? "",elementID:mp?.id)),(lp?.text?.listStyle,.init(kind:.layout,part:layout?.path ?? "",elementID:lp?.id)),(placeholderStyles(lp?.text),.init(kind:.layout,part:layout?.path ?? "",elementID:lp?.id)),(body.listStyle,.init(kind:.direct,part:slidePart,elementID:direct.id))]
            func stamp(_ text:TextStyle,_ prefix:String,_ origin:StyleOrigin) {
                for (name,exists) in [("font.family",text.font.family != nil),("font.size",text.font.size != nil),("font.eastAsianFamily",text.font.eastAsianFamily != nil),("font.complexScriptFamily",text.font.complexScriptFamily != nil),("bold",text.bold != nil),("italic",text.italic != nil),("underline",text.underline != nil),("color",text.color != nil),("language",text.language != nil)] where exists { origins[prefix+"."+name]=origin }
                if let a = text.appearance {
                    for (name, exists) in [("spacing",a.spacing != nil),("baseline",a.baseline != nil),("capitalization",a.capitalization != nil),("strike",a.strike != nil),("underlineStyle",a.underlineStyle != nil),("kerning",a.kerning != nil),("fill",a.fill != nil),("outline",a.outline != nil),("effects",a.effects != nil),("scene3D",a.scene3D != nil),("shape3D",a.shape3D != nil)] where exists { origins[prefix+".appearance."+name] = origin }
                }
            }
            func stampParagraph(_ value:ParagraphStyle,_ prefix:String,_ origin:StyleOrigin) {
                for (name,exists) in [("alignment",value.alignment != nil),("level",value.level != nil),("leftMargin",value.leftMargin != nil),("indent",value.indent != nil),("lineSpacing",value.lineSpacing != nil),("spaceBefore",value.spaceBefore != nil),("spaceAfter",value.spaceAfter != nil),("bullet",value.bullet != nil),("tabStops",value.tabStops != nil)] where exists { origins[prefix+"."+name]=origin }
            }
            for i in resolved.paragraphs.indices {
                let p=body.paragraphs[i],level=p.style.level ?? 0,prefix="paragraph[\(i)]"
                var paragraph=ParagraphStyle(),text=TextStyle()
                for (e,origin) in layers {
                    if let e,let reference=try style(e)?.child("fontRef"),let idx=reference.attr("idx"),["major","minor"].contains(idx),let theme {
                        text.font=idx == "major" ? theme.titleFont : theme.bodyFont
                        text.color=reader.color(reference,part:origin.part)
                        stamp(text,prefix+".text",.init(kind:.theme,part:theme.path))
                    }
                }
                for (list,origin) in styleLayers {
                    for value in [list?.defaultStyle,list?.levels[level]].compactMap({ $0 }) {
                        paragraph=paragraph.overlaying(value.paragraph);text=text.overlaying(value.text);stamp(value.text,prefix+".text",origin);stampParagraph(value.paragraph,prefix,origin)
                    }
                }
                let origin=layers[2].1
                paragraph=paragraph.overlaying(p.style);stampParagraph(p.style,prefix,origin)
                text=text.overlaying(p.defaultTextStyle);stamp(p.defaultTextStyle,prefix+".text",origin)
                resolved.paragraphs[i].style=paragraph;resolved.paragraphs[i].defaultTextStyle=text
                for j in p.runs.indices { resolved.paragraphs[i].runs[j].style=text.overlaying(p.runs[j].style);stamp(p.runs[j].style,prefix+".run[\(j)]",origin) }
                resolved.paragraphs[i].endTextStyle=text.overlaying(p.endTextStyle)
                func font(_ f:Font) -> Font {
                    guard let theme else { return f };var value=f
                    for (key,name) in [("latin",f.family),("ea",f.eastAsianFamily),("cs",f.complexScriptFamily)] {
                        guard let name,name.hasPrefix("+mj-") || name.hasPrefix("+mn-") else { continue }
                        let base=name.hasPrefix("+mj-") ? theme.titleFont : theme.bodyFont
                        let target=name.hasSuffix("lt") ? base.family : name.hasSuffix("ea") ? base.eastAsianFamily : name.hasSuffix("cs") ? base.complexScriptFamily : nil
                        guard let target,!target.isEmpty else { issue("themeフォントが未解決です: \(name)");continue }
                        if key == "latin" { value.family=target } else if key == "ea" { value.eastAsianFamily=target } else { value.complexScriptFamily=target }
                        origins[prefix+".font."+key] = .init(kind:.theme,part:theme.path)
                    }
                    return value
                }
                resolved.paragraphs[i].defaultTextStyle.font=font(resolved.paragraphs[i].defaultTextStyle.font)
                resolved.paragraphs[i].endTextStyle.font=font(resolved.paragraphs[i].endTextStyle.font)
                for j in p.runs.indices { resolved.paragraphs[i].runs[j].style.font=font(resolved.paragraphs[i].runs[j].style.font) }
            }
            var appearance: TextAppearance?
            for (element,origin) in layers {
                if let value = element?.text?.appearance { appearance = appearance?.overlaying(value) ?? value; origins["text.appearance"] = origin }
                if let value=element?.text?.insets { resolved.insets=value;origins["text.insets"]=origin }
                if let value=element?.text?.verticalAlignment { resolved.verticalAlignment=value;origins["text.verticalAlignment"]=origin }
                if let value=element?.text?.wrapsText { resolved.wrapsText=value;origins["text.wrapsText"]=origin }
                if let value=element?.text?.autofit { resolved.autofit=value;origins["text.autofit"]=origin }
                if let value=element?.text?.direction { resolved.direction=value;origins["text.direction"]=origin }
                if let value=element?.text?.warp { resolved.warp=value;origins["text.warp"]=origin }
                if let value=element?.text?.columnCount { resolved.columnCount=value;origins["text.columnCount"]=origin }
                if let value=element?.text?.columnSpacing { resolved.columnSpacing=value;origins["text.columnSpacing"]=origin }
            }
            resolved.appearance = appearance
            result.text=resolved
        }
        var background:Fill?
        for (value,reference,origin) in [(master?.background,master?.backgroundReference,StyleOrigin(kind:.master,part:master?.path ?? "")),(layout?.background,layout?.backgroundReference,.init(kind:.layout,part:layout?.path ?? "")),(slide.background,slide.backgroundReference,.init(kind:.direct,part:slidePart))] {
            if let reference { background=try styleFill(reference);origins["background"] = .init(kind:.theme,part:theme?.path ?? "") }
            if let value { background=value;origins["background"]=origin }
        }
        let map=slide.colorMapOverride ?? (slide.usesMasterColorMapping == true ? master?.colorMap : layout?.colorMapOverride ?? master?.colorMap) ?? [:]
        issues += reader.warnings.result
        result.id=elementID
        var conversion=conversion
        return .init(element:try conversion.element(result),details:result,background:conversion.fill(background),colorMap:map,origins:origins,diagnostics:issues,theme:theme)
    }
}
