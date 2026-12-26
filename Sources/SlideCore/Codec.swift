import Foundation

/// 対応する形式。保存できるのはPPTX・PPTM・ODPと、書き出し専用の`.keyx`で、ほかは読んで変換する。
public enum PresentationFormat: String, Sendable, Codable, CaseIterable {
    case pptx, pptm, odp, keynote, ppt, keynoteLegacy, sxi
    /// Keynoteの交換用の形式（Keynote Interchange Format）。書き出し専用。
    case keyx

    /// 標準拡張子。対応codecの有無とは独立した形式名。
    public var fileExtension: String { self == .keynote || self == .keynoteLegacy ? "key" : rawValue }
    public init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "pptx": self = .pptx
        case "pptm": self = .pptm
        case "odp", "fodp": self = .odp
        case "key": self = .keynote
        case "keyx": self = .keyx
        case "ppt", "pot", "pps": self = .ppt
        case "sxi", "sti": self = .sxi
        default: return nil
        }
    }
}
/// 解析・保存が成功できない理由。
public enum SlideError: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
    case unknownFormat
    case noCodec(for: PresentationFormat)
    case unsupportedContainer(String)
    case corruptedPackage(String)
    case invalidXML(part: String, detail: String)
    case missingPart(String)
    case invalidRelationship(part: String, detail: String)
    case limitExceeded(String)
    case invalidModel(String)
    case slideNotFound(id: String)
    case elementNotFound(id: String)
    /// 要素の種類が、編集しようとした種類と違う。
    case contentMismatch(expected: String, actual: String)
    case outputFormatMismatch(format: PresentationFormat, fileExtension: String)
    case unsafeEdit(String)
    /// 保存すると失う内容がある。すべての箇所を含む。
    case lossyWrite([SlideDiagnostic])
    case stalePlan
    case wrongPassword
    case unsupportedEncryption(detail: String)
    public var description: String {
        switch self {
        case .unknownFormat: "プレゼンテーションの形式を判定できません。"
        case .noCodec(let f): "\(f.rawValue) のコーデックは登録されていません。"
        case .unsupportedContainer(let s): "未対応のコンテナ: \(s)"
        case .corruptedPackage(let s): "破損したパッケージ: \(s)"
        case .invalidXML(let p,let s): "XMLの解析失敗 (\(p)): \(s)"
        case .missingPart(let p): "パーツがありません: \(p)"
        case .invalidRelationship(let p,let s): "不正な参照 (\(p)): \(s)"
        case .limitExceeded(let s): "制限を超えました: \(s)"
        case .invalidModel(let s): "モデルが不正です: \(s)"
        case .slideNotFound(let id): "スライドがありません: \(id)"
        case .elementNotFound(let id): "要素がありません: \(id)"
        case .contentMismatch(let expected, let actual): "要素の種類が違います。必要な種類: \(expected)、実際の種類: \(actual)"
        case .outputFormatMismatch(let format, let ext): "保存形式 \(format.rawValue) と保存先の拡張子 .\(ext) が一致しません。"
        case .unsafeEdit(let s): "安全に保存できない編集: \(s)"
        case .lossyWrite(let losses): "保存すると失う内容があります（\(losses.count)件）: " + losses.prefix(5).map(\.message).joined(separator: " / ")
        case .stalePlan: "保存計画の作成後に原本・モデル・保存条件・コーデック登録が変わりました。再計画してください。"
        case .wrongPassword: "パスワードが一致しません。"
        case .unsupportedEncryption(let s): "未対応の暗号方式: \(s)"
        }
    }
    public var errorDescription: String? { description }
}
/// 宣言サイズとXML解析量の上限。プロセスメモリ予算ではない。
public struct PackageLimits: Sendable {
    public var maxEntries: Int
    public var maxExpandedBytes: Int
    public var maxPartBytes: Int
    public var maxXMLDepth: Int
    public var maxXMLNodes: Int
    public var maxTableCells: Int
    public init(maxEntries: Int = 10_000, maxExpandedBytes: Int = 512 << 20, maxPartBytes: Int = 128 << 20, maxXMLDepth: Int = 128, maxXMLNodes: Int = 2_000_000, maxTableCells: Int = 1_000_000) {
        self.maxEntries = maxEntries; self.maxExpandedBytes = maxExpandedBytes; self.maxPartBytes = maxPartBytes; self.maxXMLDepth = maxXMLDepth; self.maxXMLNodes = maxXMLNodes; self.maxTableCells = maxTableCells
    }
}
/// モデルを構築せず検査する際の設定。
public struct InspectOptions: Sendable {
    public var limits: PackageLimits
    public init(limits: PackageLimits = .init()) { self.limits = limits }
}
public struct ReadOptions: Sendable {
    /// 展開済み索引パーツの共有cache上限。file readerの圧縮cacheBytesとは別枠。
    public var indexedCacheBytes: Int = 8 << 20
    public var odfTransformAngleUnit: ODFTransformAngleUnit = .radians
    /// 独自ODP engineの明示解釈器。nilの結果は原本/診断へ残す。
    public var geometryProvider: (@Sendable (CustomGeometryRequest) throws -> EnhancedGeometry?)?
    /// 外部workbookを呼出側が明示的に供給する。libraryはネットワーク取得しない。
    public var workbookProvider: (@Sendable (PartReference) throws -> Data)?
    public var limits: PackageLimits
    public var includesNotes: Bool
    public init(limits: PackageLimits = .init(), includesNotes: Bool = true,
                indexedCacheBytes: Int = 8 << 20, odfTransformAngleUnit: ODFTransformAngleUnit = .radians,
                geometryProvider: (@Sendable (CustomGeometryRequest) throws -> EnhancedGeometry?)? = nil,
                workbookProvider: (@Sendable (PartReference) throws -> Data)? = nil) {
        self.limits = limits; self.includesNotes = includesNotes
        self.indexedCacheBytes = indexedCacheBytes; self.odfTransformAngleUnit = odfTransformAngleUnit
        self.geometryProvider = geometryProvider; self.workbookProvider = workbookProvider
    }
}
/// 保存で失う内容の扱い。
public enum LossPolicy: Sendable, Hashable, Codable {
    /// 失う内容があれば、すべての箇所を挙げてthrowする。
    case reject
    /// 保存し、失った内容をwarningsで返す。
    case report
    /// 指定した機能の損失だけを認める。
    case allow(Set<FeatureID>)

    private enum CodingKeys: String, CodingKey { case policy, features }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .policy) {
        case "reject": self = .reject
        case "report": self = .report
        case "allow": self = .allow(Set(try c.decode([FeatureID].self, forKey: .features)))
        case let name: throw DecodingError.dataCorruptedError(forKey: .policy, in: c, debugDescription: "未知の損失規則: \(name)")
        }
    }
    /// 機能の順番をそろえ、同じ規則から同じfingerprintを作る。
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .reject: try c.encode("reject", forKey: .policy)
        case .report: try c.encode("report", forKey: .policy)
        case .allow(let features): try c.encode("allow", forKey: .policy); try c.encode(features.sorted { $0.rawValue < $1.rawValue }, forKey: .features)
        }
    }
}
public struct WriteOptions: Sendable, Hashable, Codable {
    public var losses: LossPolicy
    /// PPTXのコメントの形式。すでにコメントを持つスライドでは元の形式を保ち、ODPには影響しない。
    public var commentStyle: CommentStyle
    public var compress: Bool
    public init(losses: LossPolicy = .reject, commentStyle: CommentStyle = .threaded, compress: Bool = true) {
        self.losses = losses; self.commentStyle = commentStyle; self.compress = compress
    }
    /// 認めていない損失を全件まとめてthrowする。
    package func checkLosses(_ warnings: [SlideWarning]) throws {
        let losses = warnings.filter { $0.code == .droppedContent || $0.code == .substitutedContent }.filter { warning in
            switch self.losses {
            case .reject: true
            case .report: false
            case .allow(let features): warning.feature.map { !features.contains($0) } ?? true
            }
        }
        if !losses.isEmpty { throw SlideError.lossyWrite(losses.map { var loss = $0.diagnostic(stage: .write); loss.severity = .error; return loss }) }
    }
}
/// 機械的に判定できる警告。part/element単位に件数を集約する。
public struct SlideWarning: Sendable, Hashable, Codable {
    public enum Code: String, Sendable, Codable { case unsupportedContent, uninterpretedFormatting, unsupportedPart, notesOmitted, macrosPreserved, rewrittenContent, orphanedParts, droppedContent, substitutedContent, connectorDetached, posterSubstituted }
    public var code: Code
    public var part: String
    public var element: String
    public var message: String
    public var count: Int
    public var feature: FeatureID?
    public var slideID: String?
    public var elementID: String?
    public init(code: Code, part: String, element: String, message: String, count: Int = 1,
                feature: FeatureID? = nil, slideID: String? = nil, elementID: String? = nil) {
        self.code = code; self.part = part; self.element = element; self.message = message; self.count = count
        self.feature = feature; self.slideID = slideID; self.elementID = elementID
    }
}
package final class WarningCollector {
    private struct Key: Hashable {
        let code: SlideWarning.Code
        let part: String
        let element: String
        let feature: FeatureID?
        let slideID: String?
        let elementID: String?
    }
    private var warnings: [SlideWarning] = []
    private var indices: [Key: Int] = [:]
    package init() {}
    package func add(_ code: SlideWarning.Code, part: String, element: String, message: String,
                     feature: FeatureID? = nil, slideID: String? = nil, elementID: String? = nil) {
        let key = Key(code: code, part: part, element: element, feature: feature, slideID: slideID, elementID: elementID)
        if let i = indices[key] { warnings[i].count += 1 } else {
            indices[key] = warnings.count
            warnings.append(.init(code: code, part: part, element: element, message: message,
                                  feature: feature, slideID: slideID, elementID: elementID))
        }
    }
    package func add(_ warning: SlideWarning) {
        add(warning.code, part: warning.part, element: warning.element, message: warning.message, feature: warning.feature, slideID: warning.slideID, elementID: warning.elementID)
        if warning.count > 1, let index = indices[.init(code: warning.code, part: warning.part, element: warning.element, feature: warning.feature, slideID: warning.slideID, elementID: warning.elementID)] { warnings[index].count += warning.count - 1 }
    }
    package var result: [SlideWarning] { warnings }
}
public struct ReadResult: Sendable {
    public var presentation: Presentation
    public var warnings: [SlideWarning] { presentation.readWarnings }
    public var preservationSummary: PreservationSummary { presentation.preservationSummary }
    public var diagnostics: [SlideDiagnostic] { presentation.readDiagnostics }
    public init(presentation: Presentation) { self.presentation = presentation }
}
/// 保存結果のbytesと編集に伴う警告。
public struct WriteResult: Sendable {
    public let data: Data
    public let warnings: [SlideWarning]
    public var diagnostics: [SlideDiagnostic] { warnings.map { $0.diagnostic(stage: .write) } }
    public init(data: Data, warnings: [SlideWarning] = []) { self.data = data; self.warnings = warnings }
}
/// 全スライドをモデル化せずに取得する情報。
public struct PresentationSummary: Sendable, Codable {
    public var format: PresentationFormat
    public var size: Size
    public var slideCount: Int
    public var metadata: Metadata
    public var parts: [PackagePart]
    public var expandedBytes: Int { parts.reduce(0) { $0 + $1.expandedSize } }
    public init(format: PresentationFormat, size: Size, slideCount: Int, metadata: Metadata, parts: [PackagePart]) { self.format = format; self.size = size; self.slideCount = slideCount; self.metadata = metadata; self.parts = parts }
}
/// 一つの形式の同期的な読み取り・検査・保存契約。操作ごとに解析状態を所有する。
/// writeの設定を変更するときは新しいCodec値へ登録し直す。同じ選択内の共有状態の変化はSavePlanで追跡しない。
public protocol PresentationCodec: Sendable {
    var format: PresentationFormat { get }
    var capabilities: CodecCapabilities { get }
    func read(_ data: Data, options: ReadOptions) throws -> ReadResult
    func inspect(_ data: Data, options: InspectOptions) throws -> PresentationSummary
    func write(_ presentation: Presentation, options: WriteOptions) throws -> WriteResult
}
extension PresentationCodec {
    /// 従来の第三者codecは能力を宣言しなくても利用できる。
    public var capabilities: CodecCapabilities { .init(format: format) }
}
public struct Codec: Sendable {
    package let implementation: any PresentationCodec
    package let identity = UUID()
    public var format: PresentationFormat { implementation.format }
    public init(_ implementation: any PresentationCodec) { self.implementation = implementation }
}
/// アプリがリンクする形式を明示的に選ぶ。
public struct CodecSet: Sendable {
    private let codecs: [PresentationFormat: Codec]
    /// 最初の登録順。再登録では実装だけを置き換える。
    public let formats: [PresentationFormat]
    public init(_ codecs: [Codec]) {
        var implementations: [PresentationFormat: Codec] = [:]
        var formats: [PresentationFormat] = []
        for codec in codecs {
            if implementations.updateValue(codec, forKey: codec.format) == nil { formats.append(codec.format) }
        }
        self.codecs = implementations
        self.formats = formats
    }
    public func contains(_ format: PresentationFormat) -> Bool { codecs[format] != nil }
    public func codec(for format: PresentationFormat) throws -> Codec {
        guard let codec = codecs[format] else { throw SlideError.noCodec(for: format) }
        return codec
    }
    package func codec(_ format: PresentationFormat) throws -> any PresentationCodec { try codec(for: format).implementation }
    public func capabilities(for format: PresentationFormat) throws -> CodecCapabilities { try codec(format).capabilities }
    public func read(_ data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws -> ReadResult { try readSync(data, format: format, options: options) }
    public func read(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws -> ReadResult { try readURLSync(url, format: format, options: options) }
    public func inspect(_ data: Data, format: PresentationFormat? = nil, options: InspectOptions = .init()) throws -> PresentationSummary { try inspectSync(data, format: format, options: options) }
    public func inspect(contentsOf url: URL, format: PresentationFormat? = nil, options: InspectOptions = .init()) throws -> PresentationSummary { try inspectURLSync(url, format: format, options: options) }
    public func write(_ presentation: Presentation, as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> WriteResult { try writeSync(presentation, format: format, options: options) }
    /// atomicでbytesを保存する。警告を戻り値に含める。
    public func write(_ presentation: Presentation, to url: URL, as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> WriteResult { try writeURLSync(presentation, to: url, format: format, options: options) }

    /// 読み取って別の形式で保存する。読み取りと保存の両方の警告を返す。読み取りの警告は、失う内容に数えない。
    public func convert(_ source: URL, to output: URL, as format: PresentationFormat, readOptions: ReadOptions = .init(), writeOptions: WriteOptions = .init()) throws -> WriteResult { try convertSync(source, to: output, format: format, readOptions: readOptions, writeOptions: writeOptions) }
    @concurrent public func convert(_ source: URL, to output: URL, as format: PresentationFormat, readOptions: ReadOptions = .init(), writeOptions: WriteOptions = .init()) async throws -> WriteResult { try OperationCancellation.observing { try convertSync(source, to: output, format: format, readOptions: readOptions, writeOptions: writeOptions) } }

    /// 呼出元Actorを占有せず解析する。キャンセルは協調的。
    @concurrent public func read(_ data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) async throws -> ReadResult { try OperationCancellation.observing { try readSync(data, format: format, options: options) } }
    @concurrent public func read(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init()) async throws -> ReadResult { try OperationCancellation.observing { try readURLSync(url, format: format, options: options) } }
    @concurrent public func inspect(_ data: Data, format: PresentationFormat? = nil, options: InspectOptions = .init()) async throws -> PresentationSummary { try OperationCancellation.observing { try inspectSync(data, format: format, options: options) } }
    @concurrent public func inspect(contentsOf url: URL, format: PresentationFormat? = nil, options: InspectOptions = .init()) async throws -> PresentationSummary { try OperationCancellation.observing { try inspectURLSync(url, format: format, options: options) } }
    @concurrent public func write(_ presentation: Presentation, as format: PresentationFormat? = nil, options: WriteOptions = .init()) async throws -> WriteResult { try OperationCancellation.observing { try writeSync(presentation, format: format, options: options) } }
    /// 一時fileへの分割書込境界とatomic確定直前にキャンセル確認。確定後には確認しない。
    @concurrent public func write(_ presentation: Presentation, to url: URL, as format: PresentationFormat? = nil, options: WriteOptions = .init()) async throws -> WriteResult { try OperationCancellation.observing { try writeURLSync(presentation, to: url, format: format, options: options) } }
    @concurrent public func readAll(contentsOf urls: [URL], format: PresentationFormat? = nil, options: ReadOptions = .init(), maxConcurrentReads: Int = 4) async throws -> [ReadResult] {
        try await boundedMap(urls, maxConcurrent: maxConcurrentReads) { url in
            try await self.read(contentsOf: url, format: format, options: options)
        }
    }

    private func readSync(_ data: Data, format: PresentationFormat?, options: ReadOptions) throws -> ReadResult {
        try OperationCancellation.check()
        let result = try codec(format ?? PresentationFormat.detect(data, limits: options.limits)).read(data, options: options)
        try OperationCancellation.check(); return result
    }
    private func readURLSync(_ url: URL, format: PresentationFormat?, options: ReadOptions) throws -> ReadResult {
        try OperationCancellation.check()
        return try readSync(PackageInput.read(url, limits: options.limits), format: format, options: options)
    }
    private func inspectSync(_ data: Data, format: PresentationFormat?, options: InspectOptions) throws -> PresentationSummary {
        try OperationCancellation.check()
        let result = try codec(format ?? PresentationFormat.detect(data, limits: options.limits)).inspect(data, options: options)
        try OperationCancellation.check(); return result
    }
    private func inspectURLSync(_ url: URL, format: PresentationFormat?, options: InspectOptions) throws -> PresentationSummary {
        try OperationCancellation.check()
        return try inspectSync(PackageInput.read(url, limits: options.limits), format: format, options: options)
    }
    private func writeSync(_ presentation: Presentation, format: PresentationFormat?, options: WriteOptions) throws -> WriteResult {
        try OperationCancellation.check()
        let result = try codec(format ?? presentation.sourceFormat ?? .pptx).write(presentation, options: options)
        try OperationCancellation.check(); return result
    }
    private func convertSync(_ source: URL, to output: URL, format: PresentationFormat, readOptions: ReadOptions, writeOptions: WriteOptions) throws -> WriteResult {
        try validateDestination(output, format: format)
        let read = try readURLSync(source, format: nil, options: readOptions)
        let written = try writeURLSync(read.presentation, to: output, format: format, options: writeOptions)
        return .init(data: written.data, warnings: read.warnings + written.warnings)
    }
    private func writeURLSync(_ presentation: Presentation, to url: URL, format: PresentationFormat?, options: WriteOptions) throws -> WriteResult {
        try OperationCancellation.check()
        let destination = format ?? presentation.sourceFormat ?? .pptx
        try validateDestination(url, format: destination)
        let result = try writeSync(presentation, format: destination, options: options)
        try OperationCancellation.check()
        try FileTarget(url).write(result.data)
        return result
    }
}

/// 保存入口共通の検査。拡張子から暗黙の変換をしない。
package func validateDestination(_ url: URL, format: PresentationFormat) throws {
    if let named = PresentationFormat(fileExtension: url.pathExtension), named != format {
        throw SlideError.outputFormatMismatch(format: format, fileExtension: url.pathExtension)
    }
}
