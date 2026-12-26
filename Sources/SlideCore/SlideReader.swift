import Foundation

/// 文書順のスライドidentity。本文を含まない。
public struct SlideDescriptor: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    /// スライドの名前。
    public let name: String
    /// 文書の中の順番。0起点。
    public let index: Int
    public init(id: String, name: String = "", index: Int) { self.id = id; self.name = name; self.index = index }
}
/// 一枚の読取結果。部分文書の誤保存を避けるためPresentationにはしない。
public struct SlideReadResult: Sendable {
    /// 読み取ったスライド。
    public let slide: Slide
    /// このスライドを読み取ったときの警告。
    public let warnings: [SlideDiagnostic]
    public init(slide: Slide, warnings: [SlideDiagnostic] = []) { self.slide = slide; self.warnings = warnings }
}
/// codecが所有する不変の索引。操作ごとに解析状態を所有する。
public protocol PresentationSlideSource: Sendable {
    var cacheStatistics: ReadingCacheStatistics? { get }
    var summary: PresentationSummary { get }
    var slideDescriptors: [SlideDescriptor] { get }
    func slide(at index: Int) throws -> SlideReadResult
    /// 元形式だけにある詳細な値。提供しないcodecではnil。
    func nativeDetails(at index: Int) throws -> NativeDetails.Slide?
    func asset(at path: String) throws -> Data
}
extension PresentationSlideSource {
    public var cacheStatistics: ReadingCacheStatistics? { nil }
    public func nativeDetails(at index: Int) throws -> NativeDetails.Slide? { nil }
}
/// 選択読取を追加するcodecの能力。既存PresentationCodecの実装を変更しない。
public protocol SlideReadingCodec: PresentationCodec {
    func openSlides(_ data: Data, options: ReadOptions) throws -> any PresentationSlideSource
}
/// 読取対象。IDsの指定順を維持し、重複・欠落を拒否する。
public enum SlideSelection: Sendable { case all, ids([String]) }
/// memory snapshotと不変索引を共有する選択reader。元URLは監視しない。
public struct SlideReader: Sendable {
    private let source: any PresentationSlideSource
    private let indices: [String:Int]
    /// 文書の概要。
    public var summary: PresentationSummary { source.summary }
    /// cacheの使われ方。cacheを持たない形式ではnil。
    public var cacheStatistics: ReadingCacheStatistics? { source.cacheStatistics }
    /// 文書の順の、スライドのIDと名前。
    public var slideDescriptors: [SlideDescriptor] { source.slideDescriptors }
    /// メモリの中の文書を開く。形式を省くと内容から判定する。
    public init(data: Data, codecs: CodecSet, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws {
        try OperationCancellation.check()
        let format = try format ?? PresentationFormat.detect(data,limits:options.limits)
        guard let codec = try codecs.codec(format) as? any SlideReadingCodec else { throw SlideError.unsupportedContainer(detail: "\(format.rawValue)の選択readerは未提供です") }
        source = try codec.openSlides(data,options:options)
        self.indices = try Self.index(source)
        try OperationCancellation.check()
    }
    /// ファイルから読む方法。
    public enum Access: Sendable, Equatable {
        /// ファイル全体をメモリに読み、元のファイルから切り離す。
        case inMemory
        /// ファイルを開いたまま、必要な部分だけを読む。途中でファイルが変わると、読み取りはthrowする。
        case fileBacked(cacheBudget: ReaderCacheBudget = .init())
    }
    /// ファイルを開く。`.fileBacked`では、`options.indexedCacheBytes`の代わりに`cacheBudget`を使う。
    public init(contentsOf url: URL, codecs: CodecSet, format: PresentationFormat? = nil, options: ReadOptions = .init(), access: Access = .inMemory) throws {
        try OperationCancellation.check()
        guard case .fileBacked(let budget) = access else {
            try self.init(data: PackageInput.read(url, limits: options.limits), codecs: codecs, format: format, options: options)
            return
        }
        try self.init(file: url, codecs: codecs, format: format, options: options, budget: budget)
    }
    private init(file url: URL, codecs: CodecSet, format: PresentationFormat?, options: ReadOptions, budget: ReaderCacheBudget) throws {
        guard budget.totalBytes >= 0 else { throw SlideError.invalidModel(detail: "file-backed cache予算") }
        let cacheBytes = budget.totalBytes / 2
        var options = options; options.indexedCacheBytes = budget.totalBytes - cacheBytes
        // Guardの索引用descriptorにはcacheを作らず、codec側だけに全予算を渡す。
        let archive = try PackageArchive(contentsOf: url, limits: options.limits, cacheBytes: 0)
        let detected: PresentationFormat
        if let format { detected = format }
        else if archive.entries["mimetype"] != nil, String(data: try archive.read("mimetype"), encoding: .utf8) == "application/vnd.oasis.opendocument.presentation" { detected = .odp }
        else if archive.entries["Index/Document.iwa"] != nil || archive.entries["Index.zip"] != nil { detected = .keynote }
        else if try PresentationFormat.isInterchange(archive) { detected = .keyx }
        else { detected = try OPCPackage(archive: archive, limits: options.limits).format }
        guard let codec = try codecs.codec(detected) as? any FileSlideReadingCodec else { throw SlideError.unsupportedContainer(detail: "file-backed codecなし") }
        let opened = try codec.openSlides(contentsOf: url, options: options, cacheBytes: cacheBytes)
        try archive.validateFile()
        source = FileGuardedSource(source: opened, archive: archive)
        indices = try Self.index(source)
        try OperationCancellation.check()
    }
    private static func index(_ source: any PresentationSlideSource) throws -> [String: Int] {
        let descriptors = source.slideDescriptors
        guard descriptors.count == source.summary.slideCount else { throw SlideError.corruptedContainer(detail: "reader件数の不一致") }
        var indices: [String: Int] = [:]
        indices.reserveCapacity(descriptors.count)
        for (index, descriptor) in descriptors.enumerated() {
            try OperationCancellation.check()
            guard descriptor.index == index, !descriptor.id.isEmpty,
                  indices.updateValue(index, forKey: descriptor.id) == nil else {
                throw SlideError.corruptedContainer(detail: "readerのindex・IDが不正です")
            }
        }
        return indices
    }
    /// 指定したスライドだけを読み取る。
    public func slide(id: String) throws -> SlideReadResult {
        try OperationCancellation.check()
        guard let index = indices[id] else { throw SlideError.slideNotFound(id: id) }
        let result = try source.slide(at:index); try OperationCancellation.check(); return result
    }
    /// 元形式だけにある詳細な値を、そのスライドだけ読む。
    public func nativeDetails(ofSlide id: String) throws -> NativeDetails.Slide? {
        try OperationCancellation.check()
        guard let index = indices[id] else { throw SlideError.slideNotFound(id: id) }
        let result = try source.nativeDetails(at: index); try OperationCancellation.check(); return result
    }
    public func nativeDetails(ofElement elementID: String, onSlide slideID: String) throws -> NativeDetails.Element? {
        try nativeDetails(ofSlide: slideID)?.element(id: elementID)
    }
    /// 文書の中のパーツを、必要なときに展開して返す。
    public func asset(at path: String) throws -> Data { try assetSync(at: path) }
    /// 文書の中のパーツを、必要なときに展開して返す。
    @concurrent public func asset(at path: String) async throws -> Data { try OperationCancellation.observing { try assetSync(at: path) } }
    private func assetSync(at path: String) throws -> Data {
        try OperationCancellation.check()
        let result = try source.asset(at: path)
        try OperationCancellation.check()
        return result
    }
    /// 指定したスライドだけを読み取る。
    @concurrent public func slide(id: String) async throws -> SlideReadResult { try OperationCancellation.observing { try slideSync(id:id) } }
    private func slideSync(id: String) throws -> SlideReadResult { try slide(id:id) }
    /// next()ごとに一枚だけ読む。background producerや先読みはない。
    public func slides(selection: SlideSelection = .all) throws -> SlideSequence {
        try OperationCancellation.check()
        let ids: [String]
        switch selection { case .all: ids = slideDescriptors.map(\.id); case .ids(let selected): ids = selected }
        var seen: Set<String> = []
        for id in ids { guard indices[id] != nil, seen.insert(id).inserted else { throw SlideError.invalidModel(detail: "欠落または重複した選択ID: \(id)") } }
        return .init(reader:self,ids:ids)
    }
    /// 同一索引から指定件数だけ並列に読み、結果は選択順で返す。失敗時は残りを取り消す。
    @concurrent public func readSlides(selection: SlideSelection = .all, maxConcurrentReads: Int = 4) async throws -> [SlideReadResult] {
        let ids = try slides(selection:selection).ids
        return try await boundedMap(ids, maxConcurrent: maxConcurrentReads) { id in
            try await self.slide(id: id)
        }
    }
    /// 一枚ずつ読み取る`AsyncSequence`。
    public struct SlideSequence: AsyncSequence, Sendable {
        public typealias Element = SlideReadResult
        fileprivate let reader: SlideReader
        fileprivate let ids: [String]
        public func makeAsyncIterator() -> AsyncIterator { .init(reader:reader,ids:ids) }
        public struct AsyncIterator: AsyncIteratorProtocol {
            private let reader: SlideReader
            private let ids: [String]
            private var index = 0
            fileprivate init(reader: SlideReader, ids: [String]) { self.reader = reader; self.ids = ids }
            public mutating func next() async throws -> SlideReadResult? {
                try Task.checkCancellation()
                guard index < ids.count else { return nil }
                let result = try await reader.slide(id:ids[index]); index += 1; return result
            }
        }
    }
}

extension CodecSet {
    /// メモリの中の文書を、スライドごとに読むために開く。
    public func slideReader(_ data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws -> SlideReader {
        try SlideReader(data: data, codecs: self, format: format, options: options)
    }
    /// ファイルを、スライドごとに読むために開く。
    public func slideReader(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init(), access: SlideReader.Access = .inMemory) throws -> SlideReader {
        try SlideReader(contentsOf: url, codecs: self, format: format, options: options, access: access)
    }
    /// メモリの中の文書を、スライドごとに読むために開く。
    @concurrent public func slideReader(_ data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) async throws -> SlideReader {
        try OperationCancellation.observing { try SlideReader(data: data, codecs: self, format: format, options: options) }
    }
    /// ファイルを、スライドごとに読むために開く。
    @concurrent public func slideReader(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init(), access: SlideReader.Access = .inMemory) async throws -> SlideReader {
        try OperationCancellation.observing { try SlideReader(contentsOf: url, codecs: self, format: format, options: options, access: access) }
    }
}


public protocol FileSlideReadingCodec: SlideReadingCodec {
    func openSlides(contentsOf url: URL, options: ReadOptions, cacheBytes: Int) throws -> any PresentationSlideSource
}
private struct FileGuardedSource: PresentationSlideSource {
    let source: any PresentationSlideSource
    let archive: PackageArchive
    var summary: PresentationSummary { source.summary }
    var cacheStatistics: ReadingCacheStatistics? { source.cacheStatistics }
    var slideDescriptors: [SlideDescriptor] { source.slideDescriptors }
    func slide(at index: Int) throws -> SlideReadResult { try archive.validateFile(); let result = try source.slide(at: index); try archive.validateFile(); return result }
    func nativeDetails(at index: Int) throws -> NativeDetails.Slide? { try archive.validateFile(); let result = try source.nativeDetails(at: index); try archive.validateFile(); return result }
    func asset(at path: String) throws -> Data { try archive.validateFile(); let result = try source.asset(at: path); try archive.validateFile(); return result }
}
