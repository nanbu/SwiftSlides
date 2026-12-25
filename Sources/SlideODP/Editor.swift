import Foundation
import SlideCore

/// 既存のODPを、変えた部分だけ書き換えて保存する。
struct ODPEditor {
    let presentation: Presentation
    let storage: Preservation
    let options: WriteOptions
    init(_ presentation: Presentation, storage: Preservation, options: WriteOptions) { self.presentation = presentation; self.storage = storage; self.options = options }
    func write() throws -> WriteResult { throw SlideError.unsafeEdit("未実装") }
}
