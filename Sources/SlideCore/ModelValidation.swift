import Foundation

/// 文書全体で成り立つ条件。色・書式の値は、書くときに検査する。
package enum ModelValidation {
    package static func number(_ n: Double, nonnegative: Bool = false) throws { guard n.isFinite, abs(n) < 1e11, !nonnegative || n >= 0 else { throw SlideError.invalidModel(detail: "非有限・範囲外・負の寸法") } }
    package static func string(_ s: String) throws {
        guard s.unicodeScalars.allSatisfy({ v in v.value == 9 || v.value == 10 || v.value == 13 || v.value >= 32 && v.value != 0xFFFE && v.value != 0xFFFF }) else { throw SlideError.invalidModel(detail: "XMLに保存できない制御文字") }
    }
    package static func rect(_ r: Rect) throws { try number(r.x); try number(r.y); try number(r.width, nonnegative: true); try number(r.height, nonnegative: true) }
    package static func insets(_ i: Insets?) throws { if let i { for value in [i.top, i.left, i.bottom, i.right] { try number(value, nonnegative: true) } } }
    package static func font(_ font: Font, allowSupplemental: Bool = false) throws {
        for name in [font.family, font.eastAsianFamily, font.complexScriptFamily] { if let name { try string(name) } }
        guard allowSupplemental || font.supplementalFamilies.isEmpty else { throw SlideError.invalidModel(detail: "script別補助フォントはThemeで指定します") }
        for (script, family) in font.supplementalFamilies { guard script.count == 4 else { throw SlideError.invalidModel(detail: "scriptタグは4文字です") }; try string(script); try string(family) }
    }
    package static func style(_ s: TextStyle) throws { try font(s.font); if let language = s.language { try string(language) } }
    private static let numberings: Set<String> = ["alphaLcParenBoth","alphaUcParenBoth","alphaLcParenR","alphaUcParenR","alphaLcPeriod","alphaUcPeriod","arabicParenBoth","arabicParenR","arabicPeriod","arabicPlain","romanLcParenBoth","romanUcParenBoth","romanLcParenR","romanUcParenR","romanLcPeriod","romanUcPeriod","circleNumDbPlain","circleNumWdBlackPlain","circleNumWdWhitePlain","arabicDbPeriod","arabicDbPlain","ea1ChsPeriod","ea1ChsPlain","ea1ChtPeriod","ea1ChtPlain","ea1JpnChsDbPeriod","ea1JpnKorPlain","ea1JpnKorPeriod","arabic1Minus","arabic2Minus","hebrew2Minus","thaiAlphaPeriod","thaiAlphaParenR","thaiAlphaParenBoth","thaiNumPeriod","thaiNumParenR","thaiNumParenBoth","hindiAlphaPeriod","hindiNumPeriod","hindiNumParenR","hindiAlpha1Period"]
    package static func paragraphStyle(_ s: ParagraphStyle) throws {
        if let level = s.level, !(0...8).contains(level) { throw SlideError.invalidModel(detail: "段落レベルは0〜8です") }
        for n in [s.leftMargin, s.indent] { if let n { try number(n) } }
        for value in [s.lineSpacing, s.spaceBefore, s.spaceAfter] { switch value { case .points(let n), .percentage(let n): try number(n, nonnegative: true); case nil: break } }
        if case .character(let c) = s.bullet { guard c.count == 1 else { throw SlideError.invalidModel(detail: "箇条書きの記号は1文字です") }; try string(c) }
        if case .image(let asset) = s.bullet, asset.contentType == "image/svg+xml" { throw SlideError.invalidModel(detail: "箇条書きの記号にSVGは使えません") }
        if case .numbered(let type, let start) = s.bullet { guard numberings.contains(type), (1...32767).contains(start) else { throw SlideError.invalidModel(detail: "箇条書き番号の種類・開始値が不正です") } }
    }
    package static func levels(_ list: [TextLevelStyle]) throws { for level in list { try paragraphStyle(level.paragraph); try style(level.text) } }
    package static func text(_ t: TextBody?) throws {
        try OperationCancellation.check()
        guard let t else { return }
        try insets(t.insets); try levels(t.levelStyles)
        for value in t.warp?.adjustments.values.map(\.self) ?? [] { try number(value) }
        for p in t.paragraphs {
            try paragraphStyle(p.style); try style(p.defaultTextStyle); try style(p.endTextStyle)
            for run in p.runs {
                try string(run.text); try style(run.style)
                if let ruby = run.ruby {
                    guard case .text(let base) = run.content, !base.isEmpty, !base.contains(where: \.isNewline), !ruby.text.isEmpty, !ruby.text.contains(where: \.isNewline) else { throw SlideError.invalidModel(detail: "ふりがなは、改行のない文字列だけに付けられます") }
                    try string(ruby.text)
                }
                if let field = run.field { try string(field.kind.rawValue) }
                switch run.link { case .external(let target), .slide(let target): try string(target); guard !target.isEmpty else { throw SlideError.invalidModel(detail: "空のリンク") }; case nil: break }
            }
        }
    }
    package static func element(_ e: Element, ids: inout Set<String>, depth: Int) throws {
        try OperationCancellation.check()
        guard depth < 128, !e.id.isEmpty, ids.insert(e.id).inserted else { throw SlideError.invalidModel(detail: "要素IDの重複またはグループが深すぎます") }
        try string(e.name); if let f = e.frame { try rect(f) }; try number(e.rotation)
        if let width = e.stroke?.width { try number(width, nonnegative: true) }
        if let alternative = e.alternativeText { try string(alternative) }
        switch e.content {
        case .shape(let shape): try text(shape.text)
        case .table(let table):
            try table.validate()
            for row in table.rows { for cell in row { try text(cell.text); try insets(cell.insets) } }
        case .group(let group): try rect(group.childFrame); for child in group.children { try element(child, ids: &ids, depth: depth + 1) }
        default: break
        }
    }
    package static func presentation(_ p: Presentation) throws {
        try OperationCancellation.check()
        try number(p.size.width); try number(p.size.height); guard p.size.width > 0, p.size.height > 0 else { throw SlideError.invalidModel(detail: "スライド寸法は正です") }
        if let number = p.firstSlideNumber, !(Int(Int32.min)...Int(Int32.max)).contains(number) { throw SlideError.invalidModel(detail: "最初のスライド番号が範囲外です") }
        let info = p.metadata
        for value in [info.title, info.subject, info.creator, info.description, info.keywords, info.lastModifiedBy, info.revision, info.language, info.category, info.contentStatus, info.version, info.identifier] { if let value { try string(value) } }
        try CustomProperty.validate(info.customProperties)
        for date in [info.created, info.modified, info.lastPrinted] { if let date { _ = try DocumentDate.string(date) } }
        for master in p.masters {
            try string(master.name); try string(master.theme.name); try font(master.theme.titleFont, allowSupplemental: true); try font(master.theme.bodyFont, allowSupplemental: true)
            for list in [master.titleStyles, master.bodyStyles, master.otherStyles] { try levels(list) }
            var ids: Set<String> = []; for e in master.elements { try element(e, ids: &ids, depth: 0) }
            for layout in master.layouts {
                try string(layout.name)
                var ids: Set<String> = []; for e in layout.elements { try element(e, ids: &ids, depth: 0) }
            }
        }
        var slideIDs: Set<String> = []
        for slide in p.slides {
            guard !slide.id.isEmpty, slideIDs.insert(slide.id).inserted else { throw SlideError.invalidModel(detail: "スライドIDが重複しています") }
            try string(slide.name); try text(slide.notes)
            var ids: Set<String> = []; for e in slide.elements { try element(e, ids: &ids, depth: 0) }
            for comment in slide.comments {
                for (author, body) in [(comment.author, comment.text)] + comment.replies.map({ ($0.author, $0.text) }) { try string(author.name); try string(author.initials); try text(body) }
            }
        }
    }
}
