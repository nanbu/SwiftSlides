import Foundation
import SlideCore

/// 画面切り替え。新しい指定は、古いアプリのための代わりと組にして書く。
enum TransitionXML {
    static let timing = "http://schemas.microsoft.com/office/powerpoint/2010/main"
    static let morph = "http://schemas.microsoft.com/office/powerpoint/2015/09/main"
    private static let durationKey = "\(timing)|dur"

    /// 切り替えの組だけを入れた、互換用の包み。
    static func isContainer(_ node: MarkupNode) -> Bool {
        node.namespace == markupCompatibilityNamespace && node.name == "AlternateContent" && !node.children.isEmpty && node.children.allSatisfy { branch in
            branch.namespace == markupCompatibilityNamespace && ["Choice", "Fallback"].contains(branch.name) && branch.children.allSatisfy { $0.isP && $0.name == "transition" }
        } && node.children.contains { !$0.children.isEmpty }
    }
    static func container(in root: MarkupNode) -> MarkupNode? { root.children.first { $0.isP && $0.name == "transition" || isContainer($0) } }
    private static func branches(_ container: MarkupNode) -> [MarkupNode] { container.name == "transition" ? [container] : container.children.flatMap(\.children) }
    /// PowerPointが使う切り替え。
    static func current(in root: MarkupNode) -> MarkupNode? { container(in: root).flatMap { branches($0).first } }

    private static func time(_ value: Duration?, _ name: String) throws -> String? { try value.map { String(try $0.milliseconds(name)) } }
    private static func setDuration(_ node: MarkupNode, _ value: String?) {
        node.attributes[durationKey] = value; node.attributeNames[durationKey] = value == nil ? nil : "p14:dur"
        if value != nil { node.namespaces["p14"] = timing }
    }
    private static func speed(_ duration: Duration?) -> String? { duration.map { $0 <= .milliseconds(500) ? "fast" : $0 <= .seconds(1) ? "med" : "slow" } }

    private static func make(_ new: SlideTransition, sound: MarkupNode?, xml: PPTXXML) throws -> MarkupNode {
        guard new.effect.isAuthorable else { throw SlideError.unsafeEdit(detail: "この画面切り替えは新しく作れません: \(new.effect.name)") }
        let isMorph = new.effect.name == "morph", duration = try time(new.duration, "画面切り替えの長さ")
        func transition(_ effect: MarkupNode, isCurrent: Bool) throws -> MarkupNode {
            let node = xml.p("transition", ["spd": speed(new.duration), "advClick": new.advancesOnClick ? nil : "0", "advTm": try time(new.advancesAfter, "自動で進むまでの時間")], [effect] + (sound.map { [$0.copy()] } ?? []))
            if isCurrent { setDuration(node, duration) }
            return node
        }
        let basic = xml.p(isMorph ? "fade" : new.effect.name)
        if !isMorph { for (key, value) in new.effect.options { basic.set(key, value) } }
        guard isMorph || duration != nil else { return try transition(basic, isCurrent: false) }
        var effect = basic
        if isMorph {
            effect = .init(name: "morph", namespace: morph, qualifiedName: "p159:morph", namespaces: ["p159": morph])
            for (key, value) in new.effect.options { effect.set(key, value) }
        }
        return wrap(try transition(effect, isCurrent: true), fallback: try transition(basic.copy(), isCurrent: false), requires: isMorph ? ("p159", morph) : ("p14", timing))
    }
    static func wrap(_ choice: MarkupNode, fallback: MarkupNode, requires: (prefix: String, namespace: String)) -> MarkupNode {
        func mc(_ name: String, _ child: [MarkupNode], _ namespaces: [String: String] = [:]) -> MarkupNode {
            let node = MarkupNode(name: name, namespace: markupCompatibilityNamespace, qualifiedName: "mc:" + name, namespaces: namespaces.merging(["mc": markupCompatibilityNamespace]) { a, _ in a })
            node.content = child.map(MarkupNode.Content.node); return node
        }
        let branch = mc("Choice", [choice], [requires.prefix: requires.namespace]); branch.set("Requires", requires.prefix)
        return mc("AlternateContent", [branch, mc("Fallback", [fallback])])
    }

    static func patch(_ root: MarkupNode, from old: SlideTransition?, to new: SlideTransition?, xml: PPTXXML, sound: (Asset) throws -> String, lose: (String) -> Void) throws {
        guard old != new else { return }
        let container = container(in: root)
        guard (old == nil) == (container == nil) else { throw SlideError.unsafeEdit(detail: "画面切り替えと原本の対応が不明です") }
        let index = container.flatMap { container in root.content.firstIndex { if case .node(let node) = $0 { node === container } else { false } } }
        guard let new else { if let index { root.content.remove(at: index) }; return }
        func soundNode() throws -> MarkupNode? {
            guard let asset = new.sound else { return nil }
            if asset == old?.sound { return container.flatMap { branches($0).first }?.child("sndAc") }
            let node = xml.p("snd", ["name": ""]); node.setRel("embed", try sound(asset), strict: xml.strict)
            return xml.p("sndAc", [:], [xml.p("stSnd", [:], [node])])
        }
        let soundNode = try soundNode()
        if let container, let old, old.effect == new.effect, new.duration == nil || container.name == "AlternateContent" {
            for node in branches(container) {
                if old.advancesOnClick != new.advancesOnClick { node.set("advClick", new.advancesOnClick ? nil : "0") }
                if old.advancesAfter != new.advancesAfter { node.set("advTm", try time(new.advancesAfter, "自動で進むまでの時間")) }
                if old.duration != new.duration {
                    node.set("spd", speed(new.duration))
                    // 代わりの切り替えには、長さの指定を加えない。
                    if new.duration == nil || node === branches(container)[0] { setDuration(node, try time(new.duration, "画面切り替えの長さ")) }
                }
                guard old.sound != new.sound else { continue }
                node.remove(["sndAc"])
                if let soundNode {
                    let end = node.content.firstIndex { if case .node(let child) = $0 { child.isP && child.name == "extLst" } else { false } }
                    node.content.insert(.node(soundNode.copy()), at: end ?? node.content.count)
                }
            }
            return
        }
        for node in container.map(branches) ?? [] where node.child("extLst") != nil { lose("画面切り替えの未対応の内容が、置き換えで出力から消えます"); break }
        let made: MarkupNode
        if let container, let old, old.effect == new.effect, !new.effect.isAuthorable {
            // 作れない効果でも、長さの追加は元の指定を保って行える。
            let choice = container.copy(), value = SlideTransition(.fade, advancesOnClick: new.advancesOnClick, advancesAfter: new.advancesAfter)
            choice.set("spd", speed(new.duration)); choice.set("advClick", value.advancesOnClick ? nil : "0"); choice.set("advTm", try time(value.advancesAfter, "自動で進むまでの時間"))
            choice.remove(["sndAc"]); if let soundNode { choice.content.append(.node(soundNode.copy())) }
            let fallback = choice.copy(); setDuration(fallback, nil); setDuration(choice, try time(new.duration, "画面切り替えの長さ"))
            made = wrap(choice, fallback: fallback, requires: ("p14", timing))
        } else { made = try make(new, sound: soundNode, xml: xml) }
        if let index { root.content[index] = .node(made) }
        else {
            let next = root.content.firstIndex { item in
                guard case .node(let node) = item else { return false }
                return node.isP && ["timing", "extLst"].contains(node.name) || node.namespace == markupCompatibilityNamespace && !node.descendants("timing").isEmpty
            }
            root.content.insert(.node(made), at: next ?? root.content.count)
        }
    }
}
extension PPTXWriter {
    func patchTransition(_ root: MarkupNode, from old: SlideTransition?, to new: SlideTransition?, editor: PartEditor) throws {
        try TransitionXML.patch(root, from: old, to: new, xml: editor.xml(), sound: { asset in
            guard ["audio/wav", "audio/x-wav"].contains(asset.contentType) else { throw SlideError.invalidModel(detail: "画面切り替えの音はWAVです") }
            return try addRelationship(editor.rels, type: "audio", target: "/" + mediaPart(asset, kind: .audio), strict: editor.strict)
        }, lose: { editor.lose("transition", $0, feature: "ANI-001", elementID: nil) })
    }
}
