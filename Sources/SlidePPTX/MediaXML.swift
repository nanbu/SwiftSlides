import Foundation
import SlideCore

/// 音声・動画の参照と再生設定。
enum MediaXML {
    static let namespace = "http://schemas.microsoft.com/office/powerpoint/2010/main"
    static let relationship = "http://schemas.microsoft.com/office/2007/relationships/media"
    static let extensionID = "{DAA4B4D4-6D71-4841-9C94-3DE7FCFB9230}"
    static let types = ["video/mp4": "mp4", "video/quicktime": "mov", "video/x-m4v": "m4v", "video/mpeg": "mpg", "video/x-ms-wmv": "wmv", "video/avi": "avi",
                        "audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/wav": "wav", "audio/x-wav": "wav", "audio/aiff": "aiff", "audio/x-ms-wma": "wma"]
    /// 絵のない動画と音声に使う、濃い灰色の1画素。
    static let blankPoster = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mNwcHAAAAGEAMG9oro4AAAAAElFTkSuQmCC")!

    private static func time(_ raw: String?) -> Duration? { raw.flatMap(Double.init).flatMap { $0.isFinite && $0 >= 0 && $0 < 1e12 ? .milliseconds($0) : nil } }
    static func read(_ node: MarkupNode, into playback: inout Media.Playback) {
        func child(_ name: String) -> MarkupNode? { node.children.first { $0.namespace == namespace && $0.name == name } }
        playback.trimStart = time(child("trim")?.attr("st")) ?? .zero; playback.trimEnd = time(child("trim")?.attr("end")) ?? .zero
        playback.fadeIn = time(child("fade")?.attr("in")) ?? .zero; playback.fadeOut = time(child("fade")?.attr("out")) ?? .zero
        playback.bookmarks = child("bmkLst")?.children.compactMap { mark in time(mark.attr("time")).map { .init(mark.attr("name") ?? "", at: $0) } } ?? []
    }
    static func readTiming(_ node: MarkupNode, into playback: inout Media.Playback) {
        guard let media = node.child("cMediaNode") else { return }
        func flag(_ raw: String?, _ fallback: Bool) -> Bool { raw.map { ["1", "true"].contains($0) } ?? fallback }
        playback.volume = min(1, max(0, (media.attr("vol").flatMap(Double.init) ?? 50_000) / 100_000))
        playback.isMuted = flag(media.attr("mute"), false)
        playback.slideCount = max(1, media.attr("numSld").flatMap(Int.init) ?? 1)
        playback.hidesWhenStopped = !flag(media.attr("showWhenStopped"), true)
        playback.playsFullScreen = flag(node.attr("fullScrn"), false)
        playback.loops = media.child("cTn")?.attr("repeatCount") == "indefinite"
    }

    static func validate(_ media: Media) throws {
        let playback = media.playback
        guard (0...1).contains(playback.volume) else { throw SlideError.invalidModel(detail: "音量は0〜1です") }
        guard (1...999).contains(playback.slideCount) else { throw SlideError.invalidModel(detail: "音声を続けるスライド数は1〜999です") }
        guard media.kind == .video || !playback.playsFullScreen else { throw SlideError.invalidModel(detail: "音声は全画面で再生できません") }
        guard media.kind == .audio || playback.slideCount == 1 else { throw SlideError.invalidModel(detail: "動画は次のスライドへ続けられません") }
        for mark in playback.bookmarks { try ModelValidation.string(mark.name) }
    }
    private static func make(_ name: String, _ attributes: [String: String?] = [:]) -> MarkupNode {
        let node = MarkupNode(name: name, namespace: namespace, qualifiedName: "p14:" + name, namespaces: ["p14": namespace])
        for (key, value) in attributes { node.set(key, value) }
        return node
    }
    /// 変わった設定だけを書く。
    static func patch(_ node: MarkupNode, from old: Media.Playback?, to new: Media.Playback) throws {
        let order = ["trim", "fade", "bmkLst", "extLst"]
        func put(_ name: String, _ made: MarkupNode?) {
            node.content.removeAll { if case .node(let child) = $0 { child.name == name && child.namespace == namespace } else { false } }
            guard let made else { return }
            let rank = order.firstIndex(of: name)!
            let index = node.content.firstIndex { if case .node(let child) = $0 { (order.firstIndex(of: child.name) ?? -1) > rank } else { false } }
            node.content.insert(.node(made), at: index ?? node.content.count)
        }
        func time(_ value: Duration, _ name: String) throws -> String? { let value = try value.milliseconds(name); return value == 0 ? nil : String(value) }
        let old = old ?? .init()
        if old.trimStart != new.trimStart || old.trimEnd != new.trimEnd {
            let start = try time(new.trimStart, "先頭から省く長さ"), end = try time(new.trimEnd, "末尾から省く長さ")
            put("trim", start == nil && end == nil ? nil : make("trim", ["st": start, "end": end]))
        }
        if old.fadeIn != new.fadeIn || old.fadeOut != new.fadeOut {
            let start = try time(new.fadeIn, "音量を上げる長さ"), end = try time(new.fadeOut, "音量を下げる長さ")
            put("fade", start == nil && end == nil ? nil : make("fade", ["in": start, "out": end]))
        }
        if old.bookmarks != new.bookmarks {
            let list = make("bmkLst")
            list.content = try new.bookmarks.map { .node(make("bmk", ["name": $0.name, "time": String(try $0.time.milliseconds("目印の時刻"))])) }
            put("bmkLst", new.bookmarks.isEmpty ? nil : list)
        }
    }
    /// 時間構造の中の再生設定。
    static func timing(_ media: Media, shape: String, xml: PPTXXML) throws -> MarkupNode {
        let clock = xml.p("cTn", ["fill": "hold", "display": "0"], [xml.p("stCondLst", [:], [xml.p("cond", ["delay": "indefinite"])])])
        if media.kind == .audio {
            clock.content.append(.node(xml.p("endCondLst", [:], [xml.p("cond", ["evt": "onStopAudio", "delay": "0"], [xml.p("tgtEl", [:], [xml.p("sldTgt")])])])))
        }
        let node = xml.p(media.kind.rawValue, [:], [xml.p("cMediaNode", [:], [clock, xml.p("tgtEl", [:], [xml.p("spTgt", ["spid": shape])])])])
        try patchTiming(node, from: nil, to: media.playback)
        return node
    }
    static func patchTiming(_ node: MarkupNode, from old: Media.Playback?, to new: Media.Playback) throws {
        guard let media = node.child("cMediaNode"), let clock = media.child("cTn") else { throw SlideError.unsafeEdit(detail: "再生設定の原本構造がありません") }
        let defaults = Media.Playback()
        if old?.volume != new.volume { media.set("vol", try PPTXXML.scaled(new.volume, 100_000, 0...1, "音量")) }
        if (old ?? defaults).isMuted != new.isMuted { media.set("mute", new.isMuted ? "1" : nil) }
        if (old ?? defaults).slideCount != new.slideCount { media.set("numSld", new.slideCount == 1 ? nil : String(new.slideCount)) }
        if (old ?? defaults).hidesWhenStopped != new.hidesWhenStopped { media.set("showWhenStopped", new.hidesWhenStopped ? "0" : nil) }
        if (old ?? defaults).playsFullScreen != new.playsFullScreen { node.set("fullScrn", new.playsFullScreen ? "1" : nil) }
        if (old ?? defaults).loops != new.loops { clock.set("repeatCount", new.loops ? "indefinite" : nil) }
    }
}

extension PPTXWriter {
    /// 渡された音声・動画をパーツにする。同じbytesは一つにまとめる。
    func mediaPart(_ asset: Asset, kind: Media.Kind?) throws -> String {
        guard let ext = MediaXML.types[asset.contentType] else { throw SlideError.invalidModel(detail: "音声・動画のContent-Typeが未対応です") }
        guard kind == nil || asset.contentType.hasPrefix(kind!.rawValue + "/") else { throw SlideError.invalidModel(detail: "音声・動画の種類とContent-Typeが合いません") }
        return try assetPart(asset, extension: ext)
    }
}
extension PartEditor {
    func makeMedia(_ media: Media, _ e: Element, common: MarkupNode, holder: MarkupNode, xml: PPTXXML, properties: (ShapeGeometry) throws -> MarkupNode) throws -> MarkupNode {
        try MediaXML.validate(media)
        let click = xml.a("hlinkClick", ["action": "ppaction://media"]); click.setRel("id", "", strict: strict); common.content.insert(.node(click), at: 0)
        let part = try writer.mediaPart(media.asset, kind: media.kind)
        let file = xml.a(media.kind.rawValue + "File"); file.setRel("link", try writer.addRelationship(rels, type: media.kind.rawValue, target: "/" + part, strict: strict), strict: strict)
        holder.insert(file, order: ["ph", "audioCd", "wavAudioFile", "audioFile", "videoFile", "quickTimeFile", "custDataLst", "extLst"])
        try MediaXML.patch(try mediaNode(in: holder, part: part), from: nil, to: media.playback)
        let picture = xml.p("blipFill", [:], [xml.a("stretch", [:], [xml.a("fillRect")])])
        let poster = try media.poster ?? { () throws -> Image in
            writer.warnings.add(.posterSubstituted, part: path, element: "pic", message: "\(media.kind == .video ? "動画の表紙" : "音声のアイコン")がないため、無地の画像を書きました", feature: "MED-001", slideID: slideID, elementID: e.id)
            return try Image(data: MediaXML.blankPoster)
        }()
        try xml.patchPicture(picture, from: nil, to: poster)
        return xml.p("pic", [:], [xml.p("nvPicPr", [:], [common, xml.p("cNvPicPr", [:], [xml.a("picLocks", ["noGrp": e.placeholder == nil ? nil : "1", "noChangeAspect": "1"])]), holder]), picture, try properties(poster.mask)])
    }
    /// 再生設定を持つ拡張。なければ作る。
    private func mediaNode(in holder: MarkupNode, part: String) throws -> MarkupNode {
        if let node = holder.descendants("media", ns: MediaXML.namespace).first { return node }
        let xml = xml(), node = MarkupNode(name: "media", namespace: MediaXML.namespace, qualifiedName: "p14:media", namespaces: ["p14": MediaXML.namespace])
        node.setRel("embed", try writer.addRelationship(rels, type: MediaXML.relationship, target: "/" + part), strict: strict)
        let list: MarkupNode
        if let existing = holder.child("extLst") { list = existing } else { list = xml.p("extLst"); holder.content.append(.node(list)) }
        list.content.append(.node(xml.p("ext", ["uri": MediaXML.extensionID], [node]))); return node
    }
    func patchMedia(_ new: Media, from old: Media, _ e: Element, node: MarkupNode) throws {
        try MediaXML.validate(new)
        guard new.kind == old.kind, let holder = node.child("nvPicPr")?.child("nvPr") else { throw SlideError.unsafeEdit(detail: "音声と動画の入れ替えは未対応です") }
        let xml = xml(elementID: e.id)
        if new.asset != old.asset {
            let part = try writer.mediaPart(new.asset, kind: new.kind)
            guard let file = holder.children.first(where: { $0.isA && $0.name == new.kind.rawValue + "File" }) else { throw SlideError.unsafeEdit(detail: "この音声・動画の参照は変更できません") }
            file.setRel("link", try writer.addRelationship(rels, type: new.kind.rawValue, target: "/" + part, strict: strict), strict: strict)
            if let reference = holder.descendants("media", ns: MediaXML.namespace).first {
                reference.attributes["\(strict ? NS.strictR : NS.r)|link"] = nil
                reference.setRel("embed", try writer.addRelationship(rels, type: MediaXML.relationship, target: "/" + part), strict: strict)
            }
            writer.warnings.add(.orphanedParts, part: path, element: "media", message: "置き換えた音声・動画の未参照パーツを残します", feature: "MED-001", slideID: slideID, elementID: e.id)
        }
        let before = old.playback, after = new.playback
        if before.trimStart != after.trimStart || before.trimEnd != after.trimEnd || before.fadeIn != after.fadeIn || before.fadeOut != after.fadeOut || before.bookmarks != after.bookmarks {
            guard let part = new.asset.partPath ?? (try? writer.mediaPart(new.asset, kind: new.kind)) else { throw SlideError.unsafeEdit(detail: "外部の音声・動画の再生範囲は変更できません") }
            try MediaXML.patch(try mediaNode(in: holder, part: part), from: before, to: after)
        }
        guard new.poster != old.poster else { return }
        guard let poster = new.poster, let picture = node.child("blipFill") else { throw SlideError.unsafeEdit(detail: "音声・動画の表紙は取り除けません") }
        try xml.patchPicture(picture, from: old.poster, to: poster)
        if let mask = old.poster?.mask, mask != poster.mask, let shape = node.child("spPr") { try xml.patchGeometry(shape, from: mask, to: poster.mask) }
    }
}
