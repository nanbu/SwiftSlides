import Foundation
import SlideCore

/// 時間構造の骨組み。クリックごとのまとまりの中に、同時に始まる効果の組が順に並ぶ。
/// この形に合わない文書は、一覧を読むだけで編集しない。
struct TimingTree {
    struct Click { var node: MarkupNode; var groups: [[MarkupNode]]; var isAutomatic: Bool }
    struct Sequence {
        var node: MarkupNode
        /// クリックすると始まる図形。nilはスライドの主な順番。
        var trigger: String?
        var clicks: [Click]
        var effects: [MarkupNode] { clicks.flatMap { $0.groups.flatMap(\.self) } }
    }
    let root: MarkupNode
    var sequences: [Sequence] = []
    /// 音声・動画の再生設定。
    var media: [MarkupNode] = []
    var others: [MarkupNode] = []

    static func kind(_ effect: MarkupNode) -> String? { effect.child("cTn")?.attr("nodeType") }
    static func shape(_ node: MarkupNode) -> String? { node.descendants("spTgt").first?.attr("spid") }

    init?(_ timing: MarkupNode) {
        guard timing.children.allSatisfy({ $0.isP && ["tnLst", "bldLst", "extLst"].contains($0.name) }), let list = timing.child("tnLst"), list.children.count == 1,
              let root = list.child("par")?.child("cTn"), root.attr("nodeType") == "tmRoot" else { return nil }
        self.root = root
        for node in root.child("childTnLst")?.children ?? [] {
            if node.isP, ["audio", "video"].contains(node.name), node.child("cMediaNode")?.child("tgtEl")?.child("spTgt") != nil { media.append(node); continue }
            guard node.isP, node.name == "seq", let clock = node.child("cTn"), let kind = clock.attr("nodeType"), ["mainSeq", "interactiveSeq"].contains(kind) else { others.append(node); continue }
            var trigger: String?
            if kind == "interactiveSeq" {
                guard let conditions = clock.child("stCondLst")?.children, conditions.count == 1, conditions[0].attr("evt") == "onClick", let shape = Self.shape(conditions[0]) else { return nil }
                trigger = shape
            } else if sequences.contains(where: { $0.trigger == nil }) { return nil }
            var clicks: [Click] = []
            for (index, child) in (clock.child("childTnLst")?.children ?? []).enumerated() {
                guard let click = Self.click(child, isInteractive: trigger != nil, isFirst: index == 0) else { return nil }
                clicks.append(click)
            }
            sequences.append(.init(node: node, trigger: trigger, clicks: clicks))
        }
        // 順番の外にある効果は、一覧のどこに入るか決められない。
        guard !others.contains(where: { node in ([node] + node.descendants("cTn")).contains { $0.attr("presetClass") != nil } }) else { return nil }
    }
    /// 中身だけをまとめるpar。
    private static func wrapped(_ node: MarkupNode) -> (conditions: [MarkupNode], children: [MarkupNode])? {
        guard node.isP, node.name == "par", node.children.count == 1, let clock = node.child("cTn"), Set(clock.attributes.keys).isSubset(of: ["id", "fill", "nodeType"]),
              clock.children.allSatisfy({ $0.isP && ["stCondLst", "childTnLst"].contains($0.name) }), let children = clock.child("childTnLst")?.children, !children.isEmpty else { return nil }
        return (clock.child("stCondLst")?.children ?? [], children)
    }
    private static func click(_ node: MarkupNode, isInteractive: Bool, isFirst: Bool) -> Click? {
        guard let (conditions, children) = wrapped(node) else { return nil }
        let isAutomatic = conditions.contains { $0.attr("evt") == "onBegin" }
        guard conditions.count == (isAutomatic ? 2 : 1), !isAutomatic || isFirst && !isInteractive else { return nil }
        var groups: [[MarkupNode]] = []
        for child in children {
            guard let (conditions, effects) = wrapped(child), conditions.count == 1, conditions[0].attr("delay").flatMap(UInt32.init) != nil else { return nil }
            for (index, effect) in effects.enumerated() {
                guard effect.isP, effect.name == "par", let kind = kind(effect) else { return nil }
                // 並びから決まる始め方と、効果の指定が合っていること。
                if index > 0 { guard kind == "withEffect" else { return nil } }
                else if groups.isEmpty { guard ["clickEffect", "withEffect", "afterEffect"].contains(kind), (kind == "clickEffect") != isAutomatic else { return nil } }
                else { guard kind == "afterEffect" else { return nil } }
            }
            groups.append(effects)
        }
        return .init(node: node, groups: groups, isAutomatic: isAutomatic)
    }

    // MARK: 音声・動画の再生

    /// 音声・動画を動かす指示。
    static func call(_ effect: MarkupNode) -> (command: String, shape: String)? {
        guard let clock = effect.child("cTn"), clock.attr("presetClass") == "mediacall", let list = clock.child("childTnLst"), list.children.count == 1,
              let command = list.child("cmd"), command.attr("type") == "call", let name = command.attr("cmd"), let shape = shape(command) else { return nil }
        return (name.hasPrefix("playFrom(") ? "play" : name, shape)
    }
    struct Calls {
        /// スライドの表示と同時に始める指示。
        var automatic: [String: MarkupNode] = [:]
        /// 直前の動作の後に始める指示。
        var following: [String: MarkupNode] = [:]
        /// クリックで再生と一時停止を切り替える順番。
        var toggles: [String: Sequence] = [:]
        func contains(_ effect: MarkupNode) -> Bool { automatic.values.contains { $0 === effect } }
    }
    func calls(for media: Set<String>) -> Calls {
        var result = Calls()
        for sequence in sequences {
            let effects = sequence.effects
            if let trigger = sequence.trigger {
                if media.contains(trigger), effects.count == 1, let call = Self.call(effects[0]), call == ("togglePause", trigger), result.toggles[trigger] == nil { result.toggles[trigger] = sequence }
                continue
            }
            let first = sequence.clicks.first.flatMap { $0.isAutomatic ? $0.groups.flatMap(\.self) : nil } ?? []
            for effect in first {
                guard let call = Self.call(effect), call.command == "play", media.contains(call.shape), result.automatic[call.shape] == nil else { break }
                result.automatic[call.shape] = effect
            }
            for effect in effects where !result.contains(effect) && Self.kind(effect) == "afterEffect" {
                guard let call = Self.call(effect), call.command == "play", media.contains(call.shape), result.automatic[call.shape] == nil, result.following[call.shape] == nil else { continue }
                result.following[call.shape] = effect
            }
        }
        return result
    }
}

// MARK: 一項目と効果の対応

extension SlideAnimation {
    /// 一項目が動かす部分と、それぞれの始め方。
    func steps(on element: Element) throws -> [(part: EffectXML.Part, isWith: Bool)] {
        func paragraphs(_ range: ClosedRange<Int>?) throws -> [(EffectXML.Part, Bool)] {
            guard case .shape(let shape) = element.content, let list = shape.text?.paragraphs else { throw SlideError.invalidModel("アニメーションの対象に文字がありません") }
            let range = range ?? 0...max(0, list.count - 1)
            guard range.lowerBound >= 0, range.upperBound < list.count else { throw SlideError.invalidModel("アニメーションの対象の段落がありません") }
            var result: [(EffectXML.Part, Bool)] = []
            for index in range where !list[index].runs.allSatisfy({ $0.text.isEmpty && $0.equation == nil }) {
                // 下の階層の段落は、上の階層の段落と一緒に動かす。
                result.append((.paragraph(index), !result.isEmpty && (textBuild != .byParagraph || (list[index].style.level ?? 0) > 0)))
            }
            guard !result.isEmpty else { throw SlideError.invalidModel("アニメーションの対象に文字がありません") }
            return result
        }
        switch target {
        case .element:
            if textBuild == .byParagraph { return try paragraphs(nil) }
            return [(.whole, false)]
        case .paragraphs(let range, _): return try paragraphs(range)
        case .chart(let build, _):
            guard case .chart(let chart) = element.content else { throw SlideError.invalidModel("アニメーションの対象がチャートではありません") }
            guard textBuild == .allAtOnce else { throw SlideError.invalidModel("チャートの一部には文字の動かし方を指定できません") }
            let count: Int
            if build == .bySeries { count = chart.series.count }
            else {
                let values = chart.series.map { switch $0.data { case .values(let list): list.count; case .points(let list): list.count } }.max() ?? 0
                switch chart.categories { case .labels(let list): count = max(values, list.count); case .dates(let list): count = max(values, list.count); case .nested(let list): count = max(values, list.count) }
            }
            guard (1...10_000).contains(count) else { throw SlideError.invalidModel("アニメーションの対象のチャートにデータがありません") }
            return [(.chart(series: -3, category: -3, step: "gridLegend"), false)] + (0..<count).map { build == .bySeries ? (.chart(series: $0, category: -3, step: "series"), false) : (.chart(series: -3, category: $0, step: "category"), false) }
        }
    }
    var targetID: String { switch target { case .element(let id), .paragraphs(_, let id), .chart(_, let id): id } }
    var isUnmodeled: Bool { if case .unmodeled = effect { true } else { false } }
    /// 音声・動画を、直前の動作の後に始める位置。
    var isMediaStart: Bool { effect == .unmodeled(name: "media") }
    /// 番号と始め方のほかが同じ。
    func hasSameContent(as other: SlideAnimation) -> Bool {
        var a = renamed(""), b = other.renamed(""); a.start = .onClick; b.start = .onClick
        return a == b
    }
}

// MARK: 読み取り

struct TimingReader {
    let xml: EffectXML
    let elements: [String: Element]
    let color: (MarkupNode) -> Color?

    /// 上から順の一覧。音声・動画を始める指示は、順番が関わるものだけを含める。
    func animations(_ tree: TimingTree, calls: TimingTree.Calls) -> [SlideAnimation] {
        var result: [SlideAnimation] = []
        for sequence in tree.sequences {
            if let trigger = sequence.trigger, let toggle = calls.toggles[trigger], toggle.node === sequence.node { continue }
            let effects = sequence.effects.filter { !calls.contains($0) }
            var index = 0
            while index < effects.count {
                let (item, count) = item(at: index, in: effects, trigger: sequence.trigger, calls: calls, serial: result.count)
                result.append(item); index += count
            }
        }
        return result
    }
    private func item(at index: Int, in effects: [MarkupNode], trigger: String?, calls: TimingTree.Calls, serial: Int) -> (SlideAnimation, Int) {
        let node = effects[index], clock = node.child("cTn")!
        func start(_ node: MarkupNode) -> SlideAnimation.Start { switch TimingTree.kind(node) { case "withEffect": .withPrevious; case "afterEffect": .afterPrevious; default: trigger.map { .onClickOf($0) } ?? .onClick } }
        func movedPart(_ node: MarkupNode) -> EffectXML.Part? {
            let targets = node.descendants("spTgt"), parts = targets.map(Self.part)
            guard let first = parts.first, let first, parts.allSatisfy({ $0 == first }), Set(targets.map { $0.attr("spid") }).count == 1 else { return nil }
            return first
        }
        if var item = xml.read(node, color: color), let part = movedPart(node), let element = elements[item.targetID] {
            item.start = start(node); if item.id.isEmpty { item = item.renamed("timing-\(serial)") }
            if part == .whole { return (item, 1) }
            /// 同じ動きをする、続きの効果。
            func following(_ offset: Int) -> (part: EffectXML.Part, isWith: Bool, isSameStart: Bool)? {
                guard index + offset < effects.count, let next = xml.read(effects[index + offset], color: color), next.hasSameContent(as: item), let part = movedPart(effects[index + offset]) else { return nil }
                let begins = start(effects[index + offset]); return (part, begins == .withPrevious, begins == item.start)
            }
            func matched(_ steps: [(part: EffectXML.Part, isWith: Bool)]) -> Int {
                var count = 0
                while count < steps.count, let found = following(count), found.part == steps[count].part, steps[count].isWith ? found.isWith : found.isSameStart { count += 1 }
                return count
            }
            switch part {
            case .whole: break
            case .chart:
                for build in [SlideAnimation.ChartBuild.bySeries, .byCategory] {
                    var candidate = item; candidate.target = .chart(build, of: element.id)
                    if let steps = try? candidate.steps(on: element), matched(steps) == steps.count { return (candidate, steps.count) }
                }
            case .paragraph(let first):
                guard case .shape(let shape) = element.content, let last = shape.text.map({ $0.paragraphs.count - 1 }), first <= last else { break }
                if item.textBuild == .allAtOnce {
                    var candidate = item; candidate.textBuild = .byParagraph
                    if let steps = try? candidate.steps(on: element), matched(steps) == steps.count { return (candidate, steps.count) }
                }
                var best: (SlideAnimation, Int)?
                for build in item.textBuild == .allAtOnce ? [SlideAnimation.TextBuild.allAtOnce, .byParagraph] : [item.textBuild] {
                    var candidate = item; candidate.textBuild = build; candidate.target = .paragraphs(first...last, of: element.id)
                    guard let steps = try? candidate.steps(on: element) else { continue }
                    let count = matched(steps)
                    guard count > best?.1 ?? 0, case .paragraph(let end) = steps[count - 1].part else { continue }
                    candidate.target = .paragraphs(first...end, of: element.id); best = (candidate, count)
                }
                if let best { return best }
            }
        }
        return (unmodeled(node, clock, start: start(node), isMedia: calls.following.values.contains { $0 === node }, serial: serial), 1)
    }
    static func part(_ target: MarkupNode) -> EffectXML.Part? {
        guard let child = target.children.first else { return .whole }
        guard target.children.count == 1, child.children.count == 1 else { return nil }
        if child.name == "txEl", let range = child.child("pRg"), let start = range.attr("st").flatMap(Int.init), range.attr("end") == range.attr("st"), start >= 0 { return .paragraph(start) }
        if child.name == "graphicEl", let chart = child.child("chart"), let series = chart.attr("seriesIdx").flatMap(Int.init), let category = chart.attr("categoryIdx").flatMap(Int.init), let step = chart.attr("bldStep") { return .chart(series: series, category: category, step: step) }
        return nil
    }
    private func unmodeled(_ node: MarkupNode, _ clock: MarkupNode, start: SlideAnimation.Start, isMedia: Bool, serial: Int) -> SlideAnimation {
        var target = SlideAnimation.Target.element("")
        if let shape = node.descendants("spTgt").first, let id = shape.attr("spid") {
            target = .element(id)
            if let range = shape.descendants("pRg").first, let start = range.attr("st").flatMap(Int.init), let end = range.attr("end").flatMap(Int.init), start >= 0, start <= end { target = .paragraphs(start...end, of: id) }
        }
        let duration = node.descendants("cTn").compactMap { $0.attr("dur").flatMap(UInt32.init) }.max() ?? 0, delay = clock.child("stCondLst")?.children.lazy.compactMap { $0.attr("delay").flatMap(UInt32.init) }.first ?? 0
        let name = isMedia ? "media" : [clock.attr("presetClass"), clock.attr("presetID")].compactMap(\.self).joined(separator: ".")
        var item = SlideAnimation(id: clock.attr("id") ?? "timing-\(serial)", .unmodeled(name: name), target: target, start: start, duration: isMedia ? .zero : .milliseconds(Int64(duration)), delay: .milliseconds(Int64(delay)))
        item.autoreverses = ["1", "true"].contains(clock.attr("autoRev") ?? "")
        return item
    }
}
extension SlideAnimation {
    func renamed(_ id: String) -> SlideAnimation {
        var result = SlideAnimation(id: id, effect, target: target, start: start, duration: duration, delay: delay)
        result.textBuild = textBuild; result.repeats = repeats; result.autoreverses = autoreverses; return result
    }
}
extension PPTXReader {
    /// スライドを読み、時間構造から一覧と再生設定を取り出す。
    func modelSlide(id: String, path: String, conversion: inout ModelConversion) throws -> SlideCore.Slide {
        let root = try tree(path)
        var slide = try conversion.slide(readSlide(id: id, path: path, root: root))
        func all(_ elements: [SlideCore.Element]) -> [SlideCore.Element] { elements.flatMap { [$0] + all($0.children) } }
        let elements = Dictionary(all(slide.elements).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let media = Set(elements.values.filter { if case .media = $0.content { true } else { false } }.map(\.id))
        let tree = root.child("timing").flatMap(TimingTree.init), calls = tree?.calls(for: media) ?? .init()
        if let tree {
            let xml = EffectXML(xml: PPTXXML(strict: root.namespace == NS.strictP), slideSize: try slideSize())
            slide.animations = TimingReader(xml: xml, elements: elements, color: { self.color($0, part: path) }).animations(tree, calls: calls)
        }
        guard !media.isEmpty else { return slide }
        let nodes = Dictionary(root.descendants("pic").compactMap { node in node.child("nvPicPr")?.child("cNvPr")?.attr("id").map { ($0, node) } }, uniquingKeysWith: { first, _ in first })
        func update(_ elements: inout [SlideCore.Element]) {
            for index in elements.indices {
                let id = elements[index].id
                switch elements[index].content {
                case .group(var group): update(&group.children); elements[index].content = .group(group)
                case .media(var value):
                    if let node = nodes[id]?.descendants("media", ns: MediaXML.namespace).first { MediaXML.read(node, into: &value.playback) }
                    if let node = tree?.media.first(where: { TimingTree.shape($0) == id }) { MediaXML.readTiming(node, into: &value.playback) }
                    value.playback.start = calls.automatic[id] != nil ? .automatically : calls.following[id] != nil ? .afterPrevious : .onClick
                    elements[index].content = .media(value)
                default: break
                }
            }
        }
        update(&slide.elements)
        return slide
    }
}
