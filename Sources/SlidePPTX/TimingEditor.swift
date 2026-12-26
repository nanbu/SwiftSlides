import Foundation
import SlideCore

/// アニメーションの一覧と再生設定から、時間構造を組み直す。変えていない効果は元のノードを使う。
struct TimingEditor {
    let editor: PartEditor
    let xml: PPTXXML
    let effects: EffectXML
    let old: Slide?
    let new: Slide
    private let elements: [String: Element]
    /// グループの中の要素。PowerPointは、グループを一つの対象として動かす。
    private let nested: Set<String>

    private static func all(_ elements: [Element]) -> [Element] { elements.flatMap { [$0] + all($0.children) } }
    private static func index(_ elements: [Element]) -> [String: Element] { Dictionary(all(elements).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    private static func media(_ elements: [Element]) -> [(id: String, media: Media)] { all(elements).compactMap { if case .media(let media) = $0.content { ($0.id, media) } else { nil } } }

    init(_ editor: PartEditor, old: Slide?, new: Slide, slideSize: Size) {
        self.editor = editor; xml = editor.xml(); effects = .init(xml: xml, slideSize: slideSize); self.old = old; self.new = new
        elements = Self.index(new.elements); nested = Set(new.elements.flatMap { Self.all($0.children) }.map(\.id))
    }
    /// 時間構造を書き直す必要があるか。文字の増減で、動かす段落が変わることもある。
    static func isAffected(old: Slide?, new: Slide) -> Bool {
        guard let old else { return !new.animations.isEmpty || !media(new.elements).isEmpty }
        if old.animations != new.animations { return true }
        guard old.elements != new.elements else { return false }
        let before = media(old.elements), after = media(new.elements)
        if before.map(\.id) != after.map(\.id) || zip(before, after).contains(where: { $0.media.playback != $1.media.playback }) { return true }
        let a = index(old.elements), b = index(new.elements)
        return new.animations.contains { item in
            guard let x = a[item.targetID], let y = b[item.targetID], x != y else { return false }
            guard let before = try? item.steps(on: x) else { return false }
            guard let after = try? item.steps(on: y) else { return true }
            return !before.elementsEqual(after) { $0 == $1 }
        }
    }

    /// 一つの効果と、その始め方。
    private struct Entry { let node: MarkupNode; let start: String; let length: Int }
    private struct Click { var groups: [[Entry]]; var entries: [Entry] { groups.flatMap(\.self) } }

    func update(_ root: MarkupNode) throws {
        guard Self.isAffected(old: old, new: new) else { return }
        let timing: MarkupNode
        if let existing = root.child("timing") { timing = existing }
        else {
            guard !root.children.contains(where: { $0.namespace == markupCompatibilityNamespace && !$0.descendants("timing").isEmpty }) else { throw SlideError.unsafeEdit(detail: "互換用の分岐を持つ時間構造は編集できません") }
            timing = xml.p("timing", [:], [xml.p("tnLst", [:], [xml.p("par", [:], [xml.p("cTn", ["dur": "indefinite", "restart": "never", "nodeType": "tmRoot"], [xml.p("childTnLst")])])])])
        }
        guard let tree = TimingTree(timing) else { throw SlideError.unsafeEdit(detail: "この文書の時間構造は編集できません") }
        let media = Self.media(new.elements), previous = Dictionary(old.map { Self.media($0.elements) }?.map { ($0.id, $0.media) } ?? [], uniquingKeysWith: { first, _ in first })
        let calls = tree.calls(for: Set(previous.keys)), originals = try original(in: tree)
        /// 効果を書き換える前の並びと始め方。
        let clicks = tree.sequences.flatMap { sequence in sequence.clicks.map { click in (sequence.trigger, click, click.groups.flatMap(\.self).map { ($0, TimingTree.kind($0) ?? "") }) } }

        // 音声・動画を始める指示を、一覧の項目と一緒に並べる。
        var created: [(item: SlideAnimation, element: Element, nodes: [MarkupNode])] = []
        var main: [Entry] = [], triggered: [(shape: String, entries: [Entry])] = [], current: String?
        func add(_ entry: Entry) {
            if let current { triggered[triggered.firstIndex { $0.shape == current }!].entries.append(entry) } else { main.append(entry) }
        }
        for (id, value) in media where value.playback.start == .automatically {
            let kind = main.isEmpty ? "afterEffect" : "withEffect", node = try calls.automatic[id] ?? call("playFrom(0.0)", id: 1, shape: shape(id), delay: 0, kind: kind)
            main.append(.init(node: node, start: TimingTree.kind(node) ?? kind, length: Self.length(of: node)))
        }
        var waiting = media.filter { $0.media.playback.start == .afterPrevious }.map(\.id), used: Set<String> = []
        func addMedia(_ id: String, delay: Int) throws {
            waiting.removeAll { $0 == id }
            let node = try calls.following[id].flatMap { TimingReader.delay(of: $0) == delay ? $0 : nil } ?? call("playFrom(0.0)", id: 1, shape: shape(id), delay: delay, kind: "afterEffect")
            add(.init(node: node, start: "afterEffect", length: Self.length(of: node)))
        }
        for item in new.animations {
            try OperationCancellation.check()
            guard used.insert(item.id).inserted else { throw SlideError.invalidModel(detail: "アニメーションのIDが重複しています") }
            guard let element = elements[item.targetID] else { throw SlideError.invalidModel(detail: "アニメーションの対象の要素がスライドにありません") }
            if item.isMediaStart, case .media(let value) = element.content {
                // 始め方は再生設定が決める。一覧は位置だけを示す。
                guard value.playback.start == .afterPrevious else { continue }
                guard item.start == .afterPrevious, waiting.contains(item.targetID) else { throw SlideError.invalidModel(detail: "音声・動画の開始は、一つの「直前の動作の後」として置きます") }
                try addMedia(item.targetID, delay: item.delay.milliseconds("アニメーションの遅れ")); continue
            }
            let begins: String
            switch item.start {
            case .onClick: current = nil; begins = "clickEffect"
            case .withPrevious: begins = "withEffect"
            case .afterPrevious: begins = "afterEffect"
            case .onClickOf(let id):
                let shape = try shape(id); current = shape; begins = "clickEffect"
                if !triggered.contains(where: { $0.shape == shape }) { triggered.append((shape, [])) }
            }
            let made = try entries(for: item, on: element, begins: begins, originals: originals)
            if made.first.map({ $0.node.child("cTn")?.attr("id") == nil }) == true { created.append((item, element, made.map(\.node))) }
            for entry in made { add(entry) }
        }
        current = nil
        for id in waiting { try addMedia(id, delay: 0) }

        // 順番を組み立てる。
        var children: [MarkupNode] = []
        func sequence(_ entries: [Entry], trigger: String?) throws {
            guard !entries.isEmpty else { return }
            guard trigger == nil || entries[0].start == "clickEffect" else { throw SlideError.invalidModel(detail: "クリックで始める順番の先頭が不正です") }
            let toggle = trigger.flatMap { calls.toggles[$0]?.node }
            let node = tree.sequences.first { $0.trigger == trigger && $0.node !== toggle }?.node ?? emptySequence(trigger)
            guard let clock = node.child("cTn") else { throw SlideError.unsafeEdit(detail: "時間構造の原本構造がありません") }
            let list = clock.child("childTnLst") ?? { let made = xml.p("childTnLst"); clock.content.append(.node(made)); return made }()
            list.content = grouped(entries).enumerated().map { index, click in
                let isAutomatic = click.entries[0].start != "clickEffect"
                let same = clicks.first { $0.0 == trigger && $0.1.isAutomatic == isAutomatic && $0.2.count == click.entries.count && zip($0.2, click.entries).allSatisfy { $0.0 === $1.node && $0.1 == $1.start } }
                return .node(same?.1.node ?? make(click, isAutomatic: isAutomatic, isFirstOfTrigger: trigger != nil && index == 0))
            }
            children.append(node)
        }
        try sequence(main, trigger: nil)
        for (shape, entries) in triggered { try sequence(entries, trigger: shape) }
        for (id, value) in media {
            let shape = try shape(id), node = tree.media.first { TimingTree.shape($0) == shape }, before = previous[id]
            if before?.playback == value.playback, before != nil {
                if let toggle = calls.toggles[shape] { children.append(toggle.node) }
                if let node { children.append(node) }; continue
            }
            children.append(calls.toggles[shape]?.node ?? toggle(shape))
            if let node { try MediaXML.patchTiming(node, from: before?.playback, to: value.playback); children.append(node) }
            else { children.append(try MediaXML.timing(value, shape: shape, xml: xml)) }
        }
        let known = Set(media.map(\.id)).union(previous.keys)
        children += tree.media.filter { TimingTree.shape($0).map { !known.contains($0) } ?? true } + tree.others
        let list = tree.root.child("childTnLst") ?? { let made = xml.p("childTnLst"); tree.root.content.append(.node(made)); return made }()
        list.content = children.map(MarkupNode.Content.node)
        guard !children.isEmpty else {
            if timing.child("extLst") != nil { editor.lose("extLst", "時間構造の未対応の内容が、アニメーションと一緒に出力から消えます", feature: "ANI-005", elementID: nil) }
            root.remove(["timing"]); return
        }
        try updateBuilds(timing, created)
        number(timing, tree)
        // 書いた時間構造が、残っていない図形を指さないことを確かめる。
        let shapes = Set(root.child("cSld")?.descendants("cNvPr").compactMap { $0.attr("id") } ?? [])
        for name in ["spTgt", "bldP", "bldDgm", "bldOleChart", "bldGraphic"] {
            for node in timing.descendants(name) { guard node.attr("spid").map(shapes.contains) == true else { throw SlideError.unsafeEdit(detail: "時間構造が、スライドにない図形を参照しています") } }
        }
        if root.child("timing") == nil {
            let index = root.content.firstIndex { if case .node(let node) = $0 { node.isP && node.name == "extLst" } else { false } }
            root.content.insert(.node(timing), at: index ?? root.content.count)
        }
    }
    private func shape(_ id: String) throws -> String {
        guard elements[id] != nil else { throw SlideError.invalidModel(detail: "アニメーションが指す要素がスライドにありません") }
        guard let shape = editor.shapeID(of: id) else { throw SlideError.unsafeEdit(detail: "アニメーションの対象に図形の番号がありません") }
        return shape
    }

    // MARK: 項目と効果

    /// 編集前の項目に対応する効果。
    private func original(in tree: TimingTree) throws -> [String: (item: SlideAnimation, nodes: [MarkupNode])] {
        guard let old else { return [:] }
        let elements = Self.index(old.elements), nodes = tree.sequences.map(\.effects)
        var result: [String: (SlideAnimation, [MarkupNode])] = [:]
        for item in old.animations {
            for effects in nodes {
                guard let index = effects.firstIndex(where: { $0.child("cTn")?.attr("id") == item.id }) else { continue }
                let count = item.isUnmodeled ? 1 : try elements[item.targetID].map { try item.steps(on: $0).count } ?? 1
                guard index + count <= effects.count else { break }
                result[item.id] = (item, Array(effects[index..<(index + count)])); break
            }
            guard result[item.id] != nil else { throw SlideError.unsafeEdit(detail: "アニメーションの一覧と原本の対応が不明です") }
        }
        return result
    }
    private func entries(for item: SlideAnimation, on element: Element, begins: String, originals: [String: (item: SlideAnimation, nodes: [MarkupNode])]) throws -> [Entry] {
        let original = originals[item.id]
        if item.isUnmodeled {
            guard let original, original.item.hasSameContent(as: item) else { throw SlideError.unsafeEdit(detail: "未解釈のアニメーションは、順番の移動と削除だけができます") }
            if case .paragraphs = item.target { _ = try item.steps(on: element) }
            return [.init(node: original.nodes[0], start: begins, length: Self.length(of: original.nodes[0]))]
        }
        guard !nested.contains(element.id) else { throw SlideError.invalidModel(detail: "グループの中の要素は動かせません。グループを対象にしてください") }
        let steps = try item.steps(on: element), shape = try shape(element.id), length = try length(of: item, on: element)
        let before = try original.flatMap { original in try Self.index(old!.elements)[original.item.targetID].map { try original.item.steps(on: $0) } }
        let isSame = original.map { $0.item.hasSameContent(as: item) } ?? false && before.map { $0.elementsEqual(steps) { $0 == $1 } } ?? false
        return try steps.enumerated().map { index, step in
            let start = step.isWith ? "withEffect" : begins
            if isSame, let node = original?.nodes[index] { return .init(node: node, start: start, length: length) }
            let node = try effects.make(item, on: shape, step.part, nodeType: start)
            if let original, case .motion = item.effect, original.item.effect == item.effect, let first = original.nodes.first { effects.keepPathDetails(from: first, in: node) }
            return .init(node: node, start: start, length: length)
        }
    }
    private static func length(of effect: MarkupNode) -> Int { (TimingReader.delay(of: effect) ?? 0) + (effect.descendants("cTn").compactMap { $0.attr("dur").flatMap(UInt32.init).map(Int.init) }.max() ?? 0) }
    /// 次の「直前の動作の後」を始めるまでの長さ。
    private func length(of item: SlideAnimation, on element: Element) throws -> Int {
        var time = 0.0
        switch item.effect { case .entrance(.appear), .exit(.appear), .emphasis(.opacity): break; default: time = Double(try item.duration.milliseconds("アニメーションの長さ")) }
        let text = element.plainText
        // 文字や単語は、長さの1割ずつ遅れて動く。
        switch item.textBuild {
        case .byWord: time *= 1 + 0.1 * Double(max(0, text.split(whereSeparator: \.isWhitespace).count - 1))
        case .byLetter: time *= 1 + 0.1 * Double(max(0, text.filter { !$0.isWhitespace }.count - 1))
        default: break
        }
        if case .count(let count)? = item.repeats { time *= count }
        if item.autoreverses { time *= 2 }
        return Int(min(time.rounded(), 2_147_483_647)) + (try item.delay.milliseconds("アニメーションの遅れ"))
    }

    // MARK: 骨組み

    private func grouped(_ entries: [Entry]) -> [Click] {
        var result: [Click] = []
        for entry in entries {
            if result.isEmpty || entry.start == "clickEffect" { result.append(.init(groups: [[entry]])) }
            else if entry.start == "afterEffect" { result[result.count - 1].groups.append([entry]) }
            else { result[result.count - 1].groups[result[result.count - 1].groups.count - 1].append(entry) }
        }
        return result
    }
    private func wrap(_ conditions: [MarkupNode], _ children: [MarkupNode]) -> MarkupNode {
        xml.p("par", [:], [xml.p("cTn", ["fill": "hold"], [xml.p("stCondLst", [:], conditions), xml.p("childTnLst", [:], children)])])
    }
    private func make(_ click: Click, isAutomatic: Bool, isFirstOfTrigger: Bool) -> MarkupNode {
        var conditions = [xml.p("cond", ["delay": isFirstOfTrigger ? "0" : "indefinite"])], delay = 0
        // 参照する順番の番号は、番号を付けるときに入れる。
        if isAutomatic { conditions.append(xml.p("cond", ["evt": "onBegin", "delay": "0"], [xml.p("tn", ["val": "0"])])) }
        return wrap(conditions, click.groups.map { group in
            for entry in group { entry.node.child("cTn")?.set("nodeType", entry.start) }
            let node = wrap([xml.p("cond", ["delay": String(delay)])], group.map(\.node))
            delay = min(2_147_483_647, delay + (group.map(\.length).max() ?? 0)); return node
        })
    }
    private func slideCondition(_ event: String) -> MarkupNode { xml.p("cond", ["evt": event, "delay": "0"], [xml.p("tgtEl", [:], [xml.p("sldTgt")])]) }
    private func emptySequence(_ trigger: String?) -> MarkupNode {
        guard let trigger else {
            return xml.p("seq", ["concurrent": "1", "nextAc": "seek"], [xml.p("cTn", ["dur": "indefinite", "nodeType": "mainSeq"], [xml.p("childTnLst")]),
                xml.p("prevCondLst", [:], [slideCondition("onPrev")]), xml.p("nextCondLst", [:], [slideCondition("onNext")])])
        }
        func condition() -> MarkupNode { xml.p("cond", ["evt": "onClick", "delay": "0"], [effects.target(trigger)]) }
        return xml.p("seq", ["concurrent": "1", "nextAc": "seek"], [
            xml.p("cTn", ["restart": "whenNotActive", "fill": "hold", "evtFilter": "cancelBubble", "nodeType": "interactiveSeq"], [xml.p("stCondLst", [:], [condition()]),
                xml.p("endSync", ["evt": "end", "delay": "0"], [xml.p("rtn", ["val": "all"])]), xml.p("childTnLst")]), xml.p("nextCondLst", [:], [condition()])])
    }
    private func call(_ command: String, id: Int, shape: String, delay: Int, kind: String) -> MarkupNode {
        let behavior = xml.p("cBhvr", [:], [xml.p("cTn", ["dur": "1", "fill": "hold"]), effects.target(shape)])
        return xml.p("par", [:], [xml.p("cTn", ["presetID": String(id), "presetClass": "mediacall", "presetSubtype": "0", "fill": "hold", "nodeType": kind], [effects.start(String(delay)),
            xml.p("childTnLst", [:], [xml.p("cmd", ["type": "call", "cmd": command], [behavior])])])])
    }
    private func toggle(_ shape: String) -> MarkupNode {
        let node = emptySequence(shape)
        node.child("cTn")?.child("childTnLst")?.content = [.node(wrap([xml.p("cond", ["delay": "0"])], [wrap([xml.p("cond", ["delay": "0"])], [call("togglePause", id: 2, shape: shape, delay: 0, kind: "clickEffect")])]))]
        return node
    }

    // MARK: 番号

    private static let buildNames: Set<String> = ["bldP", "bldDgm", "bldOleChart", "bldGraphic"]
    /// 編集画面が使う、動かし方の一覧を合わせる。
    private func updateBuilds(_ timing: MarkupNode, _ created: [(item: SlideAnimation, element: Element, nodes: [MarkupNode])]) throws {
        struct Key: Hashable { let shape: String, group: String }
        func keys() -> Set<Key> { Set(timing.descendants("cTn").compactMap { clock in clock.attr("grpId").flatMap { group in TimingTree.shape(clock).map { .init(shape: $0, group: group) } } }) }
        let list = timing.child("bldLst") ?? xml.p("bldLst")
        var used = keys()
        list.content.removeAll { item in
            guard case .node(let node) = item, node.isP, Self.buildNames.contains(node.name) else { return false }
            return !used.contains(.init(shape: node.attr("spid") ?? "", group: node.attr("grpId") ?? ""))
        }
        for (item, element, nodes) in created {
            let shape = try shape(element.id), build: MarkupNode
            var group = 0; while used.contains(.init(shape: shape, group: String(group))) { group += 1 }
            switch (element.content, item.target) {
            case (.shape(let value), .element) where item.textBuild != .byParagraph: build = xml.p("bldP", ["animBg": value.isTextBox || element.placeholder != nil ? nil : "1"])
            case (.shape, _): build = xml.p("bldP", ["build": "p"])
            case (_, .chart(let kind, _)): build = xml.p("bldGraphic", [:], [xml.p("bldSub", [:], [xml.a("bldChart", ["bld": kind == .bySeries ? "series" : "category"])])])
            case (.chart, _), (.diagram, _): build = xml.p("bldGraphic", [:], [xml.p("bldAsOne")])
            // 画像・線・グループには、動かし方の選択がない。
            default: continue
            }
            build.set("spid", shape); build.set("grpId", String(group)); used.insert(.init(shape: shape, group: String(group)))
            for node in nodes { node.child("cTn")?.set("grpId", String(group)) }
            list.content.append(.node(build))
        }
        if list.children.isEmpty { timing.remove(["bldLst"]) }
        else if timing.child("bldLst") == nil { timing.insert(list, order: ["tnLst", "bldLst", "extLst"]) }
    }
    private func number(_ timing: MarkupNode, _ tree: TimingTree) {
        let clocks = timing.descendants("cTn")
        var next = (clocks.compactMap { $0.attr("id").flatMap(UInt32.init) }.max() ?? 0) + 1
        if tree.root.attr("id") == nil { tree.root.set("id", String(next)); next += 1 }
        for clock in clocks where clock.attr("id") == nil { clock.set("id", String(next)); next += 1 }
        let main = clocks.first { $0.attr("nodeType") == "mainSeq" }?.attr("id")
        for node in timing.descendants("tn") where node.attr("val") == "0" { node.set("val", main) }
    }
}
extension TimingReader {
    static func delay(of effect: MarkupNode) -> Int? { effect.child("cTn")?.child("stCondLst")?.child("cond")?.attr("delay").flatMap(Int.init) }
}
