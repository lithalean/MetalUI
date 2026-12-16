//
//  MUIHistory.swift
//  MetalUI
//
//  A fixed-capacity ring buffer of samples, oldest first: the data behind a
//  history graph (MUIGraph). Appending past capacity drops the oldest
//  sample. A value type, so @Observable models can hold one and every
//  append is observed.
//

nonisolated public struct MUIHistory<Element>: Sendable where Element: Sendable {
    public let capacity: Int
    private var storage: [Element] = []
    /// Index of the oldest sample once the buffer is full.
    private var head = 0

    public init(capacity: Int) {
        precondition(capacity > 0, "MUIHistory needs a positive capacity")
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }
    public var isFull: Bool { storage.count == capacity }

    /// The newest sample.
    public var last: Element? {
        guard !storage.isEmpty else { return nil }
        return storage[(head + storage.count - 1) % storage.count]
    }

    /// Samples in order, oldest first.
    public var values: [Element] {
        guard isFull, head != 0 else { return storage }
        return Array(storage[head...] + storage[..<head])
    }

    public mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[head] = element
            head = (head + 1) % capacity
        }
    }

    public mutating func removeAll() {
        storage.removeAll(keepingCapacity: true)
        head = 0
    }
}

extension MUIHistory where Element == Float {
    /// The largest sample (0 when empty), e.g. for auto-scaling a graph.
    public var peak: Float { storage.max() ?? 0 }
}
