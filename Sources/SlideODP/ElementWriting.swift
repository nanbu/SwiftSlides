import Foundation
import SlideCore

/// マスターページの名前と、枠の親スタイル。
struct ODPMasterPage {
    var name: String
    var displayName: String
    /// `title`・`subtitle`・`outline1`などの枠の書式。
    var frames: [String: ODFNode] = [:]
}

/// 継承する値の書き方。
enum ODPBase {
    /// 新しい文書。名前つきの親スタイルに書く。
    case page(ODPMasterPage)
    /// 既存の文書へ足す要素。自動スタイルに直接書く。
    case inlined
    var page: ODPMasterPage? { if case .page(let page) = self { page } else { nil } }
}
extension ODFNode {
    /// 同じ名前の属性と子を、`other`の値で置き換える。書式の重ね合わせに使う。
    func overlaying(_ other: ODFNode) -> ODFNode {
        var result = self; result.attributes.merge(other.attributes) { $1 }
        for child in other.children {
            if let i = result.children.firstIndex(where: { $0.name == child.name }) {
                var items = result.children; items[i] = child.name.hasSuffix("-properties") ? items[i].overlaying(child) : child; result.children = items
            } else { result.children.append(child) }
        }
        return result
    }
}

extension ODPWritingContext {
    static let defaultInsets = Insets(top: 3.6, left: 7.2, bottom: 3.6, right: 7.2)
    static let defaultText = TextStyle(font: .init(family: "+mn-lt", size: 18, eastAsianFamily: "+mn-ea", complexScriptFamily: "+mn-cs"), color: .theme(.text1))

    // MARK: 書式

    func style(family: String, parent: String?, graphic: [String: String], columns: ODFNode? = nil, paragraph: ODFNode? = nil, text: [String: String] = [:], display: String? = nil) -> ODFNode {
        var properties = ODFNode("style:graphic-properties", graphic.mapValues { $0 }); if let columns { properties.children = [columns] }
        let children = [properties, paragraph ?? ODFNode("style:paragraph-properties"), ODFNode("style:text-properties", text.mapValues { $0 })].filter { !$0.isBare }
        return ODFNode("style:style", ["style:family": family, "style:parent-style-name": parent, "style:display-name": display], children)
    }
    /// 継承する値だけの書式。読み直したときに、直接の指定と区別できる場所へ置く。
    func inheritedStyle(_ inherited: Element?, levels: [TextLevelStyle], hasBox: Bool = true, family: String = "graphic", element: String) throws -> ODFNode {
        var graphic = try fill(inherited?.fill ?? Fill.none, element: element)
        graphic.merge(try stroke(inherited?.stroke ?? Stroke.none, element: element)) { $1 }
        graphic.merge(try effects(inherited?.effects ?? Effects.none, element: element)) { $1 }
        var columns: ODFNode?
        if hasBox {
            var box = inherited?.text ?? .init()
            box.insets = box.insets ?? Self.defaultInsets; box.verticalAlignment = box.verticalAlignment ?? .top; box.wrapsText = box.wrapsText ?? true
            box.autofit = box.autofit ?? TextBody.Autofit.none
            let value = try self.box(box, element: element); graphic.merge(value.attributes) { $1 }; columns = value.columns
            graphic["draw:textarea-horizontal-align"] = "justify"; graphic["draw:auto-grow-width"] = "false"; graphic["fo:min-height"] = "0pt"; graphic["fo:min-width"] = "0pt"
        }
        let first = levels.first ?? .init()
        var paragraph = first.paragraph; paragraph.leftMargin = paragraph.leftMargin ?? 0; paragraph.indent = paragraph.indent ?? 0; paragraph.alignment = paragraph.alignment ?? .left
        paragraph.spaceBefore = paragraph.spaceBefore ?? .points(0); paragraph.spaceAfter = paragraph.spaceAfter ?? .points(0)
        return try style(family: family, parent: nil, graphic: graphic, columns: columns, paragraph: self.paragraph(paragraph, fontSize: first.text.font.size ?? 18, inList: false, element: element), text: text(first.text, element: element))
    }
    /// 本文の枠の段。記号のある段の余白は、箇条書きの書式が受け持つ。
    static func outline(_ levels: [TextLevelStyle], from index: Int) -> [TextLevelStyle] {
        var result = Array(levels[index...])
        if let bullet = result.first?.paragraph.bullet, bullet != .none { result[0].paragraph.leftMargin = 0; result[0].paragraph.indent = 0 }
        return result
    }
    /// 直接の指定だけの書式。
    func direct(_ element: Element, body: TextBody?, extra: [String: String] = [:]) throws -> (graphic: [String: String], columns: ODFNode?) {
        var graphic = try fill(element.fill, element: element.id)
        graphic.merge(try stroke(element.stroke, element: element.id)) { $1 }; graphic.merge(try effects(element.effects, element: element.id)) { $1 }
        let box = try body.map { try self.box($0, element: element.id) }
        graphic.merge(box?.attributes ?? [:]) { $1 }; graphic.merge(extra) { $1 }
        if element.isDecorative { graphic["loext:decorative"] = "true" }
        return (graphic, box?.columns)
    }

    /// 既存の要素が自分で持つ値だけの書式。編集の前後を比べるときに使う。
    func ownStyle(_ element: Element) throws -> ODFNode {
        var body: TextBody?, extra: [String: String] = [:]
        if case .shape(let shape) = element.content, Self.equationRuns(element) == nil { body = shape.text }
        if case .image(let image) = element.content { extra = try imageProperties(image, of: element) }
        let direct = try direct(element, body: body, extra: extra), first = body?.levelStyles.first ?? .init()
        return style(family: "graphic", parent: nil, graphic: direct.graphic, columns: direct.columns, paragraph: try paragraph(first.paragraph, fontSize: 18, inList: false, element: element.id), text: try text(first.text, element: element.id))
    }
    func ownStyle(_ cell: TableCell, element: String) throws -> ODFNode {
        let first = cell.text.levelStyles.first ?? .init()
        return try cellStyle(parent: nil, fill: cell.fill, insets: cell.insets, vertical: cell.verticalAlignment, borders: cell.borders, direction: cell.textDirection, paragraph: paragraph(first.paragraph, fontSize: 18, inList: false, element: element), text: text(first.text, element: element), element: element)
    }

    // MARK: 位置と共通の属性

    /// 反転が片方だけの図形は、LibreOfficeが反転のあとに回すので、角度の向きが逆になる。
    static func turnsBackwards(_ element: Element) -> Bool {
        guard case .shape = element.content else { return false }
        return element.isFlippedHorizontally != element.isFlippedVertically
    }
    func placement(_ element: Element) throws -> [String: String] {
        guard let f = element.frame else { throw SlideError.invalidModel("要素の位置がありません: \(element.id)") }
        guard f.width >= 0, f.height >= 0 else { throw SlideError.invalidModel("要素の寸法が負です: \(element.id)") }
        var result = ["svg:width": try ODFValue.points(f.width), "svg:height": try ODFValue.points(f.height)]
        guard element.rotation.isFinite else { throw SlideError.invalidModel("要素の角度が不正です: \(element.id)") }
        guard element.rotation.truncatingRemainder(dividingBy: 360) != 0 else { result["svg:x"] = try ODFValue.points(f.x); result["svg:y"] = try ODFValue.points(f.y); return result }
        // 左上を原点に回してから移す。角度は反時計回りのラジアン。
        let a = element.rotation * .pi / 180 * (Self.turnsBackwards(element) ? -1 : 1), x = f.midX - f.width / 2 * cos(a) + f.height / 2 * sin(a), y = f.midY - f.width / 2 * sin(a) - f.height / 2 * cos(a)
        result["draw:transform"] = "rotate (\(String(format: "%.12f", locale: Locale(identifier: "en_US_POSIX"), -a))) translate (\(try ODFValue.points(x)) \(try ODFValue.points(y)))"
        return result
    }
    func identity(_ element: Element) -> [String: String] {
        var result = ["draw:layer": "layout"]
        if !element.name.isEmpty { result["draw:name"] = element.name }
        if element.isHidden { result["drawooo:display"] = "none" }
        if let id = shapeIDs[element.id] { result["xml:id"] = id; result["draw:id"] = id }
        return result
    }
    func description(_ element: Element) -> [ODFNode] { element.alternativeText.map { $0.isEmpty ? [] : [ODFNode("svg:desc", text: $0)] } ?? [] }
    func listeners(_ element: Element) throws -> [ODFNode] {
        guard let link = element.link else { return [] }
        return [ODFNode("office:event-listeners", [:], [ODFNode("presentation:event-listener", ["script:event-name": "dom:click", "presentation:action": "show", "xlink:href": try target(link), "xlink:type": "simple", "xlink:show": "embed", "xlink:actuate": "onRequest"])])]
    }

    // MARK: 要素

    static func frameClass(_ element: Element) -> String? {
        guard let kind = element.placeholder?.kind else { return nil }
        switch kind {
        case .title, .centeredTitle: return "title"
        case .subtitle: return "subtitle"
        case .date: return "date-time"
        case .footer: return "footer"
        case .slideNumber: return "page-number"
        default:
            switch element.content { case .image: return "graphic"; case .table: return "table"; case .chart: return "chart"; case .shape: return "outline"; default: return "object" }
        }
    }
    /// 継承した値は親スタイル、直接の値は自動スタイルに書く。`page`がnilなら、継承を持たない要素として書く。
    func node(_ element: Element, inheritance: SlideInheritance?, base: ODPBase) throws -> ODFNode {
        try Task.checkCancellation()
        if element.scene3D != nil || element.shape3D != nil { lose("GEO-012", "立体の書式は残りません", element: element.id) }
        let inherited = element.placeholder.flatMap { placeholder in inheritance.flatMap { $0.inherited(by: placeholder) } }
        var element = try inheritance.map { try element.placed(in: $0) } ?? element
        if element.frame == nil { element.frame = inherited?.frame; element.rotation = inherited?.rotation ?? 0 }
        switch element.content {
        case .shape(let shape): return try self.shape(shape, of: element, inherited: inherited, base: base)
        case .connector(let connector): return try self.connector(connector, of: element, base: base)
        case .image(let image):
            // LibreOfficeは画像の上下反転を読まないので、同じ見た目になる回転と左右反転で書く。
            if element.isFlippedVertically { element.isFlippedVertically = false; element.isFlippedHorizontally.toggle(); element.rotation += 180 }
            return try frame(element, [content(image, of: element)].flatMap(\.self), base: base, extra: imageProperties(image, of: element))
        case .table(let table):
            // 表の大きさは、列の幅と行の高さの合計で決まる。
            element.frame = element.frame.map { .init(x: $0.x, y: $0.y, width: table.columnWidths.reduce(0, +), height: table.rowHeights.reduce(0, +)) }
            return try frame(element, [self.table(table, of: element, base: base)], base: base)
        case .chart(let chart): return try frame(element, [ODFNode("draw:object", link(object(ODPChartWriter(context: self, element: element.id).document(chart, size: element.frame?.size ?? .init(width: 400, height: 300)), type: "application/vnd.oasis.opendocument.chart")))], base: base)
        case .media(let media): return try frame(element, self.media(media, of: element), base: base)
        case .model3D(let model):
            lose("OBJ-007", "3Dモデルを、代わりの画像にします", element: element.id, substituted: true)
            return try frame(element, content(model.poster, of: element), base: base, extra: imageProperties(model.poster, of: element))
        case .group:
            if element.effects != nil { lose("PNT-009", "グループ全体の効果は残りません", element: element.id) }
            return try ODFNode("draw:g", identity(element).mapValues { $0 }, description(element) + listeners(element) + element.absoluteChildren.map { try node($0, inheritance: inheritance, base: base) })
        case .diagram, .opaque: throw SlideError.unsafeEdit("ODPに書けない要素です: \(element.id)")
        }
    }
    func link(_ href: String) -> [String: String?] { ["xlink:href": href, "xlink:type": "simple", "xlink:show": "embed", "xlink:actuate": "onLoad"] }

    /// 文字を持たない要素の書式。
    func plainStyle(_ graphic: [String: String], base: ODPBase, element: String) throws -> String? {
        let own = style(family: "graphic", parent: nil, graphic: graphic)
        switch base {
        case .inlined: return automatic.name(try inheritedStyle(nil, levels: [], hasBox: false, element: element).overlaying(own), prefix: "gr")
        case .page: return automatic.name(style(family: "graphic", parent: common.name(try inheritedStyle(nil, levels: [], hasBox: false, element: element), prefix: "Frame"), graphic: graphic), prefix: "gr")
        }
    }
    /// 中身を枠に入れる。枠そのものの文字は持たない。
    func frame(_ element: Element, _ content: [ODFNode], base: ODPBase, extra: [String: String] = [:]) throws -> ODFNode {
        var attributes = identity(element).merging(try placement(element)) { $1 }
        if let name = Self.frameClass(element) { attributes["presentation:class"] = name }
        attributes["draw:style-name"] = try plainStyle(try direct(element, body: nil, extra: extra).graphic, base: base, element: element.id)
        return try ODFNode("draw:frame", attributes.mapValues { $0 }, content + listeners(element) + description(element))
    }
    func content(_ image: Image, of element: Element) throws -> [ODFNode] {
        func picture(_ asset: Asset) throws -> ODFNode { ODFNode("draw:image", link(try reference(asset)).merging(["draw:mime-type": asset.contentType]) { $1 }) }
        if image.mask != .rectangle && image.mask != .inherited { lose("IMG-004", "図形による画像の切り抜きは残りません", element: element.id) }
        return try (image.vector.map { [try picture($0)] } ?? []) + [picture(image.asset)]
    }
    func imageProperties(_ image: Image, of element: Element) throws -> [String: String] {
        var result: [String: String] = [:]
        if image.crop != .zero {
            if let size = try physicalSize(image) {
                let c = image.crop
                result["fo:clip"] = "rect(\(try [c.top * size.height, c.right * size.width, c.bottom * size.height, c.left * size.width].map(ODFValue.points).joined(separator: ", ")))"
            } else { lose("IMG-003", "大きさの分からない画像の切り抜きは残りません", element: element.id) }
        }
        let a = image.adjustments
        if let value = a.opacity { result["draw:image-opacity"] = try ODFValue.percent(value) }
        if let value = a.brightness { result["draw:luminance"] = try ODFValue.percent(value) }
        if let value = a.contrast { result["draw:contrast"] = try ODFValue.percent(value) }
        if a.isGrayscale { result["draw:color-mode"] = "greyscale" }
        if a.duotone != nil { lose("IMG-005", "二色の色調は残りません", element: element.id) }
        if element.isFlippedHorizontally { result["style:mirror"] = "horizontal" }
        return result
    }
    func media(_ media: Media, of element: Element) throws -> [ODFNode] {
        let p = media.playback
        var parameters: [(String, String)] = [("Loop", p.loops ? "true" : "false"), ("Mute", p.isMuted ? "true" : "false")]
        guard p.volume >= 0, p.volume.isFinite else { throw SlideError.invalidModel("音量が不正です: \(element.id)") }
        parameters.append(("VolumeDB", "\(p.volume == 0 ? -40 : max(-40, min(0, Int((20 * log10(p.volume)).rounded()))))"))
        var plain = Media.Playback(loops: p.loops, volume: p.volume); plain.isMuted = p.isMuted
        if p != plain { lose("MED-003", "媒体の開始方法・切り出し・フェード・ブックマーク等は残りません", element: element.id) }
        var plugin = ODFNode("draw:plugin", link(try reference(media.asset, folder: "Media")).merging(["draw:mime-type": media.asset.contentType]) { $1 })
        plugin.children = parameters.map { ODFNode("draw:param", ["draw:name": $0.0, "draw:value": $0.1]) }
        return try [plugin] + (media.poster.map { try content($0, of: element) } ?? [])
    }

    // MARK: 図形

    /// 親の書式と文字の段。
    func parent(_ element: Element, body: TextBody?, inherited: Element?, page: ODPMasterPage) throws -> (name: String, family: String, levels: [TextLevelStyle], residual: [String: String]) {
        var levels = (inherited?.text?.levelStyles ?? []).overlaying(on: Array(repeating: TextLevelStyle(text: Self.defaultText), count: 9))
        let ownsLevels = !(body?.levelStyles.isEmpty ?? true)
        levels = (body?.levelStyles ?? []).overlaying(on: levels)
        if let name = Self.frameClass(element), ["title", "subtitle", "outline"].contains(name), let master = page.frames[name == "outline" ? "outline1" : name] {
            // 枠の書式と違う分だけを、自動スタイルに足す。
            let own = try inheritedStyle(inherited, levels: name == "outline" ? Self.outline(levels, from: 0) : levels, family: "presentation", element: element.id)
            func properties(_ node: ODFNode) -> [String: String] { node.children.first { $0.name == "style:graphic-properties" }?.attributes ?? [:] }
            if !ownsLevels || name != "outline" {
                let known = properties(master), text = { (node: ODFNode) in node.children.filter { $0.name != "style:graphic-properties" } }
                if text(own) == text(master) { return ("\(page.name)-\(name == "outline" ? "outline1" : name)", "presentation", levels, properties(own).filter { known[$0.key] != $0.value }) }
            }
        }
        return (common.name(try inheritedStyle(inherited, levels: levels, element: element.id), prefix: "Shape"), "graphic", levels, [:])
    }
    /// 数式だけを入れた文字枠の、ただ一つのrun。
    static func equationRuns(_ element: Element) -> [TextRun]? {
        guard case .shape(let shape) = element.content, let paragraphs = shape.text?.paragraphs, paragraphs.count == 1, paragraphs[0].runs.count == 1, paragraphs[0].runs[0].equation?.expression != nil,
              element.fill == nil || element.fill == Fill.none, element.stroke == nil else { return nil }
        return paragraphs[0].runs
    }
    func shape(_ shape: Shape, of element: Element, inherited: Element?, base: ODPBase) throws -> ODFNode {
        // 数式だけの文字枠は、数式のオブジェクトにする。
        if let runs = Self.equationRuns(element), let equation = runs[0].equation, let expression = equation.expression {
            var math = ODFNode("math:math", ["display": equation.display.rawValue], [expression.mathML]); math.name = "math:math"
            var element = element
            if let f = element.frame, let body = shape.text {
                // 数式は枠いっぱいに描かれるので、元の文字の大きさに近い枠にする。
                let size = (runs[0].style.font.size ?? body.paragraphs[0].defaultTextStyle.font.size ?? inherited?.text?.levelStyles.first?.text.font.size ?? 18), natural = expression.estimatedSize, i = body.insets ?? Self.defaultInsets
                let area = Size(width: max(1, f.width - i.left - i.right), height: max(1, f.height - i.top - i.bottom)), scale = min(size, area.width / natural.width, area.height / (natural.above + natural.below))
                let w = natural.width * scale, h = (natural.above + natural.below) * scale, alignment = body.paragraphs[0].style.alignment ?? .left
                element.frame = .init(x: f.x + i.left + (alignment == .center ? (area.width - w) / 2 : alignment == .right ? area.width - w : 0),
                                      y: f.y + i.top + (body.verticalAlignment == .center ? (area.height - h) / 2 : body.verticalAlignment == .bottom ? area.height - h : 0), width: w, height: h)
                note("数式の枠を、見積もった大きさに合わせます", feature: "OBJ-005", element: element.id)
            }
            if runs[0].style != .init() { note("数式の文字の書式は残りません", feature: "OBJ-005", element: element.id) }
            return try frame(element, [ODFNode("draw:object", link(object(math, type: "application/vnd.oasis.opendocument.formula")))], base: base)
        }
        var attributes = identity(element).merging(try placement(element)) { $1 }
        let direct = try direct(element, body: shape.text)
        var levels = shape.text?.levelStyles ?? [], isOutline = false, family = "graphic", definition = style(family: "graphic", parent: nil, graphic: direct.graphic, columns: direct.columns)
        switch base {
        case .page(let page):
            let parent = try parent(element, body: shape.text, inherited: inherited, page: page)
            levels = parent.levels; family = parent.family; isOutline = family == "presentation" && Self.frameClass(element) == "outline"
            // 一段目の書式の指定は、継承した値と区別できるように自動スタイルにも書く。
            let first = shape.text?.levelStyles.first ?? .init()
            definition = style(family: family, parent: parent.name, graphic: parent.residual.merging(direct.graphic) { $1 }, columns: direct.columns, paragraph: try paragraph(first.paragraph, fontSize: 18, inList: false, element: element.id), text: try text(first.text, element: element.id))
        case .inlined:
            levels = levels.overlaying(on: Array(repeating: TextLevelStyle(text: Self.defaultText), count: 9))
            definition = try inheritedStyle(nil, levels: levels, element: element.id).overlaying(definition)
        }
        if !definition.children.isEmpty || definition["style:parent-style-name"] != nil { attributes["\(family == "graphic" ? "draw" : "presentation"):style-name"] = automatic.name(definition, prefix: family == "graphic" ? "gr" : "pr") }
        if let name = Self.frameClass(element) {
            attributes["presentation:class"] = name
            if shape.text?.plainText.isEmpty ?? true { attributes["presentation:placeholder"] = "true" } else { attributes["presentation:user-transformed"] = "true" }
        }
        let paragraphs = try shape.text.map { try body($0, levels: levels, isOutline: isOutline, element: element.id) } ?? []
        var geometry = shape.geometry
        if geometry == .inherited, case .shape(let base)? = inherited?.content { geometry = base.geometry }
        let isPlain = geometry == .inherited || geometry.preset == "rect"
        if isPlain, shape.isTextBox || element.placeholder != nil, !element.isFlippedHorizontally, !element.isFlippedVertically {
            return try ODFNode("draw:frame", attributes.mapValues { $0 }, [ODFNode("draw:text-box", [:], paragraphs)] + listeners(element) + description(element))
        }
        return try ODFNode("draw:custom-shape", attributes.mapValues { $0 }, description(element) + listeners(element) + paragraphs + [self.geometry(isPlain ? .rectangle : geometry, of: element)])
    }
    /// 上・左・下・右の4点ではない、図形が自分で持つ接続点。
    static func ownSites(_ element: Element) -> [Point]? {
        guard case .shape = element.content, let sites = element.connectionGeometry?.connectionSites, sites != [.init(x: 0.5, y: 0), .init(x: 0, y: 0.5), .init(x: 0.5, y: 1), .init(x: 1, y: 0.5)] else { return nil }
        return sites
    }
    func geometry(_ value: ShapeGeometry, of element: Element) throws -> ODFNode {
        var contours: [ShapeOutline.Contour], size: Size, type: String, modifiers: String?, text: Rect?, glue: [Point]?, scale = 100.0
        switch value.kind {
        case .path(let path):
            guard !path.hasUnmodeledContent, path.size.width > 0, path.size.height > 0 else { throw SlideError.invalidModel("図形のパスが不正です: \(element.id)") }
            contours = [.init()]; contours[0].commands = path.curvedCommands; size = path.size; type = "non-primitive"
            if size.width == size.width.rounded(), size.height == size.height.rounded() { scale = 1 }
        case .preset(let name, let adjustments):
            // LibreOfficeは、組込図形の文字の範囲と接続点を1/100mmとして読む。
            scale = 2540 / 72
            let frame = element.frame?.size ?? .init(width: 1, height: 1); size = .init(width: max(frame.width, 0.01), height: max(frame.height, 0.01))
            if let outline = value.outline(size: size) {
                contours = outline.contours; text = outline.textRect; glue = connectionTargets[element.id].flatMap(Self.ownSites); type = "ooxml-\(name)"
                let defaults = ShapeGeometry.presetAdjustments[name] ?? []
                if !defaults.isEmpty { modifiers = try defaults.map { try ODFValue.number(adjustments[$0.name] ?? ($0.name == "adj" ? adjustments["adj1"] : nil) ?? $0.value) }.joined(separator: " ") }
            } else {
                lose("GEO-003", "図形\(name)を、長方形にします", element: element.id, substituted: true)
                let outline = ShapeGeometry.rectangle.outline(size: size); contours = outline?.contours ?? []; type = "ooxml-rect"
            }
        }
        var path: [String] = []
        func point(_ p: Point) throws -> String { "\(try ODFValue.number(p.x * scale)) \(try ODFValue.number(p.y * scale))" }
        for contour in contours {
            for command in contour.commands {
                switch command {
                case .move(let p): path.append("M \(try point(p))")
                case .line(let p): path.append("L \(try point(p))")
                case .quadratic(let p, let c): path.append("Q \(try point(c)) \(try point(p))")
                case .cubic(let p, let a, let b): path.append("C \(try point(a)) \(try point(b)) \(try point(p))")
                case .close: path.append("Z")
                case .arc: throw SlideError.invalidModel("図形のパスが不正です: \(element.id)")
                }
            }
            if !contour.isFilled { path.append("F") }; if !contour.isStroked { path.append("S") }
            path.append("N")
        }
        func whole(_ value: Double) -> String { String(Int((value * scale).rounded())) }
        var node = ODFNode("draw:enhanced-geometry", ["draw:type": type, "svg:viewBox": "0 0 \(max(1, Int((size.width * scale).rounded()))) \(max(1, Int((size.height * scale).rounded())))", "draw:enhanced-path": path.joined(separator: " "), "draw:modifiers": modifiers])
        if let text { node["draw:text-areas"] = [text.minX, text.minY, text.maxX, text.maxY].map(whole).joined(separator: " ") }
        if let glue { node["draw:glue-points"] = glue.map { "\(whole($0.x * size.width)) \(whole($0.y * size.height))" }.joined(separator: " ") }
        if element.isFlippedHorizontally { node["draw:mirror-horizontal"] = "true" }; if element.isFlippedVertically { node["draw:mirror-vertical"] = "true" }
        return node
    }
    func connector(_ connector: Connector, of element: Element, base: ODPBase) throws -> ODFNode {
        guard let f = element.frame else { throw SlideError.invalidModel("接続線の位置がありません: \(element.id)") }
        let start = element.placed(.init(x: 0, y: 0), in: f), end = element.placed(.init(x: 1, y: 1), in: f)
        var attributes = identity(element)
        attributes["svg:x1"] = try ODFValue.points(start.x); attributes["svg:y1"] = try ODFValue.points(start.y); attributes["svg:x2"] = try ODFValue.points(end.x); attributes["svg:y2"] = try ODFValue.points(end.y)
        let preset = connector.geometry.preset ?? "line"
        var isConnected = false
        for (key, value) in [("start", connector.start), ("end", connector.end)] {
            let target: String
            switch value { case .point: continue; case .edge(_, let id), .site(_, let id): target = id }
            guard let name = shapeIDs[target] else { throw SlideError.invalidModel("接続先の要素がありません: \(target)") }
            isConnected = true; attributes["draw:\(key)-shape"] = name
            guard let other = connectionTargets[target], let index = try other.siteIndex(value) else { continue }
            // 0〜3は上・右・下・左の決まった点。図形が自分で持つ点は4から始まる。
            let edges: [(Connector.Edge, Int)] = [(.top, 0), (.right, 1), (.bottom, 2), (.left, 3)]
            if Self.ownSites(other) != nil { attributes["draw:\(key)-glue-point"] = "\(index + 4)" }
            else if let edge = edges.first(where: { other.connectionGeometry?.connectionSite($0.0) == index }) { attributes["draw:\(key)-glue-point"] = "\(edge.1)" }
            else { lose("GEO-005", "接続先の図形の接続点を特定できないため、位置を読み手に任せます", element: element.id, substituted: true) }
        }
        let isLine = preset == "line" && !isConnected
        if !isLine { attributes["draw:type"] = preset.hasPrefix("bentConnector") ? "standard" : preset.hasPrefix("curvedConnector") ? "curve" : "line" }
        attributes["draw:style-name"] = try plainStyle(try direct(element, body: nil).graphic, base: base, element: element.id)
        return try ODFNode(isLine ? "draw:line" : "draw:connector", attributes.mapValues { $0 }, description(element) + listeners(element))
    }

    // MARK: 表

    /// よく使う表スタイルの見た目。ほかのスタイルは直接の書式だけを残す。
    func look(_ table: Table, row: Int, column: Int) -> (fill: Fill?, text: TextStyle, borders: CellBorders) {
        switch table.style {
        case .plainGrid?: return (nil, .init(), .all(.init(color: .theme(.text1), width: 1)))
        case .mediumAccent1?:
            let line = Stroke(color: .theme(.background1), width: 1), isHeader = table.showsHeaderRow && row == 0, isTotal = table.showsTotalRow && row == table.rows.count - 1
            let isSide = table.showsFirstColumn && column == 0 || table.showsLastColumn && column == table.columnWidths.count - 1
            var borders = CellBorders.all(line)
            if isHeader { borders.bottom?.width = 3 }; if isTotal { borders.top?.width = 3 }
            if isHeader || isTotal || isSide { return (.solid(.theme(.accent1)), .init(bold: true, color: .theme(.background1)), borders) }
            func tint(_ amount: Int) -> Fill { .solid(.init(.init(base: .scheme("accent1"), transforms: [.init(name: "tint", value: "\(amount)000")]))) }
            let isBand = table.showsBandedRows && (row - (table.showsHeaderRow ? 1 : 0)).isMultiple(of: 2) || table.showsBandedColumns && column.isMultiple(of: 2)
            return (tint(isBand ? 40 : 20), .init(), borders)
        default: return (nil, .init(), .init())
        }
    }
    func border(_ stroke: Stroke, element: String) throws -> String {
        if stroke.fill == .none || stroke.width == 0 { return "none" }
        let line = try self.stroke(stroke, element: element)
        return "\(line["svg:stroke-width"] ?? "0.75pt") \(stroke.dash == .solid ? "solid" : [.dot, .sysDot].contains(stroke.dash) ? "dotted" : "dashed") \(line["svg:stroke-color"] ?? "#000000")"
    }
    func cellStyle(parent: String?, fill: Fill?, insets: Insets?, vertical: VerticalAlignment?, borders: CellBorders, direction: TextBody.Direction?, paragraph: ODFNode?, text: [String: String], element: String) throws -> ODFNode {
        var graphic = try self.fill(fill, element: element), box = TextBody(); box.insets = insets; box.verticalAlignment = vertical; box.direction = direction
        graphic.merge(try self.box(box, element: element).attributes) { $1 }
        var lines: [String: String] = [:]
        for (key, value) in [("top", borders.top), ("left", borders.left), ("bottom", borders.bottom), ("right", borders.right)] { if let value { lines["fo:border-\(key)"] = try border(value, element: element) } }
        if borders.diagonalUp != nil || borders.diagonalDown != nil { lose("TBL-004", "表のセルの斜めの罫線は残りません", element: element) }
        var properties = paragraph ?? ODFNode("style:paragraph-properties"); properties.attributes.merge(lines) { $1 }
        return ODFNode("style:style", ["style:family": "table-cell", "style:parent-style-name": parent], [ODFNode("loext:graphic-properties", graphic.mapValues { $0 }), properties, ODFNode("style:text-properties", text.mapValues { $0 })].filter { !$0.isBare })
    }
    static func flags(_ table: Table) -> [String: String] {
        let values = [("first-row", table.showsHeaderRow), ("last-row", table.showsTotalRow), ("first-column", table.showsFirstColumn), ("last-column", table.showsLastColumn), ("banding-rows", table.showsBandedRows), ("banding-columns", table.showsBandedColumns)]
        return Dictionary(uniqueKeysWithValues: values.filter(\.1).map { ("table:use-\($0.0)-styles", "true") })
    }
    static func columnStyle(_ width: Double) throws -> ODFNode { ODFNode("style:style", ["style:family": "table-column"], [ODFNode("style:table-column-properties", ["style:column-width": try ODFValue.points(width)])]) }
    static func rowStyle(_ height: Double) throws -> ODFNode { ODFNode("style:style", ["style:family": "table-row"], [ODFNode("style:table-row-properties", ["style:row-height": try ODFValue.points(height)])]) }
    /// 値の型と式。
    static func cellAttributes(_ cell: TableCell) -> [String: String] {
        var result: [String: String] = [:]; result["table:formula"] = cell.formula
        guard let value = cell.value else { return result }
        result["office:value-type"] = value.type; result["office:currency"] = value.currency
        if let name = ["float": "value", "percentage": "value", "currency": "value", "boolean": "boolean-value", "date": "date-value", "time": "time-value", "string": "string-value"][value.type] { result["office:\(name)"] = value.lexicalValue }
        return result
    }
    static func spans(_ table: Table, row: Int, column: Int) -> [String: String] {
        guard let merge = table.mergedRange(row: row, column: column) else { return [:] }
        var result: [String: String] = [:]
        if merge.columns.count > 1 { result["table:number-columns-spanned"] = "\(merge.columns.count)" }; if merge.rows.count > 1 { result["table:number-rows-spanned"] = "\(merge.rows.count)" }
        return result
    }
    func cell(_ table: Table, row r: Int, column c: Int, of element: Element, base: ODPBase) throws -> ODFNode {
        let cell = table.rows[r][c]
        let merge = table.mergedRange(row: r, column: c)
        if let merge, merge.rows.lowerBound != r || merge.columns.lowerBound != c { return ODFNode("table:covered-table-cell") }
        let look = look(table, row: r, column: c), level = TextLevelStyle(text: Self.defaultText.overlaying(look.text)), levels = cell.text.levelStyles.overlaying(on: Array(repeating: level, count: 9))
        var first = levels[0].paragraph; first.leftMargin = 0; first.indent = 0; first.alignment = first.alignment ?? .left
        let inherited = try cellStyle(parent: nil, fill: look.fill ?? Fill.none, insets: Self.defaultInsets, vertical: .top, borders: look.borders, direction: nil, paragraph: paragraph(first, fontSize: 18, inList: false, element: element.id), text: text(levels[0].text, element: element.id), element: element.id)
        // LibreOfficeはセルの親スタイルを継がないので、同じ値を自動スタイルにも書く。
        let direct = try cellStyle(parent: nil, fill: cell.fill, insets: cell.insets, vertical: cell.verticalAlignment, borders: cell.borders, direction: cell.textDirection, paragraph: nil, text: [:], element: element.id)
        var node = ODFNode("table:table-cell", Self.cellAttributes(cell).merging(Self.spans(table, row: r, column: c)) { $1 }.mapValues { $0 })
        var own = inherited.overlaying(direct)
        if base.page != nil { own["style:parent-style-name"] = common.name(inherited, prefix: "Cell") }
        if !own.children.isEmpty { node["table:style-name"] = automatic.name(own, prefix: "ce") }
        node.children = try body(cell.text, levels: levels, repeatsBase: true, element: element.id)
        return node
    }
    func table(_ table: Table, of element: Element, base: ODPBase) throws -> ODFNode {
        try table.validate()
        if let style = table.style, style != .noStyle {
            if [.plainGrid, .mediumAccent1].contains(style) { note("表のスタイルを、セルの書式にします", feature: "STY-009", element: element.id) }
            else { lose("STY-009", "表のスタイル\(style.rawValue)の見た目は残りません", element: element.id) }
        }
        var node = ODFNode("table:table", Self.flags(table).mapValues { $0 })
        var children = try table.columnWidths.map { ODFNode("table:table-column", ["table:style-name": automatic.name(try Self.columnStyle($0), prefix: "co")]) }
        for (r, cells) in table.rows.enumerated() {
            var row = ODFNode("table:table-row", ["table:style-name": automatic.name(try Self.rowStyle(table.rowHeights[r]), prefix: "ro")])
            row.children = try cells.indices.map { try self.cell(table, row: r, column: $0, of: element, base: base) }
            children.append(row)
        }
        node.children = children
        return node
    }
}
