extension Presentation {
    /// 指定したIDのスライド。なければnil。編集は`editSlide(id:_:)`で行う。
    public func slide(id: String) -> Slide? { slides.first { $0.id == id } }

    /// スライドを`index`の位置へ移す。`index`は移した後の位置。
    public mutating func moveSlide(id: String, to index: Int) throws {
        let position = try slideIndex(id: id)
        guard slides.indices.contains(index) else { throw SlideError.invalidModel(detail: "スライドを移す位置が範囲外です") }
        guard position != index else { return }
        slides.insert(slides.remove(at: position), at: index)
    }

    /// スライドと、ほかのスライド・マスター・レイアウトからそのスライドへのリンクを取り除く。文字と図形は残す。
    /// モデルに現れない参照（カスタムスライドショーなど）が残れば、保存で`unsafeEdit`になる。
    public mutating func removeSlide(id: String) throws {
        let position = try slideIndex(id: id)
        // 読み取った文書では、リンク先を元の場所で表すことがある。
        let targets = Set([id, storage?.slidePaths[id], slideClones[id]?.slidePath].compactMap { $0 })
        slides.remove(at: position)
        for index in slides.indices { slides[index].removeLinks(to: targets) }
        for m in masters.indices {
            masters[m].elements.removeLinks(to: targets)
            for l in masters[m].layouts.indices { masters[m].layouts[l].elements.removeLinks(to: targets) }
        }
    }
}

extension Slide {
    /// 指定したIDの要素。グループの中も探し、なければnil。編集は`editElement(id:_:)`で行う。
    public func element(id: String) -> Element? { elements.element(id: id) }

    fileprivate mutating func removeLinks(to targets: Set<String>) {
        elements.removeLinks(to: targets); notes?.removeLinks(to: targets)
        for c in comments.indices {
            comments[c].text.removeLinks(to: targets)
            for r in comments[c].replies.indices { comments[c].replies[r].text.removeLinks(to: targets) }
        }
    }
}

extension [Element] {
    fileprivate func element(id: String) -> Element? {
        for element in self { if element.id == id { return element }; if let found = element.children.element(id: id) { return found } }
        return nil
    }
    fileprivate mutating func removeLinks(to targets: Set<String>) {
        for index in indices {
            if case .slide(let target)? = self[index].link, targets.contains(target) { self[index].link = nil }
            switch self[index].content {
            case .shape(var shape):
                guard shape.text?.links(to: targets) == true else { continue }
                shape.text?.removeLinks(to: targets); self[index].content = .shape(shape)
            case .table(var table):
                guard table.rows.contains(where: { $0.contains { $0.text.links(to: targets) } }) else { continue }
                for r in table.rows.indices { for c in table.rows[r].indices { table.rows[r][c].text.removeLinks(to: targets) } }
                self[index].content = .table(table)
            case .diagram(var diagram):
                let nodes = diagram.nodes; diagram.nodes.removeLinks(to: targets)
                if diagram.nodes != nodes { self[index].content = .diagram(diagram) }
            case .group(var group):
                let children = group.children; group.children.removeLinks(to: targets)
                if group.children != children { self[index].content = .group(group) }
            default: continue
            }
        }
    }
}

extension [Diagram.Node] {
    fileprivate mutating func removeLinks(to targets: Set<String>) {
        for index in indices { self[index].text.removeLinks(to: targets); self[index].children.removeLinks(to: targets) }
    }
}

extension TextBody {
    fileprivate func links(to targets: Set<String>) -> Bool {
        paragraphs.contains { $0.runs.contains { if case .slide(let target)? = $0.link { targets.contains(target) } else { false } } }
    }
    fileprivate mutating func removeLinks(to targets: Set<String>) {
        guard links(to: targets) else { return }
        for p in paragraphs.indices { for r in paragraphs[p].runs.indices {
            if case .slide(let target)? = paragraphs[p].runs[r].link, targets.contains(target) { paragraphs[p].runs[r].link = nil }
        } }
    }
}
