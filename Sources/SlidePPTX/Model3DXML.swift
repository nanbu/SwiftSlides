import Foundation
import SlideCore

/// 3Dモデルの枠。表示できないアプリのために、`mc:AlternateContent`で画像と並べて書く。
enum Model3DXML {
    static let namespace = "http://schemas.microsoft.com/office/drawing/2017/model3d"
    static let relationship = "http://schemas.microsoft.com/office/2017/06/relationships/model3d"
    /// PowerPointが使うとされる名前。IANAの登録名は`model/gltf-binary`で、読み取りと入力はどちらも受け付ける。
    static let contentType = "model/gltf.binary"
    static let contentTypes: Set<String> = [contentType, "model/gltf-binary"]
    /// 1メートルの長さ。モデルは、最も長い辺が1メートルになるように縮尺を合わせる。
    static let meter = 36_000_000.0
    private static let fieldOfView = 45.0

    static func model(in frame: MarkupNode) -> MarkupNode? {
        guard frame.isP, frame.name == "graphicFrame" else { return nil }
        return frame.child("graphic")?.child("graphicData")?.child("model3d", ns: namespace)
    }
    /// 互換用の包みの中の枠。3Dモデルだけを包むものでなければnil。
    static func frame(in node: MarkupNode) -> MarkupNode? {
        guard node.namespace == markupCompatibilityNamespace, node.name == "AlternateContent",
              let choice = node.child("Choice", ns: markupCompatibilityNamespace), node.children.allSatisfy({ $0 === choice || $0.namespace == markupCompatibilityNamespace && $0.name == "Fallback" }),
              choice.children.count == 1, let frame = choice.children.first, model(in: frame) != nil else { return nil }
        return frame
    }
    static func fallback(in node: MarkupNode) -> MarkupNode? {
        guard let children = node.child("Fallback", ns: markupCompatibilityNamespace)?.children, children.count == 1, let picture = children.first, picture.isP, picture.name == "pic" else { return nil }
        return picture
    }
    /// 図形やスライドを指さない、書式の定まった箇所。
    static func isKnown(_ node: MarkupNode, in parent: MarkupNode?) -> Bool {
        node.namespace == namespace || frame(in: node) != nil || parent.map { frame(in: $0) != nil } == true
    }
    static func rotation(_ model: MarkupNode) -> NativeDetails.Rotation3D? {
        guard let node = model.child("trans", ns: namespace)?.child("rot", ns: namespace) else { return nil }
        func angle(_ key: String) -> Double? { node.attr(key).flatMap(Double.init).map { $0 / 60_000 } }
        return .init(latitude: angle("ax"), longitude: angle("ay"), revolution: angle("az"))
    }

    static func validate(_ model: Model3D) throws {
        guard contentTypes.contains(model.asset.contentType) else { throw SlideError.invalidModel(detail: "3DモデルのContent-Typeはmodel/gltf-binaryです") }
        guard [model.rotation.x, model.rotation.y, model.rotation.z].allSatisfy({ $0.isFinite && abs($0) < 360 }) else { throw SlideError.invalidModel(detail: "3Dモデルの回転は-360度より大きく360度より小さい値です") }
        let poster = model.poster
        guard poster.crop == .init(), poster.mask == .rectangle, poster.adjustments == .init(), poster.vector == nil else { throw SlideError.unsafeEdit(detail: "3Dモデルの画像には切り抜きや調整を指定できません") }
    }

    /// モデルの大きさと、枠に収めるための縮尺。
    struct View {
        let center: [Double], half: [Double], scale: Double
        /// 目からモデルの中心まで。どの向きでもモデルの全体が視野に入る。
        var distance: Double { (half.reduce(0) { $0 + $1 * $1 }).squareRoot() / sin(fieldOfView / 2 * .pi / 180) }

        init(_ data: Data, limits: PackageLimits) throws {
            guard data.starts(with: [0x67, 0x6c, 0x54, 0x46]) else { throw SlideError.invalidModel(detail: "3DモデルはGLBで渡します") }
            let document = try Model3DReader.read(data, limits: limits)
            guard document.unresolvedResources.isEmpty else { throw SlideError.invalidModel(detail: "別のファイルを参照するGLBは埋め込めません") }
            var low = [Double](repeating: .infinity, count: 3), high = [Double](repeating: -.infinity, count: 3)
            func bounds(_ accessor: Int) throws -> (low: [Double], high: [Double]) {
                func list(_ key: String) -> [Double]? { document.accessors[accessor].source[key]?.array?.compactMap(\.number) }
                if let low = list("min"), let high = list("max"), low.count == 3, high.count == 3 { return (low, high) }
                let values = try document.values(forAccessor: accessor)
                guard values.allSatisfy({ $0.count == 3 }) else { throw SlideError.corruptedContainer(detail: "glTFの頂点の型") }
                return ((0..<3).map { axis in values.map { $0[axis] }.min() ?? 0 }, (0..<3).map { axis in values.map { $0[axis] }.max() ?? 0 })
            }
            func visit(_ index: Int, _ parent: [Double]) throws {
                try OperationCancellation.check()
                let node = document.nodes[index]
                // 列優先の4×4行列。
                let matrix = (0..<16).map { i in (0..<4).reduce(0) { $0 + parent[$1 * 4 + i % 4] * node.matrix[i / 4 * 4 + $1] } }
                if let mesh = node.mesh {
                    for primitive in document.meshes[mesh].primitives {
                        guard let position = primitive.attributes["POSITION"] else { continue }
                        let box = try bounds(position)
                        for corner in 0..<8 {
                            let point = (0..<3).map { corner >> $0 & 1 == 0 ? box.low[$0] : box.high[$0] }
                            for axis in 0..<3 {
                                let value = matrix[axis] * point[0] + matrix[4 + axis] * point[1] + matrix[8 + axis] * point[2] + matrix[12 + axis]
                                low[axis] = min(low[axis], value); high[axis] = max(high[axis], value)
                            }
                        }
                    }
                }
                for child in node.children { try visit(child, matrix) }
            }
            let children = Set(document.nodes.flatMap(\.children))
            let roots = document.scenes.isEmpty ? document.nodes.indices.filter { !children.contains($0) } : document.scenes[document.defaultScene ?? 0]
            for root in roots { try visit(root, [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]) }
            let longest = zip(low, high).map { $1 - $0 }.max() ?? 0
            guard longest.isFinite, longest > 0 else { throw SlideError.invalidModel(detail: "3Dモデルに形がありません") }
            scale = 1 / longest; center = zip(low, high).map { ($0 + $1) / 2 }; half = zip(low, high).map { ($1 - $0) / 2 / longest }
        }
        /// 正方形の視野の一辺。向きを変えたモデルの全体が枠に収まる、最も大きい表示になる。
        func viewport(_ rotation: Scene3D.Rotation, frame: Size) -> Double {
            var width = 0.0, height = 0.0
            for corner in 0..<8 {
                var point = (0..<3).map { corner >> $0 & 1 == 0 ? -half[$0] : half[$0] }
                for (axis, angle) in [rotation.x, rotation.y, rotation.z].enumerated() {
                    let a = (axis + 1) % 3, b = (axis + 2) % 3, radians = angle * .pi / 180
                    (point[a], point[b]) = (point[a] * cos(radians) - point[b] * sin(radians), point[a] * sin(radians) + point[b] * cos(radians))
                }
                let reach = (distance - point[2]) * tan(fieldOfView / 2 * .pi / 180)
                width = max(width, abs(point[0]) / reach); height = max(height, abs(point[1]) / reach)
            }
            return min(frame.width / max(width, 1e-3), frame.height / max(height, 1e-3))
        }
    }
    private static func coordinate(_ value: Double) throws -> String {
        guard value.isFinite, abs(value) <= 27_273_042_316_900 else { throw SlideError.invalidModel(detail: "3Dモデルの寸法が範囲外です") }
        return String(Int64(value.rounded()))
    }
    static func side(_ value: Double) throws -> String {
        guard value.isFinite, value > 0, value * 12_700 <= Double(Int32.max) else { throw SlideError.invalidModel(detail: "3Dモデルの枠の大きさが範囲外です") }
        return String(max(1, Int64((value * 12_700).rounded())))
    }
    static func angle(_ degrees: Double) -> String { String(Int64((degrees * 60_000).rounded())) }

    /// 光はOpen XML SDKの見本と同じ組み合わせ。
    private static let lights = """
    <am3d:ambientLight><am3d:clr><a:scrgbClr r="50000" g="50000" b="50000"/></am3d:clr><am3d:illuminance n="500000" d="1000000"/></am3d:ambientLight>\
    <am3d:ptLight rad="0"><am3d:clr><a:scrgbClr r="100000" g="75000" b="50000"/></am3d:clr><am3d:intensity n="9765625" d="1000000"/><am3d:pos x="21959998" y="70920001" z="16344003"/></am3d:ptLight>\
    <am3d:ptLight rad="0"><am3d:clr><a:scrgbClr r="40000" g="60000" b="95000"/></am3d:clr><am3d:intensity n="12250000" d="1000000"/><am3d:pos x="-37964106" y="51130435" z="57631972"/></am3d:ptLight>\
    <am3d:ptLight rad="0"><am3d:clr><a:scrgbClr r="86837" g="72700" b="100000"/></am3d:clr><am3d:intensity n="3125000" d="1000000"/><am3d:pos x="-37739122" y="58056624" z="-34769649"/></am3d:ptLight>
    """
    static func node(_ view: View, rotation: Scene3D.Rotation, frame: Size, model: String, poster: String, strict: Bool) throws -> MarkupNode {
        var denominator = 1_000_000.0; while view.scale * denominator < 10_000, denominator < 1e15 { denominator *= 10 }
        let ratio = view.scale * denominator; guard ratio >= 1, ratio < 1e18 else { throw SlideError.invalidModel(detail: "3Dモデルの寸法が範囲外です") }
        let shift = try view.center.map { try coordinate(-$0 * view.scale * meter) }, one = "n=\"1000000\" d=\"1000000\""
        return try MarkupNode.fragment("""
        <am3d:model3d xmlns:am3d="\(namespace)" xmlns:a="\(strict ? NS.strictA : NS.a)" xmlns:r="\(strict ? NS.strictR : NS.r)" r:embed="\(model)">\
        <am3d:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(PPTXXML.emu(frame.width))" cy="\(PPTXXML.emu(frame.height))"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></am3d:spPr>\
        <am3d:camera><am3d:pos x="0" y="0" z="\(try coordinate(view.distance * meter))"/><am3d:up dx="0" dy="\(try coordinate(meter))" dz="0"/><am3d:lookAt x="0" y="0" z="0"/><am3d:perspective fov="\(angle(fieldOfView))"/></am3d:camera>\
        <am3d:trans><am3d:meterPerModelUnit n="\(Int64(ratio.rounded()))" d="\(Int64(denominator))"/><am3d:preTrans dx="\(shift[0])" dy="\(shift[1])" dz="\(shift[2])"/>\
        <am3d:scale><am3d:sx \(one)/><am3d:sy \(one)/><am3d:sz \(one)/></am3d:scale><am3d:rot ax="\(angle(rotation.x))" ay="\(angle(rotation.y))" az="\(angle(rotation.z))"/><am3d:postTrans dx="0" dy="0" dz="0"/></am3d:trans>\
        <am3d:raster rName="Office3DRenderer" rVer="16.0.8326"><am3d:blip r:embed="\(poster)"/></am3d:raster><am3d:objViewport viewportSz="\(try side(view.viewport(rotation, frame: frame)))"/>\(lights)</am3d:model3d>
        """)
    }
}

extension PartEditor {
    private func view(_ asset: Asset) throws -> Model3DXML.View {
        let data = try asset.suppliedData()
        guard data != nil || asset.partPath != nil else { throw SlideError.unsafeEdit(detail: "外部の3Dモデルへの参照の保存は未対応です") }
        return try .init(data ?? writer.bytes(asset.partPath!), limits: writer.presentation.storage?.limits ?? .init())
    }
    func makeModel3D(_ model: Model3D, _ e: Element, common: MarkupNode, xml: PPTXXML) throws -> MarkupNode {
        try Model3DXML.validate(model); try checkPlacement(ofModel: e)
        guard let frame = e.frame, e.fill == nil, e.stroke == nil, e.effects == nil else { throw SlideError.unsafeEdit(detail: "3Dモデルには塗り・線・効果を指定できません") }
        let view = try view(model.asset), asset = model.asset.partPath == nil ? Asset(data: try model.asset.suppliedData() ?? .init(), contentType: Model3DXML.contentType) : model.asset
        let part = try writer.addRelationship(rels, type: Model3DXML.relationship, target: "/" + writer.assetPart(asset, extension: "glb"))
        let poster = try writer.assetID(model.poster.asset, rels: rels, strict: strict)
        let node = try Model3DXML.node(view, rotation: model.rotation, frame: frame.size, model: part, poster: poster, strict: strict)
        let graphic = xml.p("graphicFrame", [:], [xml.p("nvGraphicFramePr", [:], [common, xml.p("cNvGraphicFramePr", [:], [xml.a("graphicFrameLocks", ["noChangeAspect": "1"])]), xml.p("nvPr")]),
            xml.transform(e, p: true), xml.a("graphic", [:], [xml.a("graphicData", ["uri": Model3DXML.namespace], [node])])])
        let blip = xml.a("blip"); blip.setRel("embed", poster, strict: strict)
        let locks = xml.a("picLocks"); for name in ["noGrp", "noRot", "noChangeAspect", "noMove", "noResize", "noEditPoints", "noAdjustHandles", "noChangeArrowheads", "noChangeShapeType", "noCrop"] { locks.set(name, "1") }
        let picture = xml.p("pic", [:], [xml.p("nvPicPr", [:], [try MarkupNode.fragment(common.xml), xml.p("cNvPicPr", [:], [locks]), xml.p("nvPr")]),
            xml.p("blipFill", [:], [blip, xml.a("stretch", [:], [xml.a("fillRect")])]), xml.p("spPr", [:], [xml.transform(e), try xml.geometry(.rectangle)])])
        func mc(_ name: String, _ children: [MarkupNode], _ namespaces: [String: String] = [:]) -> MarkupNode {
            let node = MarkupNode(name: name, namespace: markupCompatibilityNamespace, qualifiedName: "mc:" + name, namespaces: namespaces.merging(["mc": markupCompatibilityNamespace]) { a, _ in a })
            node.content = children.map(MarkupNode.Content.node); return node
        }
        let choice = mc("Choice", [graphic], ["am3d": Model3DXML.namespace]); choice.set("Requires", "am3d")
        return mc("AlternateContent", [choice, mc("Fallback", [picture])])
    }
    private func checkPlacement(ofModel e: Element) throws {
        guard e.rotation == 0, !e.isFlippedHorizontally, !e.isFlippedVertically else { throw SlideError.unsafeEdit(detail: "3Dモデルの向きは、要素ではなくモデルの回転で指定します") }
        guard let frame = e.frame, frame.width > 0, frame.height > 0 else { throw SlideError.invalidModel(detail: "3Dモデルには正の大きさの枠が必要です") }
    }
    /// 見える大きさは、枠と向きに合わせて変える。光・カメラ・アニメーションなどは原本のまま残す。
    func patchModel3D(_ new: Model3D, from old: Model3D, _ e: Element, original o: Element, node: MarkupNode, picture: MarkupNode?) throws {
        guard new != old || e.frame != o.frame else { return }
        try Model3DXML.validate(new); try checkPlacement(ofModel: e)
        guard new.asset == old.asset else { throw SlideError.unsafeEdit(detail: "3Dモデルの資源は入れ替えられません。要素を作り直してください") }
        guard let model = Model3DXML.model(in: node), let size = e.frame?.size else { throw SlideError.unsafeEdit(detail: "3Dモデルの原本構造がありません") }
        let ns = Model3DXML.namespace, xml = xml(elementID: e.id)
        if new.rotation != old.rotation {
            guard let rotation = model.child("trans", ns: ns)?.child("rot", ns: ns) else { throw SlideError.unsafeEdit(detail: "この3Dモデルの向きは変更できません") }
            rotation.set("ax", Model3DXML.angle(new.rotation.x)); rotation.set("ay", Model3DXML.angle(new.rotation.y)); rotation.set("az", Model3DXML.angle(new.rotation.z))
        }
        if let before = o.frame?.size, new.rotation != old.rotation || size != before {
            if let viewport = model.child("objViewport", ns: ns), let side = viewport.attr("viewportSz").flatMap(Double.init) {
                // 形を読めないモデルは、枠の大きさだけに合わせる。
                let view = try? view(new.asset)
                func fit(_ rotation: Scene3D.Rotation, _ size: Size) -> Double { view?.viewport(rotation, frame: size) ?? min(size.width, size.height) }
                let ratio = fit(new.rotation, size) / fit(old.rotation, before)
                viewport.set("viewportSz", try Model3DXML.side(side / 12_700 * ratio))
            }
            if let extent = model.child("spPr", ns: ns)?.child("xfrm")?.child("ext") { extent.set("cx", PPTXXML.emu(size.width)); extent.set("cy", PPTXXML.emu(size.height)) }
        }
        if new.poster != old.poster {
            let targets = [model.child("raster", ns: ns)?.child("blip", ns: ns), picture?.child("blipFill")?.child("blip")].compactMap { $0 }
            guard !targets.isEmpty else { throw SlideError.unsafeEdit(detail: "3Dモデルの画像の原本構造がありません") }
            let id = try writer.assetID(new.poster.asset, rels: rels, strict: strict)
            for blip in targets { blip.setRel("embed", id, strict: strict) }
            writer.warnings.add(.orphanedParts, part: path, element: "model3d", message: "置き換えた画像の未参照パーツを残します", feature: "OBJ-007", slideID: slideID, elementID: e.id)
        }
        if e.frame != o.frame {
            node.put(xml.transform(e, p: true), named: "xfrm", order: ["nvGraphicFramePr", "xfrm", "graphic", "extLst"])
            picture?.child("spPr")?.put(xml.transform(e), named: "xfrm", order: PPTXXML.shapeOrder)
        }
    }
    /// 3Dモデルを表示できないアプリにも、同じ名前・代替文・リンクを見せる。
    func syncFallback(_ picture: MarkupNode, from node: MarkupNode) throws {
        guard let source = node.child("nvGraphicFramePr")?.child("cNvPr"), let properties = picture.child("nvPicPr") else { return }
        properties.replace("cNvPr", with: try MarkupNode.fragment(source.xml), first: true)
    }
}
