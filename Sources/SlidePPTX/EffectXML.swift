import Foundation
import SlideCore

extension Duration {
    /// 1000分の1秒に丸めた値。
    func milliseconds(_ name: String) throws -> Int {
        let value = (Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15).rounded()
        guard (0..<2_147_483_648).contains(value) else { throw SlideError.invalidModel(detail: "\(name)が範囲外です") }
        return Int(value)
    }
}
extension MarkupNode {
    /// 印刷用の空白と、保存のたびに変わる番号を除いて比べる。
    func isSameTiming(as other: MarkupNode) -> Bool {
        func attributes(_ node: MarkupNode) -> [String: String] {
            node.attributes.filter { key, value in
                switch node.name {
                // 省略したときと同じ意味の値は、書き方の違いとみなす。
                case "cTn": !["id", "grpId"].contains(key) && !(key == "presetSubtype" && value == "0")
                case "cBhvr": !(key == "additive" && value == "repl")
                case "animClr": !(key == "dir" && value == "cw")
                // 経路の値は別に読む。残りは編集画面だけが使う。
                case "animMotion": !["path", "pathEditMode", "ptsTypes", "rAng"].contains(key)
                default: true
                }
            }
        }
        func children(_ node: MarkupNode) -> [MarkupNode] { node.name == "animMotion" ? node.children.filter { $0.name != "rCtr" } : node.children }
        func text(_ node: MarkupNode) -> String { node.content.map { if case .text(let value) = $0 { value } else { "" } }.joined().trimmingCharacters(in: .whitespacesAndNewlines) }
        let a = children(self), b = children(other)
        return name == other.name && namespace == other.namespace && attributes(self) == attributes(other) && a.count == b.count && text(self) == text(other) && zip(a, b).allSatisfy { $0.isSameTiming(as: $1) }
    }
}

/// 一つの効果の時間構造。読むときは、読み取った値から同じ構造を作り、元と一致したものだけを型付きの効果として返す。
struct EffectXML {
    /// 要素の中で動かす部分。
    enum Part: Equatable { case whole, paragraph(Int), chart(series: Int, category: Int, step: String) }
    let xml: PPTXXML
    let slideSize: Size

    // MARK: 部品

    func target(_ shape: String, _ part: Part = .whole) -> MarkupNode {
        let inner: [MarkupNode]
        switch part {
        case .whole: inner = []
        case .paragraph(let index): inner = [xml.p("txEl", [:], [xml.p("pRg", ["st": String(index), "end": String(index)])])]
        case .chart(let series, let category, let step): inner = [xml.p("graphicEl", [:], [xml.a("chart", ["seriesIdx": String(series), "categoryIdx": String(category), "bldStep": step])])]
        }
        return xml.p("tgtEl", [:], [xml.p("spTgt", ["spid": shape], inner)])
    }
    func start(_ delay: String) -> MarkupNode { xml.p("stCondLst", [:], [xml.p("cond", ["delay": delay])]) }
    private func behavior(_ target: MarkupNode, _ duration: String, holds: Bool = true, names: [String] = [], attributes: [String: String] = [:], time: [String: String] = [:], delay: Int? = nil) -> MarkupNode {
        let clock = xml.p("cTn", ["dur": duration, "fill": holds ? "hold" : nil], delay.map { [start(String($0))] } ?? [])
        for (key, value) in time { clock.set(key, value) }
        let result = xml.p("cBhvr", [:], [clock, target.copy()])
        for (key, value) in attributes { result.set(key, value) }
        if !names.isEmpty {
            result.content.append(.node(xml.p("attrNameLst", [:], names.map { let node = xml.p("attrName"); node.content = [.text($0)]; return node })))
        }
        return result
    }
    private func set(_ behavior: MarkupNode, _ value: String) -> MarkupNode { xml.p("set", [:], [behavior, xml.p("to", [:], [xml.p("strVal", ["val": value])])]) }
    private func visibility(_ target: MarkupNode, _ value: String, delay: Int = 0) -> MarkupNode { set(behavior(target, "1", names: ["style.visibility"], delay: delay), value) }
    private func filter(_ target: MarkupNode, _ duration: Int, _ filter: String, isExit: Bool, time: [String: String] = [:]) -> MarkupNode {
        xml.p("animEffect", ["transition": isExit ? "out" : "in", "filter": filter], [behavior(target, String(duration), holds: false, time: time)])
    }
    private func change(_ target: MarkupNode, _ duration: Int, _ name: String, from: String, to: String, adds: Bool, holds: Bool) -> MarkupNode {
        func point(_ time: String, _ value: String) -> MarkupNode { xml.p("tav", ["tm": time], [xml.p("val", [:], [value == "0" ? xml.p("fltVal", ["val": "0"]) : xml.p("strVal", ["val": value])])]) }
        return xml.p("anim", ["calcmode": "lin", "valueType": "num"], [behavior(target, String(duration), holds: holds, names: [name], attributes: adds ? ["additive": "base"] : [:]), xml.p("tavLst", [:], [point("0", from), point("100000", to)])])
    }

    // MARK: 出現と終了

    private static let edges: [(edge: SlideEdge, subtype: Int, x: String, y: String, wipe: String)] = [
        (.top, 1, "#ppt_x", "0-#ppt_h/2", "up"), (.right, 2, "1+#ppt_w/2", "#ppt_y", "right"), (.bottom, 4, "#ppt_x", "1+#ppt_h/2", "down"), (.left, 8, "0-#ppt_w/2", "#ppt_y", "left")]

    private typealias Preset = (id: Int, subtype: Int, nodes: [MarkupNode])
    private func preset(_ preset: SlideAnimation.Preset, isExit: Bool, _ target: MarkupNode, _ duration: Int) throws -> Preset {
        /// 出現は外から今の位置へ、終了は今の位置から外へ動かす。
        func move(_ name: String, outside: String, adds: Bool) -> MarkupNode {
            isExit ? change(target, duration, name, from: name, to: outside.replacingOccurrences(of: "#", with: ""), adds: adds, holds: false)
                : change(target, duration, name, from: outside, to: "#" + name, adds: adds, holds: true)
        }
        let result: Preset
        switch (preset.name, preset.edge) {
        case ("appear", nil): return (1, 0, [visibility(target, isExit ? "hidden" : "visible")])
        case ("fade", nil): result = (10, 0, [filter(target, duration, "fade", isExit: isExit)])
        case ("zoom", nil): result = (53, isExit ? 32 : 16, [move("ppt_w", outside: "0", adds: false), move("ppt_h", outside: "0", adds: false), filter(target, duration, "fade", isExit: isExit)])
        case ("flyIn", let edge?):
            let entry = Self.edges.first { $0.edge == edge }!
            result = (2, entry.subtype, [move("ppt_x", outside: entry.x, adds: true), move("ppt_y", outside: entry.y, adds: true)])
        case ("wipe", let edge?):
            let entry = Self.edges.first { $0.edge == edge }!
            result = (22, entry.subtype, [filter(target, duration, "wipe(\(entry.wipe))", isExit: isExit)])
        case ("float", .bottom?), ("float", .top?):
            let isUp = preset.edge == .bottom
            result = (isUp ? 42 : 47, 0, [filter(target, duration, "fade", isExit: isExit), move("ppt_x", outside: "#ppt_x", adds: false), move("ppt_y", outside: isUp ? "#ppt_y+.1" : "#ppt_y-.1", adds: false)])
        case ("float", _?): throw SlideError.invalidModel(detail: "浮き上がる動きの向きは上か下です")
        default: throw SlideError.invalidModel(detail: "未知のアニメーションです")
        }
        return (result.id, result.subtype, isExit ? result.nodes + [visibility(target, "hidden", delay: max(0, duration - 1))] : [visibility(target, "visible")] + result.nodes)
    }

    // MARK: 強調と経路

    private static func decimal(_ value: Double, digits: Int) -> String {
        var text = String(format: "%.\(digits)f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }
    private func emphasis(_ emphasis: SlideAnimation.Emphasis, _ target: MarkupNode, _ duration: Int) throws -> Preset {
        let time = String(duration)
        func scale(_ behavior: MarkupNode, _ amount: String) -> MarkupNode { xml.p("animScale", [:], [behavior, xml.p("by", ["x": amount, "y": amount])]) }
        func color(_ color: Color, _ name: String, _ attributes: [String: String] = [:]) throws -> MarkupNode {
            xml.p("animClr", ["clrSpc": "rgb", "dir": "cw"], [behavior(target, time, names: [name], attributes: attributes), xml.p("to", [:], [try xml.color(color)])])
        }
        switch emphasis {
        case .pulse:
            return (26, 0, [filter(target, duration, "fade", isExit: true, time: ["tmFilter": "0, 0; .2, .5; .8, .5; 1, 0"]), scale(behavior(target, String(duration / 2), time: ["autoRev": "1"]), "105000")])
        case .spin(let degrees): return (8, 0, [xml.p("animRot", ["by": try PPTXXML.scaled(degrees, 60_000, -35_000...35_000, "回転の角度")], [behavior(target, time, names: ["r"])])])
        case .scale(let ratio):
            guard ratio > 0 else { throw SlideError.invalidModel(detail: "拡大の倍率は正です") }
            return (6, 0, [scale(behavior(target, time), try PPTXXML.scaled(ratio, 100_000, 0...1000, "拡大の倍率"))])
        case .fillColor(let value): return (1, 2, [try color(value, "fillcolor"), set(behavior(target, time, names: ["fill.type"]), "solid"), set(behavior(target, time, names: ["fill.on"]), "true")])
        case .textColor(let value): return (3, 2, [try color(value, "style.color", ["override": "childStyle"])])
        case .opacity(let value):
            guard (0...1).contains(value) else { throw SlideError.invalidModel(detail: "不透明度は0〜1です") }
            let amount = Self.decimal(value, digits: 5)
            return (9, 0, [set(behavior(target, "indefinite", holds: false, names: ["style.opacity"], attributes: ["rctx": "PPT"]), amount),
                           xml.p("animEffect", ["filter": "image", "prLst": "opacity: \(amount)"], [behavior(target, "indefinite", holds: false, attributes: ["rctx": "IE"])])])
        }
    }
    /// スライドの寸法に対する割合で書く。
    private func motion(_ path: ShapePath) throws -> String {
        guard !path.hasUnmodeledContent, path.size.width > 0, path.size.height > 0, path.commands.count > 1, case .move = path.commands[0] else { throw SlideError.invalidModel(detail: "動きの経路には、始点と、一つ以上の線が必要です") }
        func text(_ point: Point) throws -> String {
            let x = point.x / path.size.width, y = point.y / path.size.height
            guard x.isFinite, y.isFinite, abs(x) < 1000, abs(y) < 1000 else { throw SlideError.invalidModel(detail: "動きの経路が範囲外です") }
            return Self.decimal(x, digits: 8) + " " + Self.decimal(y, digits: 8)
        }
        func between(_ a: Point, _ b: Point) -> Point { .init(x: a.x + (b.x - a.x) * 2 / 3, y: a.y + (b.y - a.y) * 2 / 3) }
        var current = Point(x: 0, y: 0), first = current, words: [String] = []
        for command in path.commands {
            switch command {
            case .move(let point): words.append("M " + (try text(point))); current = point; first = point
            case .line(let point): words.append("L " + (try text(point))); current = point
            case .quadratic(let point, let control): words.append("C " + (try [between(current, control), between(point, control), point].map(text).joined(separator: " "))); current = point
            case .cubic(let point, let a, let b): words.append("C " + (try [a, b, point].map(text).joined(separator: " "))); current = point
            case .close: words.append("Z"); current = first
            case .arc: throw SlideError.invalidModel(detail: "動きの経路に円弧は使えません。曲線で指定してください")
            }
        }
        return words.joined(separator: " ") + " E"
    }
    private func path(_ raw: String) -> ShapePath? {
        var words = raw.split(whereSeparator: \.isWhitespace)[...], result = ShapePath(size: slideSize)
        func points(_ count: Int) -> [Point]? {
            guard words.count >= count * 2 else { return nil }
            let values = words.prefix(count * 2).map { Double($0) }; words = words.dropFirst(count * 2)
            guard values.allSatisfy({ $0.map { $0.isFinite && abs($0) < 1000 } ?? false }) else { return nil }
            func length(_ ratio: Double, _ size: Double) -> Double { (ratio * size * 10_000).rounded() / 10_000 }
            return (0..<count).map { .init(x: length(values[$0 * 2]!, slideSize.width), y: length(values[$0 * 2 + 1]!, slideSize.height)) }
        }
        while let word = words.popFirst() {
            switch word {
            case "M": guard let p = points(1) else { return nil }; result.move(to: p[0])
            case "L": guard let p = points(1) else { return nil }; result.addLine(to: p[0])
            case "C": guard let p = points(3) else { return nil }; result.addCurve(to: p[2], control1: p[0], control2: p[1])
            case "Z": result.close()
            case "E": guard words.isEmpty else { return nil }
            default: return nil
            }
        }
        guard result.commands.count > 1, case .move = result.commands[0] else { return nil }
        return result
    }

    // MARK: 一つの効果

    /// 長さを持たない効果。
    private static func isInstant(_ effect: SlideAnimation.Effect) -> Bool {
        switch effect { case .entrance(.appear), .exit(.appear), .emphasis(.opacity): true; default: false }
    }
    /// 効果を入れるpar。番号は、時間構造の全体を組み立てた後に付ける。
    func make(_ item: SlideAnimation, on shape: String, _ part: Part, nodeType: String) throws -> MarkupNode {
        let target = target(shape, part), duration = Self.isInstant(item.effect) ? 0 : try item.duration.milliseconds("アニメーションの長さ")
        guard duration > 0 || Self.isInstant(item.effect) else { throw SlideError.invalidModel(detail: "アニメーションの長さは正です") }
        let kind: String, made: Preset
        switch item.effect {
        case .entrance(let value): kind = "entr"; made = try preset(value, isExit: false, target, duration)
        case .exit(let value): kind = "exit"; made = try preset(value, isExit: true, target, duration)
        case .emphasis(let value): kind = "emph"; made = try emphasis(value, target, duration)
        case .motion(let value):
            kind = "path"; made = (0, 0, [xml.p("animMotion", ["origin": "layout", "path": try motion(value), "pathEditMode": "relative", "ptsTypes": ""], [behavior(target, String(duration), names: ["ppt_x", "ppt_y"])])])
        case .unmodeled: throw SlideError.unsafeEdit(detail: "未解釈のアニメーションは作れません")
        }
        var children = [start(String(try item.delay.milliseconds("アニメーションの遅れ")))], count: String?
        switch item.repeats {
        case nil: break
        case .count(let value): count = try PPTXXML.scaled(value, 1000, 0.001...1_000_000, "繰り返しの回数")
        case .untilNextClick:
            count = "indefinite"
            children.append(xml.p("endCondLst", [:], [xml.p("cond", ["evt": "onNext", "delay": "0"], [xml.p("tgtEl", [:], [xml.p("sldTgt")])])]))
        case .untilEndOfSlide: count = "indefinite"
        }
        if let unit = [SlideAnimation.TextBuild.byWord: "wd", .byLetter: "lt"][item.textBuild] { children.append(xml.p("iterate", ["type": unit], [xml.p("tmPct", ["val": "10000"])])) }
        children.append(xml.p("childTnLst", [:], made.nodes))
        // PowerPointの既定と同じく、経路は滑らかに始めて滑らかに止める。
        let eases = kind == "path" ? "50000" : nil
        return xml.p("par", [:], [xml.p("cTn", ["presetID": String(made.id), "presetClass": kind, "presetSubtype": String(made.subtype), "repeatCount": count, "accel": eases, "decel": eases,
                                              "autoRev": item.autoreverses ? "1" : nil, "fill": "hold", "nodeType": nodeType], children)])
    }
    /// 型付きの効果として読む。対象と始め方は呼出側が決める。
    func read(_ node: MarkupNode, color: (MarkupNode) -> Color?) -> SlideAnimation? {
        guard node.isP, node.name == "par", let clock = node.child("cTn"), let kind = clock.attr("presetClass"), let shape = node.descendants("spTgt").first?.attr("spid"),
              let list = clock.child("childTnLst"), let delay = clock.child("stCondLst")?.child("cond")?.attr("delay").flatMap(UInt32.init) else { return nil }
        let id = clock.attr("presetID").flatMap(Int.init), subtype = clock.attr("presetSubtype").flatMap(Int.init), times = list.descendants("cTn").compactMap { $0.attr("dur").flatMap(UInt32.init) }
        func edge() -> SlideEdge? { Self.edges.first { $0.subtype == subtype }?.edge }
        func preset() -> SlideAnimation.Preset? {
            switch id {
            case 1: .appear
            case 10: .fade
            case 53: .zoom
            case 2: edge().map { .flyIn(from: $0) }
            case 22: edge().map { .wipe(from: $0) }
            case 42: .float(from: .bottom)
            case 47: .float(from: .top)
            default: nil
            }
        }
        func number(_ name: String, _ key: String) -> Double? { list.descendants(name).first?.attr(key).flatMap(Double.init) }
        func effect() -> SlideAnimation.Effect? {
            switch (kind, id) {
            case ("entr", _): return preset().map { .entrance($0) }
            case ("exit", _): return preset().map { .exit($0) }
            case ("path", _): return list.child("animMotion")?.attr("path").flatMap(path).map { .motion($0) }
            case ("emph", 26): return .emphasis(.pulse)
            case ("emph", 8): return number("animRot", "by").map { .emphasis(.spin(degrees: $0 / 60_000)) }
            case ("emph", 6): return number("by", "x").map { .emphasis(.scale($0 / 100_000)) }
            case ("emph", 1): return list.child("animClr")?.child("to").flatMap(color).map { .emphasis(.fillColor($0)) }
            case ("emph", 3): return list.child("animClr")?.child("to").flatMap(color).map { .emphasis(.textColor($0)) }
            case ("emph", 9): return number("strVal", "val").map { .emphasis(.opacity($0)) }
            default: return nil
            }
        }
        guard let effect = effect() else { return nil }
        var item = SlideAnimation(id: clock.attr("id") ?? "", effect, target: .element(shape), start: .onClick, duration: Self.isInstant(effect) ? .zero : .milliseconds(Int64(times.max() ?? 0)), delay: .milliseconds(Int64(delay)))
        item.autoreverses = ["1", "true"].contains(clock.attr("autoRev") ?? "")
        if let count = clock.attr("repeatCount") {
            if count == "indefinite" { item.repeats = clock.child("endCondLst") == nil ? .untilEndOfSlide : .untilNextClick }
            else { guard let value = Double(count) else { return nil }; item.repeats = .count(value / 1000) }
        }
        switch clock.child("iterate")?.attr("type") { case nil: break; case "wd": item.textBuild = .byWord; case "lt": item.textBuild = .byLetter; default: return nil }
        guard let made = try? make(item, on: shape, .whole, nodeType: clock.attr("nodeType") ?? "") else { return nil }
        // 要素のどの部分を動かすかは、呼出側が調べる。
        let original = node.copy()
        for target in original.descendants("spTgt") { target.content = [] }
        if case .motion = effect { for key in ["presetID", "presetSubtype"] { made.child("cTn")?.set(key, clock.attr(key)) } }
        return made.isSameTiming(as: original) ? item : nil
    }
    /// 経路を変えていなければ、編集画面のための値を引き継ぐ。
    func keepPathDetails(from old: MarkupNode, in new: MarkupNode) {
        for key in ["presetID", "presetSubtype"] { new.child("cTn")?.set(key, old.child("cTn")?.attr(key)) }
        guard let before = old.descendants("animMotion").first, let after = new.descendants("animMotion").first else { return }
        for key in ["path", "pathEditMode", "ptsTypes", "rAng"] { after.set(key, before.attr(key)) }
        if let center = before.child("rCtr") { after.content.append(.node(center.copy())) }
    }
}
