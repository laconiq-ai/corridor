import Foundation

public struct PTYReadSlice: Equatable, Sendable {
    public let data: Data
    public let startOffset: UInt64
    public let nextOffset: UInt64
    public let droppedBytes: UInt64

    public init(data: Data, startOffset: UInt64, nextOffset: UInt64, droppedBytes: UInt64) {
        self.data = data
        self.startOffset = startOffset
        self.nextOffset = nextOffset
        self.droppedBytes = droppedBytes
    }
}

/// Bounded 1 MiB thread-safe ring buffer for LaconIQ Corridor pipe and PTY streams.
public final class PTYRingBuffer: @unchecked Sendable {
    public static let defaultCapacity = 1_048_576

    public let capacity: Int

    private let lock = NSLock()
    private var storage = Data()
    private var headIndex: Int = 0
    private var totalWritten: UInt64 = 0
    private var droppedBytes: UInt64 = 0

    public init(capacity: Int = PTYRingBuffer.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }

        let currentRetained = storage.count - headIndex
        if chunk.count >= capacity {
            let evictedFromIncoming = chunk.count - capacity
            droppedBytes += UInt64(currentRetained) + UInt64(evictedFromIncoming)
            totalWritten += UInt64(chunk.count)
            storage = Data(chunk.suffix(capacity))
            headIndex = 0
            return
        }

        let combinedCount = currentRetained + chunk.count
        let overflow = max(0, combinedCount - capacity)
        if overflow > 0 {
            headIndex += overflow
            droppedBytes += UInt64(overflow)
        }

        storage.append(chunk)
        totalWritten += UInt64(chunk.count)

        if headIndex >= capacity && headIndex >= 4096 {
            storage = Data(storage.dropFirst(headIndex))
            headIndex = 0
        }
    }

    public func read(fromOffset cursor: UInt64 = 0) -> PTYReadSlice {
        lock.lock()
        defer { lock.unlock() }

        let retainedCount = storage.count - headIndex
        let earliestOffset = totalWritten - UInt64(retainedCount)
        let effectiveStart = min(max(cursor, earliestOffset), totalWritten)
        let skipBytes = Int(effectiveStart - earliestOffset)
        let sliceOffset = headIndex + skipBytes

        let outData: Data
        if sliceOffset < storage.count {
            let begin = storage.startIndex + sliceOffset
            outData = Data(storage[begin..<storage.endIndex])
        } else {
            outData = Data()
        }

        return PTYReadSlice(
            data: outData,
            startOffset: effectiveStart,
            nextOffset: totalWritten,
            droppedBytes: droppedBytes
        )
    }
}
