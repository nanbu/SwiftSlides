import Foundation

extension SlideMaster {
    /// 新しい文書のマスター。標準の6レイアウトを持つ。位置はスライドの寸法に対する割合で決める。
    package static func standard(theme: Theme, size: Size, name: String = "", uniqueID: String? = nil) -> SlideMaster {
        func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Rect {
            func scaled(_ value: Double, _ length: Double, _ base: Double) -> Double { (value * length / base * 100).rounded() / 100 }
            return .init(x: scaled(x, size.width, 960), y: scaled(y, size.height, 540), width: scaled(width, size.width, 960), height: scaled(height, size.height, 540))
        }
        func holder(_ id: String, _ name: String, _ placeholder: Placeholder, _ frame: Rect? = nil, geometry: ShapeGeometry = .inherited, text: TextBody = .init(paragraphs: [.init()])) -> Element {
            var element = Element(id: id, name: name, content: .shape(.init(geometry, text: text)), frame: frame)
            element.placeholder = placeholder; return element
        }
        func number(_ text: TextBody = .init()) -> TextBody { var text = text; text.paragraphs = [.init(runs: [.init(field: .init(.slideNumber, cachedText: "‹#›"))])]; return text }
        func font(_ prefix: String, _ size: Double) -> TextStyle {
            var style = TextStyle(font: .init(family: "+\(prefix)-lt", size: size, eastAsianFamily: "+\(prefix)-ea", complexScriptFamily: "+\(prefix)-cs"), color: .theme(.text1))
            style.kerningThreshold = 12; return style
        }
        func small(_ alignment: TextAlignment) -> TextBody {
            var text = TextBody(paragraphs: [.init()]); text.verticalAlignment = .center
            text.levelStyles = [.init(paragraph: .init(alignment: alignment), text: .init(font: .init(size: 12)))]; return text
        }
        /// 箇条書きの記号を外した本文。
        func plain(_ sizes: [Double], _ alignment: TextAlignment?) -> [TextLevelStyle] {
            (0..<9).map { .init(paragraph: .init(alignment: alignment, leftMargin: Double($0) * 36, indent: 0, bullet: Bullet.none), text: .init(font: .init(size: sizes[min($0, sizes.count - 1)]))) }
        }
        func footers(from id: Int) -> [Element] {
            [holder("\(id)", "Date Placeholder", .init(.date, index: 10)), holder("\(id + 1)", "Footer Placeholder", .init(.footer, index: 11)), holder("\(id + 2)", "Slide Number Placeholder", .init(.slideNumber, index: 12), text: number())]
        }
        func layout(_ id: String, _ name: String, _ kind: SlideLayout.Kind, _ elements: [Element]) -> SlideLayout { .init(id: uniqueID.map { "\($0)-\(id)" } ?? id, name: name, kind: kind, elements: elements + footers(from: elements.count + 2)) }

        var big = TextBody(paragraphs: [.init()]); big.verticalAlignment = .bottom; big.levelStyles = [.init(text: .init(font: .init(size: 60)))]
        var cover = big; cover.levelStyles[0].paragraph.alignment = .center
        var subtitle = TextBody(paragraphs: [.init()]); subtitle.levelStyles = plain([24, 20, 18, 16], .center)
        var section = TextBody(paragraphs: [.init()]); section.levelStyles = plain([24, 20, 18, 16], nil)
        var title = TextBody("Click to edit Master title style"); title.verticalAlignment = .center; title.autofit = .shrinkText()
        var body = TextBody(paragraphs: ["Click to edit Master text styles", "Second level", "Third level", "Fourth level", "Fifth level"].enumerated().map { .init($1, style: .init(level: $0)) }); body.autofit = .shrinkText()

        let heading = holder("2", "Title", .init(.title))
        return .init(id: uniqueID ?? "master", name: name, theme: theme, background: .solid(.theme(.background1)), elements: [
            holder("2", "Title Placeholder", .init(.title), rect(66, 28.75, 828, 104.37), geometry: .rectangle, text: title),
            holder("3", "Text Placeholder", .init(.body, index: 1), rect(66, 143.75, 828, 342.63), geometry: .rectangle, text: body),
            holder("4", "Date Placeholder", .init(.date, index: 2), rect(66, 500.5, 216, 28.75), geometry: .rectangle, text: small(.left)),
            holder("5", "Footer Placeholder", .init(.footer, index: 3), rect(318, 500.5, 324, 28.75), geometry: .rectangle, text: small(.center)),
            holder("6", "Slide Number Placeholder", .init(.slideNumber, index: 4), rect(678, 500.5, 216, 28.75), geometry: .rectangle, text: number(small(.right)))
        ], titleStyles: [.init(paragraph: .init(alignment: .left, lineSpacing: .percentage(0.9), spaceBefore: .points(0), bullet: Bullet.none), text: font("mj", 44))],
        bodyStyles: [28, 24, 20, 18, 18, 18, 18, 18, 18].enumerated().map { level, size in
            .init(paragraph: .init(alignment: .left, leftMargin: 18 + Double(level) * 36, indent: -18, lineSpacing: .percentage(0.9), spaceBefore: .points(level == 0 ? 10 : 5), bullet: .character("•")), text: font("mn", size))
        }, otherStyles: (0..<9).map { .init(paragraph: .init(alignment: .left, leftMargin: Double($0) * 36), text: font("mn", 18)) },
        layouts: [
            layout("title", "Title Slide", .title, [holder("2", "Title", .init(.centeredTitle), rect(120, 88.38, 720, 188), text: cover), holder("3", "Subtitle", .init(.subtitle, index: 1), rect(120, 283.63, 720, 130.37), text: subtitle)]),
            layout("titleAndContent", "Title and Content", .titleAndContent, [heading, holder("3", "Content Placeholder", .init(.object, index: 1))]),
            layout("sectionHeader", "Section Header", .sectionHeader, [holder("2", "Title", .init(.title), rect(65.38, 134.63, 828, 224.62), text: big), holder("3", "Text Placeholder", .init(.body, index: 1), rect(65.38, 361.38, 828, 118.12), text: section)]),
            layout("twoContent", "Two Content", .twoContent, [heading, holder("3", "Content Placeholder 1", .init(.object, index: 1), rect(66, 143.75, 408, 342.63)), holder("4", "Content Placeholder 2", .init(.object, index: 2), rect(486, 143.75, 408, 342.63))]),
            layout("titleOnly", "Title Only", .titleOnly, [heading]),
            layout("blank", "Blank", .blank, [])
        ])
    }
    /// 新しい文書の標準のレイアウトのID。
    package static let standardLayoutIDs: Set<String> = ["title", "titleAndContent", "sectionHeader", "twoContent", "titleOnly", "blank"]
}

extension Presentation {
    /// 標準の6レイアウトを持つマスターを末尾に加え、そのIDを返す。スライドには、そのレイアウトのIDで結び付ける。
    @discardableResult public mutating func addMaster(theme: Theme, name: String = "") -> String {
        let id = UUID().uuidString
        masters.append(.standard(theme: theme, size: size, name: name, uniqueID: id)); return id
    }
    /// マスターとそのレイアウトを取り除く。スライドが使っているマスターと、最後の一つは取り除けない。
    public mutating func removeMaster(id: String) throws {
        guard let index = masters.firstIndex(where: { $0.id == id }) else { throw SlideError.invalidModel(detail: "該当するマスターがありません") }
        guard masters.count > 1 else { throw SlideError.invalidModel(detail: "マスターは一つ以上必要です") }
        if let slide = slides.first(where: { inheritance(of: $0).master?.id == id }) { throw SlideError.unsafeEdit(detail: "スライド\(slide.id)が使うマスターは削除できません") }
        masters.remove(at: index)
    }
}
