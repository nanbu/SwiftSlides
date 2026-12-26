import Foundation
import SlideCore

/// ひとつの文書を書く間に使う資源・識別子・警告。
final class KIFContext {
    let presentation: Presentation
    let warnings = WarningCollector(stage: .write)
    var palette: Palette
    var theme: Theme
    var slideID: String?
    /// リンク先になるスライドの識別子。
    var slideIdentifiers: [String: String] = [:]
    /// 要素の識別子。文書全体で重ならない。
    var identifiers: [String: String] = [:]
    var parts: [String: Data] = [:]
    private var assets: [Data: String] = [:]
    private var objects = 0, tables = 0

    init(_ presentation: Presentation) { self.presentation = presentation; theme = presentation.theme; palette = .init(theme: presentation.theme) }

    func lose(_ feature: FeatureID, _ message: String, element: String = "", substituted: Bool = false) {
        warnings.add(substituted ? .substitutedContent : .droppedContent, part: "main.json", element: element, message: message, feature: feature, slideID: slideID, elementID: element.isEmpty ? nil : element)
    }
    func note(_ message: String, feature: FeatureID, element: String = "") {
        warnings.add(.rewrittenContent, part: "main.json", element: element, message: message, feature: feature, slideID: slideID, elementID: element.isEmpty ? nil : element)
    }
    func nextIdentifier() -> String { objects += 1; return "object-\(objects)" }
    func nextTable() -> Int { tables += 1; return tables }

    // MARK: 資源

    /// 資源を`Data/`へ格納し、参照を返す。文書の外にある資源ではnil。
    func resource(_ asset: Asset) throws -> KIFValue? {
        if case .external = asset.location { return nil }
        let data = try presentation.data(for: asset)
        let name = assets[data] ?? "asset-\(assets.count + 1).\(asset.fileExtension)"
        assets[data] = name; parts["Data/\(name)"] = data
        return .one("indirect", .object(["identifier": .string(name), "filename": .string(name)]))
    }
    /// Keynoteへ渡せる一枚の画像か。壊れた画像までは確かめない。
    func usable(_ image: Image) throws -> (format: ImageFormat, isAnimated: Bool)? {
        if case .external = image.asset.location { return nil }
        let data = try presentation.data(for: image.asset)
        guard let format = ImageFormat.detect(data), ![.emf, .wmf].contains(format) else { return nil }
        return (format, format == .gif && KIFAnimatedImage.hasSeveralFrames(gif: data) || format == .png && KIFAnimatedImage.hasSeveralFrames(png: data))
    }

    // MARK: 色と塗り

    func color(_ value: Color, opacity: Double = 1) throws -> KIFValue {
        guard let c = palette.resolve(value) else { throw SlideError.invalidModel(detail: "色を決められません") }
        if !value.isPlainRGB { note("テーマの色と色の変換を、RGBの値にします", feature: "PNT-002") }
        func unit(_ v: Double) -> KIFValue { .number(max(0, min(1, v))) }
        return .one("rgba", .object(["red": unit(c.red), "green": unit(c.green), "blue": unit(c.blue), "alpha": unit(c.alpha * opacity), "color_space": "srgb"]))
    }
    /// 図形の塗りには「なし」がないので、透明な色で表す。
    static let clear = KIFValue.one("color", .one("rgba", .object(["red": 1, "green": 1, "blue": 1, "alpha": 0, "color_space": "srgb"])))

    func fill(_ value: Fill?, size: Size, element: String) throws -> KIFValue {
        switch value {
        case nil, Optional.some(.none): return Self.clear
        case .group: lose("PNT-003", "親のグループの塗りを引き継げません", element: element); return Self.clear
        case .solid(let color): return .one("color", try self.color(color))
        case .gradient(let gradient):
            guard gradient.stops.count >= 2, gradient.stops.allSatisfy({ (0...1).contains($0.position) }) else { throw SlideError.invalidModel(detail: "グラデーションには、0〜1の位置の色が2つ以上必要です") }
            let stops = try gradient.stops.sorted { $0.position < $1.position }.map { KIFValue.object(["fraction": .number($0.position), "color": try color($0.color)]) }
            let flavor: KIFValue
            switch gradient.kind {
            case .linear(let angle, _): flavor = .one("linear", .object(["angle": try Self.counterclockwise(angle)]))
            case .path(let path, let focus):
                if path != .circle { lose("PNT-004", "長方形や図形に沿うグラデーションを、円形のグラデーションにします", element: element, substituted: true) }
                let w = max(size.width, 1), h = max(size.height, 1), x = (focus.left + 1 - focus.right) / 2 * w, y = (focus.top + 1 - focus.bottom) / 2 * h
                // 最後の色は、中心からいちばん遠い角に来る。
                flavor = .one("radial", .object(["base_natural_size": .size(.init(width: w, height: h)), "start_point": .point(.init(x: x, y: y)), "end_point": .point(.init(x: x > w / 2 ? 0 : w, y: y > h / 2 ? 0 : h))]))
            }
            return .one("gradient", .object(["stops": .array(stops), "flavor": flavor, "opacity": 1]))
        case .pattern(let pattern):
            lose("PNT-005", "模様の塗りを、前景と背景を混ぜた単色にします", element: element, substituted: true)
            guard let a = palette.resolve(pattern.foreground), let b = palette.resolve(pattern.background) else { throw SlideError.invalidModel(detail: "色を決められません") }
            func mix(_ x: Double, _ y: Double) -> KIFValue { .number(max(0, min(1, (x + y) / 2))) }
            return .one("color", .one("rgba", .object(["red": mix(a.red, b.red), "green": mix(a.green, b.green), "blue": mix(a.blue, b.blue), "alpha": mix(a.alpha, b.alpha), "color_space": "srgb"])))
        case .image(let fill):
            // 読めない背景の画像はレイアウトごと失われるので、確かめた形式だけを書く。
            guard let usable = try usable(fill.image), !usable.isAnimated, let resource = try resource(fill.image.asset) else { lose("PNT-006", "この形式の画像は塗りに使えません", element: element); return Self.clear }
            var technique: KIFValue = "stretch", percent: Double?
            switch fill.mode {
            case .stretch(let insets): if insets != .zero { lose("PNT-006", "画像の塗りの、引き伸ばす範囲は残りません", element: element, substituted: true) }
            case .tile(let x, let y, let offset):
                technique = "tile"; percent = max(10, min(200, x * 100))
                if x != y || percent != x * 100 || offset != .init(x: 0, y: 0) { lose("PNT-006", "並べる画像の縦横の縮尺・10〜200%の外の縮尺・開始位置は残りません", element: element, substituted: true) }
            }
            if fill.image.crop != .zero || fill.image.adjustments != .init() { lose("PNT-006", "塗りに使う画像の切り抜き・不透明度・色の調整は残りません", element: element, substituted: true) }
            return .one("image", .make(["resource": resource, "technique": technique, "scale_percent": percent.map { .number($0) }]))
        }
    }
    /// 時計回りの角度を、反時計回りの0以上360未満にする。
    static func counterclockwise(_ angle: Double) throws -> KIFValue {
        var turn = (-angle).truncatingRemainder(dividingBy: 360); if turn < 0 { turn += 360 }
        turn = (turn * 1e6).rounded() / 1e6
        return .number(turn >= 360 ? 0 : turn)
    }

    // MARK: 線と影

    func stroke(_ value: Stroke?, element: String) throws -> KIFValue {
        guard let value else { return "empty" }
        let line: Color
        switch value.fill {
        case .none: return "empty"
        case .solid(let color): line = color
        case .gradient(let gradient): line = gradient.stops.first?.color ?? .black
        case .pattern(let pattern): line = pattern.foreground
        case .image, .group: line = .black
        }
        if case .solid = value.fill {} else { lose("PNT-007", "単色でない線を、単色にします", element: element, substituted: true) }
        let width = value.width ?? 0.75
        guard width >= 0, width.isFinite else { throw SlideError.invalidModel(detail: "線の太さが不正です") }
        if width > 100 { lose("PNT-007", "線の太さを、上限の100ポイントにします", element: element, substituted: true) }
        let pattern: KIFValue
        switch value.dash {
        case .solid: pattern = "solid"
        case .dot, .systemDot: pattern = "round_dash"
        case .systemDash: pattern = "short_dash"
        case .dash: pattern = "medium_dash"
        case .longDash: pattern = "long_dash"
        case .dashDot, .longDashDot, .longDashDotDot, .systemDashDot, .systemDashDotDot: pattern = "medium_dash"; lose("PNT-007", "一点鎖線と二点鎖線を、破線にします", element: element, substituted: true)
        }
        if value.cap != nil || value.join != nil { note("線の端と角の形は残りません", feature: "PNT-007", element: element) }
        return .one("line", .object(["color": try color(line), "width": .number(max(0.25, min(100, width))), "pattern": pattern]))
    }
    static func lineEnd(_ value: Arrowhead) -> KIFValue {
        switch value { case .none: "none"; case .triangle, .stealth: "filled_arrow"; case .diamond: "filled_diamond"; case .oval: "filled_circle"; case .arrow: "simple_arrow" }
    }
    func shadow(_ value: Shadow?, feature: FeatureID, element: String) throws -> KIFValue {
        guard let value else { return "none" }
        guard let c = palette.resolve(value.color) else { throw SlideError.invalidModel(detail: "色を決められません") }
        guard value.distance.isFinite, value.blurRadius.isFinite, value.distance >= 0, value.blurRadius >= 0 else { throw SlideError.invalidModel(detail: "影の値が不正です") }
        if value.scaleX != 1 || value.scaleY != 1 || value.distance > 50 || value.blurRadius > 100 { lose(feature, "影の拡大と、50ポイントを超える距離・100ポイントを超えるぼかしは残りません", element: element, substituted: true) }
        var opaque = value.color; if c.alpha > 0 { opaque = value.color.opacity(1) }
        return .one("dropShadow", .object(["angle": try Self.counterclockwise(value.angle), "offset": .number(min(50, value.distance)), "radius": .number(min(100, value.blurRadius)), "opacity": .number(max(0, min(1, c.alpha))), "color": try color(opaque)]))
    }
    /// 影と反射。ほかの効果は書けない。
    func effects(_ value: Effects?, element: String) throws -> [String: KIFValue?] {
        var result: [String: KIFValue?] = ["shadow": try shadow(value?.shadow, feature: "PNT-009", element: element)]
        guard let value else { return result }
        if value.innerShadow != nil || value.glow != nil || value.softEdgeRadius != nil { lose("PNT-009", "内側の影・光彩・ぼかした縁は残りません", element: element) }
        if value.blurRadius != nil { lose("PNT-011", "ぼかしは残りません", element: element) }
        if let reflection = value.reflection {
            lose("PNT-010", "反射の長さ・距離・ぼかしは残りません", element: element, substituted: true)
            result["reflection"] = .object(["opacity": .number(max(0, min(1, reflection.opacity)))])
        }
        return result
    }

    // MARK: 位置

    /// 回す前の矩形・時計回りの回転・反転から、Keynoteの位置を作る。
    static func geometry(center: Point, size: Size, rotation: Double, flipH: Bool, flipV: Bool) throws -> KIFValue {
        // 上下の反転は、左右の反転と180度の回転で表す。
        let turn = rotation + (flipV ? 180 : 0), a = turn * .pi / 180
        let w = abs(size.width * cos(a)) + abs(size.height * sin(a)), h = abs(size.width * sin(a)) + abs(size.height * cos(a))
        return .object(["position": .point(.init(x: center.x - w / 2, y: center.y - h / 2)), "size": .size(size), "angle": try counterclockwise(turn), "flip_horizontally": .bool(flipH != flipV)])
    }
    func geometry(_ element: Element) throws -> KIFValue {
        guard let f = element.frame else { throw SlideError.invalidModel(detail: "要素の位置がありません: \(element.id)") }
        return try Self.geometry(center: .init(x: f.midX, y: f.midY), size: f.size, rotation: element.rotation, flipH: element.isFlippedHorizontally, flipV: element.isFlippedVertically)
    }
}

/// 複数のコマを持つ画像の判定。Keynoteの画像は一コマだけなので、動画として書く。
enum KIFAnimatedImage {
    static func hasSeveralFrames(png data: Data) -> Bool {
        let b = [UInt8](data); var at = 8
        while at + 12 <= b.count {
            let length = b[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }, name = b[at + 4..<at + 8]
            if name.elementsEqual("acTL".utf8) { return true }
            if name.elementsEqual("IDAT".utf8) || length > b.count - at - 12 { return false }
            at += 12 + length
        }
        return false
    }
    static func hasSeveralFrames(gif data: Data) -> Bool {
        let b = [UInt8](data); guard b.count > 13 else { return false }
        var at = 13 + (b[10] & 0x80 != 0 ? 3 << (Int(b[10] & 7) + 1) : 0), frames = 0
        func skipBlocks() { while at < b.count, b[at] != 0 { at += Int(b[at]) + 1 }; at += 1 }
        while at < b.count {
            switch b[at] {
            case 0x21: at += 2; skipBlocks()
            case 0x2C:
                frames += 1; guard frames < 2, at + 10 < b.count else { return frames > 1 }
                at += 10 + (b[at + 9] & 0x80 != 0 ? 3 << (Int(b[at + 9] & 7) + 1) : 0) + 1; skipBlocks()
            default: return false
            }
        }
        return false
    }
}
