import Foundation
import SlideCore

/// PPTXから別の形式へ書くときに、テーマの書式参照を値にする。
enum PPTXAppearance {
    static func collect(_ presentation: Presentation) throws -> SourceAppearance {
        var result = SourceAppearance()
        let reader = try presentation.sourcePartReader(collectsDetails: true)
        var masters: [String: PPTXReader.SlideMasterPart] = [:], layouts: [String: PPTXReader.SlideLayoutPart] = [:], formats: [[String?]: PPTXReader.ThemeFormat] = [:]
        func master(_ path: String?) throws -> PPTXReader.SlideMasterPart? {
            guard let path else { return nil }
            if let known = masters[path] { return known }
            let value = try reader.master(at: path); masters[path] = value; return value
        }
        func layout(_ path: String?) throws -> PPTXReader.SlideLayoutPart? {
            guard let path else { return nil }
            if let known = layouts[path] { return known }
            let value = try reader.layout(at: path); layouts[path] = value; return value
        }
        func format(_ master: PPTXReader.SlideMasterPart?, _ overrides: [String?]) throws -> PPTXReader.ThemeFormat {
            let key = [master?.path] + overrides
            if let known = formats[key] { return known }
            let value = try reader.themeFormat(master: master, overrides: overrides); formats[key] = value; return value
        }
        func collect(_ elements: [PPTXReader.Element], _ format: PPTXReader.ThemeFormat, into id: String) throws {
            for element in elements {
                try OperationCancellation.check()
                let value = try implied(element, format, reader)
                result.elements[id, default: [:]][element.id] = value
                // 幅だけを持つ線の色は、テーマの参照から決まる。参照もなければ線を描かない。
                if element.stroke != nil, element.placeholder == nil, let line = element.sourceProperties?.children.first(where: { $0.name == "spPr" })?.children.first(where: { $0.name == "ln" }),
                   !line.children.contains(where: { ["noFill", "solidFill", "gradFill", "pattFill"].contains($0.name) }) { result.strokeFills[id, default: [:]][element.id] = value?.stroke?.fill ?? Fill.none }
                if let chart = element.chart, chart.title == nil, chart.groups.count == 1, chart.groups[0].series.count == 1, let series = chart.groups[0].series.first, let name = series.title ?? series.titleData?.points.first?.text,
                   let root = chart.properties?.children.first(where: { $0.name == "chart" }), !root.children.contains(where: { $0.name == "title" || $0.name == "autoTitleDeleted" && $0.attributes["val"] != "0" && $0.attributes["val"] != "false" }) {
                    result.chartTitles[id, default: [:]][element.id] = name
                }
                try collect(element.children, format, into: id)
            }
        }
        func background(_ reference: NativeDetails.StyleReference?, _ format: PPTXReader.ThemeFormat, _ id: String) throws {
            guard let reference else { return }
            do { if let fill = try reader.conversion.fill(format.fill(reference)) { result.backgrounds[id] = fill } }
            catch let error as PPTXReader.ThemeFormat.Unresolved { result.losses.append(.init(code: .uninterpretedFormatting, part: id, element: "bgRef", message: error.description, feature: "STY-006")) }
        }
        for model in presentation.masters where presentation.hasSourcePart(model.id) {
            let value = try master(model.id), base = try format(value, [])
            result.colorMaps[model.id] = value?.colorMap
            try collect(value?.elements ?? [], base, into: model.id); try background(value?.backgroundReference, base, model.id)
            for model in model.layouts where presentation.hasSourcePart(model.id) {
                let value = try layout(model.id), base = try format(master(value?.masterPath), [value?.themeOverridePath])
                try collect(value?.elements ?? [], base, into: model.id); try background(value?.backgroundReference, base, model.id)
            }
        }
        for slide in presentation.slides {
            guard let path = presentation.slideClones[slide.id]?.slidePath ?? presentation.storage?.slidePaths[slide.id] else { continue }
            let native = try reader.readSlide(id: slide.id, path: path), layout = try layout(native.layoutPath), master = try master(layout?.masterPath)
            let base = try format(master, [layout?.themeOverridePath, native.themeOverridePath])
            if let map = native.colorMapOverride ?? (native.usesMasterColorMapping == true ? nil : layout?.colorMapOverride) { result.colorMaps[slide.id] = map }
            try collect(native.elements, base, into: slide.id); try background(native.backgroundReference, base, slide.id)
        }
        result.losses += losses(presentation)
        if let path = presentation.storage?.mainPart {
            // スライドの並びに付く情報は、モデルに含めていない。
            let root = try reader.tree(path), sections = root.descendants("section", ns: PPTXWriter.sectionNamespace), shows = root.descendants("custShow")
            if !sections.isEmpty { result.losses.append(.init(code: .unsupportedPart, part: path, element: "sectionLst", message: "セクション", feature: "DOC-005")) }
            if !shows.isEmpty { result.losses.append(.init(code: .unsupportedPart, part: path, element: "custShowLst", message: "カスタムスライドショー", feature: "DOC-006")) }
            for relation in try reader.relationships(from: path).values where relation.type == "presProps" {
                guard let part = relation.path, let show = try reader.tree(part).child("showPr") else { continue }
                if ["1", "true"].contains(show.attr("loop")) || show.child("kiosk") != nil { result.losses.append(.init(code: .unsupportedPart, part: part, element: "showPr", message: "スライドショーの繰り返しと自動実行の設定", feature: "SHW-003")) }
                if show.child("sldRg") != nil || show.child("custShow") != nil { result.losses.append(.init(code: .unsupportedPart, part: part, element: "showPr", message: "スライドショーの範囲", feature: "SHW-004")) }
            }
        }
        return result
    }

    /// 図形の`p:style`だけから決まる値。継承や直接の指定は含めない。
    private static func implied(_ element: PPTXReader.Element, _ format: PPTXReader.ThemeFormat, _ reader: PPTXReader) throws -> SlideCore.Element? {
        guard let style = try PPTXReader.ThemeFormat.style(element) else { return nil }
        let part = format.theme?.path ?? ""
        func reference(_ name: String) -> NativeDetails.StyleReference? { reader.styleReference(style.child(name), part: part) }
        /// 範囲外の番号は、参照がないものとして扱う。
        func optional<T>(_ body: () throws -> T?) throws -> T? { do { return try body() } catch is PPTXReader.ThemeFormat.Unresolved { return nil } }
        var result = SlideCore.Element(id: element.id, content: .shape(.init(text: .init())))
        let conversion = reader.conversion
        if let value = reference("fillRef") { result.fill = try optional { try conversion.fill(format.fill(value)) } }
        if let value = reference("lnRef") { result.stroke = try optional { try format.stroke(value) } }
        if let value = reference("effectRef"), let node = try optional({ try format.matrix("effectStyleLst", value.index) }), var effects = conversion.effects(reader.effects(node, style: nil, part: part)) {
            effects.shadow.map { effects.shadow!.color = PPTXReader.ThemeFormat.recolor($0.color, value.color) }
            if effects != .none { result.effects = effects }
        }
        if let value = reference("fontRef") {
            let prefix = style.child("fontRef")?.attr("idx") == "major" ? "mj" : "mn"
            let text = TextStyle(font: .init(family: "+\(prefix)-lt", eastAsianFamily: "+\(prefix)-ea", complexScriptFamily: "+\(prefix)-cs"), color: value.color)
            var body = SlideCore.TextBody(); body.levelStyles = Array(repeating: .init(text: text), count: 9)
            result.content = .shape(.init(text: body))
        }
        return result
    }

    /// 型で表していて、変換の本体が扱う内容。
    private static let covered: Set<String> = ["ANI", "CHT", "MED", "OBJ-001", "OBJ-005", "OBJ-007", "OBJ-011", "PNT-001", "PNT-002", "STY-002", "GEO-004", "GEO-012", "SHW-001"]
    private static let coveredElements: Set<String> = ["style", "bgRef", "timing", "transition", "chart", "diagram", "video", "audio", "videoFile", "audioFile", "wavAudioFile", "media", "graphicData", "graphicFrame", "contentPart", "ph", "scene3d", "sp3d", "oleObj"]
    /// 機能番号のない警告を、指定して認められるように分ける。
    private static let features: [String: FeatureID] = ["extLst": "OBJ-009", "buFont": "TXT-011", "buClr": "TXT-011", "buSzPct": "TXT-011", "buSzPts": "TXT-011", "buBlip": "TXT-011", "buClrTx": "TXT-011", "buFontTx": "TXT-011", "buSzTx": "TXT-011",
        "rtl": "TXT-015", "eaLnBrk": "TXT-016", "latinLnBrk": "TXT-016", "hangingPunct": "TXT-016", "defTabSz": "TXT-008", "fontAlgn": "TXT-008", "marR": "TXT-008", "rot": "TXT-015", "rtlCol": "TXT-017", "anchorCtr": "TXT-014", "upright": "TXT-015",
        "spcFirstLastPara": "TXT-014", "forceAA": "TXT-014", "compatLnSpc": "TXT-014", "vertOverflow": "TXT-014", "horzOverflow": "TXT-014", "fromWordArt": "TXT-014", "prstTxWarp": "TXT-019"]
    /// 読み取り時の警告と、モデルに現れないパーツから、変換先に残らない内容を挙げる。
    private static func losses(_ presentation: Presentation) -> [SlideDiagnostic] {
        var result = presentation.readWarnings.filter { warning in
            guard warning.code == .unsupportedContent || warning.code == .uninterpretedFormatting else { return false }
            if let feature = warning.feature?.rawValue, covered.contains(feature) || covered.contains(String(feature.prefix(3))) { return false }
            return !coveredElements.contains(warning.location.sourceElement)
        }.map { warning in var value = warning; value.feature = warning.feature ?? features[warning.location.sourceElement]; return value }
        for (prefix, feature, message) in [("customXml/", "OBJ-009", "カスタムXML"), ("docProps/custom.xml", "MTA-002", "独自のプロパティ"), ("ppt/fonts/", "IMG-009", "埋め込みフォント"),
                                           ("ppt/handoutMasters/", "DOC-010", "配布資料マスター"), ("ppt/tags/", "OBJ-009", "タグ")] as [(String, FeatureID, String)] {
            if let part = presentation.packageParts.first(where: { $0.path.hasPrefix(prefix) }) { result.append(.init(code: .unsupportedPart, part: part.path, element: "part", message: message, feature: feature)) }
        }
        return result
    }
}
