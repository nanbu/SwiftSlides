import Foundation

/// 元の文書の書式の参照から決まる値。別の形式へ書くときだけ、codecに問い合わせる。
package struct SourceAppearance: Sendable {
    /// スライド・レイアウト・マスターのIDから、要素のIDごとの値を引く。モデルのnilの項目だけを埋める。
    package var elements: [String: [String: Element]] = [:]
    /// 幅だけを指定した線の塗りと、系列の名前から自動で付くグラフの題名。同じ引き方をする。
    package var strokeFills: [String: [String: Fill]] = [:]
    package var chartTitles: [String: [String: String]] = [:]
    package var backgrounds: [String: Fill] = [:]
    /// マスターまたはスライドのIDから、テーマ色の名前の読み替えを引く。
    package var colorMaps: [String: [String: String]] = [:]
    /// モデルに含めていないマスター。nilはモデルのものを使う。
    package var masters: [SlideMaster]?
    package var layoutIDs: [String: String] = [:]
    /// 変換先で使う枠。値がnilなら、枠ではない要素にする。
    package var placeholders: [String: [String: Placeholder?]] = [:]
    /// モデルには含めていない、スライドに表示される要素。
    package var additions: [String: [Element]] = [:]
    /// 読み取り時の警告のうち、別の形式へ書くと失う内容。
    package var losses: [SlideDiagnostic] = []
    package init() {}
}
/// 元のパッケージに依存しない文書。資源はすべてbytesを持つ。
package struct PortableDocument: Sendable {
    package var presentation: Presentation
    package var warnings: [SlideDiagnostic]
    /// スライド・レイアウト・マスターのIDから引く色の一覧。
    package var palettes: [String: Palette]
    package func palette(_ id: String) -> Palette { palettes[id] ?? .init(theme: presentation.theme) }
}

extension Presentation {
    /// 別の形式へ書けるように、元のパッケージへの参照をほどく。失う内容はwarningsに入れる。
    package func portable(for format: PresentationFormat) throws -> PortableDocument {
        try OperationCancellation.check()
        let source = try storage == nil && slideClones.isEmpty ? .init() : detailSource?.appearance(self) ?? .init()
        var builder = PortableBuilder(presentation: self, format: format, source: source)
        return try builder.build()
    }
}

private struct PortableBuilder {
    let presentation: Presentation
    let format: PresentationFormat
    let source: SourceAppearance
    let warnings = WarningCollector(stage: .write)
    var assets: [String: Asset] = [:]
    var container = ""
    var slideID: String?
    /// 残っている要素のID。なくなった要素への参照を消す。
    var dropped: Set<String> = []
    /// 元のパーツの場所から、変換先のスライドのIDを引く。
    var slideIDs: [String: String] = [:]

    init(presentation: Presentation, format: PresentationFormat, source: SourceAppearance) { self.presentation = presentation; self.format = format; self.source = source }
    /// レイアウトを読める形式か。Keynoteと旧形式では、文字の枠の形や位置を読めないことがある。
    private var hasLayouts: Bool { presentation.sourceFormat.map { $0.isPowerPoint || $0 == .odp } ?? true }
    private func lose(_ feature: FeatureID, _ message: String, element: String = "", substituted: Bool = false) {
        warnings.add(substituted ? .substitutedContent : .droppedContent, part: "", element: element, message: message, feature: feature, slideID: slideID, elementID: element.isEmpty ? nil : element)
    }

    mutating func build() throws -> PortableDocument {
        var result = Presentation(size: presentation.size, metadata: presentation.metadata)
        result.firstSlideNumber = presentation.firstSlideNumber
        if let macro = presentation.macroProject {
            if format == .pptm { result.macroProject = try asset(macro) } else { lose("SEC-005", "マクロは変換先に含まれません") }
        }
        if presentation.signatureStatus != .unsigned { lose("SEC-006", "電子署名は変換先に含まれません") }
        if format.isPowerPoint { result.sections = presentation.sections; result.printSettings = presentation.printSettings } else {
            if !presentation.sections.isEmpty { lose("DOC-005", "セクションは変換先に含まれません") }
            if let print = presentation.printSettings, print != .init() { lose("SHW-007", "印刷の設定は変換先に含まれません") }
        }
        result.showSettings = presentation.showSettings
        if case .customShow = result.showSettings?.range { result.showSettings?.range = .all; lose("SHW-004", "発表に使うスライドの範囲は変換先に含まれません") }
        let retained = Set(presentation.slides.map(\.id))
        for slide in presentation.slides { if let path = presentation.storage?.slidePaths[slide.id] { slideIDs[path] = slide.id } }
        for warning in source.losses where warning.location.slideID.map(retained.contains) ?? true {
            warnings.add(.droppedContent, part: warning.location.part, element: warning.location.sourceElement, message: "元の文書の内容が変換先に含まれません: \(warning.message)", feature: warning.feature ?? "OBJ-011", slideID: warning.location.slideID, elementID: warning.location.elementID)
        }
        var masters = source.masters ?? presentation.masters
        for m in masters.indices {
            let id = masters[m].id
            (container, slideID) = (id, nil)
            masters[m].elements = try elements(masters[m].elements)
            masters[m].titleStyles = try levels(masters[m].titleStyles, element: ""); masters[m].bodyStyles = try levels(masters[m].bodyStyles, element: ""); masters[m].otherStyles = try levels(masters[m].otherStyles, element: "")
            masters[m].background = try fill(masters[m].background ?? source.backgrounds[id])
            for l in masters[m].layouts.indices {
                container = masters[m].layouts[l].id
                masters[m].layouts[l].elements = try elements(masters[m].layouts[l].elements)
                masters[m].layouts[l].background = try fill(masters[m].layouts[l].background ?? source.backgrounds[container])
            }
        }
        if !masters.isEmpty { result.masters = masters }
        let layouts = Set(result.masters.flatMap(\.layouts).map(\.id)), titleOnly = result.masters.flatMap(\.layouts).first { $0.kind == .titleOnly }?.id
        for original in presentation.slides {
            try OperationCancellation.check()
            var slide = original
            container = slide.id; slideID = slide.id; dropped = []
            slide.layoutID = [slide.layoutID, source.layoutIDs[slide.id]].compactMap { $0 }.first { layouts.contains($0) }
            slide.background = try fill(slide.background ?? source.backgrounds[slide.id])
            slide.elements = try elements(slide.elements + (source.additions[slide.id] ?? []))
            slide.notes = try slide.notes.map { try text($0, element: "") }
            if !hasLayouts {
                placeUnpositioned(&slide.elements)
                // 題名の枠は一つだけ使い、題名だけのレイアウトに結び付ける。
                let titles = slide.elements.indices.filter { slide.elements[$0].placeholder != nil }
                for i in titles where i != titles[0] || titleOnly == nil {
                    slide.elements[i].placeholder = nil
                    if case .shape(var shape) = slide.elements[i].content, shape.geometry == .inherited { shape.geometry = .rectangle; slide.elements[i].content = .shape(shape) }
                }
                if !titles.isEmpty { slide.layoutID = titleOnly }
            }
            if var transition = slide.transition {
                if transition.effect.isAuthorable { transition.sound = try transition.sound.map { try asset($0) }; slide.transition = transition }
                else if transition.effect.name == "none" { transition.effect = .cut; slide.transition = transition }
                else { slide.transition = nil; lose("ANI-001", "画面切り替え\(transition.effect.name)は変換できません") }
            }
            var removed = false, kept = false
            slide.animations.removeAll { animation in
                // 音声と動画の始まる位置は、再生設定と一緒に書く。
                if animation.isMediaStart, format.isPowerPoint {
                    if removed, !kept, case .element(let id) = animation.target { lose("MED-004", "直前の動きを変換できないため、スライドを開くと再生が始まります", element: id, substituted: true) }
                    return false
                }
                if case .unmodeled(let name) = animation.effect { lose("ANI-005", "型で表せない動き\(name)は変換できません"); removed = true; return true }
                kept = true; return false
            }
            detach(&slide)
            result.slides.append(slide)
        }
        var palettes: [String: Palette] = [:]
        for master in result.masters {
            let palette = Palette(theme: master.theme, map: source.colorMaps[master.id] ?? [:])
            palettes[master.id] = palette
            for layout in master.layouts { palettes[layout.id] = palette }
        }
        for slide in result.slides {
            var palette = result.inheritance(of: slide).master.flatMap { palettes[$0.id] } ?? .init(theme: result.theme)
            if let map = source.colorMaps[slide.id] { palette.map.merge(map) { _, new in new } }
            palettes[slide.id] = palette
        }
        return .init(presentation: result, warnings: warnings.result, palettes: palettes)
    }

    /// 位置を読めない旧形式の要素を、読んだ順に上から並べる。
    private func placeUnpositioned(_ elements: inout [Element]) {
        let indices = elements.indices.filter { elements[$0].frame == nil && elements[$0].placeholder == nil }
        guard !indices.isEmpty else { return }
        let size = presentation.size, margin = size.width * 0.05, width = size.width - margin * 2
        // 文字の幅は測らず、18ポイントの全角文字として行数を見積もる。
        let lines = indices.map { i in (elements[i].text?.paragraphs ?? [.init()]).reduce(0.0) { $0 + max(1, (Double($1.plainText.count) * 18 / width).rounded(.up)) } }
        let line = min(28, (size.height - margin * 2) / lines.reduce(0, +)); var y = margin
        for (i, count) in zip(indices, lines) {
            elements[i].frame = Rect(x: margin, y: y, width: width, height: count * line); y += count * line
        }
        lose("GEO-001", "元の形式で位置を読めないため、\(indices.count)個の要素を上から並べます", substituted: true)
    }
    /// 変換先に残らない要素を指す参照を外す。
    private func detach(_ slide: inout Slide) {
        guard !dropped.isEmpty else { return }
        func isMissing(_ end: Connector.End) -> Bool { switch end { case .point: false; case .edge(_, let id), .site(_, let id): dropped.contains(id) } }
        func visit(_ element: inout Element) {
            switch element.content {
            case .group(var group): for i in group.children.indices { visit(&group.children[i]) }; element.content = .group(group)
            case .connector(var connector):
                guard let frame = element.frame, isMissing(connector.start) || isMissing(connector.end) else { return }
                if isMissing(connector.start) { connector.start = .point(element.placed(.init(x: 0, y: 0), in: frame)) }
                if isMissing(connector.end) { connector.end = .point(element.placed(.init(x: 1, y: 1), in: frame)) }
                element.content = .connector(connector); lose("GEO-005", "接続先が変換先に残らないため、線の位置だけを残します", element: element.id, substituted: true)
            default: break
            }
        }
        for i in slide.elements.indices { visit(&slide.elements[i]) }
        slide.animations.removeAll { animation in
            let id: String
            switch animation.target { case .element(let target), .paragraphs(_, let target), .chart(_, let target): id = target }
            var isTriggered = false; if case .onClickOf(let trigger) = animation.start { isTriggered = dropped.contains(trigger) }
            guard dropped.contains(id) || isTriggered else { return false }
            lose("ANI-005", "変換先に残らない要素の動きは変換できません", element: id); return true
        }
        for i in slide.comments.indices {
            switch slide.comments[i].anchor {
            case .slide: break
            case .element(let id), .text(_, let id): if dropped.contains(id) { slide.comments[i].anchor = .slide; lose("REV-001", "変換先に残らない要素へのコメントを、スライドへのコメントにします", element: id, substituted: true) }
            }
        }
    }

    // MARK: 資源

    private mutating func asset(_ value: Asset) throws -> Asset {
        guard let path = value.partPath else { return value }
        if let known = assets[path] { return known }
        let result = Asset(data: try presentation.data(for: value), contentType: value.contentType)
        assets[path] = result; return result
    }
    /// 変換先でも扱える画像。形式が分からなければnil。
    private mutating func image(_ value: Image) throws -> Image? {
        var main = try asset(value.asset)
        if value.asset.partPath != nil, main.contentType != "image/svg+xml" {
            guard let data = try main.suppliedData(), let format = ImageFormat.detect(data) else { return nil }
            main = .init(data: data, contentType: format.contentType)
        }
        return .init(asset: main, pixels: value.pixelWidth.flatMap { w in value.pixelHeight.map { (w, $0) } }, crop: value.crop, mask: value.mask, adjustments: value.adjustments, vector: try value.vector.map { try asset($0) })
    }
    private mutating func fill(_ value: Fill?) throws -> Fill? {
        guard case .image(var fill) = value else { return value }
        guard let image = try image(fill.image) else { lose("PNT-006", "塗りの画像の形式を変換できません"); return Fill.none }
        fill.image = image; return .image(fill)
    }
    private mutating func stroke(_ value: Stroke?) throws -> Stroke? {
        guard var value else { return nil }
        value.fill = try fill(value.fill) ?? .none; return value
    }
    private func effects(_ value: Effects?, element: String) -> Effects? {
        guard var value, value.hasUnmodeledEffects else { return value }
        value.hasUnmodeledEffects = false; lose("PNT-011", "型で表せない効果は変換できません", element: element)
        return value
    }

    /// 読み取った文書では、リンク先のスライドを元の場所で表すことがある。
    private func link(_ value: Link?, element: String) -> Link? {
        guard case .slide(let target)? = value, !presentation.slides.contains(where: { $0.id == target }) else { return value }
        if let slideID, presentation.slideClones[slideID]?.slidePath == target { return .slide(slideID) }
        if let id = slideIDs[target] { return .slide(id) }
        lose("SHW-001", "変換先に残らないスライドへのリンクを外します", element: element); return nil
    }

    // MARK: 文字

    private mutating func style(_ value: TextStyle, element: String) throws -> TextStyle {
        var result = value
        result.fill = try fill(value.fill); result.outline = try stroke(value.outline); result.effects = effects(value.effects, element: element)
        return result
    }
    private mutating func bullet(_ value: Bullet?, element: String) throws -> Bullet? {
        guard case .image(let source) = value else { return value }
        guard let image = try image(.init(asset: source)) else { lose("TXT-011", "箇条書きの記号の画像の形式を変換できないため、点にします", element: element, substituted: true); return .character("•") }
        return .image(image.asset)
    }
    private mutating func levels(_ value: [TextLevelStyle], element: String) throws -> [TextLevelStyle] {
        var result = value
        for l in result.indices { result[l].text = try style(result[l].text, element: element); result[l].paragraph.bullet = try bullet(result[l].paragraph.bullet, element: element) }
        return result
    }
    private mutating func text(_ value: TextBody, element: String) throws -> TextBody {
        var result = value
        for p in result.paragraphs.indices {
            result.paragraphs[p].style.bullet = try bullet(result.paragraphs[p].style.bullet, element: element)
            result.paragraphs[p].defaultTextStyle = try style(result.paragraphs[p].defaultTextStyle, element: element)
            result.paragraphs[p].endTextStyle = try style(result.paragraphs[p].endTextStyle, element: element)
            for r in result.paragraphs[p].runs.indices {
                result.paragraphs[p].runs[r].link = link(result.paragraphs[p].runs[r].link, element: element)
                result.paragraphs[p].runs[r].style = try style(result.paragraphs[p].runs[r].style, element: element)
                if let equation = result.paragraphs[p].runs[r].equation, let expression = equation.expression { result.paragraphs[p].runs[r].content = .equation(.init(expression, display: equation.display)) }
                else if let equation = result.paragraphs[p].runs[r].equation {
                    result.paragraphs[p].runs[r].content = .text(equation.lexicalText)
                    lose("OBJ-005", "構造を解釈できない数式を、文字にします", element: element, substituted: true)
                }
            }
        }
        result.levelStyles = try levels(result.levelStyles, element: element)
        return result
    }

    // MARK: 要素

    private mutating func elements(_ values: [Element]) throws -> [Element] {
        var result: [Element] = []
        for value in values { if let element = try element(value) { result.append(element) } else { dropped.insert(value.id) } }
        return result
    }
    private func path(_ value: ShapePath, id: String) -> ShapeGeometry {
        guard value.hasUnmodeledContent else { return .init(value) }
        if let native = slideID.flatMap({ try? presentation.nativeDetails(ofElement: id, onSlide: $0) }), let path = native.evaluatedPath { return .init(path) }
        lose("GEO-004", "式を含む独自の図形を評価できないため、長方形にします", element: id, substituted: true)
        return .rectangle
    }
    private func geometry(_ value: ShapeGeometry, id: String) -> ShapeGeometry { if case .path(let path) = value.kind { self.path(path, id: id) } else { value } }

    private mutating func element(_ original: Element) throws -> Element? {
        try OperationCancellation.check()
        var element = original
        if let resolved = source.elements[container]?[original.id] { element = element.filling(from: resolved) }
        if element.placeholder != nil, let placeholder = source.placeholders[container]?[original.id] {
            element.placeholder = placeholder
            // 枠でなくなった図形は、形を自分で持つ。
            if placeholder == nil, case .shape(var shape) = element.content, shape.geometry == .inherited { shape.geometry = .rectangle; shape.isTextBox = true; element.content = .shape(shape) }
        }
        // Keynoteの枠の種類は番号で読む。題名だけを枠にし、残りは普通の図形にする。
        if let kind = element.placeholder?.kind.rawValue, Int(kind) != nil { element.placeholder = kind == "2" ? .init(.title) : nil }
        if element.placeholder == nil, case .shape(var shape) = element.content, shape.geometry == .inherited, !hasLayouts { shape.geometry = .rectangle; element.content = .shape(shape) }
        // 読み取りでは、塗りのない線を文字の色で返す。
        if let fill = source.strokeFills[container]?[original.id], element.stroke?.fill == .solid(.theme(.text1)) { element.stroke!.fill = fill }
        let id = element.id
        element.link = link(element.link, element: id)
        element.fill = try fill(element.fill); element.stroke = try stroke(element.stroke); element.effects = effects(element.effects, element: id)
        switch element.content {
        case .shape, .connector, .image, .opaque: break
        default:
            // 図形と画像のほかは、塗りや線を持てない。
            if element.fill ?? Fill.none != Fill.none || element.stroke ?? Stroke.none != Stroke.none || element.effects ?? Effects.none != Effects.none { lose("PNT-007", "表・グラフ・メディアの枠の塗り・線・効果は変換できません", element: id) }
            element.fill = nil; element.stroke = nil; element.effects = nil
        }
        switch element.content {
        case .shape(var shape):
            shape.geometry = geometry(shape.geometry, id: id); shape.text = try shape.text.map { try text($0, element: id) }
            element.content = .shape(shape)
        case .connector(var connector):
            connector.geometry = geometry(connector.geometry, id: id)
            element.content = .connector(connector)
        case .image(var value):
            value.mask = geometry(value.mask, id: id); 
            guard let image = try image(value) else { lose("IMG-006", "この形式の画像は変換できません", element: id); return nil }
            element.content = .image(image)
        case .table(var table):
            for r in table.rows.indices { for c in table.rows[r].indices {
                var cell = table.rows[r][c]
                cell.text = try text(cell.text, element: id); cell.fill = try fill(cell.fill)
                var borders = cell.borders
                borders.top = try stroke(borders.top); borders.left = try stroke(borders.left); borders.bottom = try stroke(borders.bottom); borders.right = try stroke(borders.right)
                borders.diagonalDown = try stroke(borders.diagonalDown); borders.diagonalUp = try stroke(borders.diagonalUp); cell.borders = borders
                if format.isPowerPoint {
                    if cell.formula != nil { cell.formula = nil; lose("TBL-010", "表の式は変換先に含まれません。表示中の文字を残します", element: id) }
                    if let value = cell.value { cell.value = nil; if value.type != "string" { lose("TBL-009", "表の値の型は変換先に含まれません。表示中の文字を残します", element: id) } }
                }
                table.rows[r][c] = cell
            } }
            // 表スタイルの名前は形式ごとに違う。
            if let style = table.style, !style.rawValue.hasPrefix("{") { table.style = nil }
            element.content = .table(table)
        case .chart(var chart):
            if let (kind, grouping, isFlattened) = chart.kind.keynoteEquivalent {
                chart.kind = kind; chart.grouping = grouping; if grouping != .clustered, [.column, .bar].contains(kind) { chart.columnOverlap = 1 }
                if isFlattened { lose("CHT-003", "立体のチャートを平面のチャートにします", element: id, substituted: true) }
            }
            guard chart.kind.isAuthorable, chart.series.allSatisfy({ $0.kind?.isAuthorable ?? true }) else { lose("CHT-003", "この種類のチャートは変換できません: \(chart.kind.rawValue)", element: id); return nil }
            if chart.isLinkedToExternalWorkbook {
                do { try chart.embedData() } catch { lose("CHT-005", "外部ブックを参照する、値のないチャートは変換できません", element: id); return nil }
                lose("CHT-005", "外部ブックへの参照を切り、読み取った値を残します", element: id, substituted: true)
            }
            for s in chart.series.indices { chart.series[s].fill = try fill(chart.series[s].fill) }
            chart.plotFill = try fill(chart.plotFill)
            if chart.title == nil, let title = source.chartTitles[container]?[id], chart.series.count == 1, chart.series[0].name == title { chart.title = title }
            element.content = .chart(chart)
        case .diagram(let diagram):
            guard let group = try self.group(diagram, of: element) else { return nil }
            element = group
        case .media(let media):
            var value = media.kind == .video ? Media(video: try asset(media.asset), playback: media.playback) : Media(audio: try asset(media.asset), playback: media.playback)
            value.poster = try media.poster.flatMap { try image($0) }
            if media.kind == .video, value.playback.slideCount > 1, format.isPowerPoint { value.playback.slideCount = 1; lose("MED-003", "動画を次のスライドへ続ける指定は残りません", element: id) }
            element.content = .media(value)
        case .model3D(let model):
            guard let poster = try image(model.poster) else { lose("OBJ-007", "3Dモデルの代わりの画像の形式を変換できません", element: id); return nil }
            element.content = .model3D(.init(try asset(model.asset), poster: poster, rotation: model.rotation))
        case .group(var group):
            group.children = try elements(group.children); element.content = .group(group)
        case .opaque(let content):
            lose("OBJ-011", "解釈できない内容は変換できません: \(content.kind)", element: id); return nil
        }
        return element
    }
    /// 図解を、保存された表示用の図形か、箇条書きに置き換える。
    private mutating func group(_ diagram: Diagram, of element: Element) throws -> Element? {
        lose("OBJ-001", "図解を通常の図形に置き換えます", element: element.id, substituted: true)
        let native = try slideID.flatMap { try presentation.nativeDetails(ofElement: element.id, onSlide: $0)?.diagram }
        var result = element
        if let native, !native.elements.isEmpty, let frame = element.frame {
            var conversion = ModelConversion { [presentation] path in presentation.packageParts.first { $0.path == path }?.contentType }
            let drawn = try conversion.elements(native.elements).map { child in var child = child; child.id = "\(element.id)-\(child.id)"; return child }
            result.content = .group(.init(children: try elements(drawn), childFrame: .init(x: 0, y: 0, width: native.drawingChildFrame?.width ?? frame.width, height: native.drawingChildFrame?.height ?? frame.height)))
            result.placeholder = nil; return result
        }
        func list(_ nodes: [Diagram.Node], _ level: Int) -> [Paragraph] {
            nodes.flatMap { node in node.text.paragraphs.map { var p = $0; p.style.level = min(level, 8); return p } + list(node.children, level + 1) }
        }
        result.content = .shape(.init(.rectangle, text: .init(paragraphs: list(diagram.nodes, 0)), isTextBox: true)); result.placeholder = nil
        return result
    }
}

extension Chart.Kind {
    /// Keynoteのグラフの番号（TSCH.ChartType）に当たる種類。系列ごとの種類や点の組が要るものはnil。
    fileprivate var keynoteEquivalent: (kind: Self, grouping: Chart.Grouping, isFlattened: Bool)? {
        guard rawValue.hasPrefix("keynote:"), let number = Int(rawValue.dropFirst(8)) else { return nil }
        let isFlattened = (12...19).contains(number) || number == 26
        switch isFlattened ? (number == 26 ? 25 : number - 11) : number {
        case 1: return (.column, .clustered, isFlattened)
        case 2: return (.bar, .clustered, isFlattened)
        case 3: return (.line, .clustered, isFlattened)
        case 4: return (.area, .clustered, isFlattened)
        case 5: return (.pie, .clustered, isFlattened)
        case 6: return (.column, .stacked, isFlattened)
        case 7: return (.bar, .stacked, isFlattened)
        case 8: return (.area, .stacked, isFlattened)
        case 25: return (.doughnut, .clustered, isFlattened)
        case 27: return (.radar, .clustered, isFlattened)
        default: return nil
        }
    }
}
extension NativeDetails.Element {
    /// 式を含む図形を、数値だけのパスへ評価する。塗りや線を分けた複数のパスは一つにまとめられないためnil。
    package var evaluatedPath: ShapePath? {
        if let enhancedGeometry { return enhancedGeometry.evaluatedPath }
        guard let geometry = customGeometry, geometry.paths.count == 1 else { return nil }
        // 式の座標はEMU。パス固有の寸法があれば、その寸法に合わせて描く。
        let size = Size(width: (frame?.width ?? 0) * 12700, height: (frame?.height ?? 0) * 12700)
        guard let path = try? GeometryEvaluator.evaluate(geometry, width: size.width, height: size.height).paths.first, path.fillMode == nil, path.stroke != false else { return nil }
        var result = ShapePath(size: .init(width: path.width ?? size.width, height: path.height ?? size.height))
        func point(_ p: PathPoint) -> Point { .init(x: p.x, y: p.y) }
        for command in path.commands {
            switch command {
            case .move(let p): result.move(to: point(p))
            case .line(let p): result.addLine(to: point(p))
            case .quadratic(let c, let p): result.addQuadCurve(to: point(p), control: point(c))
            case .cubic(let a, let b, let p): result.addCurve(to: point(p), control1: point(a), control2: point(b))
            case .arc(let arc): result.addArc(radiusX: arc.widthRadius, radiusY: arc.heightRadius, startAngle: arc.startAngle, sweepAngle: arc.sweepAngle)
            case .close: result.close()
            }
        }
        return result
    }
}
extension EnhancedGeometry {
    /// 数値だけのパス。原点を左上に移す。評価できない命令があればnil。
    package var evaluatedPath: ShapePath? {
        guard let box = viewBox, box.width > 0, box.height > 0, let commands = try? GeometryEvaluator.evaluate(self).path, !commands.isEmpty else { return nil }
        var result = ShapePath(size: box.size), current = Point(x: 0, y: 0), start = current
        func at(_ x: Double, _ y: Double) -> Point { .init(x: x - box.x, y: y - box.y) }
        /// 中心と半径と角度で表した円弧。角度はだ円の媒介変数で、時計回りの度。
        func ellipse(_ center: Point, _ rx: Double, _ ry: Double, _ from: Double, _ sweep: Double, moves: Bool) {
            func point(_ degrees: Double) -> Point { let a = degrees * .pi / 180; return .init(x: center.x + rx * cos(a), y: center.y + ry * sin(a)) }
            if moves { result.move(to: point(from)); start = point(from) } else { result.addLine(to: point(from)) }
            let count = max(1, Int((abs(sweep) / 90 - 1e-9).rounded(.up))), step = sweep / Double(count), k = 4 / 3 * tan(step * .pi / 720)
            for i in 0..<count {
                let a = from + step * Double(i), b = a + step, p = point(a), q = point(b), ra = a * .pi / 180, rb = b * .pi / 180
                result.addCurve(to: q, control1: .init(x: p.x - k * rx * sin(ra), y: p.y + k * ry * cos(ra)), control2: .init(x: q.x + k * rx * sin(rb), y: q.y - k * ry * cos(rb)))
            }
            current = point(from + sweep)
        }
        for command in commands {
            let a = command.arguments
            func groups(_ size: Int) -> [ArraySlice<Double>]? { a.isEmpty || a.count % size != 0 ? nil : stride(from: 0, to: a.count, by: size).map { a[$0..<$0 + size] } }
            switch command.kind {
            case .move:
                guard let points = groups(2) else { return nil }
                for (i, p) in points.enumerated() { current = at(p[p.startIndex], p[p.startIndex + 1]); if i == 0 { result.move(to: current); start = current } else { result.addLine(to: current) } }
            case .line:
                guard let points = groups(2) else { return nil }
                for p in points { current = at(p[p.startIndex], p[p.startIndex + 1]); result.addLine(to: current) }
            case .cubic:
                guard let curves = groups(6) else { return nil }
                for c in curves { let s = c.startIndex; current = at(c[s + 4], c[s + 5]); result.addCurve(to: current, control1: at(c[s], c[s + 1]), control2: at(c[s + 2], c[s + 3])) }
            case .quadratic:
                guard let curves = groups(4) else { return nil }
                for c in curves { let s = c.startIndex; current = at(c[s + 2], c[s + 3]); result.addQuadCurve(to: current, control: at(c[s], c[s + 1])) }
            case .angleEllipse, .angleEllipseTo:
                guard let arcs = groups(6) else { return nil }
                for c in arcs { let s = c.startIndex; ellipse(at(c[s], c[s + 1]), c[s + 2], c[s + 3], c[s + 4], c[s + 5] - c[s + 4], moves: command.kind == .angleEllipse) }
            case .arc, .arcTo, .clockwiseArc, .clockwiseArcTo:
                guard let arcs = groups(8) else { return nil }
                for c in arcs {
                    let s = c.startIndex, p = at(c[s], c[s + 1]), q = at(c[s + 2], c[s + 3]), from = at(c[s + 4], c[s + 5]), to = at(c[s + 6], c[s + 7])
                    let center = Point(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2), rx = abs(q.x - p.x) / 2, ry = abs(q.y - p.y) / 2
                    guard rx > 0, ry > 0 else { return nil }
                    func angle(_ p: Point) -> Double { atan2((p.y - center.y) / ry, (p.x - center.x) / rx) * 180 / .pi }
                    let clockwise = command.kind == .clockwiseArc || command.kind == .clockwiseArcTo
                    var sweep = angle(to) - angle(from)
                    if clockwise { while sweep <= 0 { sweep += 360 } } else { while sweep >= 0 { sweep -= 360 } }
                    ellipse(center, rx, ry, angle(from), sweep, moves: command.kind == .arc || command.kind == .clockwiseArc)
                }
            case .ellipticalQuadrantX, .ellipticalQuadrantY:
                guard let points = groups(2) else { return nil }
                let usesHorizontal = command.kind == .ellipticalQuadrantX
                for (i, raw) in points.enumerated() {
                    let p = at(raw[raw.startIndex], raw[raw.startIndex + 1]), k = 0.5522847498, horizontal = usesHorizontal == i.isMultiple(of: 2), dx = p.x - current.x, dy = p.y - current.y
                    let a = horizontal ? Point(x: current.x + dx * k, y: current.y) : Point(x: current.x, y: current.y + dy * k)
                    let b = horizontal ? Point(x: p.x, y: p.y - dy * k) : Point(x: p.x - dx * k, y: p.y)
                    result.addCurve(to: p, control1: a, control2: b); current = p
                }
            case .close: result.close(); current = start
            case .end: break
            // 塗りと線を分ける指定は、一つのパスでは表せない。
            case .noFill, .noStroke: return nil
            }
        }
        return result
    }
}

extension Element {
    /// 自分で指定していない項目を、元の書式の参照から決まる値で埋める。
    package func filling(from other: Element) -> Element {
        var result = self
        result.fill = fill ?? other.fill; result.stroke = stroke ?? other.stroke; result.effects = effects ?? other.effects
        if frame == nil { result.frame = other.frame }
        if case .shape(var shape) = content, var text = shape.text, let base = other.text { text.fill(from: base); shape.text = text; result.content = .shape(shape) }
        if case .table(var table) = content, let base = other.table, base.rows.count == table.rows.count {
            for r in table.rows.indices where table.rows[r].count == base.rows[r].count {
                for c in table.rows[r].indices {
                    let cell = base.rows[r][c]
                    table.rows[r][c].text.fill(from: cell.text); table.rows[r][c].fill = table.rows[r][c].fill ?? cell.fill
                    table.rows[r][c].insets = table.rows[r][c].insets ?? cell.insets; table.rows[r][c].verticalAlignment = table.rows[r][c].verticalAlignment ?? cell.verticalAlignment
                    if table.rows[r][c].borders == .init() { table.rows[r][c].borders = cell.borders }
                }
            }
            result.content = .table(table)
        }
        return result
    }
}
extension TextBody {
    package mutating func fill(from other: TextBody) {
        insets = insets ?? other.insets; verticalAlignment = verticalAlignment ?? other.verticalAlignment; wrapsText = wrapsText ?? other.wrapsText; autofit = autofit ?? other.autofit
        direction = direction ?? other.direction; warp = warp ?? other.warp; columnCount = columnCount ?? other.columnCount; columnSpacing = columnSpacing ?? other.columnSpacing
        levelStyles = levelStyles.overlaying(on: other.levelStyles)
    }
}
extension [TextLevelStyle] {
    /// 下に敷く書式へ、自分の値を重ねる。
    package func overlaying(on base: [TextLevelStyle]) -> [TextLevelStyle] {
        (0..<Swift.max(count, base.count)).map { index in
            guard indices.contains(index) else { return base[index] }
            guard base.indices.contains(index) else { return self[index] }
            return .init(paragraph: base[index].paragraph.overlaying(self[index].paragraph), text: base[index].text.overlaying(self[index].text))
        }
    }
}
