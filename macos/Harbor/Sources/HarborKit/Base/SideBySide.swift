import Foundation

extension RandomAccessCollection where Self: Sendable, Index == Int, Element: Sendable {
    /// `map` with every core taking some of it, for work where no element has to do with the next. The order stays.
    func sideBySide<T: Sendable>(_ change: @Sendable (Element) -> T) -> [T] {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        if count < 32 || cores < 2 { return map(change) }
        // Several pieces a core, since some elements take longer than others.
        let size = Swift.max(8, count / (cores * 4) + 1), pieces = (count + size - 1) / size
        let done = Locked([[T]](repeating: [], count: pieces))
        DispatchQueue.concurrentPerform(iterations: pieces) { n in
            let from = startIndex + n * size, part = self[from..<Swift.min(from + size, endIndex)].map(change)
            done.withLock { $0[n] = part }
        }
        return done.withLock { $0 }.flatMap(\.self)
    }
}
