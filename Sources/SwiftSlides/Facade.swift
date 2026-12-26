import Foundation
@_exported import SlideCore
@_exported import SlidePPTX
@_exported import SlideODP
@_exported import SlideKeynote
@_exported import SlideLegacy

extension CodecSet {
    /// このライブラリが対応するすべての形式。
    public static let all = CodecSet([.pptx, .pptm, .odp, .keynote, .ppt, .keynoteLegacy, .sxi, .keyx, .potx, .ppsx])
}
extension Presentation {
    /// 文書を書き出す。形式を省くと元の形式、新しい文書ではPPTXになる。
    public func write(as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> WriteResult {
        try CodecSet.all.write(self, as: format, options: options)
    }
    /// 文書を書き出す。形式を省くと元の形式、新しい文書ではPPTXになる。
    public func write(as format: PresentationFormat? = nil, options: WriteOptions = .init()) async throws -> WriteResult {
        try await CodecSet.all.write(self, as: format, options: options)
    }
    /// 計画したとおりに書き出す。計画の後に文書や設定が変わっていれば`stalePlan`。
    public func write(using plan: SavePlan, options: WriteOptions? = nil) throws -> WriteResult {
        try CodecSet.all.write(self, using: plan, options: options)
    }
    /// 計画したとおりに書き出す。計画の後に文書や設定が変わっていれば`stalePlan`。
    public func write(using plan: SavePlan, options: WriteOptions? = nil) async throws -> WriteResult {
        try await CodecSet.all.write(self, using: plan, options: options)
    }
    /// 計画したとおりにファイルへ保存する。計画の後に文書や設定が変わっていれば`stalePlan`。
    public func write(to url: URL, using plan: SavePlan, options: WriteOptions? = nil) throws -> WriteResult {
        try CodecSet.all.write(self, to: url, using: plan, options: options)
    }
    /// 計画したとおりにファイルへ保存する。計画の後に文書や設定が変わっていれば`stalePlan`。
    public func write(to url: URL, using plan: SavePlan, options: WriteOptions? = nil) async throws -> WriteResult {
        try await CodecSet.all.write(self, to: url, using: plan, options: options)
    }
    /// スライドを複製し、新しいIDを返す。位置を省くと、元のスライドの直後に入る。
    @discardableResult public mutating func duplicateSlide(id: String, at index: Int? = nil) throws -> String {
        try CodecSet.all.duplicateSlide(id: id, in: &self, at: index)
    }
    /// ほかの文書のスライドを取り込み、新しいIDを返す。位置を省くと末尾に入る。
    @discardableResult public mutating func importSlide(id: String, from source: Presentation, at index: Int? = nil, options: SlideImportOptions = .init()) throws -> String {
        try CodecSet.all.importSlide(id: id, from: source, into: &self, at: index, options: options)
    }
    public func inspectPreservation() throws -> PackageGraph { try CodecSet.all.inspectPreservation(self) }
    /// 保存せずに、結果と損失を調べる。文書をエンコードし、損失や安全でない編集による失敗も計画に入れて返す。
    public func planWrite(as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> SavePlan { try CodecSet.all.planWrite(self, as: format, options: options) }
    /// 保存せずに、結果と損失を調べる。文書をエンコードし、損失や安全でない編集による失敗も計画に入れて返す。
    public func planWrite(as format: PresentationFormat? = nil, options: WriteOptions = .init()) async throws -> SavePlan { try await CodecSet.all.planWrite(self, as: format, options: options) }
    /// 文書を読み取る。形式を省くと内容から判定する。
    public init(data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws { self = try CodecSet.all.read(data,format:format,options:options).presentation }
    /// ファイルを読み取る。形式を省くと内容から判定する。
    public init(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws { self = try CodecSet.all.read(contentsOf:url,format:format,options:options).presentation }
    /// 文書を読み取り、警告とともに返す。形式を省くと内容から判定する。
    public static func read(_ data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws -> ReadResult { try CodecSet.all.read(data,format:format,options:options) }
    /// ファイルを読み取り、警告とともに返す。形式を省くと内容から判定する。
    public static func read(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws -> ReadResult { try CodecSet.all.read(contentsOf:url,format:format,options:options) }
    /// スライドをモデルにせず、文書の概要だけを読む。
    public static func inspect(_ data: Data, format: PresentationFormat? = nil, options: InspectOptions = .init()) throws -> PresentationSummary { try CodecSet.all.inspect(data,format:format,options: options) }
    /// スライドをモデルにせず、ファイルの概要だけを読む。
    public static func inspect(contentsOf url: URL, format: PresentationFormat? = nil, options: InspectOptions = .init()) throws -> PresentationSummary { try CodecSet.all.inspect(contentsOf:url,format:format,options: options) }
    /// 文書をファイルへ保存する。形式と拡張子が合わなければthrowし、失敗すると保存先を変えない。
    public func write(to url: URL, as format: PresentationFormat? = nil, options: WriteOptions = .init()) throws -> WriteResult { try CodecSet.all.write(self,to:url,as:format,options:options) }

    /// writerで検査できた変更だけを反映する。戻り値の警告を確認してから保存する。
    public mutating func transaction(options: WriteOptions = .init(), _ body: (inout Presentation) throws -> Void) throws -> WriteResult {
        try CodecSet.all.transaction(&self, options: options, body)
    }

    /// 文書を読み取り、警告とともに返す。形式を省くと内容から判定する。
    public static func read(_ data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) async throws -> ReadResult { try await CodecSet.all.read(data, format: format, options: options) }
    /// ファイルを読み取り、警告とともに返す。形式を省くと内容から判定する。
    public static func read(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init()) async throws -> ReadResult { try await CodecSet.all.read(contentsOf: url, format: format, options: options) }
    /// スライドをモデルにせず、文書の概要だけを読む。
    public static func inspect(_ data: Data, format: PresentationFormat? = nil, options: InspectOptions = .init()) async throws -> PresentationSummary { try await CodecSet.all.inspect(data, format: format, options: options) }
    /// スライドをモデルにせず、ファイルの概要だけを読む。
    public static func inspect(contentsOf url: URL, format: PresentationFormat? = nil, options: InspectOptions = .init()) async throws -> PresentationSummary { try await CodecSet.all.inspect(contentsOf: url, format: format, options: options) }
    /// 複数のファイルを、同時に読む数を限って読み取る。結果は渡した順に並び、一つでも失敗するとthrowする。
    public static func readAll(contentsOf urls: [URL], format: PresentationFormat? = nil, options: ReadOptions = .init(), maxConcurrentReads: Int = 4) async throws -> [ReadResult] { try await CodecSet.all.readAll(contentsOf: urls, format: format, options: options, maxConcurrentReads: maxConcurrentReads) }
    /// 読み取って別の形式で保存する。読み取りと保存の両方の警告を返す。
    public static func convert(_ source: URL, to output: URL, as format: PresentationFormat, readOptions: ReadOptions = .init(), writeOptions: WriteOptions = .init()) throws -> WriteResult { try CodecSet.all.convert(source, to: output, as: format, readOptions: readOptions, writeOptions: writeOptions) }
    /// ファイルを読み取り、別の形式で保存する。読み取りと書き込みの警告を返す。
    public static func convert(_ source: URL, to output: URL, as format: PresentationFormat, readOptions: ReadOptions = .init(), writeOptions: WriteOptions = .init()) async throws -> WriteResult { try await CodecSet.all.convert(source, to: output, as: format, readOptions: readOptions, writeOptions: writeOptions) }
    /// 文書をファイルへ保存する。形式と拡張子が合わなければthrowし、失敗すると保存先を変えない。
    public func write(to url: URL, as format: PresentationFormat? = nil, options: WriteOptions = .init()) async throws -> WriteResult { try await CodecSet.all.write(self, to: url, as: format, options: options) }
}

extension SlideReader {
    /// メモリの中の文書を、すべての形式のcodecで開く。
    public init(data: Data, format: PresentationFormat? = nil, options: ReadOptions = .init()) throws {
        try self.init(data: data, codecs: .all, format: format, options: options)
    }
    /// ファイルを、すべての形式のcodecで開く。
    public init(contentsOf url: URL, format: PresentationFormat? = nil, options: ReadOptions = .init(), access: Access = .inMemory) throws {
        try self.init(contentsOf: url, codecs: .all, format: format, options: options, access: access)
    }
}
