import Foundation

package struct Relationship: Sendable {
    package let id: String
    package let type: String
    package let target: String
    package let path: String?
    package var isExternal: Bool { path == nil }
    package init(id: String, type: String, target: String, path: String?) { self.id = id; self.type = type; self.target = target; self.path = path }
}
package struct OPCPackage: Sendable {
    package let archive: PackageArchive
    package let contentTypes: [String: String]
    package let defaults: [String: String]
    package let mainPart: String
    package let format: PresentationFormat
    package let limits: PackageLimits

    package init(_ data: Data, limits: PackageLimits) throws {
        try self.init(archive: PackageArchive(data, limits: limits), limits: limits)
    }
    package init(archive: PackageArchive, limits: PackageLimits) throws {
        self.archive = archive; self.limits = limits
        let types = try MarkupNode.parse(archive.read("[Content_Types].xml"), part: "[Content_Types].xml", limits: limits)
        guard types.name == "Types", types.namespace == NS.types else { throw SlideError.corruptedContainer(detail: "invalid content types root") }
        var overrides: [String: String] = [:], defs: [String: String] = [:]
        for child in types.children {
            guard child.namespace == NS.types else { throw SlideError.corruptedContainer(detail: "invalid content type namespace") }
            if child.name == "Override", let part = child.attr("PartName"), part.hasPrefix("/"), let mime = child.attr("ContentType") {
                let path = try Self.resolve(String(part.dropFirst()), from: "")
                guard overrides[path] == nil else { throw SlideError.corruptedContainer(detail: "duplicate content type override") }
                overrides[path] = mime
            } else if child.name == "Default", let ext = child.attr("Extension"), let mime = child.attr("ContentType") {
                let key = ext.lowercased()
                guard defs[key] == nil else { throw SlideError.corruptedContainer(detail: "duplicate default content type") }; defs[key] = mime
            } else { throw SlideError.corruptedContainer(detail: "invalid content type entry") }
        }
        contentTypes = overrides; defaults = defs
        let roots = try Self.relationships(archive: archive, source: "", limits: limits, required: true)
        let mains = roots.values.filter { $0.type == "officeDocument" }
        guard mains.count == 1, let main = mains.first?.path else { throw SlideError.corruptedContainer(detail: "expected one internal officeDocument relationship") }
        guard archive.entries[main] != nil else { throw SlideError.missingPart(path: main) }
        mainPart = main
        let mime = overrides[main] ?? defs[(main as NSString).pathExtension.lowercased()]
        switch mime {
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml": format = .pptx
        case "application/vnd.ms-powerpoint.presentation.macroEnabled.main+xml": format = .pptm
        default: throw SlideError.unrecognizedFormat
        }
    }
    package func type(of path: String) -> String? { contentTypes[path] ?? defaults[(path as NSString).pathExtension.lowercased()] }
    package var parts: [PackagePart] {
        archive.paths.filter { !$0.hasSuffix("/") }.map { p in
            let entry = archive.entries[p]!
            return PackagePart(path: p, contentType: type(of: p), compressedSize: entry.compressedSize, expandedSize: entry.expandedSize)
        }
    }
    package func relationships(from source: String) throws -> [String: Relationship] {
        try Self.relationships(archive: archive, source: source, limits: limits, required: source.isEmpty)
    }
    package static func resolve(_ target: String, from source: String) throws -> String {
        guard !target.contains("\\"), !target.contains("\0"), !target.contains("?"), !target.contains(":") else { throw SlideError.invalidRelationship(part: source, detail: "invalid internal URI") }
        let uri = String(target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
        guard let decoded = uri.removingPercentEncoding, !decoded.contains("\\"), !decoded.contains("\0"), !decoded.contains(":"), !decoded.contains("?"), !decoded.contains("#") else { throw SlideError.invalidRelationship(part: source, detail: "invalid URI encoding") }
        var segments = target.hasPrefix("/") ? [] : source.split(separator: "/").dropLast().map(String.init)
        for segment in decoded.split(separator: "/") {
            if segment == "." { continue }
            if segment == ".." {
                guard !segments.isEmpty else { throw SlideError.invalidRelationship(part: source, detail: "target escapes package") }; segments.removeLast()
            } else { segments.append(String(segment)) }
        }
        guard !segments.isEmpty else { throw SlideError.invalidRelationship(part: source, detail: "empty part URI") }
        return segments.joined(separator: "/")
    }
    private static func relationships(archive: PackageArchive, source: String, limits: PackageLimits, required: Bool) throws -> [String: Relationship] {
        let part: String
        if source.isEmpty { part = "_rels/.rels" }
        else {
            let components = source.split(separator: "/").map(String.init)
            part = (components.dropLast() + ["_rels", components.last! + ".rels"]).joined(separator: "/")
        }
        guard archive.entries[part] != nil else { if required { throw SlideError.missingPart(path: part) }; return [:] }
        let root = try MarkupNode.parse(archive.read(part), part: part, limits: limits)
        guard root.name == "Relationships", root.namespace == NS.rels else { throw SlideError.invalidRelationship(part: part, detail: "invalid root") }
        var result: [String: Relationship] = [:]
        for child in root.children {
            guard child.name == "Relationship", child.namespace == NS.rels,
                  let id = child.attr("Id"), !id.isEmpty, let uri = child.attr("Type"), let target = child.attr("Target"), !target.isEmpty,
                  result[id] == nil else { throw SlideError.invalidRelationship(part: part, detail: "malformed or duplicate relationship") }
            let mode = child.attr("TargetMode")
            guard mode == nil || mode == "Internal" || mode == "External" else { throw SlideError.invalidRelationship(part: part, detail: "invalid TargetMode") }
            let path = mode == "External" ? nil : try resolve(target, from: source)
            if let path, archive.entries[path] == nil { throw SlideError.missingPart(path: path) }
            // Keep foreign relationship URIs distinct; their last path component has no PresentationML meaning.
            let known = uri.hasPrefix(NS.r + "/") || uri.hasPrefix(NS.strictR + "/") || uri.hasPrefix(NS.rels + "/")
            result[id] = Relationship(id: id, type: known ? String(uri.split(separator: "/").last!) : uri, target: target, path: path)
        }
        return result
    }
}

extension OPCPackage {
    /// パーツパスはdecoded、relationship TargetはURI。fragmentは呼出側で保持する。
    package static func uri(for path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/"))!
    }
    package static func relationshipPart(for source: String) -> String {
        if source.isEmpty { return "_rels/.rels" }
        let segments = source.split(separator: "/").map(String.init)
        return (segments.dropLast() + ["_rels", segments.last! + ".rels"]).joined(separator: "/")
    }
}
extension PresentationFormat {
    /// `main.json`がスライドを持つ、Keynoteの交換用の形式か。
    package static func isInterchange(_ archive: PackageArchive) throws -> Bool {
        guard archive.entries["main.json"] != nil, archive.entries["[Content_Types].xml"] == nil else { return false }
        guard let root = try? JSONSerialization.jsonObject(with: archive.read("main.json")) as? [String: Any], root["slides"] is [Any] else { return false }
        return (root["type_identifier"] as? String).map { $0 == "com.apple.apps.content-language.presentation" } ?? true
    }
    /// 内容から形式を検出する。拡張子を信用せずKeynoteをZIPマーカーだけで推測しない。
    public static func detect(_ data: Data, limits: PackageLimits = .init()) throws -> Self {
        if data.starts(with: [0xD0,0xCF,0x11,0xE0,0xA1,0xB1,0x1A,0xE1]) { let compound = try CompoundFile(data: data, limits: limits)
            do { _ = try compound.stream("PowerPoint Document"); _ = try compound.stream("Current User"); return .ppt }
            catch SlideError.missingPart { throw SlideError.unsupportedContainer(detail: "暗号化Officeまたは非PPTのOLE") } }
        guard data.starts(with: [0x50,0x4B]) else {
            if data.starts(with: [0x1f, 0x8b]) || data.starts(with:[0xff,0xfe]) || data.starts(with:[0xfe,0xff]) || String(decoding: data.prefix(256), as: UTF8.self).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"\u{feff}"))).hasPrefix("<") {
                let root = try MarkupNode.parse(LegacyXMLInput.decode(data, limits: limits), part: "index.apxl", limits: limits)
                if root.name == "document", root.namespace == "urn:oasis:names:tc:opendocument:xmlns:office:1.0", root.attributes[root.namespace+"|mimetype"] == "application/vnd.oasis.opendocument.presentation" { return .odp }
                if LegacyXMLInput.isKeynote(root) { return .keynoteLegacy }
            }
            throw SlideError.unrecognizedFormat
        }
        let archive = try PackageArchive(data, limits: limits)
        if archive.entries["mimetype"] != nil, String(data: try archive.read("mimetype"), encoding: .utf8) == "application/vnd.oasis.opendocument.presentation" { return .odp }
        if let path = LegacyXMLInput.paths.first(where: { archive.entries[$0] != nil }) {
            let root = try MarkupNode.parse(LegacyXMLInput.decode(archive.read(path), limits: limits), part: path, limits: limits)
            if LegacyXMLInput.isKeynote(root) { return .keynoteLegacy }
        }
        if archive.entries["content.xml"] != nil {
            let root = try MarkupNode.parse(archive.read("content.xml"), part: "content.xml", limits: limits)
            if root.namespace == "http://openoffice.org/2000/office", root.name == "document-content", root.attributes["http://openoffice.org/2000/office|class"] == "presentation" { return .sxi }
        }
        func isKeynote(_ bytes: Data) throws -> Bool {
            do { return try IWAFraming.isKeynote(bytes, limit: limits.maxPartBytes) }
            catch SlideError.corruptedContainer { return false }
        }
        if archive.entries[".iwpv2"] != nil || archive.entries[".iwph"] != nil { throw SlideError.unsupportedEncryption(detail: "Keynote .iwpv2保護") }
        if archive.entries["Index/Document.iwa"] != nil, try isKeynote(archive.read("Index/Document.iwa")) { return .keynote }
        if archive.entries["Index.zip"] != nil {
            let index = try PackageArchive(archive.read("Index.zip"), limits: limits)
            if let path = ["Index/Document.iwa", "Document.iwa"].first(where: { index.entries[$0] != nil }), try isKeynote(index.read(path)) { return .keynote }
        }
        if try isInterchange(archive) { return .keyx }
        guard archive.entries["[Content_Types].xml"] != nil else { throw SlideError.unrecognizedFormat }
        return try OPCPackage(data, limits: limits).format
    }
}
