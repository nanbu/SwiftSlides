import Foundation
import SlideCore

/// 図形の立体。読み取らない項目（奥行きの位置、拡大率、照明の向き、背景の面）は元のまま残す。
extension PPTXXML {
    static let cameras: Set<String> = ["legacyObliqueTopLeft", "legacyObliqueTop", "legacyObliqueTopRight", "legacyObliqueLeft", "legacyObliqueFront", "legacyObliqueRight", "legacyObliqueBottomLeft", "legacyObliqueBottom", "legacyObliqueBottomRight", "legacyPerspectiveTopLeft", "legacyPerspectiveTop", "legacyPerspectiveTopRight", "legacyPerspectiveLeft", "legacyPerspectiveFront", "legacyPerspectiveRight", "legacyPerspectiveBottomLeft", "legacyPerspectiveBottom", "legacyPerspectiveBottomRight", "orthographicFront", "isometricTopUp", "isometricTopDown", "isometricBottomUp", "isometricBottomDown", "isometricLeftUp", "isometricLeftDown", "isometricRightUp", "isometricRightDown", "isometricOffAxis1Left", "isometricOffAxis1Right", "isometricOffAxis1Top", "isometricOffAxis2Left", "isometricOffAxis2Right", "isometricOffAxis2Top", "isometricOffAxis3Left", "isometricOffAxis3Right", "isometricOffAxis3Bottom", "isometricOffAxis4Left", "isometricOffAxis4Right", "isometricOffAxis4Bottom", "obliqueTopLeft", "obliqueTop", "obliqueTopRight", "obliqueLeft", "obliqueRight", "obliqueBottomLeft", "obliqueBottom", "obliqueBottomRight", "perspectiveFront", "perspectiveLeft", "perspectiveRight", "perspectiveAbove", "perspectiveBelow", "perspectiveAboveLeftFacing", "perspectiveAboveRightFacing", "perspectiveContrastingLeftFacing", "perspectiveContrastingRightFacing", "perspectiveHeroicLeftFacing", "perspectiveHeroicRightFacing", "perspectiveHeroicExtremeLeftFacing", "perspectiveHeroicExtremeRightFacing", "perspectiveRelaxed", "perspectiveRelaxedModerately"]
    static let lightRigs: Set<String> = ["legacyFlat1", "legacyFlat2", "legacyFlat3", "legacyFlat4", "legacyNormal1", "legacyNormal2", "legacyNormal3", "legacyNormal4", "legacyHarsh1", "legacyHarsh2", "legacyHarsh3", "legacyHarsh4", "threePt", "balanced", "soft", "harsh", "flood", "contrasting", "morning", "sunrise", "sunset", "chilly", "freezing", "flat", "twoPt", "glow", "brightRoom"]
    static let materials: Set<String> = ["legacyMatte", "legacyPlastic", "legacyMetal", "legacyWireframe", "matte", "plastic", "metal", "warmMatte", "translucentPowder", "powder", "dkEdge", "softEdge", "clear", "flat", "softmetal"]
    static let bevels: Set<String> = ["relaxedInset", "circle", "slope", "cross", "angle", "softRound", "convex", "coolSlant", "divot", "riblet", "hardEdge", "artDeco"]

    private func length(_ value: Double, _ name: String) throws -> String { try Self.scaled(value, 12_700, 0...1e6, name) }
    private func rotation(_ value: Scene3D.Rotation) throws -> MarkupNode {
        func angle(_ value: Double) throws -> String {
            guard value.isFinite, value >= 0, value < 360, (value * 60_000).rounded() < 21_600_000 else { throw SlideError.invalidModel(detail: "立体の回転は0以上360未満です") }
            return try Self.scaled(value, 60_000, 0...360, "立体の回転")
        }
        return a("rot", ["lat": try angle(value.x), "lon": try angle(value.y), "rev": try angle(value.z)])
    }
    func patchSolid(in parent: MarkupNode, scene: (Scene3D?, Scene3D?), shape: (Shape3D?, Shape3D?), order: [String]) throws {
        if scene.0 != scene.1 { try patchScene(in: parent, from: scene.0, to: scene.1, order: order) }
        if shape.0 != shape.1 { try patchShape(in: parent, from: shape.0, to: shape.1, order: order) }
        // 立体の指定は、カメラと照明がないと表示されない。
        if shape.1 != nil, parent.child("scene3d") == nil, scene.0 != scene.1 || shape.0 == nil { try patchScene(in: parent, from: nil, to: .init(), order: order) }
    }
    private func patchScene(in parent: MarkupNode, from old: Scene3D?, to new: Scene3D?, order: [String]) throws {
        guard let new else { parent.remove(["scene3d"]); return }
        guard Self.cameras.contains(new.camera.rawValue), Self.lightRigs.contains(new.lightRig.rawValue) else { throw SlideError.invalidModel(detail: "未知のカメラか照明です") }
        let node = parent.child("scene3d") ?? a("scene3d", [:], [a("camera"), a("lightRig", ["dir": "t"])])
        guard let camera = node.child("camera"), let light = node.child("lightRig") else { throw SlideError.unsafeEdit(detail: "立体の原本構造がありません") }
        if old?.camera != new.camera { camera.set("prst", new.camera.rawValue) }
        if old?.lightRig != new.lightRig { light.set("rig", new.lightRig.rawValue) }
        if old?.fieldOfView != new.fieldOfView { camera.set("fov", try new.fieldOfView.map { try Self.scaled($0, 60_000, 0...180, "視野角") }) }
        if old?.rotation != new.rotation { camera.put(try new.rotation.map(rotation), named: "rot", order: ["rot"]) }
        if parent.child("scene3d") == nil { parent.insert(node, order: order) }
    }
    private func patchShape(in parent: MarkupNode, from old: Shape3D?, to new: Shape3D?, order: [String]) throws {
        guard let new else { parent.remove(["sp3d"]); return }
        let node = parent.child("sp3d") ?? a("sp3d"), children = ["bevelT", "bevelB", "extrusionClr", "contourClr", "extLst"]
        for (name, before, after) in [("bevelT", old?.topBevel, new.topBevel), ("bevelB", old?.bottomBevel, new.bottomBevel)] where before != after {
            guard let after else { node.remove([name]); continue }
            guard Self.bevels.contains(after.preset.rawValue) else { throw SlideError.invalidModel(detail: "未知の面取りです") }
            node.put(a(name, ["w": try length(after.width, "面取りの幅"), "h": try length(after.height, "面取りの高さ"), "prst": after.preset.rawValue]), named: name, order: children)
        }
        for (name, before, after) in [("extrusionH", old?.depth ?? 0, new.depth), ("contourW", old?.contourWidth ?? 0, new.contourWidth)] where before != after { node.set(name, after == 0 ? nil : try length(after, "立体の長さ")) }
        for (name, before, after) in [("extrusionClr", old?.depthColor, new.depthColor), ("contourClr", old?.contourColor, new.contourColor)] where before != after {
            node.put(try after.map { a(name, [:], [try color($0)]) }, named: name, order: children)
        }
        if old?.material != new.material {
            guard new.material.map({ Self.materials.contains($0.rawValue) }) ?? true else { throw SlideError.invalidModel(detail: "未知の素材です") }
            node.set("prstMaterial", new.material?.rawValue)
        }
        if parent.child("sp3d") == nil { parent.insert(node, order: order) }
    }
}

/// 要素そのものに付く、リンクと装飾の指定。
extension PartEditor {
    private static let decorative = "http://schemas.microsoft.com/office/drawing/2017/decorative"
    private static let decorativeID = "{C183D7F6-B498-43B3-948B-1728B52AA6E4}"
    private static let order = ["hlinkClick", "hlinkHover", "extLst"]
    func patchCommon(_ common: MarkupNode, _ e: Element, from o: Element?) throws {
        if e.link != o?.link {
            // 音声と動画は、クリックを再生に使う。
            if case .media = e.content { throw SlideError.unsafeEdit(detail: "音声・動画にはリンクを付けられません") }
            if let link = e.link {
                let click = common.child("hlinkClick") ?? xml().a("hlinkClick")
                click.setRel("id", try writer.linkID(link, from: self.path, rels: rels, strict: strict), strict: strict)
                if case .slide = link { click.set("action", "ppaction://hlinksldjump") } else { click.set("action", nil) }
                if common.child("hlinkClick") == nil { common.insert(click, order: Self.order) }
            } else { common.remove(["hlinkClick"]) }
        }
        guard e.isDecorative != (o?.isDecorative ?? false) else { return }
        let list = common.child("extLst") ?? xml().a("extLst")
        list.content.removeAll { if case .node(let item) = $0 { item.children.contains { $0.name == "decorative" && $0.namespace == Self.decorative } } else { false } }
        if e.isDecorative {
            let mark = MarkupNode(name: "decorative", namespace: Self.decorative, qualifiedName: "adec:decorative", namespaces: ["adec": Self.decorative]); mark.set("val", "1")
            list.content.append(.node(xml().a("ext", ["uri": Self.decorativeID], [mark])))
        }
        if list.children.isEmpty { common.remove(["extLst"]) } else if common.child("extLst") == nil { common.insert(list, order: Self.order) }
    }
}
