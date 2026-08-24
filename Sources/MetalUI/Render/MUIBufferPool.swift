//
//  MUIBufferPool.swift
//  MetalUI
//
//  Triple-buffered dynamic vertex/uniform allocation. Each in-flight frame
//  slot owns growable shared-storage MTLBuffers; per-frame data is bump-
//  allocated so widget batches reuse memory instead of allocating fresh
//  MTLBuffers every frame. The renderer gates slot reuse with a semaphore
//  (maxFramesInFlight).
//

import Metal

final class MUIBufferPool {

    static let maxFramesInFlight = 3

    /// Offsets passed to setVertexBuffer/setFragmentBuffer must be aligned;
    /// 256 satisfies every Metal GPU family's constant-buffer rule.
    private static let alignment = 256
    private static let minBufferLength = 64 * 1024

    private struct Slot {
        var buffers: [MTLBuffer] = []
        var bufferIndex: Int = 0
        var offset: Int = 0
    }

    private let device: MTLDevice
    private var slots: [Slot]
    private var currentSlot = 0

    init(device: MTLDevice) {
        self.device = device
        self.slots = Array(repeating: Slot(), count: Self.maxFramesInFlight)
    }

    /// Call once per frame after the in-flight semaphore is acquired.
    func beginFrame(_ frameIndex: Int) {
        currentSlot = frameIndex % Self.maxFramesInFlight
        slots[currentSlot].bufferIndex = 0
        slots[currentSlot].offset = 0
    }

    /// Copies `values` into the current frame slot and returns the buffer +
    /// offset to bind. Grows the slot with a new buffer when full.
    func allocate<T>(_ values: [T]) -> (buffer: MTLBuffer, offset: Int)? {
        let length = MemoryLayout<T>.stride * values.count
        guard length > 0 else { return nil }
        guard let (buffer, offset) = reserve(length) else { return nil }
        values.withUnsafeBytes { src in
            buffer.contents().advanced(by: offset)
                .copyMemory(from: src.baseAddress!, byteCount: length)
        }
        return (buffer, offset)
    }

    /// Copies a single value (uniforms).
    func allocate<T>(_ value: T) -> (buffer: MTLBuffer, offset: Int)? {
        allocate([value])
    }

    private func reserve(_ length: Int) -> (MTLBuffer, Int)? {
        var slot = slots[currentSlot]

        while slot.bufferIndex < slot.buffers.count {
            let buffer = slot.buffers[slot.bufferIndex]
            let aligned = (slot.offset + Self.alignment - 1) & ~(Self.alignment - 1)
            if aligned + length <= buffer.length {
                slot.offset = aligned + length
                slots[currentSlot] = slot
                return (buffer, aligned)
            }
            slot.bufferIndex += 1
            slot.offset = 0
        }

        // No room in existing buffers — grow the slot.
        let capacity = max(Self.minBufferLength, length.nextPowerOfTwo)
        guard let buffer = device.makeBuffer(length: capacity, options: .storageModeShared) else {
            return nil
        }
        buffer.label = "MetalUI.pool[\(currentSlot)][\(slot.buffers.count)]"
        slot.buffers.append(buffer)
        slot.bufferIndex = slot.buffers.count - 1
        slot.offset = length
        slots[currentSlot] = slot
        return (buffer, 0)
    }
}

private extension Int {
    var nextPowerOfTwo: Int {
        guard self > 1 else { return 1 }
        return 1 << (Int.bitWidth - (self - 1).leadingZeroBitCount)
    }
}
