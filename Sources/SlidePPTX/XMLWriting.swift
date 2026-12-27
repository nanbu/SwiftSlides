import Foundation
import SlideCore

extension MarkupNode {
    func copy() -> MarkupNode {
        let result = MarkupNode(name: name, namespace: namespace, qualifiedName: qualifiedName, attributes: attributes, attributeNames: attributeNames, namespaces: namespaces)
        result.content = content.map { switch $0 { case .text: $0; case .node(let node): .node(node.copy()) } }
        return result
    }
    /// 仕様の順番を守って加える。知らない子要素の位置は変えない。
    func insert(_ child: MarkupNode, order: [String]) {
        let rank = order.firstIndex(of: child.name) ?? order.count
        let index = content.firstIndex { item in
            guard case .node(let node) = item, node.isA || node.isP, let other = order.firstIndex(of: node.name) else { return false }
            return other > rank
        }
        content.insert(.node(child), at: index ?? content.count)
    }
    /// 同じ名前の子要素を置き換える。nilなら取り除く。
    func put(_ child: MarkupNode?, named name: String, order: [String]) {
        remove([name]); if let child { insert(child, order: order) }
    }
    var isBlank: Bool { attributes.isEmpty && children.isEmpty }
}

/// 値からDrawingMLを作る。元のノードには、変わった属性だけを書く。
/// 文字列はすべてMarkupNodeのescapeを通り、数値は書く前に検査する。
struct PPTXXML {
    let strict: Bool
    /// チャートの名前空間。描画はStrictでチャートはTransitionalのファイルもあるため、別に持つ。
    let chartNamespace: String
    /// 画像を文書へ加え、このパーツからの関連IDを返す。画像を置けない場所ではnil。
    let assetID: ((Asset) throws -> String)?
    /// モデルに現れない内容が一緒に消えるときに呼ぶ。
    let lose: ((_ element: String, _ message: String, _ feature: FeatureID) -> Void)?
    init(strict: Bool = false, chartNamespace: String? = nil, assetID: ((Asset) throws -> String)? = nil, lose: ((String, String, FeatureID) -> Void)? = nil) { self.strict = strict; self.chartNamespace = chartNamespace ?? chartNamespaces[strict ? 1 : 0]; self.assetID = assetID; self.lose = lose }

    // DrawingML ST_ShapeType names from the public format specification.
    static let validPresets: Set<String> = ["line","lineInv","triangle","rtTriangle","rect","diamond","parallelogram","trapezoid","nonIsoscelesTrapezoid","pentagon","hexagon","heptagon","octagon","decagon","dodecagon","star4","star5","star6","star7","star8","star10","star12","star16","star24","star32","roundRect","round1Rect","round2SameRect","round2DiagRect","snipRoundRect","snip1Rect","snip2SameRect","snip2DiagRect","plaque","ellipse","teardrop","homePlate","chevron","pieWedge","pie","blockArc","donut","noSmoking","rightArrow","leftArrow","upArrow","downArrow","stripedRightArrow","notchedRightArrow","bentUpArrow","leftRightArrow","upDownArrow","leftUpArrow","leftRightUpArrow","quadArrow","leftArrowCallout","rightArrowCallout","upArrowCallout","downArrowCallout","leftRightArrowCallout","upDownArrowCallout","quadArrowCallout","bentArrow","uturnArrow","circularArrow","leftCircularArrow","leftRightCircularArrow","curvedRightArrow","curvedLeftArrow","curvedUpArrow","curvedDownArrow","swooshArrow","cube","can","lightningBolt","heart","sun","moon","smileyFace","irregularSeal1","irregularSeal2","foldedCorner","bevel","frame","halfFrame","corner","diagStripe","chord","arc","leftBracket","rightBracket","leftBrace","rightBrace","bracketPair","bracePair","straightConnector1","bentConnector2","bentConnector3","bentConnector4","bentConnector5","curvedConnector2","curvedConnector3","curvedConnector4","curvedConnector5","callout1","callout2","callout3","accentCallout1","accentCallout2","accentCallout3","borderCallout1","borderCallout2","borderCallout3","accentBorderCallout1","accentBorderCallout2","accentBorderCallout3","wedgeRectCallout","wedgeRoundRectCallout","wedgeEllipseCallout","cloudCallout","cloud","ribbon","ribbon2","ellipseRibbon","ellipseRibbon2","leftRightRibbon","verticalScroll","horizontalScroll","wave","doubleWave","plus","flowChartProcess","flowChartDecision","flowChartInputOutput","flowChartPredefinedProcess","flowChartInternalStorage","flowChartDocument","flowChartMultidocument","flowChartTerminator","flowChartPreparation","flowChartManualInput","flowChartManualOperation","flowChartConnector","flowChartPunchedCard","flowChartPunchedTape","flowChartSummingJunction","flowChartOr","flowChartCollate","flowChartSort","flowChartExtract","flowChartMerge","flowChartOfflineStorage","flowChartOnlineStorage","flowChartMagneticTape","flowChartMagneticDisk","flowChartMagneticDrum","flowChartDisplay","flowChartDelay","flowChartAlternateProcess","flowChartOffpageConnector","actionButtonBlank","actionButtonHome","actionButtonHelp","actionButtonInformation","actionButtonForwardNext","actionButtonBackPrevious","actionButtonEnd","actionButtonBeginning","actionButtonReturn","actionButtonDocument","actionButtonSound","actionButtonMovie","gear6","gear9","funnel","mathPlus","mathMinus","mathMultiply","mathDivide","mathEqual","mathNotEqual","cornerTabs","squareTabs","plaqueTabs","chartX","chartStar","chartPlus"]
    static let fills: Set<String> = ["noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill"]
    static let fillOrder = ["noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill"]
    static let shapeOrder = ["xfrm", "custGeom", "prstGeom"] + fillOrder + ["ln", "effectLst", "effectDag", "scene3d", "sp3d", "extLst"]
    static let lineOrder = fillOrder + ["prstDash", "custDash", "round", "bevel", "miter", "headEnd", "tailEnd", "extLst"]
    static let runOrder = ["ln"] + fillOrder + ["effectLst", "effectDag", "highlight", "uLnTx", "uLn", "uFillTx", "uFill", "latin", "ea", "cs", "sym", "hlinkClick", "hlinkMouseOver", "rtl", "extLst"]
    static let paragraphOrder = ["lnSpc", "spcBef", "spcAft", "buClrTx", "buClr", "buSzTx", "buSzPct", "buSzPts", "buFontTx", "buFont", "buNone", "buAutoNum", "buChar", "buBlip", "tabLst", "defRPr", "extLst"]
    static let bodyOrder = ["prstTxWarp", "noAutofit", "normAutofit", "spAutoFit", "scene3d", "sp3d", "flatTx", "extLst"]
    static let cellOrder = ["lnL", "lnR", "lnT", "lnB", "lnTlToBr", "lnBlToTr", "cell3D"] + fillOrder + ["headers", "extLst"]

    private func make(_ prefix: String, _ namespace: String, _ name: String, _ attributes: KeyValuePairs<String, String?>, _ children: [MarkupNode]) -> MarkupNode {
        let node = MarkupNode(name: name, namespace: namespace, qualifiedName: prefix + ":" + name,
                              namespaces: ["a": strict ? NS.strictA : NS.a, "p": strict ? NS.strictP : NS.p, "r": strict ? NS.strictR : NS.r])
        for (key, value) in attributes where value != nil { node.set(key, value) }
        node.content = children.map(MarkupNode.Content.node)
        return node
    }
    func a(_ name: String, _ attributes: KeyValuePairs<String, String?> = [:], _ children: [MarkupNode] = []) -> MarkupNode { make("a", strict ? NS.strictA : NS.a, name, attributes, children) }
    func p(_ name: String, _ attributes: KeyValuePairs<String, String?> = [:], _ children: [MarkupNode] = []) -> MarkupNode { make("p", strict ? NS.strictP : NS.p, name, attributes, children) }

    /// チャートの要素。値を一つだけ持つものは`val`へ書く。
    func c(_ name: String, _ value: String? = nil, _ children: [MarkupNode] = []) -> MarkupNode {
        let node = MarkupNode(name: name, namespace: chartNamespace, qualifiedName: "c:" + name, namespaces: ["c": chartNamespace, "a": strict ? NS.strictA : NS.a, "r": strict ? NS.strictR : NS.r])
        if let value { node.set("val", value) }
        node.content = children.map(MarkupNode.Content.node); return node
    }

    static func emu(_ value: Double) -> String { String(Int64((value * 12_700).rounded())) }
    static func scaled(_ value: Double, _ scale: Double, _ range: ClosedRange<Double>, _ name: String) throws -> String {
        guard value.isFinite, range.contains(value) else { throw SlideError.invalidModel(detail: "\(name)が範囲外です") }
        return String(Int64((value * scale).rounded()))
    }
    private static let lengths = 0.0...1e10
    static func flag(_ value: Bool) -> String { value ? "1" : "0" }

    // MARK: 塗りと線

    func color(_ color: Color) throws -> MarkupNode {
        func percent(_ value: Double) throws -> String { try Self.scaled(value, 100_000, -1000...1000, "色の成分") }
        let value = color.colorValue, node: MarkupNode
        switch value.base {
        case .sRGB(let hex):
            guard hex.utf8.count == 6, hex.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { throw SlideError.invalidModel(detail: "RGBは6桁の16進数です") }
            node = a("srgbClr", ["val": hex])
        case .scheme(let name):
            guard ThemeColors.slots.contains(where: { $0.0 == name }) || ["bg1", "bg2", "tx1", "tx2", "phClr"].contains(name) else { throw SlideError.invalidModel(detail: "未知のテーマ色") }
            node = a("schemeClr", ["val": name])
        case .system(let name, let fallback): try ModelValidation.string(name); node = a("sysClr", ["val": name, "lastClr": fallback])
        case .preset(let name): try ModelValidation.string(name); node = a("prstClr", ["val": name])
        case .scRGB(let red, let green, let blue): node = try a("scrgbClr", ["r": percent(red), "g": percent(green), "b": percent(blue)])
        case .hsl(let hue, let saturation, let luminance): node = try a("hslClr", ["hue": Self.scaled(hue, 60_000, 0...360, "色相"), "sat": percent(saturation), "lum": percent(luminance)])
        }
        for transform in value.transforms {
            guard [NS.a, NS.strictA].contains(transform.namespace), transform.name.wholeMatch(of: /[A-Za-z]+/) != nil, transform.value?.wholeMatch(of: /-?\d+(\.\d+)?%?/) != nil || transform.value == nil else { throw SlideError.invalidModel(detail: "色変換が不正です") }
            node.content.append(.node(a(transform.name, ["val": transform.value])))
        }
        return node
    }
    /// 知らない属性と、変わっていない属性には触れない。
    func patchStroke(_ node: MarkupNode, from old: Stroke?, to new: Stroke) throws {
        if new.fill == .none {
            node.content = [.node(a("noFill"))]; node.set("w", try new.width.map { try Self.scaled($0, 12_700, Self.lengths, "線の幅") }); return
        }
        guard new.fill != .group else { throw SlideError.invalidModel(detail: "線にグループの塗りは使えません") }
        if case .image = new.fill { throw SlideError.invalidModel(detail: "線に画像の塗りは使えません") }
        let old = old.flatMap { $0.fill == .none ? nil : $0 }
        if old?.fill != new.fill { try patchFill(node, from: old?.fill, to: new.fill, order: Self.lineOrder) }
        if old == nil || old?.width != new.width { node.set("w", try new.width.map { try Self.scaled($0, 12_700, Self.lengths, "線の幅") }) }
        if old?.dash != new.dash { node.remove(["prstDash", "custDash"]); node.insert(a("prstDash", ["val": new.dash.rawValue]), order: Self.lineOrder) }
        if old == nil || old?.cap != new.cap { node.set("cap", new.cap.map { switch $0 { case .flat: "flat"; case .round: "rnd"; case .square: "sq" } }) }
        if old == nil || old?.join != new.join {
            node.remove(["round", "bevel", "miter"])
            switch new.join {
            case nil: break
            case .round: node.insert(a("round"), order: Self.lineOrder)
            case .bevel: node.insert(a("bevel"), order: Self.lineOrder)
            case .miter(let limit): node.insert(a("miter", ["lim": try limit.map { try Self.scaled($0, 100_000, 0...10_000, "線の角") }]), order: Self.lineOrder)
            }
        }
        for (name, before, after) in [("headEnd", old?.startArrow, new.startArrow), ("tailEnd", old?.endArrow, new.endArrow)] where before != after {
            if let end = node.child(name) { end.set("type", after.rawValue) } else { node.insert(a(name, ["type": after.rawValue]), order: Self.lineOrder) }
        }
    }
    /// 親の中の線を、値の変化に合わせて加え、直し、取り除く。
    func patchStroke(in parent: MarkupNode, named name: String, from old: Stroke?, to new: Stroke?, order: [String]) throws {
        guard old != new else { return }
        guard let new else { parent.remove([name]); return }
        if let existing = parent.child(name) { try patchStroke(existing, from: old, to: new) }
        else { let node = a(name); try patchStroke(node, from: nil, to: new); parent.insert(node, order: order) }
    }

    // MARK: 図形

    func transform(_ e: Element, p usesP: Bool = false, childFrame: Rect? = nil) -> MarkupNode {
        let f = e.frame ?? Rect(x: 0, y: 0, width: 0, height: 0)
        var children = [a("off", ["x": Self.emu(f.x), "y": Self.emu(f.y)]), a("ext", ["cx": Self.emu(f.width), "cy": Self.emu(f.height)])]
        if let c = childFrame { children += [a("chOff", ["x": Self.emu(c.x), "y": Self.emu(c.y)]), a("chExt", ["cx": Self.emu(c.width), "cy": Self.emu(c.height)])] }
        let attributes: KeyValuePairs<String, String?> = ["rot": e.rotation == 0 ? nil : String(Int64((e.rotation * 60_000).rounded())), "flipH": e.isFlippedHorizontally ? "1" : nil, "flipV": e.isFlippedVertically ? "1" : nil]
        return usesP ? p("xfrm", attributes, children) : a("xfrm", attributes, children)
    }
    func geometry(_ value: ShapeGeometry) throws -> MarkupNode {
        switch value.kind {
        case .path(let path): return try pathGeometry(path)
        case .preset(let name, let adjustments):
            guard Self.validPresets.contains(name) else { throw SlideError.invalidModel(detail: name.isEmpty ? "新しい図形には形の指定が必要です" : "未知の図形プリセット: \(name)") }
            let list = a("avLst"); try patchAdjustments(list, from: [:], to: adjustments)
            return a("prstGeom", ["prst": name], [list])
        }
    }
    func patchAdjustments(_ list: MarkupNode, from old: [String: Double], to new: [String: Double]) throws {
        list.content.removeAll { if case .node(let node) = $0, let name = node.attr("name") { old[name] != nil && new[name] == nil } else { false } }
        for (name, value) in new.sorted(by: { $0.key < $1.key }) where old[name] != value {
            guard name.wholeMatch(of: /[A-Za-z][A-Za-z0-9]*/) != nil else { throw SlideError.invalidModel(detail: "調整値の名前が不正です") }
            let formula = "val " + (try Self.scaled(value, 1, -2_147_483_648...2_147_483_647, "図形の調整値"))
            if let guide = list.named("gd").first(where: { $0.attr("name") == name }) { guide.set("fmla", formula) } else { list.content.append(.node(a("gd", ["name": name, "fmla": formula]))) }
        }
    }

    // MARK: 文字

    /// `rPr` / `defRPr` / `endParaRPr`。
    func patchStyle(_ node: MarkupNode, from old: TextStyle, to new: TextStyle) throws {
        guard old != new else { return }
        if old.font.size != new.font.size { node.set("sz", try new.font.size.map { try Self.scaled($0, 100, 1...4000, "文字の大きさ") }) }
        if old.bold != new.bold { node.set("b", new.bold.map(Self.flag)) }
        if old.italic != new.italic { node.set("i", new.italic.map(Self.flag)) }
        if old.underline != new.underline {
            let names: Set<String> = ["none", "words", "sng", "dbl", "heavy", "dotted", "dottedHeavy", "dash", "dashHeavy", "dashLong", "dashLongHeavy", "dotDash", "dotDashHeavy", "dotDotDash", "dotDotDashHeavy", "wavy", "wavyHeavy", "wavyDbl"]
            guard new.underline.map({ names.contains($0.rawValue) }) ?? true else { throw SlideError.invalidModel(detail: "未知の下線です") }
            node.set("u", new.underline?.rawValue)
        }
        if old.strikethrough != new.strikethrough { node.set("strike", new.strikethrough.map { switch $0 { case .none: "noStrike"; case .single: "sngStrike"; case .double: "dblStrike" } }) }
        if old.capitalization != new.capitalization { node.set("cap", new.capitalization?.rawValue) }
        if old.spacing != new.spacing { node.set("spc", try new.spacing.map { try Self.scaled($0, 100, -4000...4000, "文字の間隔") }) }
        if old.baselineOffset != new.baselineOffset { node.set("baseline", try new.baselineOffset.map { try Self.scaled($0, 100_000, -10...10, "文字の上下移動") }) }
        if old.kerningThreshold != new.kerningThreshold { node.set("kern", try new.kerningThreshold.map { try Self.scaled($0, 100, 0...4000, "字間を詰める大きさ") }) }
        if old.language != new.language { node.set("lang", new.language) }
        try patchStroke(in: node, named: "ln", from: old.outline, to: new.outline, order: Self.runOrder)
        if old.fill != new.fill { try patchFill(node, from: old.fill, to: new.fill, order: Self.runOrder) }
        try patchEffects(in: node, from: old.effects, to: new.effects, order: Self.runOrder)
        if old.highlight != new.highlight { node.put(try new.highlight.map { try a("highlight", [:], [color($0)]) }, named: "highlight", order: Self.runOrder) }
        for (name, before, after) in [("latin", old.font.family, new.font.family), ("ea", old.font.eastAsianFamily, new.font.eastAsianFamily), ("cs", old.font.complexScriptFamily, new.font.complexScriptFamily)] where before != after {
            // panoseなどは元のフォントの説明なので、一緒に取り替える。
            node.put(after.map { a(name, ["typeface": $0]) }, named: name, order: Self.runOrder)
        }
    }
    func patchParagraphStyle(_ node: MarkupNode, from old: ParagraphStyle, to new: ParagraphStyle) throws {
        guard old != new else { return }
        if old.alignment != new.alignment { node.set("algn", new.alignment?.rawValue) }
        if old.level != new.level { node.set("lvl", new.level.map(String.init)) }
        if old.leftMargin != new.leftMargin { node.set("marL", new.leftMargin.map(Self.emu)) }
        if old.indent != new.indent { node.set("indent", new.indent.map(Self.emu)) }
        for (name, before, after) in [("lnSpc", old.lineSpacing, new.lineSpacing), ("spcBef", old.spaceBefore, new.spaceBefore), ("spcAft", old.spaceAfter, new.spaceAfter)] where before != after {
            node.put(try after.map { value in
                switch value {
                case .points(let n): a(name, [:], [a("spcPts", ["val": try Self.scaled(n, 100, 0...1584, "段落の間隔")])])
                case .percentage(let n): a(name, [:], [a("spcPct", ["val": try Self.scaled(n, 100_000, 0...132, "段落の間隔")])])
                }
            }, named: name, order: Self.paragraphOrder)
        }
        if old.bullet != new.bullet {
            node.remove(["buNone", "buAutoNum", "buChar", "buBlip"])
            switch new.bullet {
            case nil: break
            case Optional.some(.none): node.insert(a("buNone"), order: Self.paragraphOrder)
            case .character(let character): node.insert(a("buChar", ["char": character]), order: Self.paragraphOrder)
            case .image(let asset):
                guard let assetID else { throw SlideError.unsafeEdit(detail: "この場所の箇条書きには画像を使えません") }
                let blip = a("blip"); blip.setRel("embed", try assetID(asset), strict: strict)
                node.insert(a("buBlip", [:], [blip]), order: Self.paragraphOrder)
            case .numbered(let type, let start): node.insert(a("buAutoNum", ["type": type, "startAt": start == 1 ? nil : String(start)]), order: Self.paragraphOrder)
            }
        }
        if old.tabStops != new.tabStops {
            node.put(try new.tabStops.map { stops in
                a("tabLst", [:], try stops.map { a("tab", ["pos": try Self.scaled($0.position, 12_700, -1e5...1e5, "タブの位置"), "algn": ["left": "l", "center": "ctr", "right": "r", "decimal": "dec"][$0.alignment.rawValue]]) })
            }, named: "tabLst", order: Self.paragraphOrder)
        }
    }
    func direction(_ value: TextBody.Direction?) -> String? {
        value.map { switch $0 { case .horizontal: "horz"; case .vertical: "wordArtVert"; case .verticalEastAsian: "eaVert"; case .rotated90: "vert"; case .rotated270: "vert270" } }
    }
    func patchBody(_ node: MarkupNode, from old: TextBody, to new: TextBody) throws {
        if old.insets != new.insets {
            for (key, before, after) in [("lIns", old.insets?.left, new.insets?.left), ("tIns", old.insets?.top, new.insets?.top), ("rIns", old.insets?.right, new.insets?.right), ("bIns", old.insets?.bottom, new.insets?.bottom)] where before != after { node.set(key, after.map(Self.emu)) }
        }
        if old.verticalAlignment != new.verticalAlignment { node.set("anchor", new.verticalAlignment?.rawValue) }
        if old.wrapsText != new.wrapsText { node.set("wrap", new.wrapsText.map { $0 ? "square" : "none" }) }
        if old.direction != new.direction { node.set("vert", direction(new.direction)) }
        if old.warp != new.warp {
            if let warp = new.warp {
                let existing = node.child("prstTxWarp").flatMap { $0.attr("prst") == warp.style.rawValue ? $0 : nil }, made = existing ?? a("prstTxWarp", ["prst": warp.style.rawValue], [a("avLst")])
                if made.child("avLst") == nil { made.content.append(.node(a("avLst"))) }
                try patchAdjustments(made.child("avLst")!, from: existing == nil ? [:] : old.warp?.adjustments ?? [:], to: warp.adjustments)
                if existing == nil { node.put(made, named: "prstTxWarp", order: Self.bodyOrder) }
            } else { node.remove(["prstTxWarp"]) }
        }
        if old.columnCount != new.columnCount { node.set("numCol", try new.columnCount.map { try Self.scaled(Double($0), 1, 1...16, "段の数") }) }
        if old.columnSpacing != new.columnSpacing { node.set("spcCol", try new.columnSpacing.map { try Self.scaled($0, 12_700, Self.lengths, "段の間隔") }) }
        if old.autofit != new.autofit {
            if case .shrinkText(let scale) = new.autofit {
                let value = scale == 1 ? nil : try Self.scaled(scale, 100_000, 0.01...1, "文字の縮小率")
                if let existing = node.child("normAutofit") { existing.set("fontScale", value) }
                else { node.remove(["noAutofit", "spAutoFit"]); node.insert(a("normAutofit", ["fontScale": value]), order: Self.bodyOrder) }
            } else {
                node.remove(["noAutofit", "normAutofit", "spAutoFit"])
                if let value = new.autofit { node.insert(a(value == .none ? "noAutofit" : "spAutoFit"), order: Self.bodyOrder) }
            }
        }
    }

    static func groupHeader() -> String { "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>" }
    static func envelope(_ tag: String, _ body: String, strict: Bool = false) -> String { "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><p:\(tag) xmlns:a=\"\(strict ? NS.strictA : NS.a)\" xmlns:r=\"\(strict ? NS.strictR : NS.r)\" xmlns:p=\"\(strict ? NS.strictP : NS.p)\">\(body)</p:\(tag)>" }
    static func core(_ metadata: Metadata) throws -> String {
        let body = try CoreProperty.all.compactMap { property in try property.value(metadata).map { property.xml($0) } }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?><cp:coreProperties \(CoreProperty.namespaces)>\(body)</cp:coreProperties>"
    }
    func theme(_ theme: Theme) throws -> String {
        let colors = try ThemeColors.slots.map { name, slot in
            try "<a:\(name)>\(themeColor(theme.colors[keyPath: slot]).xml)</a:\(name)>"
        }.joined()
        func font(_ f: Font, _ tag: String) -> String { "<a:\(tag)><a:latin typeface=\"\(escapeXML(f.family ?? "Aptos"))\"/><a:ea typeface=\"\(escapeXML(f.eastAsianFamily ?? ""))\"/><a:cs typeface=\"\(escapeXML(f.complexScriptFamily ?? ""))\"/>\(f.supplementalFamilies.sorted(by: { $0.key < $1.key }).map { "<a:font script=\"\(escapeXML($0.key))\" typeface=\"\(escapeXML($0.value))\"/>" }.joined())</a:\(tag)>" }
        let fill = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>"
        let fills = Array(repeating:fill,count:3).joined()
        let lines = [1.0,2,3].map { "<a:ln w=\"\(Self.emu($0))\" cap=\"flat\" cmpd=\"sng\" algn=\"ctr\">\(fill)<a:prstDash val=\"solid\"/><a:miter lim=\"800000\"/></a:ln>" }.joined()
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?><a:theme xmlns:a=\"\(strict ? NS.strictA : NS.a)\" name=\"\(escapeXML(theme.name))\"><a:themeElements><a:clrScheme name=\"SwiftSlides\">\(colors)</a:clrScheme><a:fontScheme name=\"SwiftSlides\">\(font(theme.titleFont,"majorFont"))\(font(theme.bodyFont,"minorFont"))</a:fontScheme><a:fmtScheme name=\"SwiftSlides\"><a:fillStyleLst>\(fills)</a:fillStyleLst><a:lnStyleLst>\(lines)</a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst>\(fills)</a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>"
    }
    static let colorMap = "<p:clrMap accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" bg1=\"lt1\" bg2=\"lt2\" folHlink=\"folHlink\" hlink=\"hlink\" tx1=\"dk1\" tx2=\"dk2\"/>"
}
