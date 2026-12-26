import Foundation

/// 画像・動画・3Dモデルが共有する資源への参照。
public struct Asset: Sendable, Hashable, Codable {
    /// 資源のある場所。
    public enum Location: Sendable, Hashable, Codable {
        case data(Data)
        /// 保存時に読む。それまでに変更・削除されていればthrowする。
        case file(URL)
        case external(URL)
        /// 読み取った文書の中の資源。
        case part(String)
    }
    private struct Stamp: Sendable, Hashable, Codable { let size: Int; let modified: Date? }
    /// 資源のある場所。
    public let location: Location
    /// 内容の種類。`image/png`など。
    public let contentType: String
    private let stamp: Stamp?
    /// bytesから作る。
    public init(data: Data, contentType: String) { location = .data(data); self.contentType = contentType; stamp = nil }
    /// 形式は先頭のbytes、次に拡張子から判定する。判定できなければ`contentType`が必要。
    public init(contentsOf url: URL, contentType: String? = nil) throws {
        guard url.isFileURL else { throw SlideError.invalidModel(detail: "ファイルのURLが必要です。外部参照にはAsset(link:)を使います") }
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        let header = try handle.read(upToCount: 64) ?? Data()
        guard let type = contentType ?? ImageFormat.detect(header)?.contentType ?? Self.contentType(forExtension: url.pathExtension) else {
            throw SlideError.invalidModel(detail: "資源の種類を判定できません。contentTypeを指定してください")
        }
        location = .file(url); self.contentType = type; stamp = try Self.stamp(url)
    }
    /// 参照だけを保存する。ライブラリは取得しない。
    public init(link: URL, contentType: String) { location = .external(link); self.contentType = contentType; stamp = nil }
    package init(part: String, contentType: String) { location = .part(part); self.contentType = contentType; stamp = nil }

    private static func stamp(_ url: URL) throws -> Stamp {
        let values = try FileManager.default.attributesOfItem(atPath: url.path)
        return .init(size: (values[.size] as? NSNumber)?.intValue ?? 0, modified: values[.modificationDate] as? Date)
    }
    package static func contentType(forExtension ext: String) -> String? {
        ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "tif": "image/tiff", "tiff": "image/tiff", "bmp": "image/bmp",
         "svg": "image/svg+xml", "emf": "image/x-emf", "wmf": "image/x-wmf", "mp4": "video/mp4", "m4v": "video/mp4", "mov": "video/quicktime", "mp3": "audio/mpeg",
         "m4a": "audio/mp4", "wav": "audio/wav", "glb": "model/gltf-binary"][ext.lowercased()]
    }
    /// 呼出側が渡したbytes。文書内・外部の資源ではnil。
    package func suppliedData() throws -> Data? {
        switch location {
        case .data(let data): return data
        case .file(let url):
            guard try Self.stamp(url) == stamp else { throw SlideError.invalidModel(detail: "資源のファイルが指定後に変更されています") }
            let data = try Data(contentsOf: url)
            guard data.count == stamp?.size else { throw SlideError.invalidModel(detail: "資源のファイルが読み取り中に変更されました") }
            return data
        case .external, .part: return nil
        }
    }
    package var partPath: String? { if case .part(let path) = location { path } else { nil } }
}
/// 画像と、表示のしかた。元画像のbytesは切り抜いても変えない。
public struct Image: Sendable, Hashable, Codable {
    /// 枠と画像の縦横比が違うときの置き方。
    public enum ContentMode: String, Sendable, Codable {
        /// 枠に合わせて変形する。
        case stretch
        /// 縦横比を保って枠の内側に収める。frameを縮める。
        case fit
        /// 縦横比を保って枠を埋める。はみ出す分をcropに入れる。
        case fill
    }
    /// 画像の見え方の調整。元の画像は変えない。
    public struct Adjustments: Sendable, Hashable, Codable {
        /// 不透明度。0〜1で、nilは指定なし。
        public var opacity: Double?
        /// -1〜1。0は元のまま。
        public var brightness: Double?
        /// コントラスト。-1〜1で、0は元のまま。
        public var contrast: Double?
        /// 白黒にするか。
        public var isGrayscale: Bool
        /// 暗い部分と明るい部分に割り当てる2色。
        public var duotone: [Color]?
        public init(opacity: Double? = nil, brightness: Double? = nil, contrast: Double? = nil, isGrayscale: Bool = false, duotone: [Color]? = nil) {
            self.opacity = opacity; self.brightness = brightness; self.contrast = contrast; self.isGrayscale = isGrayscale; self.duotone = duotone
        }
    }
    /// 画像の本体。
    public let asset: Asset
    /// 読み取った画像では、bytesを展開しないためnil。
    public let pixelWidth: Int?
    /// 縦の画素数。読み取った画像では、bytesを展開しないためnil。
    public let pixelHeight: Int?
    /// 各辺から切り取る割合。負の値は余白を足す。
    public var crop: Insets
    /// 切り抜く形。
    public var mask: ShapeGeometry
    /// 見え方の調整。
    public var adjustments: Adjustments
    package let vector: Asset?
    /// PNG・JPEG・GIF・TIFF・BMP・EMF・WMFを先頭のbytesから判定する。
    public init(data: Data) throws {
        guard let format = ImageFormat.detect(data) else { throw SlideError.invalidModel(detail: "画像の形式を判定できません") }
        self.init(asset: .init(data: data, contentType: format.contentType), pixels: format.pixelSize(data))
    }
    /// ファイルから作る。形式は内容から判定し、本体は保存時に読み直す。
    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        guard let format = ImageFormat.detect(data) else { throw SlideError.invalidModel(detail: "画像の形式を判定できません") }
        self.init(asset: try .init(contentsOf: url, contentType: format.contentType), pixels: format.pixelSize(data))
    }
    /// SVGは、SVGを表示できないアプリのための代替画像と組にする。
    public init(svg: Data, fallback: Data) throws {
        let root = try MarkupNode.parse(svg, part: "SVG", limits: .init())
        guard root.name == "svg" else { throw SlideError.invalidModel(detail: "SVGのルート要素がありません") }
        guard let format = ImageFormat.detect(fallback) else { throw SlideError.invalidModel(detail: "代替画像の形式を判定できません") }
        self.init(asset: .init(data: fallback, contentType: format.contentType), pixels: format.pixelSize(fallback), vector: .init(data: svg, contentType: "image/svg+xml"))
    }
    package init(asset: Asset, pixels: (Int, Int)? = nil, crop: Insets = .zero, mask: ShapeGeometry = .rectangle, adjustments: Adjustments = .init(), vector: Asset? = nil) {
        self.asset = asset; pixelWidth = pixels?.0; pixelHeight = pixels?.1; self.crop = crop; self.mask = mask; self.adjustments = adjustments; self.vector = vector
    }
    /// 切り抜きなどを保ったまま、文書内の資源の場所だけを移す。
    package func relocated(_ map: (String) -> String) -> Image {
        func move(_ asset: Asset) -> Asset { if case .part(let path) = asset.location { .init(part: map(path), contentType: asset.contentType) } else { asset } }
        return .init(asset: move(asset), pixels: pixelWidth.flatMap { w in pixelHeight.map { (w, $0) } }, crop: crop, mask: mask, adjustments: adjustments, vector: vector.map(move))
    }
}

/// 先頭のbytesだけで画像形式と画素数を読む。デコードはしない。
package enum ImageFormat: Sendable {
    case png, jpeg, gif, tiff, bmp, emf, wmf
    package var contentType: String {
        switch self { case .png: "image/png"; case .jpeg: "image/jpeg"; case .gif: "image/gif"; case .tiff: "image/tiff"; case .bmp: "image/bmp"; case .emf: "image/x-emf"; case .wmf: "image/x-wmf" }
    }
    package static func detect(_ data: Data) -> ImageFormat? {
        let b = [UInt8](data.prefix(44))
        func starts(_ bytes: [UInt8], at offset: Int = 0) -> Bool { b.count >= offset + bytes.count && Array(b[offset..<offset + bytes.count]) == bytes }
        if starts([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if starts([0xFF, 0xD8, 0xFF]) { return .jpeg }
        if starts(Array("GIF87a".utf8)) || starts(Array("GIF89a".utf8)) { return .gif }
        if starts([0x49, 0x49, 0x2A, 0]) || starts([0x4D, 0x4D, 0, 0x2A]) { return .tiff }
        if starts(Array("BM".utf8)) { return .bmp }
        if starts([1, 0, 0, 0]), starts(Array(" EMF".utf8), at: 40) { return .emf }
        if starts([0xD7, 0xCD, 0xC6, 0x9A]) || starts([1, 0, 9, 0]) || starts([2, 0, 9, 0]) { return .wmf }
        return nil
    }
    package func pixelSize(_ data: Data) -> (Int, Int)? {
        let b = data.withUnsafeBytes { Array($0.prefix(self == .jpeg || self == .tiff ? data.count : 64)) }
        func big(_ at: Int, _ count: Int) -> Int? { at >= 0 && at + count <= b.count ? b[at..<at + count].reduce(0) { $0 << 8 | Int($1) } : nil }
        func little(_ at: Int, _ count: Int) -> Int? { at >= 0 && at + count <= b.count ? b[at..<at + count].reversed().reduce(0) { $0 << 8 | Int($1) } : nil }
        func size(_ w: Int?, _ h: Int?) -> (Int, Int)? { if let w, let h, w > 0, h > 0 { (w, h) } else { nil } }
        switch self {
        case .png: return size(big(16, 4), big(20, 4))
        case .gif: return size(little(6, 2), little(8, 2))
        case .bmp:
            guard let w = little(18, 4), let h = little(22, 4) else { return nil }
            return size(w, abs(Int(Int32(truncatingIfNeeded: h))))
        case .jpeg:
            var at = 2
            while at + 9 < b.count, b[at] == 0xFF {
                let marker = b[at + 1]
                if marker == 0xFF { at += 1; continue }
                if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) { return size(big(at + 7, 2), big(at + 5, 2)) }
                guard let length = big(at + 2, 2), length >= 2 else { return nil }
                at += 2 + length
            }
            return nil
        case .tiff:
            let read = b[0] == 0x49 ? little : big
            guard let start = read(4, 4), let count = read(start, 2) else { return nil }
            var w: Int?, h: Int?
            for i in 0..<min(count, 4096) {
                let entry = start + 2 + i * 12
                guard let tag = read(entry, 2), let type = read(entry + 2, 2) else { return nil }
                if tag == 256 { w = read(entry + 8, type == 3 ? 2 : 4) }; if tag == 257 { h = read(entry + 8, type == 3 ? 2 : 4) }
            }
            return size(w, h)
        case .emf:
            guard let l = little(8, 4), let t = little(12, 4), let r = little(16, 4), let bottom = little(20, 4) else { return nil }
            func signed(_ n: Int) -> Int { Int(Int32(truncatingIfNeeded: n)) }
            return size(signed(r) - signed(l), signed(bottom) - signed(t))
        case .wmf:
            guard b[0] == 0xD7, let l = little(6, 2), let t = little(8, 2), let r = little(10, 2), let bottom = little(12, 2) else { return nil }
            func signed(_ n: Int) -> Int { Int(Int16(truncatingIfNeeded: n)) }
            return size(signed(r) - signed(l), signed(bottom) - signed(t))
        }
    }
}

extension Asset {
    /// 文書の中に置くファイルの拡張子。
    package var fileExtension: String {
        ["image/jpeg": "jpg", "image/svg+xml": "svg", "image/x-emf": "emf", "image/x-wmf": "wmf", "audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/x-m4a": "m4a", "audio/wav": "wav", "audio/x-wav": "wav",
         "video/quicktime": "mov", "video/x-msvideo": "avi"][contentType] ?? {
            let name = contentType.split(separator: "/").last.map(String.init) ?? "bin"
            return !name.isEmpty && name.count <= 8 && name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) ? name : "bin"
        }()
    }
}
