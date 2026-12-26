import Foundation
import SlideCore

/// 元のbytesを保ったまま、変えた要素の範囲だけを差し替える。
struct XMLPatch {
    let root: MarkupNode
    private let bytes: Data
    private let isTranscoded: Bool
    private var edits: [(range: Range<Int>, data: Data)] = []
    init(_ data: Data, part: String, limits: PackageLimits, pruning: Set<String> = []) throws {
        bytes = try XMLSubtreeIndex.utf8(data); isTranscoded = bytes != data
        root = try MarkupNode.parse(data, part: part, limits: limits, pruning: pruning)
        try root.recordAttributeOrder(from: bytes)
    }
    var isChanged: Bool { !edits.isEmpty }
    func ranges(_ nodes: [MarkupNode]) throws -> [Range<Int>] {
        let found = try XMLSubtreeIndex.ranges(bytes, selected: Set(nodes.compactMap(\.sourceElementIndex)))
        return try nodes.map { guard let i = $0.sourceElementIndex, let range = found[i] else { throw SlideError.corruptedContainer(detail: "XML要素の位置がありません") }; return range }
    }
    func slice(_ range: Range<Int>) -> Data { bytes.subdata(in: range) }
    mutating func replace(_ range: Range<Int>, with data: Data) { edits.append((range, data)) }
    /// 要素の末尾に子を足す。
    mutating func append(_ children: String, to node: MarkupNode) throws {
        guard !children.isEmpty else { return }
        let range = try ranges([node])[0]
        if bytes[range.upperBound - 2] == UInt8(ascii: "/") { replace(range.upperBound - 2 ..< range.upperBound, with: Data(">\(children)</\(node.qualifiedName)>".utf8)) }
        else {
            guard let end = bytes.range(of: Data("</".utf8), options: .backwards, in: range) else { throw SlideError.corruptedContainer(detail: "XML要素の終わりがありません") }
            replace(end.lowerBound..<end.lowerBound, with: Data(children.utf8))
        }
    }
    mutating func insert(_ xml: String, before node: MarkupNode) throws { let start = try ranges([node])[0].lowerBound; replace(start..<start, with: Data(xml.utf8)) }
    var data: Data {
        var output = Data(), position = 0
        output.reserveCapacity(bytes.count + edits.reduce(0) { $0 + $1.data.count })
        for edit in edits.enumerated().sorted(by: { ($0.element.range.lowerBound, $0.offset) < ($1.element.range.lowerBound, $1.offset) }).map(\.element) {
            output += bytes[position..<edit.range.lowerBound]; output += edit.data; position = edit.range.upperBound
        }
        output += bytes[position...]
        // 文字コードを変えたときは、宣言も合わせる。
        guard isTranscoded, let end = output.range(of: Data("?>".utf8)), output.starts(with: Data("<?xml".utf8)) else { return output }
        let declaration = String(decoding: output[..<end.lowerBound], as: UTF8.self).replacing(/encoding\s*=\s*("[^"]*"|'[^']*')/, with: "encoding=\"UTF-8\"")
        output.replaceSubrange(..<end.lowerBound, with: Data(declaration.utf8)); return output
    }
}

/// 並びの対応。同じ値を先に結び、残りは間の順に結ぶ。新しい並びの添字から、古い並びの添字を引く。
func alignment<T: Equatable>(_ old: [T], _ new: [T]) -> [Int?] {
    var result = [Int?](repeating: nil, count: new.count), head = 0, tail = 0
    while head < min(old.count, new.count), old[head] == new[head] { result[head] = head; head += 1 }
    while tail < min(old.count, new.count) - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { result[new.count - 1 - tail] = old.count - 1 - tail; tail += 1 }
    let n = old.count - head - tail, m = new.count - head - tail
    if n > 0, m > 0, n * m <= 1_000_000 {
        var lengths = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) { for j in stride(from: m - 1, through: 0, by: -1) { lengths[i][j] = old[head + i] == new[head + j] ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1]) } }
        var i = 0, j = 0
        while i < n, j < m {
            if old[head + i] == new[head + j] { result[head + j] = head + i; i += 1; j += 1 } else if lengths[i + 1][j] >= lengths[i][j + 1] { i += 1 } else { j += 1 }
        }
    }
    var next = 0
    for j in new.indices {
        if let i = result[j] { next = i + 1; continue }
        let limit = result[j...].lazy.compactMap { $0 }.first ?? old.count
        if next < limit { result[j] = next; next += 1 }
    }
    return result
}

extension MarkupNode {
    /// 属性と子の並びだけの写し。子は共有する。
    func shallow(named: String? = nil) -> MarkupNode {
        let parts = named?.split(separator: ":").map(String.init)
        let result = MarkupNode(name: parts?[1] ?? name, namespace: parts.flatMap { ODFNode.namespaces[$0[0]] } ?? namespace, qualifiedName: named ?? qualifiedName, attributes: attributes, attributeNames: attributeNames, namespaces: namespaces)
        if let parts { result.namespaces[parts[0]] = ODFNode.namespaces[parts[0]] }
        result.attributeOrder = attributeOrder; result.content = content; return result
    }
    /// 指定した要素だけを置き換えた写し。変わらない部分は共有する。
    func replacing(_ replacements: [ObjectIdentifier: [MarkupNode]]) -> MarkupNode {
        guard !replacements.isEmpty else { return self }
        var changed = false
        let content = content.flatMap { item -> [Content] in
            guard case .node(let node) = item else { return [item] }
            if let nodes = replacements[ObjectIdentifier(node)] { changed = true; return nodes.map(Content.node) }
            let copy = node.replacing(replacements); if copy !== node { changed = true }; return [.node(copy)]
        }
        guard changed else { return self }
        let result = shallow(); result.content = content; return result
    }
    func index(where matches: (MarkupNode) -> Bool) -> Int? { content.firstIndex { if case .node(let node) = $0 { matches(node) } else { false } } }
    func remove(where matches: (MarkupNode) -> Bool) { content.removeAll { if case .node(let node) = $0 { matches(node) } else { false } } }
    func insert(_ nodes: [MarkupNode], before matches: (MarkupNode) -> Bool) { content.insert(contentsOf: nodes.map(Content.node), at: index(where: matches) ?? content.count) }
    /// 自分と子孫を順に見る。
    func walk(_ body: (MarkupNode) throws -> Void) rethrows { try body(self); for child in children { try child.walk(body) } }
}
