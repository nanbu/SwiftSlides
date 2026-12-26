import Foundation
import SlideCore

/// 箇条書きの番号の書式。
private enum KIFNumbering {
    static func format(_ name: String) -> KIFValue? {
        let kinds: [(String, String, Bool?)] = [("arabic", "numeric", nil), ("alphaLc", "alpha", false), ("alphaUc", "alpha", true), ("romanLc", "roman", false), ("romanUc", "roman", true)]
        let suffixes = ["Period": "decimal", "ParenR": "paren", "ParenBoth": "double_paren"]
        if name == "circleNumDbPlain" { return .object(["kind": "numeric", "format": "circled"]) }
        for (prefix, kind, upper) in kinds where name.hasPrefix(prefix) {
            guard let format = suffixes[String(name.dropFirst(prefix.count))] else { return nil }
            return .make(["kind": .string(kind), "format": .string(format), "upper": upper.map { .bool($0) }])
        }
        return nil
    }
}

extension KIFContext {
    static let defaultInsets = Insets(top: 3.6, left: 7.2, bottom: 3.6, right: 7.2)
    static let defaultText = TextStyle(font: .init(family: "+mn-lt", size: 18, eastAsianFamily: "+mn-ea", complexScriptFamily: "+mn-cs"), color: .theme(.text1))
    /// 継承した段の書式を、直接の指定がなくても値が決まる形にする。
    static func levels(_ own: [TextLevelStyle], inherited: [TextLevelStyle] = [], base: TextStyle = defaultText) -> [TextLevelStyle] {
        own.overlaying(on: inherited.overlaying(on: Array(repeating: TextLevelStyle(text: base), count: 9)))
    }

    // MARK: 文字

    private func family(_ name: String?) -> String? {
        guard let name else { return nil }
        guard name.hasPrefix("+") else { return name.isEmpty ? nil : name }
        let font = name.hasPrefix("+mj") ? theme.titleFont : theme.bodyFont
        let result = name.hasSuffix("-ea") ? font.eastAsianFamily : name.hasSuffix("-cs") ? font.complexScriptFamily : font.family
        return result?.isEmpty == true ? nil : result
    }
    private static func isEastAsian(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value { case 0x1100...0x11FF, 0x2E80...0x9FFF, 0xA960...0xA97F, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF, 0x20000...0x3FFFF: true; default: false }
    }
    /// 欧文と和文のフォントが違うときに、文字の種類で分ける。空白と記号は前の文字に合わせる。
    private func segments(_ text: String, _ style: TextStyle) -> [(text: String, isEastAsian: Bool)] {
        guard let eastAsian = family(style.font.eastAsianFamily), eastAsian != family(style.font.family) else { return [(text, false)] }
        var result: [(text: String, isEastAsian: Bool)] = []
        for character in text {
            let isWide = character.unicodeScalars.contains(where: Self.isEastAsian)
            if let last = result.last, last.isEastAsian == isWide || !isWide && !character.isLetter && !character.isNumber { result[result.count - 1].text.append(character) } else { result.append((String(character), isWide)) }
        }
        return result.isEmpty ? [("", false)] : result
    }
    func character(_ style: TextStyle, isEastAsian: Bool = false, element: String) throws -> [String: KIFValue] {
        let size = style.font.size ?? 18
        guard size > 0, size.isFinite else { throw SlideError.invalidModel(detail: "文字の大きさが不正です") }
        var result: [String: KIFValue] = ["font_size": .number(size), "bold": .bool(style.bold ?? false), "italic": .bool(style.italic ?? false), "baseline": "default", "baseline_shift": 0, "stroke": "none", "shadow": "none", "background_color": .null, "tracking": 0]
        if let name = (isEastAsian ? family(style.font.eastAsianFamily) : nil) ?? family(style.font.family) {
            result["font_name"] = .string(name); note("フォントは、書体の名前で書きます。KeynoteはPostScript名で探すため、代わりのフォントになることがあります", feature: "TXT-003")
        }
        result["character_fill"] = try fill(style.fill ?? .solid(.black), size: .init(width: 100, height: 100), element: element)
        let underline = style.underline ?? .none
        switch underline {
        case .none: result["underline"] = "none"
        case .single: result["underline"] = "single"
        case .double: result["underline"] = "double"
        case .wavy: result["underline"] = "wavy"
        default:
            result["underline"] = underline.rawValue.hasPrefix("wavy") ? "wavy" : "single"
            if underline.rawValue == "words" { result["word_underline"] = true } else { lose("TXT-005", "下線の種類\(underline.rawValue)を、近い線にします", element: element, substituted: true) }
        }
        result["strikethrough"] = .string((style.strikethrough ?? .none).rawValue)
        result["capitalization"] = switch style.capitalization ?? .none { case .none: "none"; case .all: "all_caps"; case .small: "small_caps" }
        if let highlight = style.highlight { result["background_color"] = try color(highlight) }
        if let spacing = style.spacing { result["tracking"] = .number(spacing / size) }
        if let offset = style.baselineOffset, offset != 0 { result["baseline"] = offset > 0 ? "superscript" : "subscript"; note("上付きと下付きの移動量は、Keynoteの標準になります", feature: "TXT-006", element: element) }
        if let language = style.language { result["language"] = .string(language) }
        if let outline = style.outline, outline.fill != .none { result["stroke"] = .one("stroke", try stroke(outline, element: element)) }
        if let effects = style.effects {
            result["shadow"] = try shadow(effects.shadow, feature: "TXT-007", element: element)
            var rest = effects; rest.shadow = nil
            if rest != .none { lose("TXT-007", "影のほかの文字の効果は残りません", element: element) }
        }
        return result
    }

    // MARK: 段落

    func alignment(_ value: TextAlignment?) -> KIFValue { switch value ?? .left { case .left: "left"; case .center: "center"; case .right: "right"; case .justified: "justified" } }
    /// 一つの書式だけの短い文字。軸の題名などに使う。
    func plainStyle(_ style: TextStyle, alignment: TextAlignment = .center, element: String) throws -> KIFValue {
        .object(["alignment": self.alignment(alignment), "character_properties": .object(try character(style, element: element))])
    }
    private static let unlabeled = KIFValue.object(["levels": .array([.object(["label": "none", "label_indent": 0, "text_indent": 0])])])

    func text(_ body: TextBody, levels: [TextLevelStyle], element: String) throws -> KIFValue {
        var result: [KIFValue] = [], counters: [Int: (name: String, start: Int, next: Int)] = [:]
        /// 直前の段落。同じ番号の続きかどうかを決める。
        var previous: (level: Int, list: KIFValue)?
        for paragraph in body.paragraphs {
            try OperationCancellation.check()
            let index = max(0, min(8, paragraph.style.level ?? 0)), base = levels.indices.contains(index) ? levels[index] : levels.last ?? .init(text: Self.defaultText)
            let style = base.paragraph.overlaying(paragraph.style)
            var text = base.text.overlaying(paragraph.defaultTextStyle)
            if paragraph.runs.allSatisfy({ $0.text.isEmpty }) { text = text.overlaying(paragraph.runs.first?.style ?? paragraph.endTextStyle) }
            let size = paragraph.runs.lazy.compactMap(\.style.font.size).first ?? text.font.size ?? 18
            let lines = try lines(paragraph.runs, base: text, element: element)
            if lines.count > 1 { note("段落の中の改行を、間隔と記号のない段落に分けます", feature: "TXT-001", element: element) }
            let margin = style.leftMargin ?? 0, indent = style.indent ?? 0
            var list = Self.unlabeled, start: Int?
            if let bullet = style.bullet, bullet != .none {
                // 文字の位置は、記号からの距離を文字の大きさの倍数で書く。
                let hanging = indent < 0 ? -indent / size : 1
                let label: KIFValue
                switch bullet {
                case .none: label = "none"
                case .character(let mark): label = .one("string", .object(["string": .string(mark), "scale": 1, "offset": 0])); counters[index] = nil
                case .image: lose("TXT-011", "画像の箇条書き記号を、点にします", element: element, substituted: true); label = .one("string", .object(["string": "•", "scale": 1, "offset": 0])); counters[index] = nil
                case .numbered(let name, let first):
                    let format = KIFNumbering.format(name)
                    if format == nil { lose("TXT-010", "番号の書式\(name)を、ピリオドの付く算用数字にします", element: element, substituted: true) }
                    label = .one("number", .object(["number_format": format ?? .object(["kind": "numeric", "format": "decimal"]), "tiered": false, "scale": 1]))
                    if let counter = counters[index], counter.name == name, counter.start == first { start = counter.next } else { start = first }
                    counters[index] = (name, first, start! + 1)
                }
                list = .object(["levels": .array([.object(["label": label, "label_indent": .number(max(0, margin + min(indent, 0))), "text_indent": .number(max(0, hanging))])])])
                // 同じ番号がすぐ続く段落では、番号を書かずKeynoteに数えさせる。
                if let previous, previous.level == index, previous.list == list, start != style.bullet?.firstNumber { start = nil }
            } else { counters[index] = nil }
            for level in counters.keys where level > index { counters[level] = nil }
            for (number, line) in lines.enumerated() {
                let isFirst = number == 0, isLabeled = isFirst && list != Self.unlabeled, isContinued = !isFirst && list != Self.unlabeled
                let left = isLabeled ? 0 : margin, first = isLabeled || isContinued ? left : max(0, margin + (isFirst ? indent : 0))
                let properties = try self.paragraph(style, size: size, left: left, first: first, before: isFirst, after: number == lines.count - 1, element: element)
                result.append(.make(["style": properties.adding(["character_properties": .object(try character(text, element: element))]), "list_style": isLabeled ? list : Self.unlabeled, "list_level": .integer(index),
                                     "list_start": isLabeled ? start.map { .integer($0) } : nil, "contents": line.isEmpty ? nil : .array(line), "break_type": "para"]))
            }
            previous = lines.count > 1 ? nil : (index, list)
        }
        if case .object(var last)? = result.last { last["break_type"] = "none"; result[result.count - 1] = .object(last) }
        return .one("paragraphs", .array(result))
    }
    private func paragraph(_ style: ParagraphStyle, size: Double, left: Double, first: Double, before: Bool, after: Bool, element: String) throws -> KIFValue {
        func space(_ value: TextSpacing?) -> KIFValue {
            switch value {
            case nil: return 0
            case .points(let n): return .number(n)
            case .percentage(let n): note("割合の段落間隔を、ポイントの値にします", feature: "TXT-009", element: element); return .number(n * size * 1.2)
            }
        }
        let line: KIFValue = switch style.lineSpacing { case nil: .object(["kind": "relative", "value": 1]); case .percentage(let n): .object(["kind": "relative", "value": .number(n)]); case .points(let n): .object(["kind": "exact", "value": .number(n)]) }
        let tabs = (style.tabStops ?? []).filter { $0.position > 0 }.map { KIFValue.object(["position": .number($0.position), "kind": .string($0.alignment.rawValue)]) }
        return .object(["alignment": alignment(style.alignment), "left_indent": .number(max(0, left)), "right_indent": 0, "first_line_indent": .number(first), "space_before": before ? space(style.spaceBefore) : 0,
                        "space_after": after ? space(style.spaceAfter) : 0, "line_spacing": line, "tabs": .array(tabs), "default_tabs": 72])
    }
    /// 段落の中身を、改行ごとに分ける。文字には段落の書式と違う項目だけを付ける。
    private func lines(_ runs: [TextRun], base: TextStyle, element: String) throws -> [[KIFValue]] {
        var result: [[KIFValue]] = [[]]
        let common = try character(base, element: element)
        for run in runs {
            var text = run.text
            switch run.content {
            case .text: break
            case .equation: lose("OBJ-005", "数式を、文字にします", element: element, substituted: true)
            case .field(let field): lose("TXT-020", "自動で更新するフィールド\(field.kind.rawValue)を、表示中の文字にします", element: element, substituted: true)
            }
            if run.ruby != nil { lose("TXT-016", "ふりがなは残りません", element: element) }
            text = text.replacingOccurrences(of: "\u{0B}", with: "\n")
            var style = base.overlaying(run.style)
            let link = try run.link.flatMap { try target($0, element: element) }
            if run.link != nil {
                // リンクの色と下線は、PowerPointと同じくテーマから付ける。
                if run.style.fill == nil { style.fill = .solid(.theme(.hyperlink)) }
                if run.style.underline == nil { style.underline = .single }
            }
            for (number, line) in text.components(separatedBy: "\n").enumerated() {
                if number > 0 { result.append([]) }
                guard !line.isEmpty else { continue }
                for segment in segments(line, style) {
                    let own = try character(style, isEastAsian: segment.isEastAsian, element: element).filter { common[$0.key] != $0.value }
                    let value = KIFValue.make(["string": .string(segment.text), "style": own.isEmpty ? nil : .object(own)])
                    result[result.count - 1].append(link.map { .one("hyperlink", .object(["target": $0, "run": value])) } ?? .one("run", value))
                }
            }
        }
        return result
    }
    func target(_ link: Link, element: String) throws -> KIFValue? {
        switch link {
        case .external(let value):
            let url = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { throw SlideError.invalidModel(detail: "リンク先がありません") }
            guard !url.lowercased().hasPrefix("file:"), !url.contains(where: \.isWhitespace) else { lose("SHW-001", "ファイルへのリンクと、空白を含むリンクは残りません", element: element); return nil }
            return .one("url", .string(url))
        case .slide(let id):
            guard let name = slideIdentifiers[id] else { throw SlideError.invalidModel(detail: "リンク先のスライドがありません: \(id)") }
            return .one("slide_jump", .one("by_identifier", .string(name)))
        }
    }

    // MARK: 文字の領域

    func layout(_ body: TextBody?, width: Double, element: String) throws -> KIFValue {
        let body = body ?? .init(), i = body.insets ?? Self.defaultInsets
        if body.wrapsText == false { lose("TXT-014", "折り返さない指定は残りません", element: element, substituted: true) }
        if let warp = body.warp, warp.style != .none { lose("TXT-019", "文字の変形は残りません", element: element) }
        var isVertical = false
        switch body.direction {
        case nil, .horizontal?: break
        case .verticalEastAsian?: isVertical = true
        case .vertical?: isVertical = true; lose("TXT-015", "一文字ずつ積む縦書きを、通常の縦書きにします", element: element, substituted: true)
        case .rotated90?, .rotated270?: lose("TXT-015", "文字の領域の回転は残りません", element: element, substituted: true)
        }
        var shrinks = false; if case .shrinkText? = body.autofit { shrinks = true }
        var columns: KIFValue = "single"
        if let count = body.columnCount, count > 1 {
            guard count <= 16 else { throw SlideError.invalidModel(detail: "段組みは1〜16です") }
            if count > 10 { lose("TXT-017", "段組みを、上限の10段にします", element: element, substituted: true) }
            let inner = max(1, width - i.left - i.right), share = (body.columnSpacing ?? 0) / inner * 100
            if share * Double(min(count, 10) - 1) > 75 { lose("TXT-017", "段の間隔の合計を、幅の75%までにします", element: element, substituted: true) }
            columns = .one("equal", .object(["count": .integer(min(count, 10)), "gutter_width": .number(max(0, min(75 / Double(min(count, 10) - 1), share)))]))
        }
        return .object(["padding": Self.padding(i), "vertical_alignment": vertical(body.verticalAlignment),
                        "vertical_text": .bool(isVertical), "shrink_to_fit": .bool(shrinks), "columns": columns])
    }
    static func padding(_ i: Insets) -> KIFValue { .object(["top": .number(i.top), "left": .number(i.left), "bottom": .number(i.bottom), "right": .number(i.right)]) }
    func vertical(_ value: VerticalAlignment?) -> KIFValue { switch value ?? .top { case .top: "top"; case .center: "center"; case .bottom: "bottom" } }
}
extension Bullet {
    fileprivate var firstNumber: Int? { if case .numbered(_, let start) = self { start } else { nil } }
}
