import Foundation
import Testing
import SwiftSlides

private let frame = Rect(x: 60, y: 60, width: 200, height: 80)
private func png() throws -> Image { try Image(data: fixture("fixture.png")) }
/// 中身を解釈しないので、架空のbytesでよい。
private let movie = Asset(data: Data("架空の動画".utf8), contentType: "video/mp4")
private let song = Asset(data: Data("架空の音声".utf8), contentType: "audio/mpeg")
private let chime = Asset(data: Data("RIFF架空WAVE".utf8), contentType: "audio/wav")
private func text(_ lines: [String], levels: [Int?] = []) -> TextBody {
    .init(paragraphs: lines.enumerated().map { index, line in var p = Paragraph(line); if index < levels.count { p.style.level = levels[index] }; return p })
}
private func rewritten(_ data: Data, _ edit: (inout [String: Data]) throws -> Void) throws -> Data { var p = try parts(data); try edit(&p); return try ZIPWriter.write(p, compress: true) }
private func replaced(_ data: Data, _ pairs: [(String, String)]) throws -> Data {
    try rewritten(data) { parts in
        let path = "ppt/slides/slide1.xml"; var xml = String(decoding: try #require(parts[path]), as: UTF8.self)
        for (old, new) in pairs { #expect(xml.contains(old), "\(old)"); xml = xml.replacingOccurrences(of: old, with: new) }
        parts[path] = Data(xml.utf8)
    }
}
private func timing(_ data: Data) throws -> MarkupNode { try #require(slideRoot(data).child("timing")) }
private func kinds(_ data: Data) throws -> [String] { try timing(data).descendants("cTn").compactMap { $0.attr("presetClass") == nil ? nil : $0.attr("nodeType") } }
private func expectSame(_ a: Presentation, _ b: Presentation) throws {
    let x = try content(a), y = try content(b)
    #expect(x.count == y.count)
    for (s, t) in zip(x, y) {
        #expect(s.transition == t.transition); #expect(s.animations.count == t.animations.count); for (i, j) in zip(s.animations, t.animations) { #expect(i == j) }
        for (e, f) in zip(s.elements, t.elements) { #expect(e == f) }
    }
}
/// 書いた時間構造の番号が重複せず、参照がすべて残っている。
private func expectSoundTiming(_ data: Data, _ path: String = "ppt/slides/slide1.xml") throws {
    let root = try slideRoot(data, path); guard let timing = root.child("timing") else { return }
    let ids = timing.descendants("cTn").map { $0.attr("id") ?? "" }, shapes = Set(root.child("cSld")!.descendants("cNvPr").compactMap { $0.attr("id") })
    #expect(!ids.contains("") && Set(ids).count == ids.count)
    #expect(timing.descendants("spTgt").allSatisfy { shapes.contains($0.attr("spid") ?? "") })
    #expect(timing.descendants("tn").allSatisfy { ids.contains($0.attr("val") ?? "") })
    let groups = Set(timing.descendants("cTn").compactMap { clock in clock.attr("grpId").map { "\(clock.descendants("spTgt").first?.attr("spid") ?? "")-\($0)" } })
    let builds = (timing.child("bldLst")?.children ?? []).map { "\($0.attr("spid") ?? "")-\($0.attr("grpId") ?? "")" }
    #expect(Set(builds) == groups && builds.count == groups.count)
}

private let effects: [SlideAnimation.Effect] = {
    var path = ShapePath(size: .widescreen); path.move(to: .init(x: 0, y: 0)); path.addLine(to: .init(x: 120, y: 40)); path.addCurve(to: .init(x: 300, y: 0), control1: .init(x: 180, y: 90), control2: .init(x: 240, y: -30)); path.close()
    let edges: [SlideEdge] = [.left, .right, .top, .bottom]
    let presets: [SlideAnimation.Preset] = [.appear, .fade, .zoom, .float(from: .top), .float(from: .bottom)] + edges.flatMap { [.flyIn(from: $0), .wipe(from: $0)] }
    let emphases: [SlideAnimation.Emphasis] = [.pulse, .spin(degrees: -90), .scale(1.5), .fillColor(.theme(.accent2)), .textColor(.rgb("C00000")), .opacity(0.35)]
    return presets.flatMap { [.entrance($0), .exit($0)] } + emphases.map { .emphasis($0) } + [.motion(path)]
}()
private func hasLength(_ effect: SlideAnimation.Effect) -> Bool { ![.entrance(.appear), .exit(.appear), .emphasis(.opacity(0.35))].contains(effect) }

/// 段階5で保存できる値を広く使う文書。
private func motionDeck() throws -> Presentation {
    var p = Presentation()
    for (index, effect) in effects.enumerated() {
        var slide = Slide(); let id = slide.addShape(frame: frame, fill: .solid(.theme(.accent1)), text: .init("動き\(index)"))
        slide.addAnimation(effect, to: id, duration: hasLength(effect) ? .milliseconds(700) : .zero, delay: .milliseconds(index * 10)); p.slides.append(slide)
    }
    return p
}
/// クリック・同時・後・要素のクリック・段落・チャートを組み合わせたスライド。
private func sequenceSlide() throws -> Slide {
    var slide = Slide()
    let a = slide.addShape(frame: frame, text: .init("A")), b = slide.addText("one two three", frame: .init(x: 60, y: 200, width: 300, height: 40))
    let list = slide.addShape(frame: .init(x: 400, y: 60, width: 300, height: 200), text: text(["一", "一の一", "", "二"], levels: [nil, 1]))
    var data = Chart(.column, categories: ["1月", "2月", "3月"]); data.addSeries(values: [1, 2, 3], name: "売上"); data.addSeries(values: [3, 2, 1], name: "費用")
    let chart = slide.addChart(data, frame: .init(x: 60, y: 280, width: 300, height: 200)), picture = slide.addImage(try png(), frame: .init(x: 760, y: 60, width: 40, height: 40))
    slide.addAnimation(.entrance(.fade), to: a, start: .afterPrevious)
    slide.addAnimation(.entrance(.zoom), to: picture, start: .withPrevious, delay: .milliseconds(250))
    slide.addAnimation(.emphasis(.pulse), to: a, start: .afterPrevious)
    slide.addAnimation(.entrance(.wipe(from: .left)), to: list, textBuild: .byParagraph)
    slide.addAnimation(.init(.emphasis(.textColor(.theme(.accent6))), target: .paragraphs(1...3, of: list), start: .onClick))
    slide.addAnimation(.entrance(.fade), to: b, textBuild: .byWord); slide.addAnimation(.exit(.fade), to: b, textBuild: .byLetter)
    slide.addAnimation(.init(.entrance(.fade), target: .chart(.bySeries, of: chart))); slide.addAnimation(.init(.exit(.fade), target: .chart(.byCategory, of: chart), start: .afterPrevious))
    for value in [SlideAnimation.Repeat.count(2.5), .untilNextClick, .untilEndOfSlide] {
        var spin = SlideAnimation(.emphasis(.spin(degrees: 360)), target: .element(a)); spin.repeats = value; spin.autoreverses = value == .count(2.5); slide.addAnimation(spin)
    }
    slide.addAnimation(.entrance(.fade), to: a, start: .onClickOf(picture)); slide.addAnimation(.exit(.fade), to: b, start: .withPrevious); slide.addAnimation(.exit(.fade), to: a, start: .onClickOf(picture))
    return slide
}
private let transitions: [SlideTransition.Effect] = [.cut, .fade, .dissolve, .morph(), .morph(by: .word), .morph(by: .character)] + [SlideEdge.left, .right, .top, .bottom].flatMap { [.push(from: $0), .wipe(from: $0), .cover(from: $0), .uncover(from: $0)] }

// MARK: 新規作成

@Test func everyEffectIsReadBackAsWritten() throws {
    let p = try motionDeck(), data = try p.write().data, q = try Presentation(data: data)
    try expectSame(p, q)
    for index in p.slides.indices { try expectSoundTiming(data, "ppt/slides/slide\(index + 1).xml") }
    #expect(try q.write().data == data && p.write().data == data)
}
@Test func theOrderOfAnimationsIsReadBackAsWritten() throws {
    let p = Presentation(slides: [try sequenceSlide()]), data = try p.write().data
    try expectSame(p, try Presentation(data: data)); try expectSoundTiming(data)
    // 二の段落は独立したクリック、下の階層は親と一緒に動く。空の段落は動かさない。
    let ranges = try timing(data).descendants("cTn").filter { $0.attr("presetID") == "22" }.map { ($0.descendants("pRg").first?.attr("st") ?? "", $0.attr("nodeType") ?? "") }
    #expect(ranges.map(\.0) == ["0", "1", "3"] && ranges.map(\.1) == ["clickEffect", "withEffect", "clickEffect"])
    // 後の組は、前の組が終わる時刻に始まる。
    let first = try #require(timing(data).descendants("cTn").first { $0.attr("nodeType") == "mainSeq" }?.child("childTnLst")?.children.first?.child("cTn"))
    #expect(first.child("childTnLst")?.children.compactMap { $0.child("cTn")?.child("stCondLst")?.child("cond")?.attr("delay") } == ["0", "750"])
    #expect(first.child("stCondLst")?.children.count == 2)
}
@Test func everyTransitionIsReadBackAsWritten() throws {
    var p = Presentation()
    for (index, effect) in transitions.enumerated() {
        #expect(effect.isAuthorable)
        for duration in [nil, Duration.milliseconds(400 + index)] {
            var slide = Slide(); slide.transition = .init(effect, duration: duration, advancesOnClick: index % 2 == 0, advancesAfter: index % 3 == 0 ? .milliseconds(1500) : nil, sound: index % 4 == 0 ? chime : nil); p.slides.append(slide)
        }
    }
    let data = try p.write().data; try expectSame(p, try Presentation(data: data))
    // 同じ音は一つのパーツにまとめ、長さのない切り替えは互換用の包みを使わない。
    #expect(try parts(data).keys.filter { $0.hasSuffix(".wav") }.count == 1)
    #expect(try slideRoot(data).child("transition") != nil && slideRoot(data, "ppt/slides/slide2.xml").child("transition") == nil)
    // 新しい効果には、古いアプリのためのフェードを添える。
    let morph = try #require(try slideRoot(data, "ppt/slides/slide7.xml").children.first { $0.name == "AlternateContent" })
    #expect(morph.children.map(\.name) == ["Choice", "Fallback"] && morph.children[0].attr("Requires") == "p159" && morph.children[1].child("transition")?.child("fade") != nil)
}
private func mediaDeck() throws -> Presentation {
    var video = Media.Playback(start: .automatically, loops: true, volume: 0.6); video.trimStart = .milliseconds(1200); video.trimEnd = .milliseconds(300); video.fadeIn = .milliseconds(250); video.fadeOut = .milliseconds(500)
    video.isMuted = true; video.hidesWhenStopped = true; video.playsFullScreen = true; video.bookmarks = [.init("見どころ", at: .seconds(3)), .init("終わり", at: .seconds(8))]
    var audio = Media.Playback(start: .afterPrevious); audio.slideCount = 4
    var slide = Slide(), title = "", first = "", second = ""
    title = slide.addText("動画と音声", frame: frame)
    first = slide.addMedia(.init(video: movie, poster: try png(), playback: video), frame: .init(x: 60, y: 160, width: 320, height: 180), alternativeText: "操作の実演")
    slide.addAnimation(.entrance(.fade), to: title, start: .afterPrevious)
    second = slide.addMedia(.init(audio: song, icon: try png(), playback: audio), frame: .init(x: 420, y: 160, width: 40, height: 40))
    slide.addMedia(.init(video: movie, poster: try png()), frame: .init(x: 500, y: 160, width: 160, height: 90))
    slide.addAnimation(.emphasis(.pulse), to: first); slide.addAnimation(.exit(.fade), to: second, start: .withPrevious)
    return Presentation(slides: [slide])
}
@Test func mediaIsReadBackAsWritten() throws {
    let p = try mediaDeck(), result = try p.write(), q = try Presentation(data: result.data)
    #expect(result.warnings.isEmpty); try expectSame(p, q); try expectSoundTiming(result.data)
    // 同じ動画は一つのパーツにまとめ、二種類の関連で指す。
    let files = try parts(result.data); #expect(files.keys.filter { $0.hasSuffix(".mp4") }.count == 1)
    let rels = try MarkupNode.parse(#require(files["ppt/slides/_rels/slide1.xml.rels"]), part: "rels", limits: .init()).children
    #expect(rels.filter { $0.attr("Target")?.hasSuffix(".mp4") == true }.compactMap { $0.attr("Type")?.split(separator: "/").suffix(2).joined(separator: "/") }.sorted() == ["relationships/media", "relationships/video"])
    // 自動で始める動画は一覧に出さず、直前の動作の後に始める音声は位置だけを示す。
    #expect(q.slides[0].animations.map(\.effect) == [.entrance(.fade), .unmodeled(name: "media"), .emphasis(.pulse), .exit(.fade)])
}
@Test func missingPostersAreReplacedAndReported() throws {
    var slide = Slide(); let id = slide.addMedia(.init(video: movie), frame: frame); slide.addMedia(.init(audio: song), frame: frame)
    let p = Presentation(slides: [slide]), result = try p.write(), diagnostics = result.warnings.map { $0.diagnostic(stage: .write) }
    #expect(diagnostics.map(\.code.rawValue) == ["posterSubstituted", "posterSubstituted"] && diagnostics[0].action == .substituted && diagnostics[0].location.elementID == id)
    let q = try Presentation(data: result.data)
    #expect(q.slides[0].elements.allSatisfy { $0.media?.poster != nil })
    #expect(try p.write().data == result.data)
}

// MARK: 既存の編集

@Test func unchangedMotionKeepsEveryByte() throws {
    for p in [Presentation(slides: [try sequenceSlide()]), try mediaDeck()] {
        let data = try p.write().data; var q = try Presentation(data: data); #expect(try q.write().data == data)
        // 位置だけを変えても、時間構造と切り替えのノードは変わらない。
        q.slides[0].elements[0].frame?.x += 10
        let moved = try q.write().data; #expect(try timing(moved).xml == timing(data).xml)
        let before = try parts(data), after = try parts(moved)
        #expect(before.keys.sorted() == after.keys.sorted() && before.filter { after[$0.key] != $0.value }.map(\.key) == ["ppt/slides/slide1.xml"])
    }
}
@Test func editingOneAnimationKeepsTheOthers() throws {
    let source = try replaced(Presentation(slides: [try sequenceSlide()]).write().data, [("presetID=\"53\"", "presetID=\"999\"")])
    var p = try Presentation(data: source); let before = try timing(source)
    let unknown = try #require(p.slides[0].animations.firstIndex { $0.effect == .unmodeled(name: "entr.999") })
    #expect(unknown == 1)
    func nodes(_ timing: MarkupNode) -> [String: String] { Dictionary(uniqueKeysWithValues: timing.descendants("par").compactMap { node in node.child("cTn")?.attr("presetClass") == nil ? nil : (node.child("cTn")!.attr("id")!, node.xml) }) }
    p.slides[0].animations[0].duration = .seconds(2)
    var data = try p.write().data, after = try timing(data); try expectSame(p, try Presentation(data: data)); try expectSoundTiming(data)
    let old = nodes(before), new = nodes(after)
    #expect(old.count == new.count && old.filter { new[$0.key] == $0.value }.count == old.count - 1)
    // 変えたクリックだけ、後の組の開始を計算し直す。
    func delays(_ timing: MarkupNode) -> [String?] { timing.descendants("cTn").filter { $0.attr("presetClass") == nil && $0.attr("nodeType") == nil && $0.attr("dur") == nil }.map { $0.child("stCondLst")?.child("cond")?.attr("delay") } }
    #expect(zip(delays(before), delays(after)).filter { $0 != $1 }.count == 1 && delays(after).contains("2000"))
    // 未解釈の項目も、順番の移動と削除ができる。
    p.slides[0].animations.move(unknown, to: 4); p.slides[0].animations[4].start = .onClick
    data = try p.write().data; after = try timing(data); try expectSame(p, try Presentation(data: data)); try expectSoundTiming(data)
    #expect(after.descendants("cTn").first { $0.attr("presetID") == "999" }?.child("childTnLst")?.xml == before.descendants("cTn").first { $0.attr("presetID") == "999" }?.child("childTnLst")?.xml)
    p.slides[0].animations.remove(at: 4); data = try p.write().data
    #expect(try !timing(data).descendants("cTn").contains { $0.attr("presetID") == "999" }); try expectSoundTiming(data)
    p.slides[0].animations = []; data = try p.write().data
    #expect(try slideRoot(data).child("timing") == nil)
}
private extension Array { mutating func move(_ from: Int, to: Int) { insert(remove(at: from), at: to) } }
@Test func paragraphsThatComeAndGoUpdateTheAnimation() throws {
    var slide = Slide(); let id = slide.addShape(frame: frame, text: text(["一", "二", "三"]))
    slide.addAnimation(.entrance(.fade), to: id, textBuild: .byParagraph); slide.addAnimation(.init(.emphasis(.pulse), target: .paragraphs(0...1, of: id)))
    let source = try Presentation(data: Presentation(slides: [slide]).write().data)
    for lines in [["一", "二"], ["一", "二", "三", "四"]] {
        var p = source; try p.slides[0].elements[0].editText { body in
            if lines.count == 2 { body.paragraphs.removeLast() } else { body.paragraphs.append(.init("四")) }
        }
        let data = try p.write().data; try expectSame(p, try Presentation(data: data)); try expectSoundTiming(data)
        #expect(try kinds(data).count == lines.count + 2)
    }
    // 残っていない段落を指す項目は、黙って捨てない。
    var p = source; try p.slides[0].elements[0].editText { $0.paragraphs = [$0.paragraphs[0]] }
    #expect(throws: SlideError.self) { try p.write(options: .init(losses: .report)) }
    p.slides[0].animations.removeLast(); #expect(throws: Never.self) { try p.write() }
    try p.slides[0].elements[0].editText { $0.paragraphs = [.init("")] }
    #expect(throws: SlideError.self) { try p.write(options: .init(losses: .report)) }
}
@Test func removingAnElementTakesItsAnimationsAndConnections() throws {
    var slide = Slide(); let a = slide.addShape(frame: frame), b = slide.addShape(frame: .init(x: 400, y: 200, width: 100, height: 50))
    let line = try slide.addConnector(from: .edge(.right, of: a), to: .edge(.left, of: b)), before = try #require(slide.elements.last?.frame)
    slide.addAnimation(.entrance(.fade), to: a); slide.addAnimation(.entrance(.fade), to: b); slide.addAnimation(.exit(.fade), to: b, start: .onClickOf(a)); slide.transition = .init(.fade, duration: .milliseconds(800))
    #expect(throws: SlideError.elementNotFound(id: "missing")) { try slide.removeElement(id: "missing") }
    let source = try Presentation(data: Presentation(slides: [slide]).write().data), ids = source.slides[0].elements.map(\.id)
    // 配列から取り除いただけなら、残った参照を見つけて拒否する。
    var direct = source; direct.slides[0].elements.removeFirst(); #expect(throws: SlideError.self) { try direct.write(options: .init(losses: .report)) }
    var p = source; try p.slides[0].removeElement(id: ids[0])
    #expect(p.slides[0].elements.map(\.id) == Array(ids.dropFirst()) && p.slides[0].animations.count == 1 && p.slides[0].elements[1].frame == before)
    let data = try p.write().data, q = try Presentation(data: data); try expectSame(p, q); try expectSoundTiming(data)
    guard case .connector(let connector) = q.slides[0].elements[1].content, case .point = connector.start, case .site = connector.end else { Issue.record("接続が外れていません: \(line)"); return }
    // グループの中の要素も取り除ける。
    var nested = Slide(); let child = Element(content: .shape(.init()), frame: frame), other = Element(content: .shape(.init()), frame: frame)
    nested.elements = [.init(content: .group(.init(children: [child, other], childFrame: frame)), frame: frame)]
    try nested.removeElement(id: child.id); #expect(nested.elements[0].children.map(\.id) == [other.id])
}
@Test func replacedPlaceholdersKeepTheirAnimations() throws {
    var p = Presentation(); try p.addSlide(layout: .titleAndContent) { try $0.setText("題", in: .title) }
    let title = try p.slides[0].placeholderID(.title), body = try p.slides[0].setContent(.shape(.init(.inherited, text: .init("本文"))), in: .content)
    p.slides[0].addAnimation(.entrance(.fade), to: title); p.slides[0].addAnimation(.entrance(.zoom), to: body, start: .afterPrevious)
    var q = try saved(p)
    try q.slides[0].setContent(.image(try png()), in: .content)
    var data = try q.write().data; try expectSoundTiming(data); #expect(try Presentation(data: data).slides[0].animations == q.slides[0].animations)
    try q.changeLayout(ofSlide: q.slides[0].id, to: .titleOnly)
    data = try q.write().data; try expectSoundTiming(data); #expect(try Presentation(data: data).slides[0].animations.count == 2)
}
@Test func transitionEditsKeepUnknownAttributesAndNeverAddASecondOne() throws {
    var slide = Slide(); slide.addText("A", frame: frame); slide.transition = .init(.push(from: .right), duration: .milliseconds(700), sound: chime)
    let source = try replaced(Presentation(slides: [slide]).write().data, [("<p:push", "<p:push xmlns:x=\"urn:example\" x:note=\"残す\"")]), base = try Presentation(data: source)
    func holders(_ data: Data) throws -> [MarkupNode] { try slideRoot(data).children.filter { $0.name == "AlternateContent" || $0.name == "transition" } }
    var p = base; p.slides[0].transition?.advancesAfter = .seconds(2); p.slides[0].transition?.advancesOnClick = false; p.slides[0].transition?.duration = .seconds(3)
    var data = try p.write().data; try expectSame(p, try Presentation(data: data))
    #expect(try holders(data).count == 1 && holders(data)[0].descendants("push").allSatisfy { $0.attributes["urn:example|note"] == "残す" } && holders(data)[0].descendants("transition").allSatisfy { $0.attr("advTm") == "2000" && $0.attr("advClick") == "0" })
    p = base; p.slides[0].transition?.effect = .morph(); data = try p.write().data
    #expect(try holders(data).count == 1 && holders(data)[0].descendants("snd").count == 2); try expectSame(p, try Presentation(data: data))
    p = base; p.slides[0].transition?.sound = nil; p.slides[0].transition?.duration = nil; data = try p.write().data
    #expect(try holders(data)[0].descendants("snd").isEmpty); try expectSame(p, try Presentation(data: data))
    p = base; p.slides[0].transition = nil; data = try p.write().data; #expect(try holders(data).isEmpty)
    // 長さのない切り替えに長さを加えると、元の指定を保って包む。
    let bare = try rewritten(source) { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(#require(parts[path]), part: path, limits: .init())
        root.content = root.children.map { .node($0.name == "AlternateContent" ? $0.children[1].child("transition")! : $0) }
        let node = try #require(root.child("transition")); node.content = [.node(try MarkupNode.fragment("<p:wheel spokes=\"8\"/>"))]; parts[path] = Data(root.xml.utf8)
    }
    p = try Presentation(data: bare); #expect(p.slides[0].transition?.effect.name == "wheel" && p.slides[0].transition?.effect.isAuthorable == false)
    p.slides[0].transition?.duration = .milliseconds(900); data = try p.write().data; try expectSame(p, try Presentation(data: data))
    #expect(try holders(data).count == 1 && holders(data)[0].descendants("wheel").count == 2)
    // 切り替えがあっても、時間構造より前に置く。
    p.slides[0].addAnimation(.entrance(.fade), to: p.slides[0].elements[0].id); p.slides[0].transition = .init(.cut)
    #expect(try slideRoot(p.write().data).children.map(\.name) == ["cSld", "clrMapOvr", "transition", "timing"])
}
@Test func playbackEditsChangeOnlyTheirSettings() throws {
    let source = try mediaDeck().write().data, base = try Presentation(data: source), ids = base.slides[0].elements.map(\.id)
    var p = base; try p.slides[0].editElement(id: ids[1]) { try $0.editMedia { $0.playback.volume = 0.2; $0.playback.bookmarks.removeLast(); $0.playback.fadeIn = .zero } }
    var data = try p.write().data; try expectSame(p, try Presentation(data: data)); try expectSoundTiming(data)
    #expect(try parts(data).filter { try! parts(source)[$0.key] != $0.value }.map(\.key) == ["ppt/slides/slide1.xml"])
    // 始め方を変えると、一覧の位置も変わる。
    p = base; try p.slides[0].editElement(id: ids[1]) { try $0.editMedia { $0.playback.start = .onClick } }; try p.slides[0].editElement(id: ids[2]) { try $0.editMedia { $0.playback.start = .automatically } }
    data = try p.write().data; var q = try Presentation(data: data); try expectSoundTiming(data)
    #expect(q.slides[0].elements[1].media?.playback.start == .onClick && q.slides[0].elements[2].media?.playback.start == .automatically && !q.slides[0].animations.contains { $0.effect == .unmodeled(name: "media") })
    p = base; try p.slides[0].editElement(id: ids[3]) { try $0.editMedia { $0.playback.start = .afterPrevious } }
    data = try p.write().data; q = try Presentation(data: data); #expect(q.slides[0].elements[3].media?.playback.start == .afterPrevious && q.slides[0].animations.last?.effect == .unmodeled(name: "media")); try expectSoundTiming(data)
    // 動画を取り除くと、再生の指示も消える。
    p = base; try p.slides[0].removeElement(id: ids[1]); data = try p.write().data; try expectSoundTiming(data); try expectSame(p, try Presentation(data: data))
    #expect(try !timing(data).descendants("video").contains { $0.descendants("spTgt").first?.attr("spid") == ids[1] })
    // 動画と表紙の差し替え。
    p = base; try p.slides[0].editElement(id: ids[1]) { element in
        let old = try #require(element.media); element.content = .media(.init(video: .init(data: Data("別の動画".utf8), contentType: "video/quicktime"), poster: old.poster, playback: old.playback))
    }
    let replaced = try p.write(); try expectSame(p, try Presentation(data: replaced.data)); #expect(replaced.warnings.map(\.code) == [.orphanedParts])
}
@Test func slidesWithMotionCanBeCopiedAndEdited() throws {
    var p = try saved(try mediaDeck()); let copy = try p.duplicateSlide(id: p.slides[0].id)
    let index = try #require(p.slides.firstIndex { $0.id == copy }); #expect(p.slides[index].animations.count == p.slides[0].animations.count)
    p.slides[index].animations[0].duration = .seconds(1); p.slides[index].transition = .init(.fade)
    let data = try p.write().data; try expectSame(p, try Presentation(data: data)); try expectSoundTiming(data, "ppt/slides/slide1.xml")
}

// MARK: 拒否

@Test func motionThatCannotBeSavedIsRefused() throws {
    var arc = ShapePath(size: .widescreen); arc.move(to: .init(x: 0, y: 0)); arc.addArc(radiusX: 1, radiusY: 1, startAngle: 0, sweepAngle: 90)
    var line = ShapePath(size: .widescreen); line.addLine(to: .init(x: 1, y: 1))
    var far = ShapePath(size: .init(width: 0, height: 1)); far.move(to: .init(x: 0, y: 0)); far.addLine(to: .init(x: 1, y: 1))
    var huge = ShapePath(size: .widescreen); huge.move(to: .init(x: 0, y: 0)); huge.addLine(to: .init(x: 1e8, y: 0))
    var filled = Chart(.column, categories: ["A"]); filled.addSeries(values: [1], name: "一"); let chart = filled
    func animation(_ change: @escaping (inout SlideAnimation) -> Void) -> (inout Slide) throws -> Void { { slide in var item = SlideAnimation(.entrance(.fade), target: .element(slide.elements[0].id)); change(&item); slide.addAnimation(item) } }
    func media(_ change: @escaping (inout Media.Playback) -> Void) -> (inout Slide) throws -> Void { { slide in var playback = Media.Playback(); change(&playback); slide.addMedia(.init(video: movie, poster: try png(), playback: playback), frame: frame) } }
    let changes: [(String, (inout Slide) throws -> Void)] = [
        ("missing target", animation { $0.target = .element("missing") }), ("nested target", { $0.addAnimation(.entrance(.fade), to: $0.elements[1].children[0].id) }),
        ("missing trigger", animation { $0.start = .onClickOf("missing") }), ("paragraph range", animation { $0.target = .paragraphs(0...5, of: $0.targetID) }), ("empty paragraphs", animation { $0.target = .paragraphs(1...1, of: $0.targetID) }),
        ("chart text", { let id = $0.addChart(chart, frame: frame); $0.addAnimation(.init(.entrance(.fade), target: .chart(.bySeries, of: id), textBuild: .byWord)) }), ("empty chart", { let id = $0.addChart(Chart(.column), frame: frame); $0.addAnimation(.init(.entrance(.fade), target: .chart(.bySeries, of: id))) }),
        ("not a chart", animation { $0.target = .chart(.bySeries, of: $0.targetID) }), ("no text", { $0.addAnimation(.entrance(.fade), to: $0.elements[1].id, textBuild: .byParagraph) }),
        ("float side", animation { $0.effect = .entrance(.float(from: .left)) }), ("no length", animation { $0.duration = .zero }), ("negative length", animation { $0.duration = .seconds(-1) }), ("negative delay", animation { $0.delay = .seconds(-1) }),
        ("huge length", animation { $0.duration = .seconds(3_000_000) }), ("repeat", animation { $0.repeats = .count(0) }), ("scale", animation { $0.effect = .emphasis(.scale(0)) }), ("spin", animation { $0.effect = .emphasis(.spin(degrees: .nan)) }),
        ("opacity", animation { $0.effect = .emphasis(.opacity(1.5)) }), ("color", animation { $0.effect = .emphasis(.fillColor(.theme("notASlot"))) }),
        ("arc", animation { $0.effect = .motion(arc) }), ("no start point", animation { $0.effect = .motion(line) }), ("path size", animation { $0.effect = .motion(far) }), ("path range", animation { $0.effect = .motion(huge) }),
        ("unmodeled", animation { $0.effect = .unmodeled(name: "entr.999") }), ("same id", { let item = SlideAnimation(.entrance(.fade), target: .element($0.elements[0].id)); $0.animations = [item, item] }),
        ("transition length", { $0.transition = .init(.fade, duration: .seconds(-1)) }), ("advance", { $0.transition = .init(.fade, advancesAfter: .seconds(-1)) }), ("unknown transition", { $0.transition = .init(.init(name: "wheel", options: ["spokes": "8"])) }), ("transition sound", { $0.transition = .init(.fade, sound: song) }),
        ("volume", media { $0.volume = 1.1 }), ("slide count", media { $0.slideCount = 2 }), ("no slides", { $0.addMedia(.init(audio: song, icon: try png(), playback: { var p = Media.Playback(); p.slideCount = 0; return p }()), frame: frame) }), ("trim", media { $0.trimStart = .seconds(-1) }), ("bookmark", media { $0.bookmarks = [.init("\u{1}", at: .zero)] }),
        ("full screen audio", { var playback = Media.Playback(); playback.playsFullScreen = true; $0.addMedia(.init(audio: song, icon: try png(), playback: playback), frame: frame) }),
        ("wrong type", { $0.addMedia(.init(video: song, poster: try png()), frame: frame) }), ("unknown type", { $0.addMedia(.init(video: .init(data: Data([1]), contentType: "video/x-example"), poster: try png()), frame: frame) }),
        ("external", { $0.addMedia(.init(video: .init(link: URL(string: "https://example.com/a.mp4")!, contentType: "video/mp4"), poster: try png()), frame: frame) }),
        ("media position", { let id = $0.addMedia(.init(video: movie, poster: try png(), playback: .init(start: .afterPrevious)), frame: frame); $0.addAnimation(.unmodeled(name: "media"), to: id, start: .afterPrevious) }),
        ("media start", { $0.addMedia(.init(video: movie, poster: try png(), playback: .init(start: .afterPrevious)), frame: frame); $0.animations[0].start = .onClick })
    ]
    for (name, change) in changes {
        var slide = Slide(); slide.addShape(frame: frame, text: text(["文字", ""]))
        slide.elements.append(.init(content: .group(.init(children: [.init(content: .shape(.init()), frame: frame)], childFrame: frame)), frame: frame))
        #expect(throws: Never.self) { try Presentation(slides: [slide]).write() }
        var existing = try saved(Presentation(slides: [slide]))
        try change(&slide); try change(&existing.slides[0])
        #expect(throws: SlideError.self, "新規: \(name)") { try Presentation(slides: [slide]).write(options: .init(losses: .report)) }
        #expect(throws: SlideError.self, "既存: \(name)") { try existing.write(options: .init(losses: .report)) }
    }
}
private extension SlideAnimation { var targetID: String { switch target { case .element(let id), .paragraphs(_, let id), .chart(_, let id): id } } }
@Test func unknownTimingIsKeptAndNotEdited() throws {
    let written = try Presentation(slides: [try sequenceSlide()]).write().data
    let changes: [(String, [(String, String)])] = [
        ("wrapped group", [("<p:cTn fill=\"hold\" id=\"4\">", "<p:cTn accel=\"100\" fill=\"hold\" id=\"4\">")]),
        ("unknown root child", [("<p:bldLst>", "<p:unknown/><p:bldLst>")]),
        ("order", [("nodeType=\"withEffect\" presetClass=\"entr\" presetID=\"53\"", "nodeType=\"clickEffect\" presetClass=\"entr\" presetID=\"53\"")])
    ]
    for (name, change) in changes {
        let data = try replaced(written, change); var p = try Presentation(data: data)
        #expect(!p.slides[0].animations.isEmpty && p.slides[0].animations.allSatisfy { if case .unmodeled = $0.effect { true } else { false } }, "\(name)")
        #expect(try p.write().data == data)
        p.slides[0].elements[0].frame?.x += 1; #expect(try timing(p.write().data).xml == timing(data).xml)
        p.slides[0].animations.removeLast(); #expect(throws: SlideError.self, "\(name)") { try p.write(options: .init(losses: .report)) }
    }
    // 互換用の分岐に入った時間構造に、二つ目を足さない。
    let wrapped = try rewritten(written) { parts in
        let path = "ppt/slides/slide1.xml", root = try MarkupNode.parse(#require(parts[path]), part: path, limits: .init()), timing = try #require(root.child("timing"))
        let mc = "http://schemas.openxmlformats.org/markup-compatibility/2006", box = MarkupNode(name: "AlternateContent", namespace: mc, qualifiedName: "mc:AlternateContent", namespaces: ["mc": mc])
        let choice = MarkupNode(name: "Fallback", namespace: mc, qualifiedName: "mc:Fallback"); choice.content = [.node(timing)]; box.content = [.node(choice)]
        root.remove(["timing"]); root.content.append(.node(box)); parts[path] = Data(root.xml.utf8)
    }
    var p = try Presentation(data: wrapped); p.slides[0].addAnimation(.entrance(.fade), to: p.slides[0].elements[0].id)
    #expect(throws: SlideError.self) { try p.write(options: .init(losses: .report)) }
    // 読んだ値と少しでも違う効果は、型付きの値として返さない。
    let altered = try Presentation(data: replaced(written, [("filter=\"wipe(left)\"", "filter=\"wipe(right)\"")]))
    #expect(altered.slides[0].animations.contains { $0.effect == .unmodeled(name: "entr.22") } && !altered.slides[0].animations.contains { $0.effect == .entrance(.wipe(from: .left)) })
    // 未解釈の項目は、内容を変えたり、別のスライドへ写したりできない。
    var changed = altered; let index = try #require(changed.slides[0].animations.firstIndex { $0.effect == .unmodeled(name: "entr.22") }); changed.slides[0].animations[index].duration = .seconds(9)
    #expect(throws: SlideError.self) { try changed.write(options: .init(losses: .report)) }
}
@Test func strictDocumentsKeepTheirNamespacesInMotion() throws {
    var p = try Presentation(data: fixture("strict.pptx")); let id = p.slides[0].addText("動く文字", frame: frame)
    p.slides[0].addAnimation(.entrance(.wipe(from: .left)), to: id); p.slides[0].transition = .init(.fade, duration: .milliseconds(600), sound: chime)
    p.slides[0].addMedia(.init(video: movie, poster: try png(), playback: .init(start: .automatically)), frame: frame)
    let data = try p.write().data, q = try Presentation(data: data); try expectSame(p, q); try expectSoundTiming(data)
    let strict = "http://purl.oclc.org/ooxml/presentationml/main", root = try slideRoot(data)
    #expect(root.namespace == strict && root.child("timing")?.namespace == strict && root.descendants("transition").allSatisfy { $0.namespace == strict })
    let rels = String(decoding: try #require(parts(data)["ppt/slides/_rels/slide1.xml.rels"]), as: UTF8.self)
    #expect(rels.contains("http://purl.oclc.org/ooxml/officeDocument/relationships/video") && rels.contains("http://schemas.microsoft.com/office/2007/relationships/media") && !rels.contains("schemas.openxmlformats.org/officeDocument/2006/relationships/audio"))
}
/// LibreOfficeは、長さを持つ切り替えを互換用の包みに入れる。
@Test func transitionsWrappedByOtherProducersAreRead() throws {
    let source = try fixture("libreoffice.pptx"); var p = try Presentation(data: source); #expect(try p.write().data == source)
    let index = try #require(p.slides.firstIndex { $0.transition?.duration == .seconds(2) })
    p.slides[index].transition = .init(.wipe(from: .left), duration: .milliseconds(900))
    let data = try p.write().data, path = "ppt/slides/slide\(index + 1).xml"; try expectSame(p, try Presentation(data: data))
    #expect(try slideRoot(data, path).children.filter { $0.name == "AlternateContent" || $0.name == "transition" }.count == 1)
}
@Test func releasedConnectorsKeepTheirEndPoints() throws {
    // 右下から左上・左下から右上へ向かう線でも、外した端は接続点の位置に残る。
    for (from, to) in [(Rect(x: 500, y: 300, width: 100, height: 50), Rect(x: 60, y: 60, width: 200, height: 80)), (Rect(x: 60, y: 300, width: 200, height: 80), Rect(x: 500, y: 60, width: 100, height: 50))] {
        var slide = Slide(); let a = slide.addShape(frame: from), b = slide.addShape(frame: to)
        try slide.addConnector(from: .edge(.top, of: a), to: .edge(.bottom, of: b)); let source = try saved(Presentation(slides: [slide])), ids = source.slides[0].elements.map(\.id)
        let start = Point(x: from.x + from.width / 2, y: from.y), end = Point(x: to.x + to.width / 2, y: to.y + to.height)
        for removed in [0, 1] {
            var p = source; try p.slides[0].removeElement(id: ids[removed]); let q = try saved(p)
            for slide in [p.slides[0], q.slides[0]] {
                guard case .connector(let line) = try #require(slide.elements.last).content else { Issue.record("接続線ではありません"); continue }
                guard case .point(let point) = removed == 0 ? line.start : line.end else { Issue.record("端が外れていません"); continue }
                let expected = removed == 0 ? start : end; #expect(abs(point.x - expected.x) < 0.001 && abs(point.y - expected.y) < 0.001); #expect(slide.elements.last?.frame == source.slides[0].elements.last?.frame)
            }
        }
    }
}
/// ほかのアプリは、省略と同じ意味の値を書いたり省いたりする。
@Test func equivalentSpellingsOfEffectsAreReadAsTheSame() throws {
    var slide = Slide(); let id = slide.addShape(frame: frame); slide.addAnimation(.entrance(.fade), to: id); slide.addAnimation(.emphasis(.fillColor(.rgb("C00000"))), to: id)
    let source = try Presentation(slides: [slide]).write().data
    let other = try replaced(source, [(" presetSubtype=\"0\"", ""), ("transition=\"in\"><p:cBhvr>", "transition=\"in\"><p:cBhvr additive=\"repl\">"), (" dir=\"cw\"", "")])
    #expect(try Presentation(data: other).slides[0].animations.map(\.effect) == slide.animations.map(\.effect))
    let changed = try Presentation(data: replaced(source, [("transition=\"in\"><p:cBhvr>", "transition=\"in\"><p:cBhvr additive=\"sum\">")]))
    #expect(changed.slides[0].animations.map(\.effect) == [.unmodeled(name: "entr.10"), slide.animations[1].effect])
}
