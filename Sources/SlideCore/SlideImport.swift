import Foundation

/// 別文書へのリンクを暗黙に失わないための対応表。
public struct SlideImportOptions: Sendable {
    /// 取り込み元のスライドIDから、取り込み先のスライドIDへの対応。
    public var slideLinks: [String: String]
    public init(slideLinks: [String: String] = [:]) { self.slideLinks = slideLinks }
}

public protocol SlideImportingCodec: PresentationCodec {
    @discardableResult func duplicateSlide(id: String, in presentation: inout Presentation, at index: Int?) throws -> String
    @discardableResult func importSlide(id: String, from source: Presentation, into destination: inout Presentation,
        at index: Int?, options: SlideImportOptions) throws -> String
}

extension CodecSet {
    /// スライドを文書の中で複製し、新しいIDを返す。位置を省くと、元のスライドの直後に入る。
    @discardableResult public func duplicateSlide(id: String, in presentation: inout Presentation, at index: Int? = nil) throws -> String {
        try OperationCancellation.check()
        guard let implementation = try codec(presentation.sourceFormat ?? .pptx) as? any SlideImportingCodec else {
            throw SlideError.unsafeEdit(detail: "このコーデックはスライドの複製を提供しません")
        }
        return try implementation.duplicateSlide(id: id, in: &presentation, at: index)
    }
    /// ほかの文書のスライドを取り込み、新しいIDを返す。位置を省くと末尾に入る。
    @discardableResult public func importSlide(id: String, from source: Presentation, into destination: inout Presentation,
        at index: Int? = nil, options: SlideImportOptions = .init()) throws -> String {
        try OperationCancellation.check()
        guard let implementation = try codec(destination.sourceFormat ?? .pptx) as? any SlideImportingCodec else {
            throw SlideError.unsafeEdit(detail: "このコーデックはスライドの取り込みを提供しません")
        }
        return try implementation.importSlide(id: id, from: source, into: &destination, at: index, options: options)
    }
}

package struct CloneSlideLink: Sendable, Equatable, Codable {
    package let part: String
    package let relationshipID: String
    package let slideID: String
    package let fragment: String
    package init(part: String, relationshipID: String, slideID: String, fragment: String = "") {
        self.part = part; self.relationshipID = relationshipID; self.slideID = slideID; self.fragment = fragment
    }
}

/// writerが原本XMLとして扱う、不変の取り込みsnapshot。
package struct SlideClone: Sendable, Equatable, Codable {
    package let baseline: Slide
    /// この取り込みで加えたマスター。
    package let masters: [SlideMaster]
    package let slidePath: String
    package let notesPath: String?
    package let notesOmitted: Bool
    package let parts: [String: Data]
    package let contentTypes: [String: String]
    package let links: [CloneSlideLink]
    package let graph: PackageGraph
    package let origins: [String: String]
    /// 取り込み元の新形式のコメントの作者。番号から属性を引く。
    package let commentAuthors: [String: [String: String]]?
    package init(baseline: Slide, masters: [SlideMaster], slidePath: String, notesPath: String?, notesOmitted: Bool, parts: [String: Data],
                 contentTypes: [String: String], links: [CloneSlideLink], graph: PackageGraph, origins: [String: String], commentAuthors: [String: [String: String]]? = nil) {
        self.baseline = baseline; self.masters = masters; self.slidePath = slidePath; self.notesPath = notesPath; self.notesOmitted = notesOmitted
        self.parts = parts; self.contentTypes = contentTypes; self.links = links; self.graph = graph; self.origins = origins; self.commentAuthors = commentAuthors
    }
}
