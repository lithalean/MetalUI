//
//  MUIAnimation.swift
//  MetalUI
//
//  Spring/ease curves + the retained animation state store (design doc
//  §12). Widgets are value types rebuilt every frame; anything that must
//  survive across frames — animation phase, positions in flight — lives in
//  MUIRetainedStore keyed by (MUIID, key). Widgets declare targets; the
//  store integrates toward them with the frame delta. This is how the
//  legacy polish (indicator slides, pop-ins, fades) survives the move to
//  declarative descriptions.
//

// MARK: - Curves

nonisolated public enum MUIAnimationCurve: Hashable, Sendable {
    /// Jump straight to the target (used for first appearance).
    case instant
    /// SwiftUI-style spring: `response` is the period in seconds, `damping`
    /// 0..1 (1 = critically damped, no overshoot).
    case spring(response: Float, damping: Float)
    /// Cubic ease-out over `duration` seconds.
    case easeOut(duration: Float)

    /// The kit default — close to the legacy indicator's exponential
    /// approach (speed 8/s) but with a soft settle.
    public static let standard = MUIAnimationCurve.spring(response: 0.35, damping: 0.9)
}

// MARK: - Animated Value

nonisolated public struct MUIAnimatedValue: Sendable {
    public private(set) var current: Float
    public private(set) var target: Float
    // Spring state
    private var velocity: Float = 0
    // Ease state
    private var from: Float
    private var elapsed: Float = 0

    public init(_ value: Float) {
        self.current = value
        self.target = value
        self.from = value
    }

    public var isSettled: Bool {
        abs(current - target) < 0.05 && abs(velocity) < 0.5
    }

    /// Jumps current + target to `value` with no motion (drag scrolling).
    public mutating func snap(to value: Float) {
        current = value
        target = value
        from = value
        velocity = 0
        elapsed = 0
    }

    public mutating func retarget(_ newTarget: Float) {
        guard newTarget != target else { return }
        target = newTarget
        from = current
        elapsed = 0
    }

    public mutating func update(deltaTime dt: Float, curve: MUIAnimationCurve) {
        guard dt > 0 else { return }
        switch curve {
        case .instant:
            current = target
            velocity = 0

        case .spring(let response, let damping):
            guard !isSettled else {
                current = target
                velocity = 0
                return
            }
            // Semi-implicit Euler; sub-step for stability at low frame rates
            let omega = 2 * Float.pi / max(0.01, response)
            var remaining = dt
            while remaining > 0 {
                let h = min(remaining, 1.0 / 120.0)
                let accel = -omega * omega * (current - target) - 2 * damping * omega * velocity
                velocity += accel * h
                current += velocity * h
                remaining -= h
            }

        case .easeOut(let duration):
            elapsed = min(elapsed + dt, duration)
            guard duration > 0 else {
                current = target
                return
            }
            let t = elapsed / duration
            let eased = 1 - (1 - t) * (1 - t) * (1 - t)
            current = from + (target - from) * eased
            if elapsed >= duration { current = target }
        }
    }
}

// MARK: - Retained Store

/// Per-widget retained animation state, keyed by stable (MUIID, key).
/// Owned by MUIRenderer; widgets reach it through MUIContext.animate(...).
/// Entries untouched for a few frames are evicted (the widget disappeared).
public final class MUIRetainedStore {

    private struct Key: Hashable {
        let id: MUIID
        let key: String
    }

    private struct Entry {
        var value: MUIAnimatedValue
        var framesUntouched: Int = 0
        var advancedThisFrame: Bool = false
    }

    private var entries: [Key: Entry] = [:]
    private var deltaTime: Float = 0
    private static let evictionAge = 3

    public init() {}

    /// Call once per frame before widgets emit.
    public func beginFrame(deltaTime dt: Float) {
        deltaTime = dt
        for (key, var entry) in entries {
            entry.framesUntouched += 1
            entry.advancedThisFrame = false
            if entry.framesUntouched > Self.evictionAge {
                entries[key] = nil
            } else {
                entries[key] = entry
            }
        }
    }

    /// Declares `target` for the value at (id, key), advances it by this
    /// frame's delta (once per frame, no matter how often it's read), and
    /// returns the current animated value. New entries start at `initial`
    /// (defaulting to the target — first appearance doesn't animate in
    /// from 0).
    public func animate(_ id: MUIID, _ key: String, to target: Float,
                        curve: MUIAnimationCurve = .standard,
                        initial: Float? = nil) -> Float {
        let storeKey = Key(id: id, key: key)
        var entry = entries[storeKey] ?? Entry(value: MUIAnimatedValue(initial ?? target))
        entry.value.retarget(target)
        if !entry.advancedThisFrame {
            entry.value.update(deltaTime: deltaTime, curve: curve)
            entry.advancedThisFrame = true
        }
        entry.framesUntouched = 0
        entries[storeKey] = entry
        return entry.value.current
    }

    /// Whether any value touched this frame is still in flight — on-demand
    /// hosts keep drawing until this turns false.
    public var hasActiveAnimations: Bool {
        entries.values.contains { $0.framesUntouched == 0 && !$0.value.isSettled }
    }

    /// Read without declaring/advancing (tests, tooling).
    public func currentValue(_ id: MUIID, _ key: String) -> Float? {
        entries[Key(id: id, key: key)]?.value.current
    }

    /// The last declared target for (id, key) — lets a widget derive this
    /// frame's target from last frame's (e.g. grid scroll that only moves
    /// when focus leaves the visible rows).
    public func targetValue(_ id: MUIID, _ key: String) -> Float? {
        entries[Key(id: id, key: key)]?.value.target
    }

    /// Jumps (id, key) to `value` with no animation, creating the entry if
    /// needed. Following `animate` calls continue from there.
    public func snap(_ id: MUIID, _ key: String, to value: Float) {
        let storeKey = Key(id: id, key: key)
        var entry = entries[storeKey] ?? Entry(value: MUIAnimatedValue(value))
        entry.value.snap(to: value)
        entry.framesUntouched = 0
        entries[storeKey] = entry
    }

    public func removeAll() {
        entries.removeAll()
    }
}
