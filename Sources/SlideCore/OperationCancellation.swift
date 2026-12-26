/// 非同期の入口だけがキャンセルに応じるための確認。
/// 同期の入口から呼ばれた処理は、キャンセル済みのTaskの中でも最後まで進む。
package enum OperationCancellation {
    @TaskLocal private static var isObserved = false

    /// `operation`の中の`check()`を、現在のTaskのキャンセルに応じさせる。
    package static func observing<T>(_ operation: () throws -> T) throws -> T {
        try Task.checkCancellation()
        return try $isObserved.withValue(true, operation: operation)
    }
    /// 非同期の入口のTaskがキャンセルされていれば`CancellationError`をthrowする。同期の入口では何もしない。
    /// Task localはキャンセル後だけ読む。
    package static func check() throws {
        if Task.isCancelled, isObserved { throw CancellationError() }
    }
}
