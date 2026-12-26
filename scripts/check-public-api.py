#!/usr/bin/env python3
"""Build independent consumers, then check visibility and non-discardable save results."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]

CORE = '''
let empty = CodecSet([])
precondition(empty.formats.isEmpty && !empty.contains(.pptx))
do { _ = try empty.codec(for: .pptx); fatalError("empty set") }
catch SlideError.noCodec(for: .pptx) {}
var slide = Slide(id: "slide")
let id = slide.addText("before", frame: Rect(x: 10, y: 10, width: 100, height: 30))
var p = Presentation(slides: [slide])
let count = try p.editSlide(id: "slide") { slide in
    try slide.editElement(id: id) { element in
        try element.editText { body in
            body.paragraphs[0].runs[0].content = .text("after")
            return body.paragraphs.count
        }
    }
}
precondition(count == 1 && p.plainText == "after")
var ordered = Presentation(slides: [Slide(id: "a"), Slide(id: "b")], metadata: Metadata(lastModifiedBy: "Editor", created: Date(timeIntervalSince1970: 0)))
let unordered = ordered; ordered.slides[0].addTable(Table(rows: [["Region", "\\(1)"]], columnWidths: [40, 40]), frame: Rect(x: 0, y: 0, width: 80, height: 30), name: "table", alternativeText: "Sales")
precondition(ordered != unordered && ordered.slide(id: "a")?.element(id: ordered.slides[0].elements[0].id)?.name == "table")
try ordered.moveSlide(id: "a", to: 1); try ordered.removeSlide(id: "b"); precondition(ordered.slides.map(\\.id) == ["a"])
precondition(Set([Color.black, .black]).count == 1 && PresentationFormat.allCases.contains(.odp))
let failure: any Error = SlideError.slideNotFound(id: "x"); precondition(failure.localizedDescription == SlideError.slideNotFound(id: "x").description)
let spacing = ParagraphStyle(lineSpacing: .points(18)).overlaying(.init(lineSpacing: .percentage(0)))
precondition(spacing.lineSpacing == .percentage(0))
let field = TextField(.slideNumber, cachedText: "1")
let context = TextFieldContext(slideNumber: 2, date: Date(timeIntervalSince1970: 0), localeIdentifier: "en_US_POSIX", timeZoneIdentifier: "UTC")
precondition(TextFieldEvaluator.evaluate(field, context: context).text == "2")
precondition(ColorResolver.resolve(.white.opacity(0.5)).color?.alpha == 0.5)
var outline = ShapePath(size: Size(width: 10, height: 10)); outline.move(to: Point(x: 0, y: 0)); outline.close()
var shape = Element(content: .shape(Shape(ShapeGeometry(outline))), frame: Rect(x: 0, y: 0, width: 10, height: 10))
shape.fill = .gradient(GradientFill(from: .rgb("FF0000"), to: .theme(.accent1).lightened(by: 0.4)))
shape.effects = Effects.none
do { try shape.editTable { _ in }; fatalError("a shape is not a table") } catch SlideError.contentMismatch(expected: "table", actual: _) {}
var strong = TextStyle(bold: true, underline: true); strong.spacing = 2; strong.baselineOffset = 0.3
var spaced = TextStyle(); spaced.spacing = 0
precondition(strong.overlaying(spaced).spacing == 0 && strong.underline == .single)
var styled = TextBody("alpha beta"); try styled.setStyle(in: styled.ranges(of: "beta")[0]) { $0.color = .rgb("C00000") }
precondition(styled.paragraphs[0].runs.map(\\.text) == ["alpha ", "beta"])
var cell = TableCell("display", borders: CellBorders(right: Stroke.none)); cell.value = TableCellValue(type: "float", lexicalValue: "12.50"); cell.formula = "of:=1+1"
precondition(cell.value?.number == 12.5 && cell.borders.right == Stroke.none && cell.borders.left == nil)
var merged = Table(columnWidths: [10, 10], rowHeights: [10], rows: [[cell, TableCell()]]); try merged.merge(TableRange(rows: 0..<1, columns: 0..<2))
precondition(merged.merges.count == 1)
try merged.insertRows(at: 1, count: 2); try merged.deleteRows(at: 1); try merged.insertColumns(at: 0); try merged.deleteColumns(at: 0)
precondition(merged.rows.count == 2 && merged.merges.count == 1)
var flow = Slide(); let first = flow.addShape("flowChartProcess", frame: Rect(x: 0, y: 0, width: 40, height: 20)), second = flow.addShape(.diamond, frame: Rect(x: 90, y: 60, width: 40, height: 40))
let joined = try flow.addConnector(from: .edge(.right, of: first), to: .edge(.top, of: second), stroke: Stroke(color: .black, width: 1.5, endArrow: .triangle))
precondition(flow.elements.last?.id == joined && flow.elements.last?.frame == Rect(x: 40, y: 10, width: 70, height: 50))
do { try flow.addConnector(from: .edge(.right, of: first), to: .site(0, of: "missing")); fatalError("missing element") } catch SlideError.elementNotFound(id: "missing") {}
var secured = Presentation(); secured.macroProject = Asset(data: Data(), contentType: "application/vnd.ms-office.vbaProject"); secured.removeSignatures()
precondition(secured.signatureStatus == .unsigned && secured.macroProject != nil)
var figures = Chart(.column, title: "Sales", categories: ["Q1", "Q2"]); figures.addSeries(values: [1, nil], name: "A"); figures.addSeries(values: [0.1, 0.2], kind: .line, axis: .secondary)
figures.series[0].pointStyles = [0: Chart.PointStyle(fill: .solid(.black))]; figures.series[1].marker = Chart.Marker(.circle, size: 7); figures.legend = Chart.Legend(.bottom); try figures.validate()
var board = Slide(); let chartID = board.addChart(figures, frame: Rect(x: 0, y: 0, width: 300, height: 200), alternativeText: "Sales"); try board.editElement(id: chartID) { try $0.editChart { $0.kind = .bar; $0.series[1].kind = .bar } }
precondition(board.elements[0].chart?.kind == .bar && Chart.Kind.stock.isAuthorable && !Chart.Kind.waterfall.isAuthorable)
var planned = Presentation(); let coverID = try planned.addSlide(layout: .title) { try $0.setText("Plan", in: .title); try $0.setText("2027", in: .subtitle) }
try planned.addSlide(layout: .titleAndContent) { try $0.setContent(.chart(figures), in: .content) }; try planned.changeLayout(ofSlide: coverID, to: .titleOnly)
try planned.editLayout(.blank) { $0.addPlaceholder(Placeholder(.picture, index: 20), frame: Rect(x: 0, y: 0, width: 10, height: 10), prompt: "Photo") }; planned.masters[0].bodyStyles[0].text.bold = true
precondition(planned.slides.count == 2 && planned.masters[0].layouts.count == 6 && TextBody().levelStyles.isEmpty)
var moving = Slide(); let heading = moving.addText("Plan", frame: Rect(x: 0, y: 0, width: 100, height: 40)); moving.transition = SlideTransition(.push(from: .right), duration: .milliseconds(600))
moving.addAnimation(.entrance(.fade), to: heading, start: .afterPrevious); moving.addAnimation(SlideAnimation(.emphasis(.pulse), target: .element(heading)))
var playback = Media.Playback(start: .automatically, volume: 0.6); playback.trimStart = .seconds(2)
let clip = moving.addMedia(Media(video: Asset(data: Data([0]), contentType: "video/mp4"), playback: playback), frame: Rect(x: 0, y: 50, width: 160, height: 90)); moving.addAnimation(.exit(.fade), to: clip)
try moving.removeElement(id: clip); precondition(moving.animations.count == 2 && moving.transition?.effect.isAuthorable == true)
var reviewed = Slide(); let target = reviewed.addText("Plan", frame: Rect(x: 0, y: 0, width: 100, height: 40)); let note = reviewed.addComment("Check", author: "Fictional", created: Date(timeIntervalSince1970: 0), on: .element(target))
try reviewed.editComment(id: note) { $0.replies.append(.init("Done", author: .init("Other", initials: "O"), created: Date(timeIntervalSince1970: 60))); $0.isResolved = true }
reviewed.addEquation(try Equation(latex: "\\\\frac{1}{2}"), frame: Rect(x: 0, y: 50, width: 100, height: 40)); reviewed.addEquation(Equation(.fraction(.number("1"), .number("2"))), frame: Rect(x: 0, y: 90, width: 100, height: 40))
try reviewed.addShapeDiagram(ShapeDiagram(.process, nodes: [.init("A"), .init("B", children: [.init("C")])]), frame: Rect(x: 0, y: 140, width: 400, height: 100))
func modelAPI(_ data: Data, _ poster: Image, _ slide: inout Slide) { slide.addModel3D(Model3D(Asset(data: data, contentType: "model/gltf-binary"), poster: poster, rotation: .init(x: 10)), frame: Rect(x: 0, y: 0, width: 10, height: 10)) }
try reviewed.editElement(id: target) { $0.shape3D = Shape3D(topBevel: .init(.softRound), depth: 10, material: .metal); $0.scene3D = Scene3D(camera: .isometricTopUp); $0.isDecorative = true; $0.link = .external("https://example.com") }
precondition(reviewed.comments[0].isResolved && WriteOptions(commentStyle: .classic).commentStyle == .classic && Equation.supportedLaTeXCommands.contains("\\\\frac"))
let policies: [LossPolicy] = [.reject, .report, .allow(["TXT-003"])]
precondition(WriteOptions().losses == policies[0])
func nativeValues(_ p: Presentation, slide: String, element: String) throws -> (NativeDetails.Element?, SourceXMLNode?) {
    (try p.nativeDetails(ofElement: element, onSlide: slide), try p.sourceXML(ofElement: element, onSlide: slide))
}
func workbookAPI(_ data: Data) throws -> WorkbookRangeResolution { try WorkbookDataReader.readXLSX(data).resolve("Sheet1!A1:A2") }
let guide = try GeometryEvaluator.evaluate(CustomGeometry(guides:[.init(name:"half",formula:"val wd2")]),width:100,height:50)
precondition(guide.guides["half"] == 50)
let names = WorkbookData(sheets:[.init(name:"Sheet1",cells:["A1":.init(address:"A1",type:"n",value:"3")])],definedNames:[.init(name:"Value",formula:"Sheet1!A1")])
precondition(try names.resolve("Value").points.first?.number == 3)
precondition(try WorkbookFormulaResolver.translate("A1",from:"A1",to:"B2") == "B2")
let model = try Model3DReader.read(Data(#"{"asset":{"version":"2.0"},"nodes":[{}],"scenes":[{"nodes":[0]}]}"#.utf8))
precondition(model.scenes == [[0]] && model.nodes[0].matrix.count == 16)
precondition(try model.materials.isEmpty && model.skins.isEmpty && model.animations.isEmpty)
precondition(try VectorPath.readSVG("M0 0L1 2").commands.count == 2)
func parallelReadingAPI(_ reader: SlideReader) async throws -> [SlideReadResult] {
    _ = reader.cacheStatistics
    return try await reader.readSlides(selection:.all,maxConcurrentReads:2)
}
func cacheBudgetAPI(_ url: URL, _ codecs: CodecSet) async throws -> SlideReader {
    try await codecs.slideReader(contentsOf:url,format:.pptx,access:.fileBacked(cacheBudget:.init(totalBytes:8 << 20)))
}
func originalXMLNames(_ node: SourceXMLNode) -> (String, [String: String], [String: String]) {
    (node.qualifiedName, node.namespaceBindings, node.attributeNames)
}
'''

PPTX = '''
let codecs = CodecSet([.pptx, .pptm, .pptx])
precondition(codecs.formats == [.pptx, .pptm] && codecs.contains(.pptx))
precondition(try codecs.codec(for: .pptm).format == .pptm)
var slide = Slide(); slide.addText("consumer", frame: Rect(x: 10, y: 10, width: 100, height: 30))
var p = Presentation(slides: [slide])
let result = try codecs.transaction(&p) { $0.metadata.title = "committed" }
precondition(result.warnings.isEmpty)
let read = try codecs.read(result.data, format: .pptx)
precondition(read.presentation.metadata.title == "committed")
let xml = try read.presentation.readSourceXML(at: "ppt/slides/slide1.xml")
let prefix = xml.root.qualifiedName.contains(":") ? String(xml.root.qualifiedName.split(separator: ":")[0]) : ""
precondition(xml.root.namespaceBindings[prefix] == xml.root.namespace)
let master = read.presentation.masters[0]
precondition(master.layouts.contains { $0.id == read.presentation.slides[0].layoutID })
precondition(try read.presentation.nativeDetails(ofMaster: master.id)!.themePath != nil)
precondition(try read.presentation.slideNumber(for: read.presentation.slides[0].id) == 1)
precondition(try codecs.inspect(result.data, format: .pptx).slideCount == 1)
let reader = try codecs.slideReader(result.data, format: .pptx)
precondition(try reader.slide(id: reader.slideDescriptors[0].id).slide.plainText == "consumer")
let plan = try codecs.planWrite(p)
let output = try codecs.write(p, using: plan)
precondition(output.warnings.isEmpty)
let sameChoice = CodecSet([try codecs.codec(for: .pptx)])
precondition(try sameChoice.write(p, using: plan).data == output.data)
let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pptx")
defer { try? FileManager.default.removeItem(at: url) }
let saved = try codecs.write(p, to: url, using: plan)
precondition(saved.warnings.isEmpty)
precondition(try codecs.slideReader(contentsOf: url, format: .pptx).summary.slideCount == 1)
precondition(try codecs.read(contentsOf: url, format: .pptx).presentation.plainText == "consumer")
precondition(try codecs.inspect(contentsOf: url, format: .pptx).slideCount == 1)
precondition(try codecs.slideReader(contentsOf: url, access: .fileBacked(cacheBudget: .init(totalBytes: 65536))).slide(id: reader.slideDescriptors[0].id).slide.plainText == "consumer")
'''

ODP = '''
precondition(try ODPTransformReader.read("translate(2pt 3pt)").matrix.tx == 2)
let styleIndex = try ODPStyleIndex(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
_ = styleIndex
let codecs = CodecSet([.odp])
precondition(codecs.formats == [.odp] && codecs.contains(.odp))
let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
var p = try codecs.read(data, format: .odp).presentation
let metadata = p.metadata
let reader = try codecs.slideReader(data, format: .odp, options: .init(includesNotes: false))
precondition(reader.summary.format == .odp && !reader.slideDescriptors.isEmpty)
let saved = try codecs.transaction(&p) { $0.metadata.title = "ODP title" }
precondition(try p.metadata != metadata && codecs.read(saved.data).presentation.metadata.title == "ODP title")
do { _ = try codecs.transaction(&p) { $0.metadata.title = "refuse"; $0.slides[0].elements[0].frame = Rect(x: 0, y: 0, width: -1, height: 1) }; fatalError("ODP size") }
catch SlideError.invalidModel(_) {}
precondition(p.metadata.title == "ODP title")
let semantic = try codecs.read(contentsOf: URL(fileURLWithPath: CommandLine.arguments[5])).presentation
let details = try semantic.nativeDetails(ofSlide: semantic.slides[0].id)!
let geometry = details.element(id: "enhanced")!.enhancedGeometry!
precondition(geometry.path!.count == 16 && geometry.path![1].arguments == [GeometryOperand.modifier(0), .formula("edge")])
precondition(geometry.mirrorHorizontal == false && geometry.viewBox!.x == -10)
let rebuilt = EnhancedGeometry(shapeType: geometry.shapeType, viewBox: geometry.viewBox, modifiers: geometry.modifiers,
    equations: geometry.equations, path: geometry.path, textAreas: geometry.textAreas,
    mirrorHorizontal: geometry.mirrorHorizontal, mirrorVertical: geometry.mirrorVertical, handles: geometry.handles, source: geometry.source)
precondition(rebuilt == geometry)
let evaluated = try GeometryEvaluator.evaluate(geometry)
precondition(evaluated.guides["edge"] == 50 && evaluated.handles[0].values["handle-position-x"] == 25)
let math = details.element(id: "package-math")!.equation!
precondition(math.dialect == NativeDetails.Equation.Dialect.mathML && math.root.kind == NativeDetails.EquationNode.Kind.math)
precondition(!math.lexicalText.contains("NOT DISPLAYED"))
let snapshot = try JSONDecoder().decode(NativeDetails.Equation.self, from: JSONEncoder().encode(math))
precondition(snapshot == math)
let selected = try codecs.slideReader(contentsOf: URL(fileURLWithPath: CommandLine.arguments[5]))
precondition(try selected.slide(id: "semantic-page").slide == semantic.slides[0])
'''

UMBRELLA = '''
var slide = Slide(); slide.addText("umbrella", frame: Rect(x: 10, y: 10, width: 100, height: 30))
var p = Presentation(slides: [slide])
let result = try p.transaction { $0.metadata.title = "committed" }
let written = try p.write()
precondition(written.warnings.isEmpty)
let explicitPlan = try p.planWrite()
precondition(try p.write(using: explicitPlan).data == CodecSet.all.write(p, using: explicitPlan).data)
precondition(result.warnings.isEmpty)
let reopened = try Presentation(data: result.data, format: .pptx)
precondition(try Presentation.read(result.data, format: .pptx).presentation.plainText == "umbrella")
precondition(try Presentation.inspect(result.data, format: .pptx).slideCount == 1)
precondition(try SlideReader(data: result.data, format: .pptx).summary.slideCount == 1)
let plan = try reopened.planWrite()
precondition(try reopened.write(using: plan).data == result.data)
func asyncAPIs(_ p: Presentation, _ bytes: Data, _ url: URL) async throws {
    let read = try await Presentation.read(bytes, format: .pptx)
    let summary = try await Presentation.inspect(bytes, format: .pptx)
    let reader = try await CodecSet.all.slideReader(bytes, format: .pptx)
    let plan = try await p.planWrite()
    let result = try await p.write(using: plan)
    let saved = try await p.write(to: url, using: plan)
    print(read.warnings, summary.slideCount, reader.summary.slideCount, result.warnings, saved.warnings)
}
func convertAPI(_ source: URL, _ output: URL) async throws -> [SlideDiagnostic] {
    _ = try await CodecSet.all.convert(source, to: output, as: .pptx)
    return try await Presentation.convert(source, to: output, as: .odp, writeOptions: .init(losses: .allow(["ANI-005"]))).warnings
}
var converted = Slide(); converted.addText("Plan", frame: Rect(x: 0, y: 0, width: 100, height: 40))
let odpBytes = try Presentation(slides: [converted]).write(as: .odp, options: .init(losses: .report)).data
precondition(try CodecSet.all.capabilities(for: .odp)[.convert] == .partial && Presentation(data: odpBytes).slides.count == 1)
'''

KEYNOTE = '''
let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
let set = CodecSet([.keynote])
let read = try set.read(bytes)
precondition(read.presentation.sourceFormat == .keynote && !read.presentation.slides.isEmpty)
let interchange = try CodecSet([.keynote, .keyx]).write(read.presentation, as: .keyx, options: .init(losses: .report))
precondition(interchange.data.starts(with: [0x50, 0x4B, 0x03, 0x04]))
let inventory = try read.presentation.readKeynoteObjects()
precondition(!inventory.objects.isEmpty)
precondition(read.presentation.plainText.contains("Fictional"))
if inventory.objects.contains(where: { $0.type == 6000 }) {
    let tables=read.presentation.slides.flatMap { $0.elements }.compactMap { $0.table }
    precondition(!tables.isEmpty && tables[0].plainText.contains("Fictional cell"))
    precondition(tables[0].rows[0][1].value?.number == 42.5)
}
if inventory.objects.contains(where: { $0.type == 5021 }) {
    let charts=read.presentation.slides.flatMap { $0.elements }.compactMap { $0.chart }
    let native=try read.presentation.slides.compactMap { try read.presentation.nativeDetails(ofSlide:$0.id) }.flatMap(\\.elements).compactMap(\\.chart)
    precondition(!charts.isEmpty && native[0].groups[0].series[0].values?.points[0].number == 12.5)
}
precondition(try set.slideReader(bytes).slideDescriptors.count == read.presentation.slides.count)
'''
DECRYPT = '''
let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3]))
let unlocked = try Presentation(data: bytes, password: "fictional-鍵")
precondition(unlocked.sourceFormat == .keynote && !unlocked.slides.isEmpty)
precondition(unlocked.plainText.contains("Fictional"))
precondition(unlocked.readWarnings.contains { $0.feature == "SEC-001" })
func asyncPasswordAPIs(_ bytes:Data,_ url:URL) async throws {
    _ = try await decrypt(bytes,password:"fictional-鍵")
    _ = try await Presentation.read(contentsOf:url,password:"fictional-鍵")
    _ = try await Presentation.inspect(bytes,password:"fictional-鍵")
    _ = try await CodecSet.all.slideReader(contentsOf:url,password:"fictional-鍵")
}
'''

MATH3D = '''
let mathBytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4]))
let mathDeck = try CodecSet([.pptx]).read(mathBytes).presentation
let modelShape = mathDeck.slides[0].elements.first { $0.name == "Fictional equation and 3D" }!
precondition(modelShape.text!.paragraphs[0].runs[1].equation!.lexicalText == "a+bcx21234")
precondition(modelShape.shape3D!.topBevel == Bevel(.circle, width: 1, height: 2))
let mathShape = try mathDeck.nativeDetails(ofElement: modelShape.id, onSlide: mathDeck.slides[0].id)!
let equation: NativeDetails.Equation = mathShape.text!.paragraphs[0].runs[1].equation!
precondition(equation.root.kind == NativeDetails.EquationNode.Kind.paragraph && equation.lexicalText == "a+bcx21234")
let scene: NativeDetails.Scene3D = mathShape.scene3D!
let shape: NativeDetails.Shape3D = mathShape.shape3D!
precondition(scene.cameraRotation == NativeDetails.Rotation3D(latitude:10,longitude:20,revolution:0))
precondition(shape.topBevel == NativeDetails.Bevel3D(width:1,height:2,preset:"circle"))
precondition(try CodecSet([.pptx]).write(mathDeck).data == mathBytes)
'''

LEGACY = '\n'.join([
 'let set = CodecSet([.ppt, .keynoteLegacy, .sxi])',
 'require(set.formats.count == 3)',
 'for index in 6...8 {',
 ' let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index]))',
 ' let result = try set.read(bytes)',
 ' require(!result.presentation.slides.isEmpty)',
 ' require(try set.slideReader(bytes).summary.format == result.presentation.sourceFormat)',
 '}',
 'require(try set.capabilities(for: .ppt).capability(for: "PKG-013", operation: .read, profile: .pptBinary).status == .partial)',
])

CONFIGURATIONS = [
    ('KeynoteClient', ['SlideCore', 'SlideKeynote'], CORE + KEYNOTE),
    ('DecryptClient', ['SlideDecrypt'], CORE + DECRYPT),
    ('LegacyClient', ['SlideCore', 'SlideLegacy'], CORE + LEGACY),
    ('CoreClient', ['SlideCore'], CORE),
    ('PPTXClient', ['SlideCore', 'SlidePPTX'], PPTX + MATH3D),
    ('ODPClient', ['SlideCore', 'SlideODP'], ODP),
    ('FullClient', ['SwiftSlides'], UMBRELLA + MATH3D),
]


def client_source(products, body):
    # A plain Bool parameter lets throwing expressions run before the assertion.
    return ('import Foundation\n' + ''.join('import ' + p + '\n' for p in products)
            + 'func require(_ value: Bool) { precondition(value) }\n'
            + body.replace('precondition(', 'require('))

NEGATIVE = [
    ('removed data alias', '_ = try Presentation().data(as: .pptx)'),
    ('removed encoded alias', '_ = try Presentation().encoded()'),
    ('removed save alias', 'let p = Presentation(); _ = try p.save(to: URL(fileURLWithPath: "x.pptx"), using: p.planWrite())'),
    ('WriteResult.data setter', 'var r = WriteResult(data: Data()); r.data = Data()'),
    ('WriteResult.warnings setter', 'var r = WriteResult(data: Data()); r.warnings = []'),
    ('PPTXCodec', '_ = PPTXCodec.self'),
    ('ODPCodec', '_ = ODPCodec.self'),
    ('KeynoteCodec', '_ = KeynoteCodec.self'),
    ('PPTLegacyCodec', '_ = PPTLegacyCodec.self'),
    ('LegacyXMLCodec', '_ = LegacyXMLCodec.self'),
    ('Codec.implementation', '_ = try CodecSet.all.codec(for: .pptx).implementation'),
    ('Codec.identity', '_ = try CodecSet.all.codec(for: .pptx).identity'),
    ('SavePlan.codecIdentity', '_ = try Presentation().planWrite().codecIdentity'),
    ('Presentation.storage', '_ = Presentation().storage'),
    ('Presentation.slideClones', '_ = Presentation().slideClones'),
    ('Element.text setter', 'var s = Slide(); s.addText("x", frame: .init(x: 0, y: 0, width: 1, height: 1)); s.elements[0].text = nil'),
    ('removed strict option', '_ = WriteOptions(strict: true)'),
    ('removed Element kind', 'let k = Slide().elements[0].kind; _ = k'),
    ('Slide.layoutID setter', 'var s = Slide(); s.layoutID = "ppt/slideLayouts/slideLayout1.xml"'),
    ('Table.merges setter', 'var t = Table(columnWidths: [], rowHeights: [], rows: []); t.merges = []'),
    ('SavePlan.canSave setter', 'var plan = try Presentation().planWrite(); plan.canSave = true'),
    ('PackageArchive', '_ = PackageArchive.self'),
    ('MarkupNode', '_ = MarkupNode.self'),
    ('ZIPWriter', '_ = ZIPWriter.self'),
]

RESULT_CALLS = [
    'p.write()', 'p.write(using: plan)',
    'codecs.write(p, using: plan)', 'codecs.write(p, to: url, using: plan)',
    'p.write(to: url, using: plan)',
    'codecs.write(p, to: url)',
    'p.write(to: url)',
    'codecs.transaction(&p) { $0.metadata.title = "x" }',
    'p.transaction { $0.metadata.title = "x" }',
]


def run(command, *, success=True, needles=()):
    result = subprocess.run(command, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    diagnostics = result.stdout + result.stderr
    if success and result.returncode:
        raise SystemExit(diagnostics)
    if not success and (not result.returncode or not any(n in diagnostics for n in needles)):
        raise SystemExit('Negative probe missed its intended failure:\n' + diagnostics)
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--disable-sandbox', action='store_true', help='Use SwiftPM without its nested manifest sandbox.')
    parser.add_argument('--keynote-fixture',type=Path,default=ROOT/'Tests/SwiftSlidesTests/Fixtures/native-synthetic.keynote.zip')
    parser.add_argument('--encrypted-keynote-fixture',type=Path,default=ROOT/'Tests/SwiftSlidesTests/Fixtures/encrypted-native.keynote.zip')
    args = parser.parse_args()
    flags = ['--disable-sandbox'] if args.disable_sandbox else []
    with tempfile.TemporaryDirectory(prefix='swiftslides-public-api-') as tmp:
        directory = Path(tmp)
        targets = ',\n'.join('.executableTarget(name: %s, dependencies: [%s])' % (
            json.dumps(name), ', '.join('.product(name: %s, package: "SwiftSlides")' % json.dumps(p) for p in products))
            for name, products, _ in CONFIGURATIONS)
        (directory / 'Package.swift').write_text('''// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "APIClient", platforms: [.macOS(.v14)],
    dependencies: [.package(name: "SwiftSlides", path: %s)], targets: [%s])
''' % (json.dumps(str(ROOT)), targets))
        for name, products, body in CONFIGURATIONS:
            source = directory / 'Sources' / name / 'main.swift'
            source.parent.mkdir(parents=True)
            source.write_text(client_source(products, body))
        run(['swift', 'build', '--package-path', str(directory), *flags, '-Xswiftc', '-warnings-as-errors'])
        binary = Path(run(['swift', 'build', '--package-path', str(directory), *flags, '--show-bin-path']).strip())
        for name, _, _ in CONFIGURATIONS:
            run([str(binary / name), str(ROOT / 'Tests/SwiftSlidesTests/Fixtures/styles.odp'),str(args.keynote_fixture),str(args.encrypted_keynote_fixture),str(ROOT / 'Tests/SwiftSlidesTests/Fixtures/math-3d.pptx'),str(ROOT / 'Tests/SwiftSlidesTests/Fixtures/semantic-reading.odp'), str(ROOT / 'Tests/SwiftSlidesTests/Fixtures/libreoffice-legacy.ppt'), str(ROOT / 'Tests/SwiftSlidesTests/Fixtures/legacy-xml.key.zip'), str(ROOT / 'Tests/SwiftSlidesTests/Fixtures/legacy-impress.sxi')])
            print('PASS: independent ' + name, flush=True)

        modules = binary / 'Modules' if (binary / 'Modules').is_dir() else binary
        command = ['swiftc', '-typecheck', '-I', str(modules), '-Xcc', '-fmodule-map-file=' + str(ROOT / 'Sources/CSlideZlib/module.modulemap')]
        probe = directory / 'Probe.swift'
        for name, code in NEGATIVE:
            probe.write_text('import Foundation\nimport SwiftSlides\n' + code + '\n')
            run(command + [str(probe)], success=False, needles=('inaccessible', 'cannot find', 'get-only', "'let' constant", 'has no member', 'incorrect argument label', 'extra argument', 'setter'))
            print('PASS: hidden or read-only ' + name, flush=True)

        for asynchronous in (False, True):
            prefix = 'try await ' if asynchronous else 'try '
            setup = 'func probe() %sthrows {\nvar p = Presentation(); p.metadata.title = "baseline"\nlet codecs = CodecSet.all\nlet url = URL(fileURLWithPath: "output.pptx")\nlet plan = %sp.planWrite()\n_ = (codecs, url, plan)\n' % ('async ' if asynchronous else '', prefix)
            for call in [c for c in RESULT_CALLS if 'transaction' not in c] if asynchronous else RESULT_CALLS:
                probe.write_text('import Foundation\nimport SwiftSlides\n' + setup + prefix + call + '\n}\n')
                run(command + ['-warnings-as-errors', str(probe)], success=False, needles=('result of call to',))
                probe.write_text('import Foundation\nimport SwiftSlides\n' + setup + '_ = ' + prefix + call + '\n}\n')
                run(command + ['-warnings-as-errors', str(probe)])
                print('PASS: explicit result use required: ' + ('async ' if asynchronous else '') + call.split('(')[0], flush=True)

        # Positive control after every negative probe: a broken module cannot count as successful refusal.
        probe.write_text(client_source(['SwiftSlides'], UMBRELLA))
        run(command + ['-warnings-as-errors', str(probe)])
        print('PASS: positive consumer compiles after negative probes', flush=True)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
