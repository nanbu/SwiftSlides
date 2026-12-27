import Foundation
import SlideCore

/// 箇条書きの番号の書式。
enum ODFNumbering {
    private static let formats: [String: (format: String, prefix: String, suffix: String)] = {
        var result: [String: (format: String, prefix: String, suffix: String)] = ["circleNumDbPlain": ("①, ②, ③, ...", "", "")]
        for (name, format) in [("arabic", "1"), ("alphaLc", "a"), ("alphaUc", "A"), ("romanLc", "i"), ("romanUc", "I")] {
            result[name + "Period"] = (format, "", "."); result[name + "ParenR"] = (format, "", ")"); result[name + "ParenBoth"] = (format, "(", ")"); result[name + "Plain"] = (format, "", "")
        }
        return result
    }()
    static func attributes(_ name: String) -> (format: String, prefix: String, suffix: String)? { formats[name] }
    static func name(format: String, prefix: String, suffix: String) -> String? { formats.first { $0.value == (format, prefix, suffix) }?.key }
}

extension ODPWritingContext {
    func level(_ level: Int, _ bullet: Bullet, margin: Double, indent: Double, size: Double, element: String) throws -> ODFNode {
        let hanging = max(0, -indent)
        let properties = ODFNode("style:list-level-properties", ["text:space-before": try ODFValue.points(margin - hanging), "text:min-label-width": try ODFValue.points(hanging)])
        let text = ODFNode("style:text-properties", ["fo:font-size": "100%"])
        switch bullet {
        case .none: return ODFNode("text:list-level-style-number", ["text:level": "\(level + 1)", "style:num-format": ""], [properties])
        case .character(let mark):
            return ODFNode("text:list-level-style-bullet", ["text:level": "\(level + 1)", "text:bullet-char": mark], [properties, text])
        case .image(let asset):
            // 文字の大きさのままだと、続く行の記号がつながって見える。高さを文字の3/4にし、幅は画像の縦横比で決める。
            let pixels = try? presentation.data(for: asset), ratio = pixels.flatMap { data in ImageFormat.detect(data)?.pixelSize(data) }.map { $0.1 > 0 ? Double($0.0) / Double($0.1) : 1 } ?? 1
            var place = properties; place["style:vertical-pos"] = "middle"; place["style:vertical-rel"] = "line"; place["fo:width"] = try ODFValue.points(size * 0.75 * ratio); place["fo:height"] = try ODFValue.points(size * 0.75)
            return ODFNode("text:list-level-style-image", ["text:level": "\(level + 1)", "xlink:href": try reference(asset), "xlink:type": "simple", "xlink:show": "embed", "xlink:actuate": "onLoad"], [place])
        case .numbered(let name, let start):
            var format = ODFNumbering.attributes(name)
            if format == nil { lose("TXT-010", "番号の書式\(name)を、算用数字にします", element: element, substituted: true); format = ("1", "", ".") }
            var node = ODFNode("text:list-level-style-number", ["text:level": "\(level + 1)", "style:num-format": format!.format, "style:num-suffix": format!.suffix, "style:num-prefix": format!.prefix], [properties, text])
            if start != 1 { node["text:start-value"] = "\(start)" }
            return node
        }
    }
    /// 段落と箇条書き。`levels`は親スタイルが受け持つ値で、一段目とアウトラインの枠では重ねて書かない。
    func body(_ body: TextBody, levels: [TextLevelStyle], isOutline: Bool = false, repeatsBase: Bool = false, element: String) throws -> [ODFNode] {
        struct Item { var level: Int; var definition: ODFNode?; var node: ODFNode }
        var result: [ODFNode] = [], pending: [Item] = [], definitions: [Int: ODFNode] = [:], isStyled = false
        func nest(_ items: ArraySlice<Item>, depth: Int) -> ODFNode {
            var list = ODFNode("text:list"), rows: [ODFNode] = [], index = items.startIndex
            while index < items.endIndex {
                if items[index].level <= depth { rows.append(ODFNode("text:list-item", [:], [items[index].node])); index += 1; continue }
                let end = items[index...].firstIndex { $0.level <= depth } ?? items.endIndex, inner = nest(items[index..<end], depth: depth + 1)
                if rows.isEmpty { rows.append(ODFNode("text:list-item", [:], [inner])) } else { rows[rows.count - 1].children.append(inner) }
                index = end
            }
            list.children = rows; return list
        }
        func flush() {
            guard !pending.isEmpty else { return }
            var list = nest(pending[...], depth: 0)
            if isStyled { list["text:style-name"] = automatic.name(ODFNode("text:list-style", [:], definitions.sorted { $0.key < $1.key }.map(\.value)), prefix: "L") }
            result.append(list); pending = []; definitions = [:]
        }
        for paragraph in body.paragraphs {
            try OperationCancellation.check()
            let index = paragraph.style.level ?? 0
            let base = levels.indices.contains(index) ? levels[index] : levels.last ?? .init()
            let extra = !repeatsBase && (isOutline || index == 0) ? TextLevelStyle() : base
            let effective = base.paragraph.overlaying(paragraph.style), bullet = effective.bullet
            let isBulleted = bullet.map { $0 != .none } ?? false
            /// 親の枠の箇条書きをそのまま使う段落。
            let inherits = isOutline && paragraph.style.bullet == nil && paragraph.style.leftMargin == nil && paragraph.style.indent == nil
            let inList = inherits ? isBulleted || index > 0 : isBulleted || index > 0 || isOutline && bullet == Bullet.none
            var direct = extra.paragraph.overlaying(paragraph.style), style = extra.text.overlaying(paragraph.defaultTextStyle)
            if paragraph.runs.allSatisfy({ $0.text.isEmpty }) { style = style.overlaying(paragraph.endTextStyle) }
            let size = paragraph.runs.lazy.compactMap(\.style.font.size).first ?? base.text.overlaying(paragraph.defaultTextStyle).font.size ?? 18
            if inList { direct.leftMargin = nil; direct.indent = nil }
            var properties = try self.paragraph(direct, fontSize: size, inList: inList, element: element)
            if inList, !inherits { properties["fo:margin-left"] = "0pt"; properties["fo:text-indent"] = try ODFValue.points(max(0, effective.indent ?? 0)) }
            let text = ODFNode("style:text-properties", try self.text(style, element: element).mapValues { $0 })
            var node = ODFNode("text:p")
            let children = [properties, text].filter { !$0.isBare }
            if !children.isEmpty { node["text:style-name"] = automatic.name(ODFNode("style:style", ["style:family": "paragraph"], children), prefix: "P") }
            node.content = try paragraph.runs.flatMap { try run($0, element: element) }
            guard inList else { flush(); result.append(node); continue }
            let definition = inherits ? nil : try level(index, bullet ?? .none, margin: effective.leftMargin ?? 0, indent: effective.indent ?? 0, size: size, element: element)
            if !pending.isEmpty, isStyled != (definition != nil) || definition != nil && definitions[index] != nil && definitions[index] != definition { flush() }
            isStyled = definition != nil; definitions[index] = definition
            pending.append(.init(level: index, definition: definition, node: node))
        }
        flush()
        return result
    }
    /// リンクと書式を付ける前の中身。
    func content(_ run: TextRun, element: String) throws -> [ODFNode.Content] {
        let content: [ODFNode.Content]
        switch run.content {
        case .text(let text): content = Self.inline(text)
        case .equation(let equation): lose("OBJ-005", "文の中の数式を、文字にします", element: element, substituted: true); content = Self.inline(equation.lexicalText)
        case .field(let field):
            if field.kind == .slideNumber { content = [.node(ODFNode("text:page-number", text: field.cachedText))] }
            else if field.kind.rawValue.hasPrefix("datetime") {
                if field.kind != .date { note("日付の書式の種類は残りません。表示中の文字は残します", feature: "TXT-020", element: element) }
                content = [.node(ODFNode("text:date", ["text:fixed": "false"], text: field.cachedText))]
            } else { lose("TXT-020", "フィールド\(field.kind.rawValue)を、表示中の文字にします", element: element, substituted: true); content = Self.inline(field.cachedText) }
        }
        return content
    }
    func run(_ run: TextRun, element: String) throws -> [ODFNode.Content] {
        let content = try plainRun(run, element: element)
        guard let ruby = run.ruby else { return content }
        var base = ODFNode("text:ruby-base"); base.content = content
        return [.node(ODFNode("text:ruby", [:], [base, ODFNode("text:ruby-text", text: ruby.text)]))]
    }
    private func plainRun(_ run: TextRun, element: String) throws -> [ODFNode.Content] {
        var content = try content(run, element: element)
        if let link = run.link {
            var node = ODFNode("text:a", ["xlink:href": try target(link), "xlink:type": "simple"]); node.content = content; content = [.node(node)]
        }
        guard let style = try ownStyle(run.style, element: element) else { return content }
        var span = ODFNode("text:span", ["text:style-name": automatic.name(style, prefix: "T")])
        span.content = content
        return [.node(span)]
    }
    /// 文字に直接付ける書式。指定がなければnil。
    func ownStyle(_ style: TextStyle, element: String) throws -> ODFNode? {
        let values = try text(style, element: element)
        return values.isEmpty ? nil : ODFNode("style:style", ["style:family": "text"], [ODFNode("style:text-properties", values.mapValues { $0 })])
    }
    func target(_ link: Link) throws -> String {
        switch link {
        case .external(let url): guard !url.isEmpty else { throw SlideError.invalidModel(detail: "リンク先がありません") }; return url
        case .slide(let id): guard let name = pageNames[id] ?? removedPageNames[id] else { throw SlideError.invalidModel(detail: "リンク先のスライドがありません: \(id)") }; usedPages.insert(id); return "#" + name
        }
    }
    /// 続く空白・タブ・改行は、ODFの要素で書かないと失われる。
    static func inline(_ text: String) -> [ODFNode.Content] {
        var result: [ODFNode.Content] = [], buffer = "", spaces = 0
        func flushSpaces() {
            guard spaces > 0 else { return }
            if !buffer.isEmpty { buffer += " "; spaces -= 1 }
            if spaces > 0 { flushText(); result.append(.node(ODFNode("text:s", ["text:c": spaces == 1 ? nil : "\(spaces)"]))); spaces = 0 }
        }
        func flushText() { if !buffer.isEmpty { result.append(.text(buffer)); buffer = "" } }
        for character in text.replacingOccurrences(of: "\r\n", with: "\n") {
            switch character {
            case " ": spaces += 1
            case "\t", "\n", "\u{b}", "\r": flushSpaces(); flushText(); result.append(.node(ODFNode(character == "\t" ? "text:tab" : "text:line-break")))
            default: flushSpaces(); buffer.append(character)
            }
        }
        // 行末の空白も残す。
        if spaces > 0 { flushText(); result.append(.node(ODFNode("text:s", ["text:c": spaces == 1 ? nil : "\(spaces)"]))) }
        flushText()
        return result
    }
    /// 文字枠の属性。
    func box(_ body: TextBody, element: String) throws -> (attributes: [String: String], columns: ODFNode?) {
        var result: [String: String] = [:]
        if let i = body.insets { result = ["fo:padding-top": try ODFValue.points(i.top), "fo:padding-left": try ODFValue.points(i.left), "fo:padding-bottom": try ODFValue.points(i.bottom), "fo:padding-right": try ODFValue.points(i.right)] }
        if let value = body.verticalAlignment { result["draw:textarea-vertical-align"] = [VerticalAlignment.top: "top", .center: "middle", .bottom: "bottom"][value] }
        if let wraps = body.wrapsText { result["fo:wrap-option"] = wraps ? "wrap" : "no-wrap" }
        switch body.autofit {
        case nil: break
        case .some(.none): result["draw:auto-grow-height"] = "false"; result["style:shrink-to-fit"] = "false"; result["draw:fit-to-size"] = "false"
        case .shrinkText: result["draw:auto-grow-height"] = "false"; result["style:shrink-to-fit"] = "true"; result["draw:fit-to-size"] = "shrink-to-fit"
        case .resizeShape: result["draw:auto-grow-height"] = "true"; result["style:shrink-to-fit"] = "false"; result["draw:fit-to-size"] = "false"
        }
        switch body.direction {
        case nil: break
        case .horizontal: result["style:writing-mode"] = "lr-tb"
        case .verticalEastAsian: result["style:writing-mode"] = "tb-rl"
        case .rotated90: result["loext:writing-mode"] = "tb-rl90"
        case .rotated270: result["loext:writing-mode"] = "bt-lr"
        case .vertical: result["style:writing-mode"] = "tb-rl"; lose("TXT-015", "一文字ずつ積む縦書きを、通常の縦書きにします", element: element, substituted: true)
        }
        if let warp = body.warp, warp.style != .none { lose("TXT-019", "文字の変形は残りません。文字は残します", element: element) }
        var columns: ODFNode?
        if let count = body.columnCount {
            guard (1...16).contains(count) else { throw SlideError.invalidModel(detail: "段組みは1〜16です") }
            columns = ODFNode("style:columns", ["fo:column-count": "\(count)", "fo:column-gap": try ODFValue.points(body.columnSpacing ?? 0)])
        }
        return (result, columns)
    }
}
