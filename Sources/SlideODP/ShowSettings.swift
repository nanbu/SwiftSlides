import Foundation
import SlideCore

/// 発表の設定（`presentation:settings`）。
enum ODPShowSettings {
    /// 型で表す属性が一つもなければ、指定なしとして読む。
    static func read(_ node: MarkupNode?) -> SlideShowSettings? {
        guard let node else { return nil }
        func value(_ name: String) -> String? { node.odf(ODF.presentation, name) }
        guard ["endless", "force-manual", "animations", "full-screen"].contains(where: { value($0) != nil }) else { return nil }
        return .init(mode: value("full-screen") == "false" ? .window() : .presenter, loops: value("endless") == "true", playsAnimations: value("animations") != "disabled", usesTimings: value("force-manual") != "true")
    }
    static func node(_ settings: SlideShowSettings?) -> ODFNode? {
        guard let settings else { return nil }
        var node = ODFNode("presentation:settings"); for (key, value) in attributes(settings) { node["presentation:" + key] = value }
        return node.isBare ? nil : node
    }
    static func update(_ node: MarkupNode, _ settings: SlideShowSettings?) {
        for (key, value) in attributes(settings ?? .init()) { node.setODF("presentation:" + key, value) }
    }
    private static func attributes(_ settings: SlideShowSettings) -> [(String, String?)] {
        var isWindow = false, isKiosk = false
        switch settings.mode { case .presenter: break; case .window: isWindow = true; case .kiosk: isKiosk = true }
        return [("full-screen", isWindow ? "false" : nil), ("endless", settings.loops || isKiosk ? "true" : nil), ("animations", settings.playsAnimations ? nil : "disabled"), ("force-manual", settings.usesTimings ? nil : "true")]
    }
    static func losses(_ settings: SlideShowSettings?, _ warnings: WarningCollector) {
        guard let settings else { return }
        func lose(_ feature: FeatureID, _ message: String) { warnings.add(.droppedContent, part: "content.xml", element: "settings", message: message, feature: feature) }
        if case .kiosk = settings.mode { lose("SHW-003", "操作なしで繰り返す発表の形はODPに保存できません") }
        if settings.range != .all { lose("SHW-004", "発表に使うスライドの範囲はODPに保存できません") }
        if settings.penColor != nil { lose("SHW-005", "ペンの色はODPに保存できません") }
    }
}
