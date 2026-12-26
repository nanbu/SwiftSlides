import Foundation

/// 保存で一つのパーツに行うこと。
public struct SavePartAction: Sendable, Equatable, Codable {
    /// パーツの扱い。`patch`は、元のパーツの一部だけを書き換える。
    public enum Kind: String, Sendable, Codable { case copy, create, patch, remove }
    /// パーツのパス。
    public let part: String
    /// パーツの扱い。
    public let kind: Kind
    /// 展開したときの大きさ（bytes）。
    public let expandedBytes: Int
    public init(part: String, kind: Kind, expandedBytes: Int) { self.part = part; self.kind = kind; self.expandedBytes = expandedBytes }
}

/// 現行writerの出力snapshotを持つ保存計画。計画作成時にエンコードする。
public struct SavePlan: Sendable {
    /// 保存する形式。
    public let format: PresentationFormat
    /// 保存する版や変種。分からなければnil。
    public let profile: CapabilityProfile?
    /// 計画に使った保存の設定。
    public let options: WriteOptions
    /// パーツごとに行うこと。
    public let actions: [SavePartAction]
    /// 保存を止める理由、または保存で生じる警告。
    public let diagnostics: [SlideDiagnostic]
    /// 計画したときの原本を表す値。
    public let sourceFingerprint: String
    /// 計画したときの内容を表す値。
    public let modelFingerprint: String
    /// 計画したときの保存の設定を表す値。
    public let optionsFingerprint: String
    /// この計画で保存できるか。
    public var canSave: Bool { result != nil && !diagnostics.contains { $0.severity == .error } }
    /// そのまま写す以外のパーツの数。
    public var changedPartCount: Int { actions.reduce(0) { $0 + ($1.kind != .copy ? 1 : 0) } }
    /// 新しく作る、または書き換えるパーツの大きさの合計（bytes）。
    public var changedExpandedBytes: Int { actions.reduce(0) { $0 + ($1.kind == .create || $1.kind == .patch ? $1.expandedBytes : 0) } }
    package let result: WriteResult?
    package let codecIdentity: UUID?
    package init(format: PresentationFormat, profile: CapabilityProfile?, options: WriteOptions, actions: [SavePartAction], diagnostics: [SlideDiagnostic],
                 sourceFingerprint: String, modelFingerprint: String, optionsFingerprint: String, result: WriteResult?, codecIdentity: UUID?) {
        self.format = format; self.profile = profile; self.options = options; self.actions = actions; self.diagnostics = diagnostics
        self.sourceFingerprint = sourceFingerprint; self.modelFingerprint = modelFingerprint; self.optionsFingerprint = optionsFingerprint; self.result = result
        self.codecIdentity = codecIdentity
    }
}

private struct ModelSnapshot: Encodable {
    let size: Size
    let slides: [Slide]
    let metadata: Metadata
    let masters: [SlideMaster]
    let sourceFormat: PresentationFormat?
    let firstSlideNumber: Int?
    let macroProject: Asset?
    let removesSignatures: Bool
}

extension Presentation {
    package func modelFingerprint() throws -> String {
        try Fingerprint.encode(ModelSnapshot(size: size, slides: slides, metadata: metadata, masters: masters, sourceFormat: sourceFormat, firstSlideNumber: firstSlideNumber, macroProject: macroProject, removesSignatures: removesSignatures))
    }
    package func sourceFingerprint() throws -> String {
        struct Snapshot: Encodable { let original: String; let clones: [String: SlideClone] }
        return try Fingerprint.encode(Snapshot(original: Fingerprint.hash(storage?.data ?? Data()), clones: slideClones))
    }
}

extension CodecSet {
    /// 保存せずに、結果と損失を調べる。文書をエンコードし、損失や安全でない編集による失敗も計画に入れて返す。
    public func planWrite(_ presentation: Presentation, as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> SavePlan {
        try OperationCancellation.check()
        let destination = format ?? presentation.sourceFormat ?? .pptx
        let source = try presentation.sourceFingerprint(), model = try presentation.modelFingerprint(), conditions = try Fingerprint.encode(options)
        let result: WriteResult?
        let diagnostics: [SlideDiagnostic]
        do {
            let encoded = try codec(destination).write(presentation, options: options)
            result = encoded; diagnostics = encoded.warnings
        } catch SlideError.lossyWrite(let losses) {
            result = nil
            diagnostics = losses
        } catch let error as SlideError {
            let code: DiagnosticCode
            switch error {
            case .invalidModel: code = "invalidModel"
            case .unsafeEdit: code = "unsafeEdit"
            case .noCodec: code = "noCodec"
            default: throw error
            }
            result = nil
            diagnostics = [.init(code: code, severity: .error, stage: .write, action: .unresolved,
                location: .init(part: "", sourceElement: ""), message: error.description)]
        }
        var actions: [SavePartAction] = []
        var profile: CapabilityProfile?
        let isPPTX = [.pptx, .pptm].contains(destination)
        if let result, isPPTX || [.odp, .keyx].contains(destination) {
            // Comparison uses exact compressed payloads, never CRC alone, and does not inflate untouched assets.
            let limits = PackageLimits(maxEntries: Int.max, maxExpandedBytes: Int.max, maxPartBytes: Int.max)
            let output = try PackageArchive(result.data, limits: limits)
            if isPPTX {
                let package = try OPCPackage(archive: output, limits: limits)
                let root = try MarkupNode.parse(output.read(package.mainPart), part: package.mainPart, limits: limits)
                profile = root.namespace == NS.strictP ? .ooxmlStrict : .ooxmlTransitional
            }
            // 形式を変えるときは、元のパーツを引き継がない。
            let isSameFamily = isPPTX ? [.pptx, .pptm].contains(presentation.sourceFormat) : destination == .odp && presentation.sourceFormat == .odp
            let original = isSameFamily ? presentation.storage?.archive : nil
            for path in Set(output.paths).union(original?.paths ?? []).sorted() where !path.hasSuffix("/") {
                try OperationCancellation.check()
                let kind: SavePartAction.Kind
                if output.entries[path] == nil { kind = .remove }
                else if original?.entries[path] == nil { kind = .create }
                else if let old = original, old.entries[path]?.method == output.entries[path]?.method,
                        old.entries[path]?.expandedSize == output.entries[path]?.expandedSize,
                        old.entries[path]?.crc == output.entries[path]?.crc,
                        try old.compressedBytes(path) == output.compressedBytes(path) { kind = .copy }
                else { kind = .patch }
                actions.append(.init(part: path, kind: kind, expandedBytes: output.entries[path]?.expandedSize ?? 0))
            }
        }
        try OperationCancellation.check()
        return .init(format: destination, profile: profile, options: options, actions: actions, diagnostics: diagnostics,
                     sourceFingerprint: source, modelFingerprint: model, optionsFingerprint: conditions, result: result,
                     codecIdentity: try? codec(for: destination).identity)
    }

    /// 計画したとおりに書き出す。計画の後に文書や設定が変わっていれば`stalePlan`。
    public func write(_ presentation: Presentation, using plan: SavePlan, options: WriteOptions? = nil) throws -> WriteResult {
        try OperationCancellation.check()
        let selected = try codec(for: plan.format)
        guard selected.identity == plan.codecIdentity,
              try presentation.sourceFingerprint() == plan.sourceFingerprint,
              try presentation.modelFingerprint() == plan.modelFingerprint,
              try Fingerprint.encode(options ?? plan.options) == plan.optionsFingerprint else { throw SlideError.stalePlan }
        guard plan.canSave, let result = plan.result else {
            let losses = plan.diagnostics.filter { $0.action == .dropped || $0.action == .substituted }
            if !losses.isEmpty { throw SlideError.lossyWrite(losses) }
            throw SlideError.unsafeEdit(detail: plan.diagnostics.map(\.message).joined(separator: "; "))
        }
        try OperationCancellation.check(); return result
    }

    /// 計画したとおりにファイルへ保存する。計画の後に文書や設定が変わっていれば`stalePlan`。
    public func write(_ presentation: Presentation, to url: URL, using plan: SavePlan, options: WriteOptions? = nil) throws -> WriteResult {
        try OperationCancellation.check()
        try validateDestination(url, format: plan.format)
        let result = try write(presentation, using: plan, options: options)
        try OperationCancellation.check()
        try FileTarget(url).write(result.data)
        return result
    }
    /// 保存せずに、結果と損失を調べる。文書をエンコードし、損失や安全でない編集による失敗も計画に入れて返す。
    @concurrent public func planWrite(_ presentation: Presentation, as format: PresentationFormat? = nil, options: WriteOptions = .init()) async throws -> SavePlan {
        try OperationCancellation.observing { try planWriteSync(presentation, format: format, options: options) }
    }
    private func planWriteSync(_ presentation: Presentation, format: PresentationFormat?, options: WriteOptions) throws -> SavePlan {
        try planWrite(presentation, as: format, options: options)
    }
    /// 計画したとおりに書き出す。計画の後に文書や設定が変わっていれば`stalePlan`。
    @concurrent public func write(_ presentation: Presentation, using plan: SavePlan, options: WriteOptions? = nil) async throws -> WriteResult {
        try OperationCancellation.observing { try writePlanSync(presentation, using: plan, options: options) }
    }
    private func writePlanSync(_ presentation: Presentation, using plan: SavePlan, options: WriteOptions?) throws -> WriteResult {
        try write(presentation, using: plan, options: options)
    }
    /// 計画したとおりにファイルへ保存する。計画の後に文書や設定が変わっていれば`stalePlan`。
    @concurrent public func write(_ presentation: Presentation, to url: URL, using plan: SavePlan, options: WriteOptions? = nil) async throws -> WriteResult {
        try OperationCancellation.observing { try writePlanURLSync(presentation, to: url, using: plan, options: options) }
    }
    private func writePlanURLSync(_ presentation: Presentation, to url: URL, using plan: SavePlan, options: WriteOptions?) throws -> WriteResult {
        try write(presentation, to: url, using: plan, options: options)
    }
}
