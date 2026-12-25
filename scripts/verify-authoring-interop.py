#!/usr/bin/env python3
"""Create and edit a deck through the public API, then check it with python-pptx.

--libreoffice also resaves every output with LibreOffice; --keep copies the
outputs to a folder so that they can be opened in PowerPoint; --schema-dir
validates every part against the public OOXML schemas and --keynote-schema-dir
validates every .keyx package against Apple's schemas (neither is bundled).
"""
import argparse
import importlib.util
import io
import json
import re
import shutil
import struct
import subprocess
import tempfile
import zipfile
from pathlib import Path

from lxml import etree
from pptx import Presentation
from pptx.enum.chart import XL_CHART_TYPE
from pptx.enum.dml import MSO_FILL_TYPE
from pptx.enum.shapes import MSO_SHAPE, MSO_SHAPE_TYPE, PP_PLACEHOLDER
from pptx.util import Inches

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / 'Tests/SwiftSlidesTests/Fixtures'
A = '{http://schemas.openxmlformats.org/drawingml/2006/main}'
C = '{http://schemas.openxmlformats.org/drawingml/2006/chart}'
R = '{http://schemas.openxmlformats.org/officeDocument/2006/relationships}'
MC = '{http://schemas.openxmlformats.org/markup-compatibility/2006}'
OUTPUTS = ['created.pptx', 'edited.pptx', 'charts.pptx', 'chart-edited.pptx', 'charts-edited.pptx', 'layouts.pptx', 'template.pptx', 'motion.pptx', 'motion-edited.pptx',
           'objects.pptx', 'review.pptx', 'review-classic.pptx', 'review-edited.pptx']
KEYX_OUTPUTS = [name.removesuffix('.pptx') + '.keyx' for name in OUTPUTS]
ODP_OUTPUTS = ['created.odp', 'charts.odp', 'layouts.odp', 'objects.odp', 'review.odp', 'odp-edited.odp']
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
let chartKinds: [Chart.Kind] = [.column, .bar, .line, .area, .pie, .doughnut, .scatter, .bubble, .radar, .stock]
func charts() throws -> Presentation {
    var slides: [Slide] = []
    func add(_ name: String, _ chart: Chart) { var slide = Slide(name: name); slide.addChart(chart, frame: .init(x: 60, y: 60, width: 840, height: 420), alternativeText: name); slides.append(slide) }
    for kind in chartKinds {
        var chart = Chart(kind, title: "グラフ \(kind.rawValue)", categories: ["1Q", "2Q & 3Q", "4Q"])
        switch kind {
        case .scatter, .bubble: chart.categories = []; for n in 1...2 { chart.addSeries(points: (1...3).map { .init(x: Double($0), y: Double($0 * n), size: kind == .bubble ? Double($0) : nil) }, name: "点\(n)"); chart.series[n - 1].marker = kind == .scatter ? .init(.diamond, size: 9) : nil }
        case .stock: for (name, base) in [("高値", 30.0), ("安値", 10), ("終値", 20)] { chart.addSeries(values: [base, base + 2, base - 1], name: name) }
        default: chart.addSeries(values: [12, 15.5, nil], name: "売上"); if kind != .pie { chart.addSeries(values: [4, -2, 6], name: "費用 <税込>") }
        }
        chart.legend = .init(.bottom); add(kind.rawValue, chart)
    }
    for grouping in [Chart.Grouping.stacked, .percentStacked] { var chart = Chart(.column, grouping: grouping, categories: ["A", "B"]); chart.addSeries(values: [1, 2], name: "一"); chart.addSeries(values: [3, 4], name: "二"); add("column \(grouping.rawValue)", chart) }
    var mixed = Chart(.column, title: "売上と利益率", categories: ["1Q", "2Q", "3Q"]); mixed.addSeries(values: [120, 135, 150], name: "売上"); mixed.addSeries(values: [0.08, 0.09, 0.12], name: "利益率", kind: .line, axis: .secondary)
    mixed.secondaryValueAxis.numberFormat = "0%"; mixed.titleStyle = .init(font: .init(size: 20), bold: true); mixed.valueAxis.title = "百万円"; mixed.valueAxis.minimum = 0; mixed.valueAxis.maximum = 200; mixed.valueAxis.majorUnit = 50
    mixed.series[0].fill = .gradient(.init(from: .theme(.accent1), to: .white)); mixed.series[0].pointStyles = [1: .init(fill: .solid(.rgb("C00000")))]; mixed.series[0].labels = .init(position: .outsideEnd); mixed.series[0].trendlines = [.init(.linear, showsEquation: true)]
    mixed.series[0].errorBars = .init(.percentage(0.1)); mixed.series[1].marker = .init(.circle, size: 8); mixed.series[1].isSmoothed = true; mixed.columnGap = 0.8; mixed.legend = .init(.top); mixed.textStyle = .init(font: .init(size: 12)); mixed.plotFill = .solid(.theme(.background2)); add("組合せ", mixed)
    var dated = Chart(.line, categories: .dates((1...3).map { .init(year: 2026, month: $0, day: 1) })); dated.addSeries(values: [1, 3, 2], name: "日次"); add("日付", dated)
    var nested = Chart(.column, categories: .nested([["東", "1Q"], ["東", "2Q"], ["西", "1Q"]])); nested.addSeries(values: [1, 2, 3], name: "地域"); add("階層", nested)
    return .init(slides: slides)
}
/// python-pptxが作ったグラフの値と、作ったグラフの種類・系列を変える。
func editCharts(_ source: URL) throws -> (Presentation, Presentation) {
    var foreign = try Presentation(contentsOf: source), own = try Presentation(data: charts().write().data)
    let index = foreign.slides[1].elements.firstIndex { $0.chart != nil }!
    try foreign.slides[1].elements[index].editChart { chart in
        if case .values(var values) = chart.series[0].data { values[0] = 99.5; chart.series[0].data = .values(values) }
        chart.series[0].name = "変えた系列"; chart.title = "変えた題名"
    }
    try own.slides[0].elements[0].editChart { $0.addSeries(values: [7, 8, 9], name: "追加"); $0.title = nil }
    try own.slides[1].elements[0].editChart { $0.kind = .line }
    return (foreign, own)
}
/// 標準のレイアウトへ中身を入れ、レイアウトの切り替えと、マスターの変更を加える。
func layouts(_ image: URL) throws -> Presentation {
    var p = Presentation(metadata: .init(title: "レイアウトの検証")); let picture = try Image(contentsOf: image)
    p.theme.colors.accent1 = .rgb("1779C4"); p.theme.titleFont.supplementalFamilies["Jpan"] = "游ゴシック"
    try p.addSlide(layout: .title) { try $0.setText("年間計画", in: .title); try $0.setText("架空の会社", in: .subtitle) }
    try p.addSlide(layout: .titleAndContent) { try $0.setText("要点", in: .title); try $0.setText("一つめ\n二つめ", in: .content); try $0.setText("社外秘", in: .footer); try $0.setText("2", in: .slideNumber) }
    try p.addSlide(layout: .sectionHeader) { try $0.setText("第1章", in: .title); try $0.setText("現状", in: .content) }
    try p.addSlide(layout: .twoContent) { slide in
        var chart = Chart(.column, categories: ["1Q", "2Q"]); chart.addSeries(values: [3, 5], name: "売上")
        try slide.setText("比較", in: .title); try slide.setContent(.image(picture), in: .index(1)); try slide.setContent(.chart(chart), in: .index(2))
    }
    try p.addSlide(layout: .titleAndContent) { try $0.setText("表", in: .title); try $0.setContent(.table(.init(columnWidths: [200, 200], rowHeights: [30, 30], rows: [[.init("項目"), .init("値")], [.init("A"), .init("1")]])), in: .content) }
    var photo = SlideLayout(name: "写真と説明", kind: nil); photo.background = .solid(.theme(.background2))
    photo.addPlaceholder(.init(.title), frame: .init(x: 40, y: 30, width: 880, height: 70)); photo.addPlaceholder(.init(.picture, index: 13), frame: .init(x: 40, y: 120, width: 400, height: 360), prompt: "写真を入れる")
    let caption = photo.addPlaceholder(.init(.body, index: 14), frame: .init(x: 480, y: 120, width: 440, height: 360), prompt: "説明")
    for index in photo.elements.indices where photo.elements[index].id == caption { try photo.elements[index].editText { $0.levelStyles = [.init(paragraph: .init(leftMargin: 0, indent: 0, bullet: Bullet.none), text: .init(font: .init(size: 18), color: .theme(.accent1)))] } }
    p.masters[0].layouts.append(photo)
    try p.addSlide(layout: .named("写真と説明")) { try $0.setText("写真", in: .title); try $0.setContent(.image(picture), in: .index(13)); try $0.setText("説明の文", in: .index(14)) }
    let moved = try p.addSlide(layout: .twoContent) { try $0.setText("移したスライド", in: .title); try $0.setText("左", in: .index(1)); try $0.setText("右", in: .index(2)) }
    try p.changeLayout(ofSlide: moved, to: .titleAndContent)
    try p.addSlide(); return p
}
/// python-pptxのひな型を使って、スライドを入れ替える。
func template(_ source: URL) throws -> Presentation {
    var p = try Presentation(contentsOf: source)
    p.slides.removeAll(); p.theme.colors.accent1 = .rgb("C00000"); p.masters[0].bodyStyles[0].text.bold = true
    try p.editLayout(.title) { $0.name = "表紙"; $0.background = .solid(.theme(.accent1).lightened(by: 0.8)) }
    try p.addSlide(layout: .title) { try $0.setText("2027年度の計画", in: .title) }
    try p.addSlide(layout: .titleAndContent) { try $0.setText("要点", in: .title); try $0.setText("一つめ\n二つめ", in: .content) }
    return p
}
/// 一枚に一つの効果、組み合わせた順番、切り替え、動画と音声。中身は架空のbytesで、再生はできない。
func motion(_ image: URL) throws -> Presentation {
    var p = Presentation(metadata: .init(title: "動きの検証")); let picture = try Image(contentsOf: image), box = Rect(x: 360, y: 220, width: 240, height: 100)
    var path = ShapePath(size: .widescreen); path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: 240, y: 60)); path.addCurve(to: .init(x: -120, y: 0), control1: .init(x: 200, y: 160), control2: .init(x: 0, y: 160))
    let entrances: [SlideAnimation.Preset] = [.appear, .fade, .zoom, .flyIn(from: .bottom), .wipe(from: .left), .float(from: .bottom)]
    let effects: [SlideAnimation.Effect] = entrances.flatMap { [.entrance($0), .exit($0)] } + [.emphasis(.pulse), .emphasis(.spin(degrees: 360)), .emphasis(.scale(1.5)), .emphasis(.fillColor(.theme(.accent2))), .emphasis(.textColor(.rgb("C00000"))), .emphasis(.opacity(0.5)), .motion(path)]
    let transitions: [SlideTransition.Effect] = [.cut, .fade, .dissolve, .push(from: .right), .wipe(from: .top), .cover(from: .left), .uncover(from: .bottom), .morph(), .morph(by: .word)]
    for (index, effect) in effects.enumerated() {
        var slide = Slide(name: "効果\(index)"); let id = slide.addShape(frame: box, fill: .solid(.theme(.accent1)), text: .init("効果\(index)"))
        slide.addAnimation(effect, to: id); slide.transition = .init(transitions[index % transitions.count], duration: index % 2 == 0 ? .milliseconds(800) : nil, advancesAfter: index == 3 ? .seconds(2) : nil); p.slides.append(slide)
    }
    var order = Slide(name: "順番"); let a = order.addShape(frame: .init(x: 40, y: 40, width: 200, height: 80), fill: .solid(.theme(.accent1)), text: .init("押すと右が出る")), b = order.addShape(frame: .init(x: 280, y: 40, width: 200, height: 80), fill: .solid(.theme(.accent2)), text: .init("右"))
    let list = order.addText("一つめ\n二つめ\n三つめ", frame: .init(x: 40, y: 160, width: 400, height: 160))
    var chart = Chart(.column, categories: ["1Q", "2Q"]); chart.addSeries(values: [3, 5], name: "売上"); chart.addSeries(values: [2, 4], name: "費用"); let graph = order.addChart(chart, frame: .init(x: 480, y: 160, width: 420, height: 300))
    order.addAnimation(.entrance(.fade), to: a, start: .afterPrevious); order.addAnimation(.emphasis(.pulse), to: a, start: .afterPrevious); order.addAnimation(.entrance(.wipe(from: .left)), to: list, textBuild: .byParagraph)
    order.addAnimation(.init(.entrance(.fade), target: .chart(.bySeries, of: graph))); order.addAnimation(.entrance(.fade), to: b, start: .onClickOf(a)); p.slides.append(order)
    var media = Slide(name: "動画と音声"), video = Media.Playback(start: .automatically, loops: true, volume: 0.5); video.trimStart = .seconds(1); video.fadeIn = .milliseconds(500); video.bookmarks = [.init("見どころ", at: .seconds(2))]
    media.addMedia(.init(video: .init(data: Data("fictional video".utf8), contentType: "video/mp4"), poster: picture, playback: video), frame: .init(x: 40, y: 60, width: 480, height: 270), alternativeText: "操作の実演")
    media.addMedia(.init(audio: .init(data: Data("fictional audio".utf8), contentType: "audio/mpeg"), icon: picture, playback: .init(start: .afterPrevious)), frame: .init(x: 560, y: 60, width: 40, height: 40)); p.slides.append(media)
    return p
}
/// python-pptxが作った動画の設定を変え、写真と動きを足し、複製する。
func editMotion(_ source: URL) throws -> Presentation {
    var p = try Presentation(contentsOf: source); let index = p.slides[0].elements.firstIndex { $0.media != nil }!
    try p.slides[0].elements[index].editMedia { $0.playback.volume = 0.25; $0.playback.start = .automatically }
    let id = p.slides[0].addText("動く文字", frame: .init(x: 40, y: 400, width: 300, height: 40)); p.slides[0].addAnimation(.entrance(.fade), to: id, start: .withPrevious)
    p.slides[0].transition = .init(.fade, duration: .milliseconds(700)); let copy = try p.duplicateSlide(id: p.slides[0].id)
    try p.editSlide(id: copy) { slide in try slide.removeElement(id: slide.elements.first { $0.media != nil }!.id) }
    return p
}
func objects(_ image: URL, model: URL) throws -> Presentation {
    let title = Rect(x: 60, y: 20, width: 840, height: 50), frame = Rect(x: 60, y: 100, width: 840, height: 380); var p = Presentation()
    var solid = Slide(); solid.addText("立体・リンク・装飾", frame: title)
    for (i, camera) in [Scene3D.Camera.front, .perspectiveFront, .isometricTopUp].enumerated() {
        let id = solid.addShape(.roundedRectangle, frame: Rect(x: 80 + Double(i) * 290, y: 160, width: 220, height: 160), fill: .solid(.theme(.accent1)), text: .init("立体\(i + 1)"), name: "立体\(i + 1)")
        try solid.editElement(id: id) { $0.shape3D = Shape3D(topBevel: .init(.softRound, width: 12, height: 8), depth: 24, material: .metal); $0.shape3D?.depthColor = .theme(.accent2); if i > 0 { $0.scene3D = .init(camera: camera, rotation: i == 1 ? .init(x: 10, y: 320, z: 0) : nil, lightRig: .soft) } }
    }
    let link = solid.addShape(frame: Rect(x: 80, y: 400, width: 220, height: 60), text: .init("リンク"), name: "リンク"), jump = solid.addShape(frame: Rect(x: 370, y: 400, width: 220, height: 60), text: .init("二枚目へ"), name: "移動")
    let picture = solid.addImage(try Image(contentsOf: image), frame: Rect(x: 660, y: 400, width: 60, height: 60))
    var math = Slide(); math.addText("数式", frame: title)
    try solid.editElement(id: link) { $0.link = .external("https://example.com/?a=1&b=2") }; try solid.editElement(id: jump) { $0.link = .slide(math.id) }; try solid.editElement(id: picture) { $0.isDecorative = true; $0.name = "飾り" }
    for (i, latex) in [#"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#, #"\sum_{k=1}^{n} k = \frac{n(n+1)}{2}"#, #"\lim_{x \to 0} \frac{\sin x}{x} = 1"#, #"A = \begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}"#].enumerated() {
        math.addEquation(try Equation(latex: latex), frame: Rect(x: 60, y: 90 + Double(i) * 95, width: 840, height: 85), style: .init(font: .init(size: 28), color: i == 1 ? .theme(.accent2) : nil))
    }
    let sentence = math.addText("面積は", frame: Rect(x: 60, y: 480, width: 840, height: 40), name: "文中"); try math.editElement(id: sentence) { try $0.editText { $0.paragraphs[0].runs += [.init(equation: try Equation(latex: #"\pi r^2"#, display: .inline)), .init("です")] } }
    p.slides = [solid, math]
    let tree = ShapeDiagram.Node("本部", children: [.init("営業", children: [.init("東"), .init("西")]), .init("開発")])
    for diagram in [ShapeDiagram(.process, nodes: [.init("受付", children: [.init("確認")]), .init("審査"), .init("契約")]), .init(.cycle, nodes: ["計画", "実行", "評価", "改善", "共有"].map { .init($0) }), .init(.hierarchy, nodes: [tree], spacing: 40), .init(.list, nodes: [.init("目的", children: [.init("成長")]), .init("手段")])] {
        var slide = Slide(); slide.addText(diagram.kind.rawValue, frame: title); let id = try slide.addShapeDiagram(diagram, frame: frame); try slide.editElement(id: id) { $0.name = "図解" }; p.slides.append(slide)
    }
    // 面ごとに色の違う、横長の箱。向きの順番を見分けられる。
    var models = Slide(); models.addText("3Dモデル", frame: title); let poster = try Image(contentsOf: image)
    for (i, rotation) in [Scene3D.Rotation(), .init(x: 20, y: 30), .init(x: 90, y: 90)].enumerated() {
        let id = models.addModel3D(.init(try Asset(contentsOf: model), poster: poster, rotation: rotation), frame: Rect(x: 60 + Double(i) * 290, y: 140, width: 260, height: 260), alternativeText: "箱")
        try models.editElement(id: id) { $0.name = "箱\(i + 1)" }
    }
    p.slides.append(models)
    return p
}
func review() -> Presentation {
    let day = Date(timeIntervalSince1970: 1_790_000_000), author = SlideComment.Author("架空 花子", initials: "花"); var slide = Slide()
    let id = slide.addText("確かめる文字", frame: Rect(x: 60, y: 60, width: 600, height: 60)); slide.addComment("スライドへの指摘", author: author, created: day)
    let comment = slide.addComment("図形への指摘\n二行目", author: author, created: day, on: .element(id)); try! slide.editComment(id: comment) { $0.replies.append(.init("直しました", author: "架空 太郎", created: day.addingTimeInterval(60))); $0.isResolved = true }
    var second = Slide(); second.addText("二枚目", frame: Rect(x: 60, y: 60, width: 600, height: 60)); return Presentation(slides: [slide, second])
}
/// 既存の図解の文字と、保存済みのコメントを直す。
func reviewEdited(_ diagram: URL) throws -> Presentation {
    var p = try Presentation(contentsOf: diagram); let index = p.slides[0].elements.firstIndex { $0.diagram != nil }!
    try p.slides[0].elements[index].editDiagram { $0.nodes[0].text = .init("申込の受付"); $0.nodes[1].children[1].text = .init("上限額"); $0.nodes[3].text = .init("納品") }
    p.slides[0].addComment("図解の文字を直した", author: "架空 花子", created: Date(timeIntervalSince1970: 1_790_000_000), on: .element(p.slides[0].elements[index].id)); return p
}
let folder = URL(filePath: CommandLine.arguments[1]), image = URL(filePath: CommandLine.arguments[3])
let created = try create(image), edited = try edit(URL(filePath: CommandLine.arguments[2]), image)
let (foreignChart, ownChart) = try editCharts(URL(filePath: CommandLine.arguments[2]))
_ = try review().write(to: folder.appending(path: "review-classic.pptx"), options: .init(losses: .report, commentStyle: .classic))
for (name, p) in [("objects.pptx", try objects(image, model: folder.appending(path: "box.glb"))), ("review.pptx", review()), ("review-edited.pptx", try reviewEdited(URL(filePath: CommandLine.arguments[2]).deletingLastPathComponent().appending(path: "smartart.pptx"))), ("created.pptx", created), ("edited.pptx", edited), ("charts.pptx", try charts()), ("chart-edited.pptx", foreignChart), ("charts-edited.pptx", ownChart), ("layouts.pptx", try layouts(image)), ("template.pptx", try template(URL(filePath: CommandLine.arguments[2]))), ("motion.pptx", try motion(image)), ("motion-edited.pptx", try editMotion(folder.appending(path: "movie.pptx")))] {
    let result = try p.write(to: folder.appending(path: name))
    // 系列を増やすと埋込ブックを作り直し、書き換えの警告だけが出る。
    precondition(result.warnings.allSatisfy { name == "charts-edited.pptx" && $0.code == .rewrittenContent || name == "template.pptx" && $0.code == .orphanedParts }, "\(result.warnings)")
}
// ODPへの書き出しと、LibreOfficeが保存したODPの編集・変換。
for name in ["created", "charts", "layouts", "objects", "review"] {
    _ = try Presentation(contentsOf: folder.appending(path: name + ".pptx")).write(to: folder.appending(path: name + ".odp"), as: .odp, options: .init(losses: .report))
}
// Keynoteの交換用の形式への書き出し。
for name in CommandLine.arguments[4...] { _ = try Presentation(contentsOf: folder.appending(path: name)).write(to: folder.appending(path: name).deletingPathExtension().appendingPathExtension("keyx"), as: .keyx, options: .init(losses: .report)) }
let odpSource = try Data(contentsOf: URL(filePath: CommandLine.arguments[2]).deletingLastPathComponent().appending(path: "libreoffice.odp"))
var odp = try Presentation(data: odpSource)
let unchangedODP = try odp.write(); _ = try odp.write(to: folder.appending(path: "odp-converted.pptx"), as: .pptx, options: .init(losses: .report))
precondition(unchangedODP.data == odpSource)
if case .shape(var shape) = odp.slides[0].elements[1].content { shape.text!.paragraphs.append(.init("追加した段落")); odp.slides[0].elements[1].content = .shape(shape) }
odp.slides[0].elements[3].fill = .solid(.rgb("CC0011"))
if case .table(var table) = odp.slides[0].elements[4].content { table.rows[1][1].text = .init("変更"); try table.insertRows(at: 2); table.rows[2] = table.columnWidths.map { _ in TableCell("追加行") }; odp.slides[0].elements[4].content = .table(table) }
if case .chart(var chart) = odp.slides[1].elements[0].content, case .values(var values) = chart.series[0].data { values[0] = 77.5; chart.series[0].data = .values(values); odp.slides[1].elements[0].content = .chart(chart) }
odp.slides[0].notes!.paragraphs = [.init("変更したノート")]; odp.slides.append({ var slide = Slide(name: "追加"); slide.addText("追加したスライド", frame: Rect(x: 60, y: 30, width: 600, height: 40)); return slide }())
_ = try odp.write(to: folder.appending(path: "odp-edited.odp"))
var macros = edited; macros.macroProject = .init(data: Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data("fictional".utf8), contentType: "application/vnd.ms-office.vbaProject")
_ = try macros.write(to: folder.appending(path: "macros.pptm"), as: .pptm)
var plain = try Presentation(contentsOf: folder.appending(path: "macros.pptm")); plain.macroProject = nil
_ = try plain.write(to: folder.appending(path: "without-macros.pptx"), as: .pptx)
'''


def make_box(path, size=(2, 1, 0.5)):
    """A box whose six faces have different colors: +z blue, -z orange, +x green, -x yellow, +y red, -y gray."""
    colors = [(0.1, 0.3, 0.8), (0.9, 0.5, 0.1), (0.1, 0.6, 0.2), (0.9, 0.8, 0.1), (0.8, 0.1, 0.1), (0.5, 0.5, 0.5)]
    faces = [((0, 0, 1), (1, 0, 0), (0, 1, 0)), ((0, 0, -1), (-1, 0, 0), (0, 1, 0)), ((1, 0, 0), (0, 0, -1), (0, 1, 0)),
             ((-1, 0, 0), (0, 0, 1), (0, 1, 0)), ((0, 1, 0), (1, 0, 0), (0, 0, -1)), ((0, -1, 0), (1, 0, 0), (0, 0, 1))]
    position = [[(n[i] + a * u[i] + b * v[i]) * size[i] / 2 for i in range(3)] for n, u, v in faces for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    normal = [n for n, _, _ in faces for _ in range(4)]
    index = [4 * f + i for f in range(6) for i in (0, 1, 2, 0, 2, 3)]
    binary = b''.join(struct.pack('<3f', *v) for v in position + normal) + struct.pack('<36H', *index)
    root = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': [0]}], 'nodes': [{'mesh': 0}],
            'meshes': [{'primitives': [{'attributes': {'POSITION': 0, 'NORMAL': 1}, 'indices': 2 + f, 'material': f} for f in range(6)]}],
            'materials': [{'pbrMetallicRoughness': {'baseColorFactor': [*c, 1], 'metallicFactor': 0, 'roughnessFactor': 0.8}} for c in colors],
            'buffers': [{'byteLength': len(binary)}],
            'bufferViews': [{'buffer': 0, 'byteOffset': 0, 'byteLength': 288}, {'buffer': 0, 'byteOffset': 288, 'byteLength': 288}, {'buffer': 0, 'byteOffset': 576, 'byteLength': 72}],
            'accessors': [{'bufferView': 0, 'componentType': 5126, 'count': 24, 'type': 'VEC3', 'min': [-v / 2 for v in size], 'max': [v / 2 for v in size]},
                          {'bufferView': 1, 'componentType': 5126, 'count': 24, 'type': 'VEC3'}]
                         + [{'bufferView': 2, 'byteOffset': 12 * f, 'componentType': 5123, 'count': 6, 'type': 'SCALAR'} for f in range(6)]}
    text = json.dumps(root).encode()
    text += b' ' * (-len(text) % 4)
    path.write_bytes(struct.pack('<3I', 0x46546c67, 2, 28 + len(text) + len(binary)) + struct.pack('<2I', len(text), 0x4e4f534a) + text
                     + struct.pack('<2I', len(binary), 0x004e4942) + binary)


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


def charts_of(path):
    return [s.chart for slide in Presentation(path).slides for s in slide.shapes if s.has_chart]


def workbook_values(chart):
    # 埋込ブックを、作成に使ったライブラリとは別に読む。
    main = '{http://schemas.openxmlformats.org/spreadsheetml/2006/main}'
    with zipfile.ZipFile(io.BytesIO(chart.part.chart_workbook.xlsx_part.blob)) as book:
        strings = [''.join(t.text or '' for t in item.iter(main + 't')) for item in etree.fromstring(book.read('xl/sharedStrings.xml'))] if 'xl/sharedStrings.xml' in book.namelist() else []
        sheet = next(n for n in book.namelist() if n.startswith('xl/worksheets/sheet'))
        cells = {}
        for cell in etree.fromstring(book.read(sheet)).iter(main + 'c'):
            text = ''.join(t.text or '' for t in cell.iter(main + 't')) if cell.get('t') == 'inlineStr' else cell.findtext(main + 'v')
            if text is not None:
                cells[cell.get('r')] = strings[int(text)] if cell.get('t') == 's' else text
        return cells


def check_workbook(chart):
    # 表示用のキャッシュと、式が指すセルが一致する。
    cells, count = workbook_values(chart), 0
    for reference in chart._chartSpace.iter(C + 'strRef', C + 'numRef'):
        sheet, area = reference.findtext(C + 'f').rsplit('!', 1)
        first, _, last = area.replace('$', '').partition(':')
        column, start = re.fullmatch(r'([A-Z]+)([0-9]+)', first).groups()
        for point in reference.iter(C + 'pt'):
            value, cell = point.findtext(C + 'v'), cells[column + str(int(start) + int(point.get('idx')))]
            assert value == cell or float(value) == float(cell), (reference.findtext(C + 'f'), value, cell)
            count += 1
    assert count > 0


def check_charts(path, resaved=False):
    found = charts_of(path)
    assert len(found) == 15, len(found)
    kinds = [XL_CHART_TYPE.COLUMN_CLUSTERED, XL_CHART_TYPE.BAR_CLUSTERED, XL_CHART_TYPE.LINE_MARKERS, XL_CHART_TYPE.AREA, XL_CHART_TYPE.PIE, XL_CHART_TYPE.DOUGHNUT, XL_CHART_TYPE.XY_SCATTER, XL_CHART_TYPE.BUBBLE, XL_CHART_TYPE.RADAR_MARKERS, None,
             XL_CHART_TYPE.COLUMN_STACKED, XL_CHART_TYPE.COLUMN_STACKED_100, XL_CHART_TYPE.COLUMN_CLUSTERED, XL_CHART_TYPE.LINE_MARKERS, XL_CHART_TYPE.COLUMN_CLUSTERED]
    if not resaved:
        for index, (chart, kind) in enumerate(zip(found, kinds)):
            check_workbook(chart)
            if kind is not None:
                assert chart.chart_type in (kind, XL_CHART_TYPE.LINE if kind == XL_CHART_TYPE.LINE_MARKERS else kind), (index, chart.chart_type)
    assert list(found[0].plots[0].categories) == ['1Q', '2Q & 3Q', '4Q']
    assert [(s.name, tuple(s.values)) for s in found[0].plots[0].series] == [('売上', (12.0, 15.5, None)), ('費用 <税込>', (4.0, -2.0, 6.0))]
    assert [tuple(s.values) for s in found[6].plots[0].series] == [(1.0, 2.0, 3.0), (2.0, 4.0, 6.0)]
    assert len(found[12].plots) == 2 and found[12].chart_title.text_frame.text == '売上と利益率'
    assert [len(c.plots[0].categories.levels) for c in (found[0], found[14])] == [0, 2] or resaved


def check_edited_charts(folder, original):
    chart, before = (charts_of(p)[0] for p in (folder / 'chart-edited.pptx', original))
    names = [s.name for s in before.plots[0].series]
    assert [s.name for s in chart.plots[0].series] == ['変えた系列'] + names[1:] and chart.chart_title.text_frame.text == '変えた題名'
    assert tuple(chart.plots[0].series[0].values)[0] == 99.5 and tuple(chart.plots[0].series[0].values)[1:] == tuple(before.plots[0].series[0].values)[1:]
    check_workbook(chart)
    own = charts_of(folder / 'charts-edited.pptx')
    assert [s.name for s in own[0].plots[0].series] == ['売上', '費用 <税込>', '追加'] and not own[0].has_title
    assert own[1].chart_type in (XL_CHART_TYPE.LINE, XL_CHART_TYPE.LINE_MARKERS)
    for chart in own:
        check_workbook(chart)


def check_layouts(path, resaved=False):
    deck = Presentation(path)
    slides, names = list(deck.slides), [l.name for l in deck.slide_layouts]
    assert len(slides) == 8
    def text(index):
        return [s.text_frame.text for s in slides[index].placeholders if s.has_text_frame]
    assert text(0)[:2] == ['年間計画', '架空の会社'] and text(1)[:2] == ['要点', '一つめ\n二つめ'] and '第1章' in text(2)
    assert any(s.has_chart for s in slides[3].shapes) and any(s.has_table for s in slides[4].shapes)
    assert any(s.has_text_frame and s.text_frame.text == '右' for s in slides[6].shapes)
    if resaved:
        return
    assert names == ['Title Slide', 'Title and Content', 'Section Header', 'Two Content', 'Title Only', 'Blank', '写真と説明']
    assert [s.slide_layout.name for s in slides] == [names[i] for i in (0, 1, 2, 3, 1, 6, 1, 5)]
    assert [p.placeholder_format.type for p in slides[0].placeholders] == [PP_PLACEHOLDER.CENTER_TITLE, PP_PLACEHOLDER.SUBTITLE]
    # 位置は書かず、レイアウトから継承する。
    title = slides[1].shapes.title
    assert title._element.spPr.find(A + 'xfrm') is None and title.width == slides[1].slide_layout.placeholders[0].width
    picture = [p for p in slides[5].placeholders if p.placeholder_format.idx == 13][0]
    assert picture.image.blob and picture.width == slides[5].slide_layout.placeholders[1].width and picture.crop_top + picture.crop_left > 0
    fixed = [s for s in slides[6].shapes if s.has_text_frame and s.text_frame.text == '右'][0]
    assert not fixed.is_placeholder and fixed.width > 0


def check_template(path, original, resaved=False):
    deck, source = Presentation(path), Presentation(original)
    slides = list(deck.slides)
    assert len(slides) == 2 and slides[0].shapes.title.text == '2027年度の計画'
    # LibreOfficeは枠の番号を振り直す。
    assert '一つめ\n二つめ' in [p.text for p in slides[1].placeholders if resaved or p.placeholder_format.idx == 1]
    if not resaved:
        assert [l.name for l in deck.slide_layouts][1:] == [l.name for l in source.slide_layouts][1:] and deck.slide_layouts[0].name == '表紙'
        with zipfile.ZipFile(path) as after, zipfile.ZipFile(original) as before:
            for name in before.namelist():
                if 'slideLayouts/slideLayout' in name and not name.endswith('slideLayout1.xml'):
                    assert after.read(name) == before.read(name), name


P = '{http://schemas.openxmlformats.org/presentationml/2006/main}'


def make_movie(path, poster):
    deck = Presentation()
    slide = deck.slides.add_slide(deck.slide_layouts[6])
    slide.shapes.add_movie(io.BytesIO(b'another fictional video'), Inches(1), Inches(1), Inches(4), Inches(3), poster_frame_image=str(poster), mime_type='video/mp4')
    deck.save(path)


def effects_of(slide):
    return [n for n in slide._element.iter(P + 'cTn') if n.get('presetClass')]


def check_motion(path, resaved=False):
    slides = list(Presentation(path).slides)
    assert len(slides) == 21
    singles = [[(e.get('presetClass'), int(e.get('presetID') or 0)) for e in effects_of(s)] for s in slides[:19]]
    presets = [1, 10, 53, 2, 22, 42]
    expected = [(kind, n) for n in presets for kind in ('entr', 'exit')] + [('emph', n) for n in (26, 8, 6, 1, 3, 9)]
    # LibreOfficeは脈動・上昇などを別の番号で保存し直すので、種類と数だけを比べる。
    if resaved:
        assert [s[0][0] for s in singles[:18]] == [k for k, _ in expected] and all(len(s) == 1 for s in singles)
    else:
        assert [s[0] for s in singles[:18]] == expected and singles[18][0][0] == 'path', singles
    assert len(effects_of(slides[19])) == 2 + 3 + 3 + 1
    video, audio = [s for s in slides[20].shapes]
    assert video.shape_type == MSO_SHAPE_TYPE.MEDIA and audio is not None
    if not resaved:
        assert video.media_type is not None and [n.get('delay') for n in slides[19]._element.iter(P + 'cond') if n.getparent().getparent().get('nodeType') == 'interactiveSeq' and n.get('evt') == 'onClick']
    for slide in slides:
        shapes = {str(s.shape_id) for s in slide.shapes}
        assert all(n.get('spid') in shapes for n in slide._element.iter(P + 'spTgt'))


def check_motion_edited(path, resaved=False):
    slides = list(Presentation(path).slides)
    movies = [[s for s in slide.shapes if s.shape_type == MSO_SHAPE_TYPE.MEDIA] for slide in slides]
    assert len(slides) == 2 and [len(m) for m in movies] == [1, 0] and all(len(effects_of(s)) >= 1 for s in slides)
    if not resaved:
        assert [n.get('vol') for n in slides[0]._element.iter(P + 'cMediaNode')] == ['25000'] and not list(slides[1]._element.iter(P + 'video'))


M = '{http://schemas.openxmlformats.org/officeDocument/2006/math}'


def check_objects(path, resaved=False):
    slides = Presentation(path).slides
    shapes = {s.name: s for s in slides[0].shapes}
    assert shapes['リンク'].click_action.hyperlink.address == 'https://example.com/?a=1&b=2'
    assert shapes['移動'].click_action.target_slide.slide_id == slides[1].slide_id
    for number in (1, 2, 3):
        assert next(shapes['立体%d' % number]._element.iter(A + 'sp3d')) is not None and next(shapes['立体%d' % number]._element.iter(A + 'scene3d')) is not None
    groups = [next(s for s in slide.shapes if s.shape_type == MSO_SHAPE_TYPE.GROUP) for slide in list(slides)[2:6]]
    texts = [[s.text_frame.text for s in g.shapes if s.has_text_frame and s.text_frame.text] for g in groups]
    assert texts == [['受付\n確認', '審査', '契約'], ['計画', '実行', '評価', '改善', '共有'], ['本部', '営業', '東', '西', '開発'], ['目的\n成長', '手段']], texts
    assert [sum(s._element.tag.endswith('}cxnSp') for s in g.shapes) for g in groups] == [2, 5, 4, 0]
    if resaved:
        # 3Dモデルを読まないアプリには、代わりの画像が見える。
        assert len([s for s in slides[6].shapes if s.shape_type == MSO_SHAPE_TYPE.PICTURE]) == 3
        return
    for slide in slides:
        check_order(slide._element)
    boxes = list(slides[6]._element.iter(MC + 'AlternateContent'))
    assert len(boxes) == 3 and all(len(box) == 2 and box[0].get('Requires') == 'am3d' and len(list(box[1].iter('{*}pic'))) == 1 for box in boxes)
    targets = {slides[6].part.rels[n.get(R + 'embed')].target_part.content_type for box in boxes for n in box[0].iter('{*}model3d')}
    assert targets == {'model/gltf.binary'}, targets
    formulas = list(slides[1]._element.iter(M + 'oMath'))
    assert len(formulas) == 5 and [sum(1 for _ in f.iter(M + tag)) for f, tag in zip(formulas, ('rad', 'nary', 'limLow', 'm'))] == [1, 1, 1, 1]
    assert len(list(slides[1]._element.iter(MC + 'AlternateContent'))) == 5
    decorative = [n for n in shapes['飾り']._element.iter('{*}decorative')]
    assert len(decorative) == 1 and decorative[0].get('val') == '1' and not list(shapes['リンク']._element.iter('{*}decorative'))


def check_review(folder):
    def parts(name):
        with zipfile.ZipFile(folder / name) as file:
            return {n: file.read(n) for n in file.namelist()}
    text = lambda files, kind: [''.join(etree.fromstring(v).itertext()) for n, v in sorted(files.items()) if re.search(kind, n)]
    new, classic, edited = parts('review.pptx'), parts('review-classic.pptx'), parts('review-edited.pptx')
    kinds = lambda files: set(re.findall(r'application/vnd\.[\w.-]*(?:comments|authors|commentAuthors)\+xml', files['[Content_Types].xml'].decode()))
    assert kinds(new) == {'application/vnd.ms-powerpoint.comments+xml', 'application/vnd.ms-powerpoint.authors+xml'}, kinds(new)
    assert kinds(classic) == {'application/vnd.openxmlformats-officedocument.presentationml.' + k + '+xml' for k in ('comments', 'commentAuthors')}, kinds(classic)
    threaded = text(new, r'(?i)comments?/?[^/]*\.xml$')
    assert len(threaded) == 1 and all(t in threaded[0] for t in ('スライドへの指摘', '図形への指摘', '二行目', '直しました'))
    assert any('図形への指摘' in t for t in text(classic, r'(?i)comments?/?[^/]*\.xml$'))
    # 図解は、データと表示用の図形を同じ文字に直す。
    for kind in ('data', 'drawing'):
        found = text(edited, r'^ppt/diagrams/%s\d' % kind)[0]
        assert all(t in found for t in ('申込の受付', '上限額', '納品', '契約')) and '[テキスト]' not in found, (kind, found)


def check_schema(paths, directory, original):
    schemas, count = {}, 0
    for name in ('pml.xsd', 'dml-main.xsd', 'dml-chart.xsd', 'dml-diagram.xsd', 'sml.xsd'):
        tree = etree.parse(str(directory / name))
        schemas[tree.getroot().get('targetNamespace')] = etree.XMLSchema(tree)
    with zipfile.ZipFile(original) as archive:
        source = {archive.read(n) for n in archive.namelist()}
    # 原本がもともと持つ違反（python-pptxの負の軸番号）は、変えずに残すので数えない。
    inherited = set()
    for data in source:
        node = etree.fromstring(data) if data.lstrip().startswith(b'<') else None
        schema = schemas.get(etree.QName(node).namespace) if node is not None else None
        if schema is not None and not schema.validate(node):
            inherited |= {e.message for e in schema.error_log}
    def check(archive, label):
        nonlocal count
        for part in archive.namelist():
            data = archive.read(part)
            if part.endswith('.xlsx') and data not in source:
                check(zipfile.ZipFile(io.BytesIO(data)), label + ' / ' + part)
            if not part.endswith('.xml') or data in source:
                continue
            node = etree.fromstring(data)
            # Excelも書く`xml:space`は、公開スキーマの文字列型にない。
            for item in node.iter('{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t'):
                item.attrib.pop('{http://www.w3.org/XML/1998/namespace}space', None)
            # 互換用の選択肢は、新しい側を仕様の木に置いて調べる。
            for choice in list(node.iter(MC + 'AlternateContent')):
                fallback = choice.find(MC + 'Fallback')
                parent, position = choice.getparent(), choice.getparent().index(choice)
                parent.remove(choice)
                for child in reversed(list(fallback if fallback is not None else [])):
                    parent.insert(position, child)
            schema = schemas.get(etree.QName(node).namespace)
            if schema is not None:
                errors = [] if schema.validate(node) else [e.message for e in schema.error_log if e.message not in inherited]
                assert not errors, (label, part, errors[:5])
                count += 1
    for path in paths:
        with zipfile.ZipFile(path) as archive:
            check(archive, path.name)
    assert count > 0
    print('Authoring: %d changed or created parts are valid against the OOXML schemas' % count)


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


def values_of(chart):
    """The numbers of every series, in any order: LibreOffice groups the series of a chart by type."""
    series = chart.part._element.iter(C + 'ser')
    return sorted([float(v.text) for box in ser if box.tag in (C + 'val', C + 'yVal') for v in box.iter(C + 'v')] for ser in series)


def summary(path):
    """What must survive any format: texts, tables, charts and notes of every slide."""
    def walk(shapes):
        for shape in shapes:
            yield from walk(shape.shapes) if shape.shape_type == MSO_SHAPE_TYPE.GROUP else [shape]
    result = []
    for slide in Presentation(path).slides:
        shapes = list(walk(slide.shapes))
        texts = sorted(' '.join(s.text_frame.text.split()) for s in shapes if s.has_text_frame and s.text_frame.text.strip())
        tables = [[[c.text for c in row.cells] for row in s.table.rows] for s in shapes if getattr(s, 'has_table', False) and s.has_table]
        charts = [values_of(s.chart) for s in shapes if getattr(s, 'has_chart', False) and s.has_chart]
        notes = ' '.join(slide.notes_slide.notes_text_frame.text.split()) if slide.has_notes_slide and slide.notes_slide.notes_text_frame is not None else ''
        result.append({'texts': texts, 'tables': tables, 'charts': charts, 'notes': notes})
    return result


def check_odp_package(path):
    """The package rules of ODF that a reader relies on before it parses any content."""
    office = '{urn:oasis:names:tc:opendocument:xmlns:office:1.0}'
    manifest = '{urn:oasis:names:tc:opendocument:xmlns:manifest:1.0}'
    with zipfile.ZipFile(path) as z:
        first = z.infolist()[0]
        assert (first.filename, first.compress_type, first.extra) == ('mimetype', zipfile.ZIP_STORED, b'')
        assert z.read('mimetype') == b'application/vnd.oasis.opendocument.presentation'
        listed = {e.get(manifest + 'full-path') for e in etree.fromstring(z.read('META-INF/manifest.xml'))}
        parts = {n for n in z.namelist() if not n.endswith('/') and n != 'mimetype' and not n.startswith('META-INF/')}
        assert parts <= listed and {n for n in listed if not n.endswith('/')} <= parts, (path.name, parts ^ listed)
        for name in parts:
            if name.endswith('.xml'):
                root = etree.fromstring(z.read(name))
                names = [e.get('{urn:oasis:names:tc:opendocument:xmlns:style:1.0}name') for e in root.iterfind(office + 'automatic-styles/')]
                families = [e.get('{urn:oasis:names:tc:opendocument:xmlns:style:1.0}family') for e in root.iterfind(office + 'automatic-styles/')]
                assert len(set(zip(names, families))) == len(names), (path.name, name)


def check_odp(folder, converted):
    """`converted` holds what LibreOffice read from every ODP, saved again as PPTX."""
    for name in ['created', 'charts', 'layouts', 'review']:
        ours, theirs = summary(folder / (name + '.pptx')), summary(converted / (name + '.pptx'))
        assert len(ours) == len(theirs), name
        for i, (a, b) in enumerate(zip(ours, theirs)):
            # LibreOffice writes a placeholder such as <number> as the cached text of a slide number field.
            b['texts'] = [re.sub(r'<(番号|number)>', str(i + 1), t) for t in b['texts']]
            assert a == b, (name, i, a, b)
    # LibreOffice exports equations and pictures of models differently, so only the slides and plain texts are compared.
    ours, theirs = summary(folder / 'objects.pptx'), summary(converted / 'objects.pptx')
    assert len(ours) == len(theirs) and ours[2:] == theirs[2:], (ours[2:], theirs[2:])
    edited = summary(converted / 'odp-edited.pptx')
    assert len(edited) == 3 and edited[2]['texts'] == ['追加したスライド'] and '顧客集中 追加した段落' in edited[0]['texts']
    assert edited[0]['notes'] == '変更したノート' and edited[1]['charts'][0][0][0] == 77.5
    assert edited[0]['tables'][0][1][1] == '変更' and edited[0]['tables'][0][2] == ['追加行'] * 3
    fills = [s.fill.fore_color.rgb for s in Presentation(converted / 'odp-edited.pptx').slides[0].shapes if s.has_text_frame and s.text_frame.text == '実行']
    assert [str(f) for f in fills] == ['CC0011']


def check_keyx(folder, schema_dir):
    """Read every .keyx package on our own and compare it with what python-pptx reads from the PPTX."""
    spec = importlib.util.spec_from_file_location('verify_keyx', ROOT / 'scripts/verify-keyx.py')
    keyx = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(keyx)
    schemas = keyx.Schemas(schema_dir) if schema_dir else None
    words = lambda text: ''.join(text.split())
    def contains(long, short):
        rest = iter(long)
        return len(long) - len(short) <= 8 and all(c in rest for c in short)
    for name in OUTPUTS:
        main = keyx.check(folder / (name.removesuffix('.pptx') + '.keyx'), schemas)
        ours, theirs = main['slides'], summary(folder / name)
        assert len(ours) == len(theirs), name
        for i, (slide, expected) in enumerate(zip(ours, theirs)):
            texts, tables, charts = [], [], []
            for kind, value, _ in keyx.objects([c['object'] for c in slide['contents'] if c.get('placeholder_info', {}).get('defined', {}).get('is_visible', True)]):
                if kind == 'table':
                    tables.append([[words(c.get('value', '')) for c in row['cells']] for row in value['content']])
                elif kind == 'chart':
                    rows = [[c['number'] for c in row['values'] if c != 'empty'] for row in value['data']['rows']]
                    charts.append(([n for row in rows for n in row], any(k.startswith('value_axis') for k in value)))
                elif 'text' in value:
                    runs = [c.get('run') or c['hyperlink']['run'] for p in value['text']['paragraphs'] for c in p.get('contents', [])]
                    texts.append(words(''.join(r['string'] for r in runs)))
            # python-pptx does not see fields, equations and diagrams, whose texts are in the package.
            missing = [t for t in map(words, expected['texts']) if t not in texts and not any(contains(o, t) for o in texts)]
            assert not missing, (name, i, missing, texts)
            assert tables == [[[words(c) for c in row] for row in table] for table in expected['tables']], (name, i, tables, expected['tables'])
            assert len(charts) == len(expected['charts']), (name, i)
            for a, b in zip(charts, expected['charts']):
                # Pie and doughnut charts keep one series. Scatter charts also hold the horizontal values.
                kept = [all(n in a[0] for n in series) for series in b]
                assert all(kept) if a[1] else any(kept), (name, i, a, b)
            assert ''.join(words(c['run']['string']) for p in slide.get('note', {}).get('paragraphs', []) for c in p.get('contents', [])) == words(expected['notes']), (name, i)
    print('Authoring: %d keyx packages match python-pptx%s' % (len(OUTPUTS), ' and are valid against the Keynote schemas' if schemas else ''))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--libreoffice', action='store_true')
    parser.add_argument('--keep', type=Path)
    parser.add_argument('--schema-dir', type=Path)
    parser.add_argument('--keynote-schema-dir', type=Path)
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
        make_movie(temp / 'movie.pptx', FIXTURES / 'fixture.png')
        make_box(temp / 'box.glb')
        subprocess.run(['swift', 'run', '--package-path', str(temp), '--scratch-path', str(ROOT / '.build/authoring-interop'),
                        'Authoring', str(temp), str(original), str(FIXTURES / 'fixture.png')] + OUTPUTS, check=True)
        check_created(temp / 'created.pptx')
        check_appearance(temp / 'created.pptx')
        check_macros(temp)
        check_edited(temp / 'edited.pptx', original)
        check_charts(temp / 'charts.pptx')
        check_edited_charts(temp, original)
        check_layouts(temp / 'layouts.pptx')
        check_template(temp / 'template.pptx', original)
        check_motion(temp / 'motion.pptx')
        check_motion_edited(temp / 'motion-edited.pptx')
        check_objects(temp / 'objects.pptx')
        check_review(temp)
        for name in ODP_OUTPUTS:
            check_odp_package(temp / name)
        check_keyx(temp, args.keynote_schema_dir)
        source = summary(temp / 'odp-converted.pptx')
        assert len(source) == 2 and '顧客集中' in source[0]['texts'] and len(source[0]['tables']) == 1 and len(source[1]['charts']) == 1 and source[0]['notes'] == '架空データの提案資料です。'
        if args.schema_dir:
            check_schema([temp / name for name in OUTPUTS], args.schema_dir, original)
        print('Authoring: python-pptx and ODF package checks passed for created, edited, chart, layout, template, motion, object, review and macro-enabled decks')
        if args.keep:
            args.keep.mkdir(parents=True, exist_ok=True)
            for name in OUTPUTS + ODP_OUTPUTS + KEYX_OUTPUTS + ['macros.pptm', 'without-macros.pptx', 'odp-converted.pptx']:
                shutil.copyfile(temp / name, args.keep / name)
        if args.libreoffice:
            mac = Path('/Applications/LibreOffice.app/Contents/MacOS/soffice')
            soffice = shutil.which('soffice') or (str(mac) if mac.exists() else None)
            if not soffice:
                raise RuntimeError('LibreOffice is required for this requested check')
            out = temp / 'resaved'
            subprocess.run([soffice, '-env:UserInstallation=' + (temp / 'profile').as_uri(), '--headless', '--convert-to',
                            'pptx:Impress MS PowerPoint 2007 XML', '--outdir', str(out)] + [str(temp / name) for name in OUTPUTS], check=True, timeout=120)
            check_created(out / 'created.pptx', resaved=True)
            check_appearance(out / 'created.pptx', resaved=True)
            check_edited(out / 'edited.pptx', original, resaved=True)
            check_charts(out / 'charts.pptx', resaved=True)
            check_layouts(out / 'layouts.pptx', resaved=True)
            check_template(out / 'template.pptx', original, resaved=True)
            check_motion(out / 'motion.pptx', resaved=True)
            check_motion_edited(out / 'motion-edited.pptx', resaved=True)
            check_objects(out / 'objects.pptx', resaved=True)
            opened = temp / 'from-odp'
            subprocess.run([soffice, '-env:UserInstallation=' + (temp / 'profile').as_uri(), '--headless', '--convert-to',
                            'pptx:Impress MS PowerPoint 2007 XML', '--outdir', str(opened)] + [str(temp / name) for name in ODP_OUTPUTS], check=True, timeout=120)
            check_odp(temp, opened)
            print('Authoring: LibreOffice resave and ODP checks passed')


if __name__ == '__main__':
    main()
