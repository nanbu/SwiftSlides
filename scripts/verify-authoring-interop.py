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
from pathlib import Path

from lxml import etree
from pptx import Presentation
from pptx.enum.shapes import MSO_SHAPE_TYPE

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
    return Presentation(slides: [Slide(name: "表紙"), slide], metadata: .init(title: "作成の検証"))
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
    p.slides[0].elements[1].fill = .solid(.theme(.accent3)); p.slides[0].notes = .init("変更したノート")
    return p
}
let folder = URL(filePath: CommandLine.arguments[1]), image = URL(filePath: CommandLine.arguments[3])
let created = try create(image), edited = try edit(URL(filePath: CommandLine.arguments[2]), image)
for (name, p) in [("created.pptx", created), ("edited.pptx", edited)] {
    let result = try p.write(to: folder.appending(path: name))
    precondition(result.warnings.isEmpty, "\(result.warnings)")
}
'''


def check_created(path, resaved=False):
    deck = Presentation(path)
    assert len(deck.slides) == 2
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
        check_edited(temp / 'edited.pptx', original)
        print('Authoring: python-pptx checks passed for a created and an edited deck')
        if args.libreoffice:
            mac = Path('/Applications/LibreOffice.app/Contents/MacOS/soffice')
            soffice = shutil.which('soffice') or (str(mac) if mac.exists() else None)
            if not soffice:
                raise RuntimeError('LibreOffice is required for this requested check')
            out = temp / 'resaved'
            subprocess.run([soffice, '-env:UserInstallation=' + (temp / 'profile').as_uri(), '--headless', '--convert-to',
                            'pptx:Impress MS PowerPoint 2007 XML', '--outdir', str(out), str(temp / 'created.pptx'), str(temp / 'edited.pptx')], check=True, timeout=120)
            check_created(out / 'created.pptx', resaved=True)
            check_edited(out / 'edited.pptx', original, resaved=True)
            print('Authoring: LibreOffice resave checks passed')
        if args.keep:
            args.keep.mkdir(parents=True, exist_ok=True)
            for name in ['created.pptx', 'edited.pptx']:
                shutil.copyfile(temp / name, args.keep / name)


if __name__ == '__main__':
    main()
