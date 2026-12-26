import Foundation

/// 段落の番号と、段落の中の文字（`Character`）の番号。0起点。
public struct TextPosition: Sendable, Hashable, Comparable, Codable {
    /// 段落の番号。
    public var paragraph: Int
    /// 段落の中の文字の番号。
    public var offset: Int
    public init(paragraph: Int, offset: Int) { self.paragraph = paragraph; self.offset = offset }
    public static func < (a: TextPosition, b: TextPosition) -> Bool { (a.paragraph, a.offset) < (b.paragraph, b.offset) }
}

extension Paragraph {
    /// 文字番号をrunの連結文字列のUTF-8位置へ直す。結合文字がrunをまたいでも、途中を指さない。
    fileprivate func byteOffset(_ offset: Int) throws -> Int {
        let text = plainText
        guard offset >= 0, let index = text.index(text.startIndex, offsetBy: offset, limitedBy: text.endIndex) else { throw SlideError.invalidModel(detail: "文字の位置が範囲外です") }
        return text.utf8.distance(from: text.startIndex, to: index)
    }
    /// 指定位置でrunを分け、その位置から始まるrunの番号を返す。フィールドと数式は分けられない。
    fileprivate mutating func split(at byte: Int) throws -> Int {
        var start = 0
        for index in runs.indices {
            if byte <= start { return index }
            let text = runs[index].text, end = start + text.utf8.count
            if byte < end {
                guard case .text = runs[index].content else { throw SlideError.invalidModel(detail: "フィールドまたは数式の途中は編集できません") }
                let position = text.utf8.index(text.startIndex, offsetBy: byte - start)
                var tail = runs[index]
                runs[index].content = .text(String(text[..<position])); tail.content = .text(String(text[position...]))
                runs.insert(tail, at: index + 1); return index + 1
            }
            start = end
        }
        return runs.count
    }
}

extension TextBody {
    private func paragraph(_ index: Int) throws -> Paragraph {
        guard paragraphs.indices.contains(index) else { throw SlideError.invalidModel(detail: "段落の番号が範囲外です") }; return paragraphs[index]
    }
    private func validate(_ range: Range<TextPosition>) throws {
        for position in [range.lowerBound, range.upperBound] { _ = try paragraph(position.paragraph).byteOffset(position.offset) }
    }
    /// 一致した範囲を先頭から重ならずに返す。段落をまたぐ一致は探さない。
    public func ranges(of target: String) -> [Range<TextPosition>] {
        let pattern = Array(target)
        guard !pattern.isEmpty else { return [] }
        var result: [Range<TextPosition>] = []
        for (number, paragraph) in paragraphs.enumerated() {
            let text = Array(paragraph.plainText); var at = 0
            while at + pattern.count <= text.count {
                if text[at] == pattern[0], text[at..<at + pattern.count].elementsEqual(pattern) {
                    result.append(.init(paragraph: number, offset: at)..<(.init(paragraph: number, offset: at + pattern.count))); at += pattern.count
                } else { at += 1 }
            }
        }
        return result
    }
    /// 指定した範囲の文字。段落の間は改行で区切る。
    public func plainText(in range: Range<TextPosition>) throws -> String {
        try validate(range)
        return (range.lowerBound.paragraph...range.upperBound.paragraph).map { number in
            let text = Array(paragraphs[number].plainText)
            return String(text[(number == range.lowerBound.paragraph ? range.lowerBound.offset : 0)..<(number == range.upperBound.paragraph ? range.upperBound.offset : text.count)])
        }.joined(separator: "\n")
    }
    /// 範囲の先頭の書式とリンクを引き継ぐ。範囲の外のrun・リンク・フィールドは変えない。
    /// 置き換える文字の改行は段落の区切りになる。フィールドと数式の途中を含む範囲はthrowする。
    public mutating func replaceText(in range: Range<TextPosition>, with replacement: String) throws {
        try validate(range)
        let first = range.lowerBound.paragraph, last = range.upperBound.paragraph
        var head = paragraphs[first], tail = paragraphs[last]
        let start = try head.byteOffset(range.lowerBound.offset), end = try tail.byteOffset(range.upperBound.offset)
        let from = try head.split(at: start), to = try tail.split(at: end)
        // 挿入では直前のrun、置換では範囲の最初のrunの書式を使う。
        let isInsertion = range.isEmpty
        let source = isInsertion ? (from > 0 ? head.runs[from - 1] : head.runs.first) : head.runs[from...].first ?? head.runs.last
        var template = TextRun("", style: source?.style ?? head.endTextStyle, link: source?.link)
        if case .equation = source?.content { template.style = head.endTextStyle }
        var before = Array(head.runs[..<from]), after = Array(tail.runs[to...])
        // 同じrunの中の編集は、runを分けたままにしない。
        func joined(_ a: TextRun, _ b: TextRun) -> TextRun? {
            guard case .text(let x) = a.content, case .text(let y) = b.content, a.style == b.style, a.link == b.link else { return nil }
            var run = a; run.content = .text(x + y); return run
        }
        let splitsHead = start > 0 && paragraphs[first].runs.count != head.runs.count, splitsTail = to > 0 && paragraphs[last].runs.count != tail.runs.count
        var lines = replacement.components(separatedBy: "\n").map { text -> [TextRun] in
            guard !text.isEmpty else { return [] }; var run = template; run.content = .text(text); return [run]
        }
        if splitsHead || isInsertion, let previous = before.last, let next = lines[0].first, let run = joined(previous, next) { before.removeLast(); lines[0] = [run] }
        if splitsTail || (isInsertion && from == 0), let next = after.first {
            if let previous = lines[lines.count - 1].last, let run = joined(previous, next) { after.removeFirst(); lines[lines.count - 1][lines[lines.count - 1].count - 1] = run }
            else if lines.count == 1, lines[0].isEmpty, let previous = before.last, let run = joined(previous, next) { after.removeFirst(); before[before.count - 1] = run }
        }
        var result = lines.map { runs -> Paragraph in var p = head; p.runs = runs; return p }
        result[0].runs = before + result[0].runs
        result[result.count - 1].runs += after
        result[result.count - 1].endTextStyle = tail.endTextStyle
        // すべて消した段落にも、入力していた文字の書式を残す。
        for i in result.indices where result[i].runs.isEmpty && !(paragraphs[first].runs.isEmpty) { var run = template; run.content = .text(""); result[i].runs = [run] }
        paragraphs.replaceSubrange(first...last, with: result)
    }
    /// 件数を返す。フィールドや数式の一部だけに一致した箇所は変えず、件数に含めない。
    @discardableResult public mutating func replaceText(_ target: String, with replacement: String) -> Int {
        var count = 0
        for range in ranges(of: target).reversed() where (try? replaceText(in: range, with: replacement)) != nil { count += 1 }
        return count
    }
    /// 必要な位置でrunを分け、範囲の文字だけ書式を変える。数式の書式は変えない。
    public mutating func setStyle(in range: Range<TextPosition>, _ body: (inout TextStyle) throws -> Void) throws {
        try validate(range)
        guard !range.isEmpty else { return }
        var result = paragraphs
        for number in range.lowerBound.paragraph...range.upperBound.paragraph {
            let end = number == range.upperBound.paragraph ? try paragraphs[number].byteOffset(range.upperBound.offset) : paragraphs[number].plainText.utf8.count
            let start = number == range.lowerBound.paragraph ? try paragraphs[number].byteOffset(range.lowerBound.offset) : 0
            guard start < end else { continue }
            let from = try result[number].split(at: start), to = try result[number].split(at: end)
            for i in from..<to where result[number].runs[i].equation == nil && !result[number].runs[i].text.isEmpty { try body(&result[number].runs[i].style) }
        }
        paragraphs = result
    }
    /// UTF-16の位置を文字の位置へ直す。文字の途中ならthrowする。
    public func position(paragraph number: Int, utf16Offset: Int) throws -> TextPosition {
        let text = try paragraph(number).plainText
        var at = 0, offset = 0
        for character in text where at < utf16Offset { at += character.utf16.count; offset += 1 }
        guard at >= utf16Offset, utf16Offset >= 0 else { throw SlideError.invalidModel(detail: "UTF-16の位置が範囲外です") }
        guard at == utf16Offset else { throw SlideError.invalidModel(detail: "UTF-16の位置が文字の途中です") }
        return .init(paragraph: number, offset: offset)
    }
    /// 段落の先頭から数えた、UTF-16での位置。
    public func utf16Offset(of position: TextPosition) throws -> Int {
        let text = try paragraph(position.paragraph).plainText
        guard position.offset >= 0, let index = text.index(text.startIndex, offsetBy: position.offset, limitedBy: text.endIndex) else { throw SlideError.invalidModel(detail: "文字の位置が範囲外です") }
        return text.utf16.distance(from: text.startIndex, to: index)
    }
}

extension TextBody {
    /// 段落の終わりを1文字と数えた、UTF-16での位置。
    package func utf16Range(of range: Range<TextPosition>) throws -> Range<Int> {
        guard !paragraphs.contains(where: { $0.runs.contains { $0.field != nil || $0.equation != nil } }) else { throw SlideError.unsafeEdit(detail: "フィールドか数式のある文字の範囲は指定できません") }
        func offset(_ position: TextPosition) throws -> Int {
            guard paragraphs.indices.contains(position.paragraph) else { throw SlideError.invalidModel(detail: "文字の位置が範囲外です") }
            let text = paragraphs[position.paragraph].plainText
            guard position.offset >= 0, let index = text.index(text.startIndex, offsetBy: position.offset, limitedBy: text.endIndex) else { throw SlideError.invalidModel(detail: "文字の位置が範囲外です") }
            return paragraphs[..<position.paragraph].reduce(0) { $0 + $1.plainText.utf16.count + 1 } + text.utf16.distance(from: text.startIndex, to: index)
        }
        let start = try offset(range.lowerBound), end = try offset(range.upperBound)
        guard start < end else { throw SlideError.invalidModel(detail: "文字の範囲が空です") }
        return start..<end
    }
    /// UTF-16での位置を、段落と文字の番号に直す。文字の途中や範囲外ではnil。
    package func textRange(utf16 range: Range<Int>) -> Range<TextPosition>? {
        guard !range.isEmpty, !paragraphs.contains(where: { $0.runs.contains { $0.field != nil || $0.equation != nil } }) else { return nil }
        func position(_ offset: Int) -> TextPosition? {
            var rest = offset
            for (index, paragraph) in paragraphs.enumerated() {
                let text = paragraph.plainText, count = text.utf16.count
                if rest <= count {
                    guard rest >= 0, let end = text.utf16.index(text.startIndex, offsetBy: rest).samePosition(in: text) else { return nil }
                    return .init(paragraph: index, offset: text.distance(from: text.startIndex, to: end))
                }
                rest -= count + 1
            }
            return nil
        }
        guard let start = position(range.lowerBound), let end = position(range.upperBound), start < end else { return nil }
        return start..<end
    }
}
