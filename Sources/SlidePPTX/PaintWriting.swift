import Foundation
import SlideCore

/// 塗り・画像・効果・自由曲線。元のノードがあれば、変わった部分だけを書く。
extension PPTXXML {
    private static let patterns: Set<String> = ["pct5", "pct10", "pct20", "pct25", "pct30", "pct40", "pct50", "pct60", "pct70", "pct75", "pct80", "pct90", "horz", "vert", "ltHorz", "ltVert", "dkHorz", "dkVert", "narHorz", "narVert", "dashHorz", "dashVert", "cross", "dnDiag", "upDiag", "ltDnDiag", "ltUpDiag", "dkDnDiag", "dkUpDiag", "wdDnDiag", "wdUpDiag", "dashDnDiag", "dashUpDiag", "diagCross", "smCheck", "lgCheck", "smGrid", "lgGrid", "dotGrid", "smConfetti", "lgConfetti", "horzBrick", "diagBrick", "solidDmnd", "openDmnd", "dotDmnd", "plaid", "sphere", "weave", "divot", "shingle", "wave", "trellis", "zigZag"]
    private static let gradientOrder = ["gsLst", "lin", "path", "tileRect"]
    private static let pictureOrder = ["blip", "srcRect", "tile", "stretch"]
    private static let blipOrder = ["alphaModFix", "grayscl", "duotone", "lum", "extLst"]
    private static let effectOrder = ["blur", "fillOverlay", "glow", "innerShdw", "outerShdw", "prstShdw", "reflection", "softEdge"]
    private static let modeledEffects: Set<String> = ["blur", "glow", "innerShdw", "outerShdw", "reflection", "softEdge"]
    private static let geometryOrder = ["avLst", "gdLst", "ahLst", "cxnLst", "rect", "pathLst"]
    static let svg = "http://schemas.microsoft.com/office/drawing/2016/SVG/main"

    private static func percent(_ value: Double, _ range: ClosedRange<Double>, _ name: String) throws -> String { try scaled(value, 100_000, range, name) }
    /// 0以上360未満。360は書けない。
    private static func angle(_ value: Double, _ name: String) throws -> String { try scaled(value, 60_000, 0...(21_599_999.0 / 60_000), name) }
    private static func length(_ value: Double, _ name: String) throws -> String { try scaled(value, 12_700, 0...1e5, name) }
    private func rect(_ name: String, _ value: Insets, _ range: ClosedRange<Double>, _ label: String) throws -> MarkupNode {
        func edge(_ value: Double) throws -> String? { let text = try Self.percent(value, range, label); return text == "0" ? nil : text }
        return try a(name, ["l": edge(value.left), "t": edge(value.top), "r": edge(value.right), "b": edge(value.bottom)])
    }

    // MARK: 塗り

    func fill(_ fill: Fill) throws -> MarkupNode {
        switch fill {
        case .none: return a("noFill")
        case .solid(let value): return try a("solidFill", [:], [color(value)])
        case .group: return a("grpFill")
        case .gradient(let value): let node = a("gradFill"); try patchGradient(node, from: nil, to: value); return node
        case .pattern(let value):
            guard Self.patterns.contains(value.preset.rawValue) else { throw SlideError.invalidModel(detail: "未知の模様です") }
            return try a("pattFill", ["prst": value.preset.rawValue], [a("fgClr", [:], [color(value.foreground)]), a("bgClr", [:], [color(value.background)])])
        case .image(let value): let node = a("blipFill"); try patchImageFill(node, from: nil, to: value); return node
        }
    }
    func patchFill(_ node: MarkupNode, from old: Fill?, to value: Fill?, order: [String]) throws {
        switch (old, value) {
        case (.gradient(let old), .gradient(let new)): if let existing = node.child("gradFill") { try patchGradient(existing, from: old, to: new); return }
        case (.image(let old), .image(let new)): if let existing = node.child("blipFill") { try patchImageFill(existing, from: old, to: new); return }
        default: break
        }
        let new = try value.map(fill)
        node.remove(Self.fills); if let new { node.insert(new, order: order) }
    }
    private func patchGradient(_ node: MarkupNode, from old: GradientFill?, to new: GradientFill) throws {
        guard new.stops.count >= 2 else { throw SlideError.invalidModel(detail: "グラデーションには2つ以上の色が必要です") }
        if old?.stops != new.stops {
            node.put(a("gsLst", [:], try new.stops.map { try a("gs", ["pos": Self.percent($0.position, 0...1, "グラデーションの位置")], [color($0.color)]) }), named: "gsLst", order: Self.gradientOrder)
        }
        if old?.kind != new.kind {
            // tileRectは中心から広がる形の一部なので、種類を変えるときは残さない。
            switch (old?.kind, new.kind) { case (.linear, .linear), (.path, .path): break; default: node.remove(["tileRect"]) }
            node.remove(["lin", "path"])
            switch new.kind {
            case .linear(let angle, let isScaled): node.insert(try a("lin", ["ang": Self.angle(angle, "グラデーションの角度"), "scaled": Self.flag(isScaled)]), order: Self.gradientOrder)
            case .path(let path, let focus):
                node.insert(try a("path", ["path": path == .rectangle ? "rect" : path.rawValue], [rect("fillToRect", focus, 0...1, "グラデーションの中心")]), order: Self.gradientOrder)
            }
        }
        if old?.rotatesWithShape != new.rotatesWithShape { node.set("rotWithShape", new.rotatesWithShape.map(Self.flag)) }
    }
    private func patchImageFill(_ node: MarkupNode, from old: ImageFill?, to new: ImageFill) throws {
        guard new.image.mask == .rectangle else { throw SlideError.invalidModel(detail: "画像の塗りには切り抜く形を指定できません") }
        try patchPicture(node, from: old?.image, to: new.image)
        if old?.mode != new.mode {
            switch new.mode {
            case .stretch(let insets):
                node.remove(["tile"]); node.put(a("stretch", [:], [try rect("fillRect", insets, -100...100, "画像を引き伸ばす範囲")]), named: "stretch", order: Self.pictureOrder)
            case .tile(let scaleX, let scaleY, let offset):
                node.remove(["stretch"])
                let tile = node.child("tile") ?? a("tile", ["flip": "none", "algn": "tl"])
                for (key, value) in [("sx", scaleX), ("sy", scaleY)] { tile.set(key, try Self.percent(value, 0.0001...100, "並べる画像の倍率")) }
                for (key, value) in [("tx", offset.x), ("ty", offset.y)] { tile.set(key, try Self.scaled(value, 12_700, -1e5...1e5, "並べる画像の位置")) }
                if node.child("tile") == nil { node.insert(tile, order: Self.pictureOrder) }
            }
        }
        if old?.rotatesWithShape != new.rotatesWithShape { node.set("rotWithShape", new.rotatesWithShape.map(Self.flag)) }
    }

    // MARK: 画像

    /// `blipFill`の中の、画像への参照・切り抜き・補正。
    func patchPicture(_ node: MarkupNode, from old: Image?, to new: Image) throws {
        guard old != new else { return }
        let blip = node.child("blip") ?? a("blip")
        if node.child("blip") == nil { node.content.insert(.node(blip), at: 0) }
        if old?.asset != new.asset || old?.vector != new.vector { try replaceImage(blip, with: new) }
        if (old?.crop ?? .zero) != new.crop {
            guard new.crop.left + new.crop.right < 1, new.crop.top + new.crop.bottom < 1 else { throw SlideError.invalidModel(detail: "画像の見える範囲が残りません") }
            let made = try rect("srcRect", new.crop, -100...1, "画像の切り抜き")
            node.put(made.isBlank ? nil : made, named: "srcRect", order: Self.pictureOrder)
        }
        let before = old?.adjustments ?? .init(), after = new.adjustments
        if before.opacity != after.opacity { blip.put(try after.opacity.map { try a("alphaModFix", ["amt": Self.percent($0, 0...1, "画像の不透明度")]) }, named: "alphaModFix", order: Self.blipOrder) }
        if before.isGrayscale != after.isGrayscale { blip.put(after.isGrayscale ? a("grayscl") : nil, named: "grayscl", order: Self.blipOrder) }
        if before.duotone != after.duotone {
            guard after.duotone.map({ $0.count == 2 }) ?? true else { throw SlideError.invalidModel(detail: "2色の補正には2つの色が必要です") }
            blip.put(try after.duotone.map { a("duotone", [:], try $0.map(color)) }, named: "duotone", order: Self.blipOrder)
        }
        if before.brightness != after.brightness || before.contrast != after.contrast {
            func value(_ value: Double?, _ name: String) throws -> String? { try value.map { try Self.percent($0, -1...1, name) } }
            let made = try a("lum", ["bright": value(after.brightness, "画像の明るさ"), "contrast": value(after.contrast, "画像のコントラスト")])
            blip.put(made.isBlank ? nil : made, named: "lum", order: Self.blipOrder)
        }
    }
    private func replaceImage(_ blip: MarkupNode, with image: Image) throws {
        guard let assetID else { throw SlideError.unsafeEdit(detail: "この場所には画像を保存できません") }
        // 元の画像から作った加工情報とSVGは、新しい画像には使えない。
        if let list = blip.child("extLst") {
            func hasReference(_ node: MarkupNode) -> Bool { node.attributes.keys.contains { $0.hasPrefix(NS.r + "|") || $0.hasPrefix(NS.strictR + "|") } || node.children.contains(where: hasReference) }
            list.content.removeAll { item in
                guard case .node(let ext) = item, hasReference(ext) else { return false }
                if let name = ext.children.first?.name, name != "svgBlip" { lose?(name, "元の画像の加工情報が出力から消えます", "IMG-005") }
                return true
            }
            if list.children.isEmpty { blip.remove(["extLst"]) }
        }
        for namespace in [NS.r, NS.strictR] { blip.attributes["\(namespace)|link"] = nil; blip.attributeNames["\(namespace)|link"] = nil }
        blip.setRel("embed", try assetID(image.asset), strict: strict)
        guard let vector = image.vector else { return }
        let reference = MarkupNode(name: "svgBlip", namespace: Self.svg, qualifiedName: "asvg:svgBlip", namespaces: ["asvg": Self.svg, "r": strict ? NS.strictR : NS.r])
        reference.setRel("embed", try assetID(vector), strict: strict)
        let list = blip.child("extLst") ?? a("extLst")
        list.content.append(.node(a("ext", ["uri": "{96DAC541-7B7A-43D3-8B79-37D633B846F1}"], [reference])))
        if blip.child("extLst") == nil { blip.insert(list, order: Self.blipOrder) }
    }

    // MARK: 効果

    /// 親の`effectLst`を、値の変化に合わせて書く。
    func patchEffects(in parent: MarkupNode, from old: Effects?, to new: Effects?, order: [String]) throws {
        guard old != new else { return }
        var old = old
        if new?.hasUnmodeledEffects == true {
            guard old?.hasUnmodeledEffects == true, parent.child("effectDag") == nil else { throw SlideError.unsafeEdit(detail: "型で表せない効果は、別の要素へ写したり組み合わせを変えたりできません") }
        } else if old?.hasUnmodeledEffects == true || new == nil {
            // 型にある効果は呼出側が値を見て置き換えている。見えない効果だけを損失に数える。
            var lost = parent.child("effectDag").map { [$0.name] } ?? []
            for child in parent.child("effectLst")?.children ?? [] where !Self.modeledEffects.contains(child.name) { lost.append(child.name) }
            for name in lost { lose?(name, "型で表せない効果が出力から消えます", "PNT-009") }
            parent.remove(["effectLst", "effectDag"]); old = nil
        }
        guard let new else { return }
        let list = parent.child("effectLst") ?? a("effectLst")
        /// 値がなければ消し、あれば変わった属性だけを書く。
        func put<T: Equatable>(_ name: String, _ before: T?, _ after: T?, color: (T) -> Color?, _ attributes: (T) throws -> [(String, String?)], fixed: KeyValuePairs<String, String?> = [:]) throws {
            guard before != after else { return }
            guard let after else { list.remove([name]); return }
            let existing = before == nil ? nil : list.named(name).last, node = existing ?? a(name, fixed)
            if existing == nil { list.remove([name]) }
            let previous = existing == nil ? [] : try before.map(attributes) ?? [], values = try attributes(after)
            for (index, (key, value)) in values.enumerated() where existing == nil || previous[index].1 != value { node.set(key, value) }
            if let new = color(after), existing == nil || before.flatMap(color) != new { node.content = [.node(try self.color(new))] }
            if existing == nil { list.insert(node, order: Self.effectOrder) }
        }
        try put("blur", old?.blurRadius, new.blurRadius, color: { _ in nil }) { [("rad", try Self.length($0, "ぼかしの大きさ"))] }
        try put("glow", old?.glow, new.glow, color: \.color) { [("rad", try Self.length($0.radius, "光彩の大きさ"))] }
        try put("innerShdw", old?.innerShadow, new.innerShadow, color: \.color) {
            [("blurRad", try Self.length($0.blurRadius, "影のぼかし")), ("dist", try Self.length($0.distance, "影の距離")), ("dir", try Self.angle($0.angle, "影の向き"))]
        }
        try put("outerShdw", old?.shadow, new.shadow, color: \.color) {
            [("blurRad", try Self.length($0.blurRadius, "影のぼかし")), ("dist", try Self.length($0.distance, "影の距離")), ("dir", try Self.angle($0.angle, "影の向き")),
             ("sx", $0.scaleX == 1 ? nil : try Self.percent($0.scaleX, -100...100, "影の倍率")), ("sy", $0.scaleY == 1 ? nil : try Self.percent($0.scaleY, -100...100, "影の倍率")), ("rotWithShape", $0.rotatesWithShape.map(Self.flag))]
        }
        // 揃え位置は大きさを変えない影では働かない。大きさを変えたときに、見えない指定を効かせない。
        if !new.hasUnmodeledEffects, let shadow = new.shadow, shadow.scaleX != 1 || shadow.scaleY != 1 { list.child("outerShdw")?.set("algn", nil) }
        try put("reflection", old?.reflection, new.reflection, color: { _ in nil }, {
            [("blurRad", try Self.length($0.blurRadius, "反射のぼかし")), ("stA", try Self.percent($0.opacity, 0...1, "反射の不透明度")), ("endPos", try Self.percent($0.length, 0...1, "反射の長さ")), ("dist", try Self.length($0.distance, "反射の距離"))]
        }, fixed: ["dir": "5400000", "sy": "-100000", "algn": "bl", "rotWithShape": "0"])
        try put("softEdge", old?.softEdgeRadius, new.softEdgeRadius, color: { _ in nil }) { [("rad", try Self.length($0, "縁のぼかし"))] }
        if parent.child("effectLst") == nil { parent.insert(list, order: order) }
    }

    // MARK: 自由曲線

    func pathGeometry(_ path: ShapePath) throws -> MarkupNode {
        a("custGeom", [:], [a("avLst"), a("gdLst"), a("ahLst"), a("cxnLst"), a("rect", ["l": "0", "t": "0", "r": "r", "b": "b"]), try pathList(path)])
    }
    func pathList(_ path: ShapePath) throws -> MarkupNode {
        guard !path.hasUnmodeledContent else { throw SlideError.unsafeEdit(detail: "型で表せない内容を持つ自由曲線は、別の図形へ写したり変更したりできません") }
        guard case .move = path.commands.first else { throw SlideError.invalidModel(detail: "自由曲線は移動から始めます") }
        var lengths = [path.size.width, path.size.height]
        for command in path.commands {
            switch command {
            case .move(let p), .line(let p): lengths += [p.x, p.y]
            case .quadratic(let p, let c): lengths += [p.x, p.y, c.x, c.y]
            case .cubic(let p, let c, let d): lengths += [p.x, p.y, c.x, c.y, d.x, d.y]
            case .arc(let w, let h, _, _): lengths += [w, h]; guard w >= 0, h >= 0 else { throw SlideError.invalidModel(detail: "円弧の半径が負です") }
            case .close: break
            }
        }
        guard path.size.width >= 0, path.size.height >= 0, path.size.width + path.size.height > 0 else { throw SlideError.invalidModel(detail: "自由曲線の基準の大きさが不正です") }
        // 座標は整数でしか書けない。小数があるときは、形を保ったまま全体を拡大する。
        let scale = lengths.allSatisfy { $0 == $0.rounded() } ? 1.0 : 12_700
        func n(_ value: Double) throws -> String { try Self.scaled(value, scale, -1e9...1e9, "自由曲線の座標") }
        func pt(_ p: Point) throws -> MarkupNode { try a("pt", ["x": n(p.x), "y": n(p.y)]) }
        let commands = try path.commands.map { command in
            switch command {
            case .move(let p): try a("moveTo", [:], [pt(p)])
            case .line(let p): try a("lnTo", [:], [pt(p)])
            case .quadratic(let p, let c): try a("quadBezTo", [:], [pt(c), pt(p)])
            case .cubic(let p, let c, let d): try a("cubicBezTo", [:], [pt(c), pt(d), pt(p)])
            case .arc(let w, let h, let start, let sweep): try a("arcTo", ["wR": n(w), "hR": n(h), "stAng": Self.scaled(start, 60_000, -360...360, "円弧の角度"), "swAng": Self.scaled(sweep, 60_000, -360...360, "円弧の角度")])
            case .close: a("close")
            }
        }
        return a("pathLst", [:], [try a("path", ["w": n(path.size.width), "h": n(path.size.height)], commands)])
    }
    func patchGeometry(_ properties: MarkupNode, from old: ShapeGeometry, to new: ShapeGeometry) throws {
        guard old != new else { return }
        if case .preset(let before, let oldValues) = old.kind, case .preset(let after, let newValues) = new.kind, before == after, let node = properties.child("prstGeom") {
            let list = node.child("avLst") ?? a("avLst")
            try patchAdjustments(list, from: oldValues, to: newValues)
            if node.child("avLst") == nil { node.content.append(.node(list)) }
            return
        }
        if case .path(let before) = old.kind, case .path(let after) = new.kind, !before.hasUnmodeledContent, let node = properties.child("custGeom") {
            node.put(try pathList(after), named: "pathLst", order: Self.geometryOrder); return
        }
        let made = new == .inherited ? nil : try geometry(new)
        properties.remove(["prstGeom", "custGeom"])
        if let made { properties.insert(made, order: Self.shapeOrder) }
    }
}
