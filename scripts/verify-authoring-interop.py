#!/usr/bin/env python3
"""Create and edit a deck through the public API, then check it with python-pptx.

--libreoffice also resaves every output with LibreOffice; --keep copies the
outputs to a folder so that they can be opened in PowerPoint.
"""
import argparse
import json
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path

from lxml import etree
from pptx import Presentation
from pptx.enum.dml import MSO_FILL_TYPE
from pptx.enum.shapes import MSO_SHAPE, MSO_SHAPE_TYPE

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / 'Tests/SwiftSlidesTests/Fixtures'
A = '{http://schemas.openxmlformats.org/drawingml/2006/main}'
SWIFT = r'''
import Foundation
import SwiftSlides

func create(_ image: URL) throws -> Presentation {
    var strong = TextStyle(font: .init(family: "Arial", size: 24, eastAsianFamily: "Yu Gothic"), bold: true, italic: true, underline: .double, color: .theme(.accent2).darkened(by: 0.25))
    strong.strikethrough = .single; strong.capitalization = .small; strong.spacing = 1.5; strong.highlight = .rgb("FFFF00"); strong.outline = .init(color: .rgb("112233"), width: 0.5)
    var raised = TextStyle(); raised.baselineOffset = 0.3
    var style = ParagraphStyle(alignment: .left, level: 1, leftMargin: 36, indent: -18, lineSpacing: .percentage(1.2), spaceBefore: .points(6), spaceAfter: .points(3), bullet: .numbered("arabicPeriod", start: 3))
    style.tabStops = [.init(120), .init(240, alignment: .decimal)]
    var text = TextBody(paragraphs: [
        .init(runs: [.init("強調", style: strong), .init("と通常\n改行のあと"), .init("2", style: raised), .init("リンク", link: .external("https://example.com/?a=1&b=2"))], style: style),
        .init(runs: [.init("ページ "), .init(field: .init(.slideNumber, cachedText: "2"))])
    ])
    text.autofit = .shrinkText(scale: 0.9); text.columnCount = 2; text.columnSpacing = 18; text.verticalAlignment = .center; text.insets = .init(9)
    var slide = Slide(name: "作成", notes: .init("架空のノート"), background: .solid(.theme(.background2)))
    slide.addShape(.roundedRectangle(cornerRadius: 0.2), frame: .init(x: 40, y: 40, width: 420, height: 160), fill: .solid(.theme(.accent1).lightened(by: 0.6).opacity(0.8)), text: text, name: "書式")
    slide.elements[0].stroke = .init(color: .black, width: 2.5, dash: .dashDot); slide.elements[0].stroke?.cap = .round; slide.elements[0].stroke?.join = .bevel
    slide.elements[0].rotation = 5; slide.elements[0].alternativeText = "図形の代替文"
    slide.addShape(.ellipse, frame: .init(x: 500, y: 40, width: 80, height: 80), fill: Fill.none, stroke: Stroke.none, name: "隠した図形"); slide.elements[1].isHidden = true
    var head = TableCell("見出し", fill: .solid(.theme(.accent1)), borders: .init(top: .init(color: .black, width: 3), right: Stroke.none, diagonalDown: .init(color: .blue, width: 1))); head.verticalAlignment = .bottom
    var table = Table(columnWidths: [150, 100], rowHeights: [40, 40], rows: [[head, .init("B")], [.init("C"), .init("D")]], style: .mediumAccent1); table.showsFirstColumn = true
    slide.addTable(table, frame: .init(x: 40, y: 240, width: 250, height: 80))
    slide.addLine(from: .init(x: 700, y: 300), to: .init(x: 500, y: 200), stroke: .init(color: .blue, width: 2, startArrow: .oval, endArrow: .stealth))
    slide.addImage(try .init(contentsOf: image), frame: .init(x: 500, y: 320, width: 100, height: 100), alternativeText: "架空の画像")
    let child = Element(name: "子", content: .shape(.init(.triangle)), frame: .init(x: 10, y: 10, width: 40, height: 40))
    slide.elements.append(.init(name: "組", content: .group(.init(children: [child], childFrame: .init(x: 0, y: 0, width: 100, height: 100))), frame: .init(x: 700, y: 320, width: 200, height: 200)))
    return Presentation(slides: [Slide(name: "表紙"), slide, try appearance(image)], metadata: .init(title: "作成の検証"))
}
func appearance(_ image: URL) throws -> Slide {
    var slide = Slide(name: "見た目", background: .gradient(.init(from: .white, to: .theme(.accent1).lightened(by: 0.8), angle: 90)))
    let left = slide.addShape(frame: .init(x: 40, y: 40, width: 140, height: 60), fill: .gradient(.init(kind: .linear(angle: 45), stops: [.init(0, .theme(.accent1)), .init(0.4, .white), .init(1, .theme(.accent2))])), text: .init("線形"), name: "線形")
    let right = slide.addShape(.ellipse, frame: .init(x: 300, y: 120, width: 120, height: 80), fill: .gradient(.radial(from: .white, to: .theme(.accent3))), text: .init("放射"), name: "放射")
    slide.addShape(.diamond, frame: .init(x: 460, y: 40, width: 100, height: 80), fill: .pattern(.init(.percent50, foreground: .theme(.accent4), background: .white)), name: "模様")
    slide.addShape(frame: .init(x: 600, y: 40, width: 120, height: 80), fill: .image(.init(try .init(contentsOf: image), mode: .tile(scaleX: 0.5, scaleY: 0.5, offset: .init(x: 0, y: 0)))), name: "画像の塗り")
    slide.elements[0].effects = .init(shadow: .init(), glow: .init(color: .theme(.accent2).opacity(0.4), radius: 6))
    slide.elements[1].effects = .init(reflection: .init()); slide.elements[1].stroke = .init(fill: .gradient(.init(from: .black, to: .blue)), width: 3)
    slide.elements[2].effects = .init(innerShadow: .init(), softEdgeRadius: 2)
    var outline = ShapePath(size: .init(width: 100, height: 60))
    outline.move(to: .init(x: 0, y: 30)); outline.addCurve(to: .init(x: 100, y: 30), control1: .init(x: 30, y: -20), control2: .init(x: 70, y: 80)); outline.addLine(to: .init(x: 100, y: 60))
    outline.addArc(radiusX: 50, radiusY: 10, startAngle: 0, sweepAngle: 180); outline.close()
    slide.addShape(.init(outline), frame: .init(x: 760, y: 40, width: 150, height: 90), fill: .solid(.theme(.accent5)), name: "自由曲線")
    var picture = try Image(contentsOf: image); picture.crop = .init(top: 0.1, left: 0.25, bottom: 0, right: 0.125); picture.mask = .roundedRectangle(cornerRadius: 0.2); picture.adjustments = .init(opacity: 0.8, brightness: 0.1, contrast: -0.2)
    slide.addImage(picture, frame: .init(x: 40, y: 240, width: 120, height: 90), alternativeText: "切り抜いた画像"); slide.elements[5].name = "切り抜き"; slide.elements[5].stroke = .init(color: .black, width: 2)
    let vector = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><circle cx=\"5\" cy=\"5\" r=\"4\" fill=\"#C00000\"/></svg>".utf8)
    slide.addImage(try .init(svg: vector, fallback: Data(contentsOf: image)), frame: .init(x: 200, y: 240, width: 80, height: 80), alternativeText: "SVG"); slide.elements[6].name = "SVG"
    var table = Table(columnWidths: [80, 80, 80], rowHeights: [30, 30, 30], rows: [["A", "B", "C"], ["D", "E", "F"], ["G", "H", "I"]].map { $0.map { TableCell($0) } })
    // LibreOfficeは、結合が最終行まで届く表の位置と文字を失う。python-pptxで作った表でも同じ。
    try table.merge(.init(rows: 0..<2, columns: 0..<2)); try table.insertRows(at: 1); table[0, 2].fill = .gradient(.init(from: .white, to: .theme(.accent6)))
    slide.addTable(table, frame: .init(x: 460, y: 240, width: 240, height: 120))
    var style = TextStyle(font: .init(size: 32), bold: true); style.fill = .gradient(.init(from: .theme(.accent1), to: .theme(.accent2))); style.effects = .init(shadow: .init())
    slide.addText("飾り文字", frame: .init(x: 40, y: 380, width: 300, height: 60), style: style, name: "飾り文字")
    try slide.addConnector(from: .edge(.right, of: left), to: .edge(.top, of: right), stroke: .init(color: .black, width: 2, endArrow: .triangle)); slide.elements[9].name = "折れ線"
    try slide.addConnector(from: .edge(.bottom, of: left), to: .edge(.left, of: right), geometry: .straightConnector); slide.elements[10].name = "直線"
    return slide
}
func edit(_ source: URL, _ image: URL) throws -> Presentation {
    var p = try Presentation(contentsOf: source)
    try p.slides[0].elements[0].editText { text in
        let run = text.paragraphs[0].runs[0]; var first = run, second = run
        first.content = .text("前半"); second.content = .text("後半"); second.style.color = .rgb("C00000")
        text.paragraphs[0].runs.replaceSubrange(0..<1, with: [first, second]); text.paragraphs.append(.init("追加した段落"))
    }
    for index in p.slides[0].elements.indices {
        if p.slides[0].elements[index].table != nil {
            try p.slides[0].elements[index].editTable { table in
                table.rows.append(table.columnWidths.map { _ in TableCell("追加行") }); table.rowHeights.append(30)
                table[0, 0].borders.bottom = .init(color: .rgb("C00000"), width: 3)
            }
        }
        if p.slides[0].elements[index].image != nil { p.slides[0].elements[index].content = .image(try .init(contentsOf: image)) }
    }
    p.slides[0].elements[1].fill = .gradient(.init(from: .theme(.accent3), to: .white)); p.slides[0].elements[1].effects = .init(shadow: .init()); p.slides[0].notes = .init("変更したノート")
    return p
}
let folder = URL(filePath: CommandLine.arguments[1]), image = URL(filePath: CommandLine.arguments[3])
let created = try create(image), edited = try edit(URL(filePath: CommandLine.arguments[2]), image)
for (name, p) in [("created.pptx", created), ("edited.pptx", edited)] {
    let result = try p.write(to: folder.appending(path: name))
    precondition(result.warnings.isEmpty, "\(result.warnings)")
}
var macros = edited; macros.macroProject = .init(data: Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data("fictional".utf8), contentType: "application/vnd.ms-office.vbaProject")
_ = try macros.write(to: folder.appending(path: "macros.pptm"), as: .pptm)
var plain = try Presentation(contentsOf: folder.appending(path: "macros.pptm")); plain.macroProject = nil
_ = try plain.write(to: folder.appending(path: "without-macros.pptx"), as: .pptx)
'''


def check_created(path, resaved=False):
    deck = Presentation(path)
    assert len(deck.slides) == 3
    shapes = {s.name: s for s in deck.slides[1].shapes}
    text = shapes['書式'].text_frame
    assert text.paragraphs[0].text.replace('\v', '\n') == '強調と通常\n改行のあと2リンク', repr(text.paragraphs[0].text)
    run = text.paragraphs[0].runs[0]
    assert run.font.bold and run.font.italic and run.font.size.pt == 24
    tables = [s for s in deck.slides[1].shapes if s.has_table]
    assert [[c.text for c in row.cells] for row in tables[0].table.rows] == [['見出し', 'B'], ['C', 'D']]
    assert deck.slides[1].notes_slide.notes_text_frame.text == '架空のノート'
    assert any(s.shape_type == MSO_SHAPE_TYPE.GROUP and len(s.shapes) == 1 for s in deck.slides[1].shapes)
    assert any(s.shape_type == MSO_SHAPE_TYPE.PICTURE for s in deck.slides[1].shapes)
    if resaved:
        return
    shape = shapes['書式']
    assert abs(shape.adjustments[0] - 0.2) < 1e-6 and shape.rotation == 5 and shape.line.width.pt == 2.5
    assert [r.hyperlink.address for r in text.paragraphs[0].runs if r.hyperlink.address] == ['https://example.com/?a=1&b=2']
    properties = run._r.find(A + 'rPr')
    assert [properties.get(k) for k in ('u', 'strike', 'cap', 'spc')] == ['dbl', 'sngStrike', 'small', '150']
    # DrawingMLが定める順序。違うとPowerPointが修復を求める。
    order = ['ln', 'noFill', 'solidFill', 'gradFill', 'effectLst', 'highlight', 'uLn', 'latin', 'ea', 'cs', 'sym', 'hlinkClick', 'extLst']
    names = [etree.QName(n).localname for n in properties]
    assert names == sorted(names, key=order.index), names
    assert [b.start_num if hasattr(b, 'start_num') else b.get('startAt') for b in text._txBody.iter(A + 'buAutoNum')] == ['3']


def check_order(root):
    # DrawingMLが定める順序。
    orders = {
        'spPr': ['xfrm', 'custGeom', 'prstGeom', 'noFill', 'solidFill', 'gradFill', 'blipFill', 'pattFill', 'grpFill', 'ln', 'effectLst', 'effectDag', 'scene3d', 'sp3d', 'extLst'],
        'effectLst': ['blur', 'fillOverlay', 'glow', 'innerShdw', 'outerShdw', 'prstShdw', 'reflection', 'softEdge'],
        'gradFill': ['gsLst', 'lin', 'path', 'tileRect'], 'pattFill': ['fgClr', 'bgClr'], 'blipFill': ['blip', 'srcRect', 'tile', 'stretch'],
        'custGeom': ['avLst', 'gdLst', 'ahLst', 'cxnLst', 'rect', 'pathLst'], 'cNvCxnSpPr': ['cxnSpLocks', 'stCxn', 'endCxn', 'extLst'],
        'tcPr': ['lnL', 'lnR', 'lnT', 'lnB', 'lnTlToBr', 'lnBlToTr', 'cell3D', 'noFill', 'solidFill', 'gradFill', 'blipFill', 'pattFill', 'grpFill', 'headers', 'extLst'],
    }
    for node in root.iter(etree.Element):
        order = orders.get(etree.QName(node).localname)
        if order:
            names = [etree.QName(n).localname for n in node]
            assert names == sorted(names, key=order.index), (node.tag, names)


def check_appearance(path, resaved=False):
    slide = Presentation(path).slides[2]
    shapes = {s.name: s for s in slide.shapes}
    assert shapes['SVG'].shape_type == MSO_SHAPE_TYPE.PICTURE
    # LibreOfficeは、形で切り抜いた画像を画像で塗った図形として保存する。
    assert next(shapes['切り抜き']._element.iter(A + 'blip')) is not None
    table = [s for s in slide.shapes if s.has_table][0].table
    origin = table.cell(0, 0)
    assert origin.is_merge_origin and (origin.span_height, origin.span_width) == (3, 2) and table.cell(2, 1).is_spanned and origin.text == 'A'
    assert [table.cell(row, 2).text for row in range(4)] == ['C', '', 'F', 'I']
    assert shapes['線形'].fill.type == MSO_FILL_TYPE.GRADIENT and shapes['自由曲線'].shape_type == MSO_SHAPE_TYPE.FREEFORM
    assert shapes['飾り文字'].text_frame.text == '飾り文字'
    ends = {name: [shapes[name]._element.find('.//' + A + tag) for tag in ('stCxn', 'endCxn')] for name in ('折れ線', '直線')}
    for name, (start, end) in ends.items():
        assert int(start.get('id')) == shapes['線形'].shape_id and int(end.get('id')) == shapes['放射'].shape_id, name
    if resaved:
        return
    check_order(slide._element)
    picture = shapes['切り抜き']
    assert picture.shape_type == MSO_SHAPE_TYPE.PICTURE and picture.auto_shape_type == MSO_SHAPE.ROUNDED_RECTANGLE
    assert abs(picture.crop_left - 0.25) < 1e-6 and abs(picture.crop_right - 0.125) < 1e-6
    assert [stop.position for stop in shapes['線形'].fill.gradient_stops] == [0, 0.4, 1]
    assert shapes['模様'].fill.type == MSO_FILL_TYPE.PATTERNED and shapes['画像の塗り'].fill.type == MSO_FILL_TYPE.PICTURE
    assert [(s.get('idx'), e.get('idx')) for s, e in ends.values()] == [('3', '0'), ('2', '2')]
    line = shapes['直線']
    assert [round(v.pt) for v in (line.begin_x, line.begin_y, line.end_x, line.end_y)] == [110, 100, 300, 160]


def check_macros(folder):
    with zipfile.ZipFile(folder / 'macros.pptm') as file:
        assert 'ppt/vbaProject.bin' in file.namelist() and b'macroEnabled.main+xml' in file.read('[Content_Types].xml')
    with zipfile.ZipFile(folder / 'without-macros.pptx') as file:
        assert not any(b'vba' in file.read(n).lower() for n in file.namelist() if n.endswith(('.rels', '[Content_Types].xml')))
    check_edited(folder / 'without-macros.pptx', FIXTURES / 'python-pptx.pptx')


def check_edited(path, original, resaved=False):
    deck, source = Presentation(path), Presentation(original)
    assert len(deck.slides) == len(source.slides)
    paragraphs = deck.slides[0].shapes[0].text_frame.paragraphs
    assert paragraphs[0].text.startswith('前半後半') and paragraphs[-1].text == '追加した段落'
    table, before = ([s for s in d.slides[0].shapes if s.has_table][0].table for d in (deck, source))
    assert len(table.rows) == len(before.rows) + 1 and all(c.text == '追加行' for c in table.rows[len(before.rows)].cells)
    assert [[c.text for c in r.cells] for r in list(table.rows)[:-1]] == [[c.text for c in r.cells] for r in before.rows]
    assert deck.slides[0].notes_slide.notes_text_frame.text == '変更したノート'
    if not resaved:
        chart, old = ([s for s in d.slides[1].shapes if s.has_chart][0].chart for d in (deck, source))
        assert chart.part.blob == old.part.blob and chart.part.chart_workbook.xlsx_part.blob == old.part.chart_workbook.xlsx_part.blob
        fonts = [source.slides[0].shapes[0].text_frame.paragraphs[0].runs[0].font] + [r.font for r in paragraphs[0].runs[:2]]
        assert len({(f.size, f.bold, f.name) for f in fonts}) == 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--libreoffice', action='store_true')
    parser.add_argument('--keep', type=Path)
    args = parser.parse_args()
    original = FIXTURES / 'python-pptx.pptx'
    with tempfile.TemporaryDirectory(prefix='swiftslides-authoring-') as folder:
        temp = Path(folder)
        (temp / 'Sources/Authoring').mkdir(parents=True)
        (temp / 'Sources/Authoring/main.swift').write_text(SWIFT)
        (temp / 'Package.swift').write_text('// swift-tools-version: 6.4\nimport PackageDescription\n'
            'let package = Package(name: "Authoring", platforms: [.macOS(.v14)], dependencies: [.package(name: "SwiftSlides", path: %s)],\n'
            '    targets: [.executableTarget(name: "Authoring", dependencies: [.product(name: "SwiftSlides", package: "SwiftSlides")])],\n'
            '    swiftLanguageModes: [.v6])\n' % json.dumps(str(ROOT)))
        subprocess.run(['swift', 'run', '--package-path', str(temp), '--scratch-path', str(ROOT / '.build/authoring-interop'),
                        'Authoring', str(temp), str(original), str(FIXTURES / 'fixture.png')], check=True)
        check_created(temp / 'created.pptx')
        check_appearance(temp / 'created.pptx')
        check_macros(temp)
        check_edited(temp / 'edited.pptx', original)
        print('Authoring: python-pptx checks passed for created, edited and macro-enabled decks')
        if args.keep:
            args.keep.mkdir(parents=True, exist_ok=True)
            for name in ['created.pptx', 'edited.pptx', 'macros.pptm', 'without-macros.pptx']:
                shutil.copyfile(temp / name, args.keep / name)
        if args.libreoffice:
            mac = Path('/Applications/LibreOffice.app/Contents/MacOS/soffice')
            soffice = shutil.which('soffice') or (str(mac) if mac.exists() else None)
            if not soffice:
                raise RuntimeError('LibreOffice is required for this requested check')
            out = temp / 'resaved'
            subprocess.run([soffice, '-env:UserInstallation=' + (temp / 'profile').as_uri(), '--headless', '--convert-to',
                            'pptx:Impress MS PowerPoint 2007 XML', '--outdir', str(out), str(temp / 'created.pptx'), str(temp / 'edited.pptx')], check=True, timeout=120)
            check_created(out / 'created.pptx', resaved=True)
            check_appearance(out / 'created.pptx', resaved=True)
            check_edited(out / 'edited.pptx', original, resaved=True)
            print('Authoring: LibreOffice resave checks passed')


if __name__ == '__main__':
    main()
