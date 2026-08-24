//
//  MUIAnimationTests.swift
//  MetalUITests
//
//  Curves, animated values, and the retained store — GPU-free.
//

import Testing
@testable import MetalUI

@Suite("MUIAnimation")
struct MUIAnimationTests {

    @Test func springConvergesAndSettles() {
        var value = MUIAnimatedValue(0)
        value.retarget(100)
        for _ in 0..<120 {   // 2 simulated seconds at 60fps
            value.update(deltaTime: 1.0 / 60.0, curve: .spring(response: 0.35, damping: 0.9))
        }
        #expect(abs(value.current - 100) < 0.5)
        #expect(value.isSettled)
    }

    @Test func springMovesTowardTargetImmediately() {
        var value = MUIAnimatedValue(0)
        value.retarget(100)
        value.update(deltaTime: 1.0 / 60.0, curve: .standard)
        #expect(value.current > 0)
        #expect(value.current < 100)
    }

    @Test func easeOutReachesTargetAtDuration() {
        var value = MUIAnimatedValue(0)
        value.retarget(80)
        value.update(deltaTime: 0.15, curve: .easeOut(duration: 0.3))
        let midway = value.current
        #expect(midway > 40 && midway < 80)   // ease-out front-loads motion
        value.update(deltaTime: 0.15, curve: .easeOut(duration: 0.3))
        #expect(value.current == 80)
    }

    @Test func retargetMidFlightRestartsEase() {
        var value = MUIAnimatedValue(0)
        value.retarget(100)
        value.update(deltaTime: 0.1, curve: .easeOut(duration: 0.2))
        let before = value.current
        value.retarget(0)   // reverse
        value.update(deltaTime: 0.2, curve: .easeOut(duration: 0.2))
        #expect(value.current == 0)
        #expect(before > 0)
    }

    @Test func instantSnaps() {
        var value = MUIAnimatedValue(5)
        value.retarget(42)
        value.update(deltaTime: 0.001, curve: .instant)
        #expect(value.current == 42)
    }

    @Test func storeAdvancesOncePerFrame() {
        let store = MUIRetainedStore()
        store.beginFrame(deltaTime: 1.0 / 60.0)
        let first = store.animate("w", "x", to: 100, initial: 0)
        let second = store.animate("w", "x", to: 100, initial: 0)
        #expect(first == second)   // second read same frame: no double-step

        store.beginFrame(deltaTime: 1.0 / 60.0)
        let nextFrame = store.animate("w", "x", to: 100, initial: 0)
        #expect(nextFrame > first)
    }

    @Test func storeStartsAtInitialThenTargets() {
        let store = MUIRetainedStore()
        store.beginFrame(deltaTime: 0)
        // First appearance with no initial: starts settled at target
        let settled = store.animate("a", "x", to: 250)
        #expect(settled == 250)
        // With explicit initial: starts there
        let fromZero = store.animate("b", "x", to: 250, initial: 0)
        #expect(fromZero == 0)
    }

    @Test func storeEvictsUntouchedEntries() {
        let store = MUIRetainedStore()
        store.beginFrame(deltaTime: 1.0 / 60.0)
        _ = store.animate("gone", "x", to: 10, initial: 0)
        #expect(store.currentValue("gone", "x") != nil)

        for _ in 0..<5 {   // widget stops emitting
            store.beginFrame(deltaTime: 1.0 / 60.0)
        }
        #expect(store.currentValue("gone", "x") == nil)
    }
}
