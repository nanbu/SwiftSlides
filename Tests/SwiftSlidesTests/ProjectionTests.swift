import Foundation
import Testing
@testable import SlideCore
import SwiftSlides

private let projectionFixtures = ["reading-models.pptx", "reading-models-strict.pptx"]
private func projection(_ name: String) throws -> Presentation { try Presentation(data: fixture(name)) }

@Test(arguments: projectionFixtures)
func unitSpacingFieldsAndSourceStyles(_ name: String) throws {
    let p = try projection(name), e = p.native.slides[0].elements[0]
    let paragraph = try #require(e.text?.paragraphs[0])
    #expect(paragraph.style.lineSpacing == .points(18))
    #expect(paragraph.style.spaceBefore == .percentage(0.5))
    #expect(paragraph.style.spaceAfter == .points(0))
    #expect(e.text?.listStyle?.levels[0]?.paragraph.lineSpacing == .percentage(1))
    #expect(e.text?.listStyle?.levels[0]?.paragraph.spaceBefore == .percentage(0))
    #expect(p.native.defaultTextStyle?.levels[0]?.paragraph.lineSpacing == .percentage(1.2))
    #expect(paragraph.runs.count == 3)
    let run = paragraph.runs[1], field = try #require(run.field)
    #expect(field.type == "slidenum" && field.cachedText == "7")
    #expect(field.paragraphStyle?.paragraph.lineSpacing == .points(20))
    #expect(run.style.font.size == 24 && run.style.bold == false)
    #expect(try p.slideNumber(for:p.slides[0].id) == 7)
    let layout = try p.nativeLayout(ofSlide: 0)
    let master = try p.nativeMaster(of: layout)
    for style in ["titleStyle", "bodyStyle", "otherStyle"] {
        #expect(master.textStyles[style]?.levels[0]?.paragraph.lineSpacing == .points(22))
        #expect(master.textStyles[style]?.levels[0]?.paragraph.spaceAfter == .percentage(1))
    }
    #expect(try p.write().data == fixture(name))
}

@Test func spacingOverlayAndFieldEvaluationAreExplicit() throws {
    let source = ParagraphStyle(lineSpacing:.points(18),spaceBefore:.percentage(0.5))
    let direct = ParagraphStyle(lineSpacing:.percentage(0),spaceBefore:.points(0))
    let combined = source.overlaying(direct)
    #expect(combined.lineSpacing == .percentage(0))
    #expect(combined.spaceBefore == .points(0))
    let context = TextFieldContext(slideNumber:9,date:Date(timeIntervalSince1970:1_728_299_434),localeIdentifier:"en_US_POSIX",timeZoneIdentifier:"UTC")
    var field = TextField(.slideNumber,cachedText:"cached")
    #expect(TextFieldEvaluator.evaluate(field,context:context).text == "9")
    let formats = ["datetime1":"10/07/2024","datetime2":"Monday, October 07, 2024","datetime3":"07 October 2024","datetime4":"October 07, 2024","datetime5":"07-Oct-24","datetime6":"October 24","datetime7":"Oct-24","datetime8":"10/07/2024 11:10 AM","datetime9":"10/07/2024 11:10:34 AM","datetime10":"11:10","datetime11":"11:10:34","datetime12":"11:10 AM","datetime13":"11:10:34 AM","datetimeFigureOut":"10/07/2024"]
    for (type,text) in formats { field.kind = .init(rawValue:type); let result = TextFieldEvaluator.evaluate(field,context:context); #expect(result.text == text); #expect(result.diagnostics.isEmpty) }
    field.kind = .init(rawValue:"datetime"); #expect(TextFieldEvaluator.evaluate(field,context:context).diagnostics.isEmpty)
    field.kind = .init(rawValue:"uaqdatetime1"); #expect(TextFieldEvaluator.evaluate(field,context:context).text == "cached")
    #expect(!TextFieldEvaluator.evaluate(field,context:context).diagnostics.isEmpty)
    field.kind = .init(rawValue:"datetime1")
    var bad = context; bad.timeZoneIdentifier = "Unknown/Nowhere"
    #expect(TextFieldEvaluator.evaluate(field,context:bad).text == "cached")
    bad = context; bad.localeIdentifier = "th_TH@calendar=buddhist"
    #expect(TextFieldEvaluator.evaluate(field,context:bad).text == "cached")
    var p = try projection(projectionFixtures[0]); p.slides[1].isHidden = true; p.slides.reverse()
    #expect(try p.slideNumber(for:p.slides[1].id) == 8)
    #expect(p.native.slides[1].elements[0].text?.paragraphs[0].runs[1].text == "7")
}

@Test func spacingAndFieldsSaveWithoutFlattening() throws {
    var s = Slide(); s.addText("field",frame:.init(x:0,y:0,width:100,height:30))
    try s.elements[0].editText { $0.paragraphs = [.init(runs:[.init("Page "),.init(field:.init(.slideNumber,cachedText:"7"),style:.init(bold:false))],style:.init(lineSpacing:.points(0),spaceBefore:.percentage(0.5),spaceAfter:.points(4)))] }
    var p = Presentation(slides:[s]); p.firstSlideNumber = 7
    let output = try p.write().data, read = try Presentation(data:output)
    #expect(try p.write().data == output)
    #expect(read.firstSlideNumber == 7)
    #expect(read.slides[0].elements[0].text == p.slides[0].elements[0].text)
    var edited = read
    try edited.slides[0].elements[0].editText { $0.paragraphs[0].runs[1].content = .field(.init(.slideNumber,cachedText:"8")) }
    let saved = try Presentation(data:edited.write().data)
    #expect(saved.slides[0].elements[0].text?.paragraphs[0].runs[1].field == .init(.slideNumber,cachedText:"8"))
    #expect(saved.native.slides[0].elements[0].text?.paragraphs[0].runs[1].field?.id == read.native.slides[0].elements[0].text?.paragraphs[0].runs[1].field?.id)
    var existing = try projection(projectionFixtures[0]); existing.firstSlideNumber = 9
    #expect(try Presentation(data:existing.write().data).firstSlideNumber == 9)
    let plan = try existing.planWrite(); existing.firstSlideNumber = 10
    #expect(throws:SlideError.stalePlan) { try existing.write(using:plan) }
}

@Test(arguments: projectionFixtures)
func colorGeometryAndOuterShadowProjection(_ name: String) throws {
    let p = try projection(name), e = p.native.slides[0].elements[0]
    guard case .solid(let color) = e.fill else { Issue.record("missing fill"); return }
    let resolved = ColorResolver.resolve(color,theme:["accent1":.rgb("336699")])
    #expect(abs(try #require(resolved.color).alpha - 0.35) < 0.000001)
    #expect(resolved.diagnostics.isEmpty)
    #expect(ColorResolver.resolve(try #require({ if case .solid(let color) = e.stroke?.fill { color } else { nil } }())).color?.alpha == 0)
    #expect(e.rotation == 90 && e.isFlippedHorizontally)
    let geometry = try #require(e.customGeometry), path = try #require(geometry.paths.first)
    #expect(e.geometry == nil && path.width == 100 && path.height == 50)
    #expect(path.fillMode == "none" && path.stroke == false && path.commands.count == 5)
    #expect(path.commands[2] == .quadratic(control:.init(x:"50",y:"25"),end:.init(x:"100",y:"50")))
    guard case .outerShadow(let shadow) = e.effects?.direct?.first else { Issue.record("missing shadow"); return }
    #expect(shadow.distance == 2 && shadow.direction == 90 && shadow.blurRadius == 1)
    #expect(shadow.scaleX == 1 && shadow.scaleY == 0.5 && shadow.rotatesWithShape == false)
    #expect(e.effects?.reference?.index == 1)
    #expect(ColorResolver.resolve(try #require(shadow.color)).color?.alpha == 0.5)
    #expect(!p.native.themes[0].effectStyles!.isEmpty)
}

@Test func colorOrderUnknownAndThemeComposition() throws {
    let alpha = ColorTransform(name:"alpha",value:"50000"), mod = ColorTransform(name:"alphaMod",value:"50000"), off = ColorTransform(name:"alphaOff",value:"20000")
    let one = Color.value(.init(base:.sRGB("123456"),transforms:[alpha,off,mod]))
    let two = Color.value(.init(base:.sRGB("123456"),transforms:[alpha,mod,off]))
    #expect(ColorResolver.resolve(one).color?.alpha != ColorResolver.resolve(two).color?.alpha)
    let themed = Color.value(.init(base:.scheme("tx1"),transforms:[mod]))
    #expect(ColorResolver.resolve(themed,theme:["dk1":one],colorMap:["tx1":"dk1"]).color?.alpha == 0.175)
    #expect(ColorResolver.resolve(.theme("phClr"),placeholder:one).color?.alpha == ColorResolver.resolve(one).color?.alpha)
    #expect(ColorResolver.resolve(.theme("cycle"),theme:["cycle":.theme("cycle")]).color == nil)
    let unknown = Color.value(.init(base:.sRGB("123456"),transforms:[.init(name:"tint",value:"50000")]))
    #expect(ColorResolver.resolve(unknown).color == nil && !ColorResolver.resolve(unknown).diagnostics.isEmpty)
    for value in ["0", "50000", "100000"] { #expect(ColorResolver.resolve(.value(.init(base:.sRGB("000000"),transforms:[.init(name:"alpha",value:value)]))).color?.alpha == Double(value)! / 100_000) }
}

@Test(arguments: projectionFixtures)
func inheritedPartsTablesChartsAndSavedDiagram(_ name: String) throws {
    let p = try projection(name), s = p.native.slides[0]
    #expect(s.showsMasterShapes == false && s.colorMapOverride?["accent1"] == "accent2")
    let layout = try p.nativeLayout(ofSlide: 0)
    #expect(layout.showsMasterShapes == false && layout.usesMasterColorMapping == true)
    #expect(layout.elements[1].table?.rows[1][2].text.plainText == "作業時間")
    #expect(layout.elements[1].table?.columnWidths.count == 3)
    let image = try #require(layout.elements[2].image)
    #expect(try p.asset(at:#require(image.path)).starts(with:[137,80,78,71]))
    let master = try p.nativeMaster(of: layout)
    #expect(master.elements[0].id == s.elements[0].id && master.path != layout.path)
    #expect(master.themePath != nil && master.layoutPaths.contains(layout.path))
    let chart = try #require(s.elements[1].chart), series = try #require(chart.groups.first?.series.first)
    #expect(s.elements[1].kind == .opaque)
    #expect(chart.groups[0].kind == "barChart" && chart.groups[0].orientation == "col")
    #expect(series.title == "Series" && series.categories?.formula == "Sheet1!A1:A3")
    #expect(series.categories?.points.map(\.index) == [0,2])
    #expect(series.values?.source == .numberLiteral && series.values?.points.map(\.number) == [10,30])
    #expect(chart.axes[1].minimum == 0 && chart.axes[1].maximum == 40)
    #expect(chart.legendPosition == "r" && chart.title == "Fictional chart")
    let diagram = try #require(s.elements[2].diagram)
    #expect(diagram.dataTexts == ["Data text"] && diagram.elements.count == 1)
    #expect(diagram.elements[0].text?.plainText == "Before7After")
    #expect(diagram.drawingFrame == .init(x:1,y:2,width:100,height:100))
    #expect(diagram.drawingChildFrame == .init(x:0,y:0,width:200,height:200))
    #expect(diagram.elements[0].customGeometry != nil)
}

@Test(arguments: projectionFixtures)
func projectionPreservesSourceAndRefusesUnsupportedEdits(_ name: String) throws {
    let bytes = try fixture(name); var p = try Presentation(data:bytes)
    let original = try parts(bytes)
    p.slides[0].elements[0].frame?.x += 1
    let output = try p.write().data, saved = try parts(output)
    #expect(saved["ppt/charts/readingChart.xml"] == original["ppt/charts/readingChart.xml"])
    #expect(saved["ppt/diagrams/drawing.xml"] == original["ppt/diagrams/drawing.xml"])
    let reopened = try Presentation(data:output)
    #expect(reopened.native.slides[0].elements[0].customGeometry == p.native.slides[0].elements[0].customGeometry)
    let mutations: [(inout Presentation) throws -> Void] = [
        { var path = ShapePath(size:.init(width:10,height:10)); path.move(to:.init(x:0,y:0)); $0.slides[0].elements[0].content = .shape(.init(.init(path),text:$0.slides[0].elements[0].text)) },
        { $0.slides[0].elements[0].effects = nil },
        { try $0.slides[0].elements[1].editChart { $0.title = "変更" } },
        { try $0.slides[0].elements[2].editDiagram { $0.nodes.append(.init(id:"new",text:.init("追加"))) } },
        { $0.slides[0].elements[2].frame?.width += 10 }
    ]
    for (number, mutate) in mutations.enumerated() {
        var candidate = try Presentation(data:bytes); let before = candidate.slides
        try mutate(&candidate); #expect(candidate.slides != before, "変更\(number)")
        #expect(throws:SlideError.self, "変更\(number)") { try candidate.write().data }
    }
    // 色変換は順序ごと保存できる。
    p = try Presentation(data:bytes); p.slides[0].elements[0].fill = .solid(.theme(.accent1).lightened(by:0.4).opacity(0.25))
    #expect(try Presentation(data:p.write().data).slides[0].elements[0].fill == p.slides[0].elements[0].fill)
}

@Test func missingCachesReferencesAndMalformedPartsAreVisible() throws {
    let bytes = try changedFixture("reading-models.pptx") { parts in
        parts["ppt/diagrams/data.xml"] = Data(String(decoding:parts["ppt/diagrams/data.xml"]!,as:UTF8.self).replacingOccurrences(of:"relId=\"drawing\"",with:"relId=\"absent\"").utf8)
    }
    #expect(throws:SlideError.self) { try Presentation(data:bytes) }
    let noDrawing = try changedFixture("reading-models.pptx") { parts in
        let root = try MarkupNode.parse(parts["ppt/diagrams/data.xml"]!,part:"data",limits:.init())
        root.content.removeAll { if case .node(let n) = $0 { n.name == "extLst" } else { false } }
        parts["ppt/diagrams/data.xml"] = Data(root.xml.utf8)
    }
    let p = try Presentation(data:noDrawing)
    #expect(p.native.slides[0].elements[2].diagram?.dataTexts == ["Data text"])
    #expect(p.readDiagnostics.contains { $0.feature == "OBJ-001" && $0.message.contains("ありません") })
    #expect(try p.write().data == noDrawing)
    let missing = try changedFixture("reading-models.pptx") { $0.removeValue(forKey:"ppt/charts/readingChart.xml") }
    #expect(throws:SlideError.self) { try Presentation(data:missing) }
    let brokenLayout = try changedFixture("reading-models.pptx") { $0["ppt/slideLayouts/slideLayout1.xml"] = Data("broken".utf8) }
    #expect(throws:SlideError.self) { try Presentation(data:brokenLayout) }
}


@Test(arguments: projectionFixtures)
func fieldAndSpacingEditsKeepRunsAndStrictNamespace(_ name: String) throws {
    var p = try projection(name)
    let before = try #require(p.native.slides[0].elements[0].text)
    try p.slides[0].elements[0].editText {
        $0.paragraphs[0].style.lineSpacing = .percentage(1.1)
        $0.paragraphs[0].runs[1].content = .field(.init(.slideNumber,cachedText:"8"))
    }
    let output = try p.write().data, reopened = try Presentation(data:output)
    let body = try #require(reopened.native.slides[0].elements[0].text)
    #expect(reopened.slides[0].elements[0].text == p.slides[0].elements[0].text)
    #expect(body.listStyle == before.listStyle && body.paragraphs[0].runs.count == 3)
    #expect(body.paragraphs[0].runs[1].field?.id == before.paragraphs[0].runs[1].field?.id)
    #expect(body.paragraphs[0].runs[1].field?.paragraphStyle == before.paragraphs[0].runs[1].field?.paragraphStyle)
    #expect(body.paragraphs[0].runs[0] == before.paragraphs[0].runs[0])
    if name.contains("strict") {
        let xml = try #require(parts(output)["ppt/slides/slide1.xml"])
        let root = try MarkupNode.parse(xml,part:"slide",limits:.init())
        #expect(root.descendants("fld").first?.child("pPr")?.namespace == NS.strictA)
    }
}

@Test func clonedFieldsRenewIdentityAndChartReferences() throws {
    var s = Slide(); s.addText("",frame:.init(x:0,y:0,width:100,height:40))
    try s.elements[0].editText { $0.paragraphs = [.init(runs:[.init(field:.init(.slideNumber,cachedText:"7"))])] }
    var p = try Presentation(data:Presentation(slides:[s]).write().data)
    let id = try p.duplicateSlide(id:p.slides[0].id)
    let reopened = try Presentation(data:p.write().data)
    let ids = reopened.native.slides.map { $0.elements[0].text?.paragraphs[0].runs[0].field?.id }
    #expect(ids.count == 2 && ids[0] != nil && ids[1] != nil && ids[0] != ids[1])
    #expect(try p.slideNumber(for:id) == 2)
    var chartDocument = try Presentation(data:fixture())
    _ = try chartDocument.duplicateSlide(id:chartDocument.slides[1].id)
    let copy = try #require(chartDocument.native.slides.last), chartPath = try #require(copy.elements[0].chart?.part.path)
    #expect(chartPath != chartDocument.native.slides[1].elements[0].chart?.part.path)
    #expect(try chartDocument.asset(at:chartPath).count > 0)
    #expect(try chartDocument.nativeLayout(ofSlide:2).masterPath != nil)
}

@Test func malformedUnknownValuesStayPreservedAndDiagnosed() throws {
    let changed = try changedFixture("reading-models.pptx") { parts in
        let xml = String(decoding:parts["ppt/slides/slide1.xml"]!,as:UTF8.self)
            .replacingOccurrences(of:"type=\"slidenum\"",with:"type=\"futureField\"")
            .replacingOccurrences(of:"<a:gdLst/>",with:"<a:gdLst><a:gd name=\"x\" fmla=\"val 20\"/></a:gdLst>")
            .replacingOccurrences(of:"<a:pt x=\"100\" y=\"0\"/>",with:"<a:pt x=\"x\" y=\"0\"/>")
        parts["ppt/slides/slide1.xml"] = Data(xml.utf8)
    }
    let p = try Presentation(data:changed)
    #expect(p.readDiagnostics.contains { $0.feature == "TXT-020" })
    #expect(p.readDiagnostics.contains { $0.feature == "GEO-004" })
    #expect(p.native.slides[0].elements[0].customGeometry?.guides.first?.formula == "val 20")
    #expect(try p.write().data == changed)
    let noCache = try changedFixture("reading-models.pptx") { parts in
        let xml = String(decoding:parts["ppt/charts/readingChart.xml"]!,as:UTF8.self)
        let start = xml.range(of:"<c:strCache>")!.lowerBound, end = xml.range(of:"</c:strCache>")!.upperBound
        parts["ppt/charts/readingChart.xml"] = Data(xml.replacingCharacters(in:start..<end,with:"").utf8)
    }
    let withoutCache = try Presentation(data:noCache)
    let data = withoutCache.native.slides[0].elements[1].chart?.groups[0].series[0].categories
    #expect(data?.formula == "Sheet1!A1:A3" && data?.source == .stringReference && data?.points.isEmpty == true)
    #expect(withoutCache.readDiagnostics.contains { $0.feature == "CHT-004" })
    let percent = Color.value(.init(base:.sRGB("000000"),transforms:[.init(name:"alpha",value:"50%")]))
    #expect(ColorResolver.resolve(percent).color?.alpha == 0.5)
}

@Test func layoutAndMasterDetailsHonorCancellation() async throws {
    let p = try projection(projectionFixtures[0]), layout = try p.nativeLayout(ofSlide:0), path = try #require(p.slides[0].layoutID)
    #expect(layout.elements.count == 3)
    #expect(try p.nativeMaster(of: layout).elements.count == 1)
    #expect(try p.nativeDetails(ofLayout:"ppt/slideLayouts/missing.xml") == nil)
    let task = Task { withUnsafeCurrentTask { $0?.cancel() }; return try p.nativeDetails(ofLayout:path) }
    await #expect(throws:CancellationError.self) { try await task.value }
}

@Test func themeOverrideAndColorValuesAreSharedAcrossProperties() throws {
    let bytes = try changedFixture("reading-models.pptx") { parts in
        let typeRoot = try MarkupNode.parse(parts["[Content_Types].xml"]!,part:"types",limits:.init())
        let override = try MarkupNode.parse(Data("<Override xmlns=\"\(NS.types)\" PartName=\"/ppt/theme/override.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.themeOverride+xml\"/>".utf8),part:"override",limits:.init())
        typeRoot.content.append(.node(override)); parts["[Content_Types].xml"] = Data(typeRoot.xml.utf8)
        parts["ppt/theme/override.xml"] = Data("<a:themeOverride xmlns:a=\"\(NS.a)\"><a:clrScheme name=\"override\"><a:accent1><a:srgbClr val=\"336699\"><a:alpha val=\"50000\"/></a:srgbClr></a:accent1></a:clrScheme></a:themeOverride>".utf8)
        let relPath = "ppt/slides/_rels/slide1.xml.rels"
        let rel = try MarkupNode.parse(parts[relPath]!,part:relPath,limits:.init())
        rel.content.append(.node(try MarkupNode.parse(Data("<Relationship xmlns=\"\(NS.rels)\" Id=\"override\" Type=\"\(NS.r)/themeOverride\" Target=\"../theme/override.xml\"/>".utf8),part:relPath,limits:.init())))
        parts[relPath] = Data(rel.xml.utf8)
        let slide = try MarkupNode.parse(parts["ppt/slides/slide1.xml"]!,part:"slide",limits:.init())
        let solid = try MarkupNode.fragment("<a:solidFill><a:srgbClr val=\"336699\"><a:alpha val=\"50000\"/></a:srgbClr></a:solidFill>")
        slide.descendants("rPr").first?.content.append(.node(solid))
        parts["ppt/slides/slide1.xml"] = Data(slide.xml.utf8)
        let layout = try MarkupNode.parse(parts["ppt/slideLayouts/slideLayout1.xml"]!,part:"layout",limits:.init())
        layout.descendants("tcPr").first?.content.append(.node(solid))
        parts["ppt/slideLayouts/slideLayout1.xml"] = Data(layout.xml.utf8)
    }
    let p = try Presentation(data:bytes)
    #expect(p.native.slides[0].themeOverridePath == "ppt/theme/override.xml")
    let override = try #require(p.native.themes.first { $0.isOverride == true })
    #expect(ColorResolver.resolve(try #require(override.colors["accent1"])).color?.alpha == 0.5)
    let text = try #require(p.native.slides[0].elements[0].text?.paragraphs[0].runs[0].style.color)
    #expect(ColorResolver.resolve(text).color?.alpha == 0.5)
    let layout = try p.nativeLayout(ofSlide:0)
    guard case .solid(let cellColor) = layout.elements[1].table?.rows[0][0].fill,
          case .solid(let background) = p.native.slides[0].background else { Issue.record("missing direct colors"); return }
    #expect(ColorResolver.resolve(cellColor).color?.alpha == 0.5)
    #expect(ColorResolver.resolve(background).color?.alpha == 0.5)
    #expect(try p.write().data == bytes)
}
