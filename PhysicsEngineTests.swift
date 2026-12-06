import Foundation
import CoreGraphics

private var passedCount = 0
private var failedCount = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if !condition() {
        fputs("FAIL [\(file):\(line)] \(message)\n", stderr)
        failedCount += 1
    }
}

func runTest(_ name: String, _ body: () -> Void) {
    let before = failedCount
    body()
    if failedCount == before {
        passedCount += 1
        print("PASS: \(name)")
    } else {
        print("FAIL: \(name)")
    }
}

func testConfigureClampsBulbCountAndCatenarySag() {
    let engine = PhysicsEngine(width: 360, cordBaseY: 46)
    expect((8...12).contains(engine.bulbs.count), "Expected 8...12 bulbs at width 360, got \(engine.bulbs.count)")

    engine.configure(width: 1200, cordBaseY: 46)
    expect((14...20).contains(engine.bulbs.count), "Expected 14...20 bulbs at width 1200, got \(engine.bulbs.count)")

    let startY = engine.cordY(at: 16)
    let midSwoopX: CGFloat = 16 + (1200 - 32) / 6.0
    let midY = engine.cordY(at: midSwoopX)
    expect(midY > startY + 8.0, "Expected mid-swoop cordY (\(midY)) > attachment startY (\(startY)) + 8")

    engine.configure(width: 2560, cordBaseY: 46)
    expect(engine.bulbs.count <= 24 && engine.bulbs.count >= 18, "Expected clamped <= 24 bulbs at width 2560, got \(engine.bulbs.count)")
}

func testStepClampsLargeDtAndBoundsAngles() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 46)
    let b = engine.bulbs[4]
    _ = engine.applyCursorMove(localPoint: CGPoint(x: b.anchorX, y: b.anchorY + 14), velocityX: 12000)
    _ = engine.step(dt: 2.5)
    for bulb in engine.bulbs {
        expect(!bulb.angle.isNaN && !bulb.angularVelocity.isNaN, "Bulb \(bulb.index) became NaN")
        expect(abs(bulb.angle) <= 1.25, "Bulb \(bulb.index) angle \(bulb.angle) exceeded 1.25 rad")
    }
}

func testCursorBrushStrumsAndRespectsCooldown() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 46)
    let b3 = engine.bulbs[3]
    let pt = CGPoint(x: b3.anchorX, y: b3.anchorY + 14)

    let cues1 = engine.applyCursorMove(localPoint: pt, velocityX: 480)
    expect(abs(engine.bulbs[3].angularVelocity) > 0.5, "Expected non-zero angularVelocity after brush")
    let hasChime1 = cues1.contains { cue in
        if case .bulbChime(let idx, _, _) = cue { return idx == 3 }
        return false
    }
    expect(hasChime1, "Expected bulbChime for bulb 3 on initial brush")

    _ = engine.step(dt: 0.02)
    let cues2 = engine.applyCursorMove(localPoint: pt, velocityX: 480)
    let hasChime2 = cues2.contains { cue in
        if case .bulbChime(let idx, _, _) = cue { return idx == 3 }
        return false
    }
    expect(!hasChime2, "Expected cooldown to suppress duplicate chime at 0.02s")

    for _ in 0..<12 {
        _ = engine.step(dt: 0.016)
    }
    let cues3 = engine.applyCursorMove(localPoint: pt, velocityX: 480)
    let hasChime3 = cues3.contains { cue in
        if case .bulbChime(let idx, _, _) = cue { return idx == 3 }
        return false
    }
    expect(hasChime3, "Expected chime again after >= 0.16s cooldown")
}

func testWindowInertiaSwaysAllBulbs() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 46)
    engine.applyWindowDeltaX(25)
    for bulb in engine.bulbs {
        expect(bulb.angularVelocity < -0.1, "Expected opposite angularVelocity for bulb \(bulb.index), got \(bulb.angularVelocity)")
    }
}

func testRepairModeRunsFullAutoFixSequence() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 46)
    engine.setMode(.repair)

    var emittedSputter = false
    var bonkStrikes: [Int] = []
    var emittedPass = false
    var sawFaulty = engine.bulbs.contains(where: { $0.isFaulty })
    var reachedFaultBulb = false

    let faultIdx = engine.bulbs.firstIndex(where: { $0.isFaulty }) ?? (engine.bulbs.count / 2)
    let faultX = engine.bulbs[faultIdx].anchorX

    for _ in 0..<420 { // 7.0s at 60fps
        let cues = engine.step(dt: 1.0 / 60.0)
        if engine.bulbs.contains(where: { $0.isFaulty }) { sawFaulty = true }
        if abs(engine.elf.x - faultX) < 34 { reachedFaultBulb = true }
        for c in cues {
            switch c {
            case .faultSputter: emittedSputter = true
            case .wrenchBonk(let s): bonkStrikes.append(s)
            case .passChord: emittedPass = true
            case .bulbChime: break
            }
        }
    }

    expect(sawFaulty, "Expected central bulb marked faulty in repair mode")
    expect(emittedSputter, "Expected faultSputter cue")
    expect(reachedFaultBulb, "Expected elf to move near faulty bulb")
    expect(bonkStrikes == [1, 2], "Expected two wrenchBonk cues [1, 2], got \(bonkStrikes)")
    expect(emittedPass, "Expected passChord after repair")
    expect(!engine.bulbs.contains(where: { $0.isFaulty }), "Expected faulty flag cleared after repair")
    expect(engine.mode == .idle, "Expected mode to settle to .idle within 7s, got \(engine.mode)")
}

func testLatchedFaultStaysFaultedUntilPass() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 46)
    expect(engine.applyExternalCommand("  fault\n") == true, "Expected 'fault' command accepted")
    expect(engine.mode == .fault, "Expected mode == .fault")

    for _ in 0..<480 { // 8.0s
        _ = engine.step(dt: 1.0 / 60.0)
    }
    expect(engine.mode == .fault, "Expected latched fault to remain .fault after 8s")
    expect(engine.bulbs.contains(where: { $0.isFaulty }), "Expected faulty bulb still active while latched")
    expect(engine.elf.pose == .tinkering, "Expected elf in .tinkering pose while fault is latched, got \(engine.elf.pose)")

    expect(engine.applyExternalCommand("bogus") == false, "Expected bogus command rejected")
    expect(engine.mode == .fault, "Expected bogus command not to alter mode")

    expect(engine.applyExternalCommand("pass") == true, "Expected 'pass' command accepted")
    expect(engine.mode == .pass, "Expected transition to .pass")
    expect(!engine.bulbs.contains(where: { $0.isFaulty }), "Expected faulty bulb cleared on pass")
}

func testDemoModeCompletes15SecondChoreography() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 46)
    engine.setMode(.demo)

    var sawThinking = false
    var sawFaulty = false
    var sawBonks = 0
    var sawPass = false
    var sawSputter = false

    for i in 0..<940 { // ~15.67s at 60fps
        let cues = engine.step(dt: 1.0 / 60.0)
        let t = Double(i + 1) / 60.0
        if t > 3.8 && t < 6.0 && engine.elf.pose == .walking { sawThinking = true }
        if engine.bulbs.contains(where: { $0.isFaulty }) { sawFaulty = true }
        for c in cues {
            switch c {
            case .faultSputter: sawSputter = true
            case .wrenchBonk: sawBonks += 1
            case .passChord: sawPass = true
            case .bulbChime: break
            }
        }
    }

    expect(sawThinking, "Expected elf walking during thinking beat (3.5-6.5s)")
    expect(sawFaulty, "Expected faulty bulb during demo beat (6.5-11.5s)")
    expect(sawSputter, "Expected faultSputter during demo")
    expect(sawBonks == 2, "Expected 2 wrenchBonk cues during demo, got \(sawBonks)")
    expect(sawPass, "Expected passChord during demo finale")
    expect(engine.mode == .idle, "Expected demo to return to .idle by 15.6s, got \(engine.mode)")
}

func testSoundPCMHeadroomAndNonSilence() {
    let chimeLeft = SoundPCMGenerator.bulbChimeSamples(index: 0, total: 16, intensity: 0.9)
    let chimeRight = SoundPCMGenerator.bulbChimeSamples(index: 15, total: 16, intensity: 0.9)
    let sputter = SoundPCMGenerator.faultSputterSamples()
    let bonk1 = SoundPCMGenerator.wrenchBonkSamples(strike: 1)
    let bonk2 = SoundPCMGenerator.wrenchBonkSamples(strike: 2)
    let passChord = SoundPCMGenerator.passChordSamples()

    let clips: [(String, [Float])] = [
        ("chimeLeft", chimeLeft),
        ("chimeRight", chimeRight),
        ("sputter", sputter),
        ("bonk1", bonk1),
        ("bonk2", bonk2),
        ("passChord", passChord),
    ]
    for (label, samples) in clips {
        expect(!samples.isEmpty, "\(label) should not be empty")
        var peak: Float = 0
        for s in samples {
            expect(s.isFinite, "\(label) contains non-finite sample")
            peak = max(peak, abs(s))
        }
        expect(peak > 0.02, "\(label) peak \(peak) too quiet")
        expect(peak <= 0.50, "\(label) peak \(peak) exceeded -6 dBFS ceiling (0.50)")
    }

    // Verify left-to-right chime pitch mapping differs (higher zero-crossing rate on the right)
    func zeroCrossings(_ s: [Float]) -> Int {
        var count = 0
        for i in 1..<min(s.count, 4000) {
            if (s[i - 1] <= 0 && s[i] > 0) || (s[i - 1] >= 0 && s[i] < 0) { count += 1 }
        }
        return count
    }
    expect(zeroCrossings(chimeRight) > zeroCrossings(chimeLeft), "Expected higher pitch on right-side bulb than left-side bulb")
}

func testTrackAntigravityMidScreenAddsHeadroomAndClearsTrafficLights() {
    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
    let visible = NSRect(x: 0, y: 0, width: 1728, height: 1080)
    // Quartz top-left y=120 => AppKit top = 1117 - 120 = 997
    let ag = TrackedWindowInfo(
        ownerName: "Antigravity",
        ownerPID: 500,
        boundsTopLeft: CGRect(x: 200, y: 120, width: 1200, height: 800),
        layer: 0,
        alpha: 1.0
    )
    let p = WindowTracker.computePlacement(
        mode: .trackAntigravity,
        windows: [ag],
        ownPID: 999,
        screens: [screen],
        visibleScreenFrames: [visible]
    )
    expect(p.isVisible, "Expected visible overlay for mid-screen Antigravity")
    expect(abs(p.frame.origin.x - 278) < 0.5, "Expected x=278 (+78pt traffic light clearance), got \(p.frame.origin.x)")
    expect(abs(p.frame.width - 1106) < 0.5, "Expected width=1106 (-78 - 16), got \(p.frame.width)")
    expect(abs(p.frame.height - 156) < 0.5, "Expected height=156, got \(p.frame.height)")
    expect(abs(p.frame.maxY - (997 + 56)) < 0.5, "Expected top extending 56pt above window top (1053), got \(p.frame.maxY)")
    expect(abs(p.cordBaseY - 56) < 0.5, "Expected cordBaseY=56, got \(p.cordBaseY)")
}

func testTrackAntigravityMaximizedClampsBelowMenuBar() {
    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
    let visible = NSRect(x: 0, y: 0, width: 1728, height: 1080)
    // Flush against menu bar: Quartz top y = 37 => AppKit top = 1080
    let ag = TrackedWindowInfo(
        ownerName: "Antigravity",
        ownerPID: 500,
        boundsTopLeft: CGRect(x: 0, y: 37, width: 1728, height: 1080),
        layer: 0,
        alpha: 1.0
    )
    let p = WindowTracker.computePlacement(
        mode: .trackAntigravity,
        windows: [ag],
        ownPID: 999,
        screens: [screen],
        visibleScreenFrames: [visible]
    )
    expect(p.isVisible, "Expected visible overlay when maximized")
    expect(p.frame.maxY <= visible.maxY + 0.5, "Expected frame.maxY (\(p.frame.maxY)) <= visible.maxY (\(visible.maxY))")
    expect(p.cordBaseY >= 54 && p.cordBaseY <= 60, "Expected cordBaseY >= 54 for Elf headroom at swoop peaks, got \(p.cordBaseY)")
}

func testOcclusionHidesOnlyWhenTopRimCovered() {
    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
    let visible = NSRect(x: 0, y: 0, width: 1728, height: 1080)
    let ag = TrackedWindowInfo(
        ownerName: "Antigravity",
        ownerPID: 500,
        boundsTopLeft: CGRect(x: 100, y: 120, width: 900, height: 700),
        layer: 0,
        alpha: 1.0
    )
    // Side-by-side window should NOT hide it
    let sideWin = TrackedWindowInfo(
        ownerName: "Terminal",
        ownerPID: 600,
        boundsTopLeft: CGRect(x: 1020, y: 120, width: 600, height: 700),
        layer: 0,
        alpha: 1.0
    )
    let pSide = WindowTracker.computePlacement(
        mode: .trackAntigravity,
        windows: [sideWin, ag],
        ownPID: 999,
        screens: [screen],
        visibleScreenFrames: [visible]
    )
    expect(pSide.isVisible, "Side-by-side window should not hide overlay")

    // Large window directly covering Antigravity top rim SHOULD hide it
    let coverWin = TrackedWindowInfo(
        ownerName: "Safari",
        ownerPID: 700,
        boundsTopLeft: CGRect(x: 80, y: 80, width: 1000, height: 600),
        layer: 0,
        alpha: 1.0
    )
    let pCovered = WindowTracker.computePlacement(
        mode: .trackAntigravity,
        windows: [coverWin, ag],
        ownPID: 999,
        screens: [screen],
        visibleScreenFrames: [visible]
    )
    expect(!pCovered.isVisible, "Covering window over top rim should hide overlay")
}

func testPinScreenTopAlwaysVisible() {
    let screen = NSRect(x: 0, y: 0, width: 1728, height: 1117)
    let visible = NSRect(x: 0, y: 0, width: 1728, height: 1080)
    let p = WindowTracker.computePlacement(
        mode: .pinScreenTop,
        windows: [],
        ownPID: 999,
        screens: [screen],
        visibleScreenFrames: [visible]
    )
    expect(p.isVisible, "Expected pinScreenTop always visible even without Antigravity")
    expect(abs(p.frame.width - 1728) < 1.0, "Expected full screen width in pinScreenTop, got \(p.frame.width)")
    expect(p.frame.maxY <= visible.maxY + 0.5, "Expected pinScreenTop below menu bar")
    expect(p.cordBaseY >= 54, "Expected pinScreenTop cordBaseY >= 54 for Elf headroom, got \(p.cordBaseY)")
}

func testDemoNeverTeleportsElfAndHopsImmediatelyOnPass() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 56)
    engine.setMode(.demo)

    var prevX = engine.elf.x
    var maxFrameJump: CGFloat = 0
    var passChordFrame: Int?
    var firstHopAfterPassFrame: Int?

    for frame in 0..<940 {
        let cues = engine.step(dt: 1.0 / 60.0)
        let jump = abs(engine.elf.x - prevX)
        maxFrameJump = max(maxFrameJump, jump)
        prevX = engine.elf.x

        if cues.contains(.passChord) && passChordFrame == nil {
            passChordFrame = frame
        }
        if let pf = passChordFrame, firstHopAfterPassFrame == nil, frame > pf, engine.elf.hopOffsetY > 4.0 {
            firstHopAfterPassFrame = frame
        }
    }

    expect(maxFrameJump <= 10.0, "Expected smooth Elf motion with zero teleportation (maxFrameJump=\(maxFrameJump))")
    expect(passChordFrame != nil, "Expected passChord during demo")
    if let pf = passChordFrame, let hf = firstHopAfterPassFrame {
        expect(hf - pf <= 30, "Expected celebration hop within 0.5s (30 frames) of passChord, took \(hf - pf) frames")
    } else {
        expect(false, "Expected Elf hop after passChord")
    }
}

func testBonkImpactStandDistanceReachesFaultBulb() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 56)
    engine.setMode(.repair)
    let faultIdx = engine.bulbs.firstIndex(where: { $0.isFaulty }) ?? (engine.bulbs.count / 2)
    let faultX = engine.bulbs[faultIdx].anchorX

    var bonkDist: CGFloat = 999
    for _ in 0..<300 {
        let cues = engine.step(dt: 1.0 / 60.0)
        if cues.contains(.wrenchBonk(strike: 1)) {
            bonkDist = abs(engine.elf.x - faultX)
            break
        }
    }
    expect(bonkDist <= 20.0, "Expected Elf within 20pt of fault bulb during bonk strike, got \(bonkDist)")
}

func testSoundSynthHandlesConfigChangeGracefully() {
    let synth = SoundSynth()
    synth.isEnabled = false
    synth.handleConfigurationChange()
    expect(synth.needsEngineRestart == true, "Expected config change to mark engine for restart")
}

func testStateFilePollerRetriesAfterTruncatedEmptyRead() {
    var poller = StateFilePoller()
    let t1 = Date(timeIntervalSince1970: 1_700_000_000)
    // Simulate O_TRUNC empty read at mtime t1
    let cmd1 = poller.consumeIfNew(mtime: t1, content: "")
    expect(cmd1 == nil, "Empty truncated content should return nil")
    // Now real content arrives within the same mtime tick t1
    let cmd2 = poller.consumeIfNew(mtime: t1, content: "fault\n")
    expect(cmd2 == "fault\n", "Expected non-empty write at same mtime to be consumed after empty read")
    // Same mtime and same content should not re-trigger
    let cmd3 = poller.consumeIfNew(mtime: t1, content: "fault\n")
    expect(cmd3 == nil, "Expected already-consumed content at same mtime to be skipped")
}

func testBulbsStartOffByDefaultAndLightUpOnHover() {
    let engine = PhysicsEngine(width: 1100, cordBaseY: 56)
    _ = engine.step(dt: 1.0 / 60.0)
    for b in engine.bulbs {
        expect(!b.isLit, "Expected bulb \(b.index) to start OFF by default")
        expect(b.brightness < 0.10, "Expected unlit bulb \(b.index) brightness < 0.10, got \(b.brightness)")
    }

    // Hover over bulb 2 -> lights up and stays on
    let b2 = engine.bulbs[2]
    let hoverCues = engine.applyCursorMove(localPoint: CGPoint(x: b2.anchorX, y: b2.anchorY + 14), velocityX: 300)
    expect(engine.bulbs[2].isLit, "Expected bulb 2 to turn ON when hovered")
    expect(!hoverCues.isEmpty, "Expected chime cue when lighting bulb 2")

    for _ in 0..<20 { _ = engine.step(dt: 1.0 / 60.0) }
    expect(engine.bulbs[2].isLit && engine.bulbs[2].brightness >= 0.75, "Expected bulb 2 to stay brightly lit (\(engine.bulbs[2].brightness))")
    expect(!engine.bulbs[3].isLit && engine.bulbs[3].brightness < 0.10, "Expected unhovered bulb 3 to remain OFF")

    // Hover remaining bulbs -> completing the strand triggers celebration chord
    var sawCompletionChord = false
    for i in engine.bulbs.indices where !engine.bulbs[i].isLit {
        let b = engine.bulbs[i]
        let cues = engine.applyCursorMove(localPoint: CGPoint(x: b.anchorX, y: b.anchorY + 14), velocityX: 320)
        if cues.contains(.passChord) { sawCompletionChord = true }
    }
    for _ in 0..<4 {
        if engine.step(dt: 1.0 / 60.0).contains(.passChord) { sawCompletionChord = true }
    }
    expect(engine.bulbs.allSatisfy { $0.isLit }, "Expected all bulbs lit after hovering every bulb")
    expect(sawCompletionChord, "Expected passChord celebration when final bulb turns on")

    // Reset back to all OFF
    engine.turnAllLightsOff()
    for _ in 0..<20 { _ = engine.step(dt: 1.0 / 60.0) }
    expect(engine.bulbs.allSatisfy { !$0.isLit && $0.brightness < 0.10 }, "Expected turnAllLightsOff to switch every bulb off")
}

func testMultiFuseQueueFixesAllThreeBulbsSequentially() {
    let engine = PhysicsEngine(width: 1060, cordBaseY: 56)
    engine.turnAllLightsOn()
    _ = engine.fuseBulb(at: 3, autoDispatch: true)
    _ = engine.fuseBulb(at: 8, autoDispatch: true)
    _ = engine.fuseBulb(at: 12, autoDispatch: true)

    expect(engine.bulbs.filter { $0.isFaulty }.count == 3, "Expected 3 bulbs simultaneously fused")

    var bonks = 0
    var sawPass = false
    for _ in 0..<600 { // 10s
        let cues = engine.step(dt: 1.0 / 60.0)
        for c in cues {
            if case .wrenchBonk = c { bonks += 1 }
            if c == .passChord { sawPass = true }
        }
    }
    expect(bonks == 6, "Expected 6 wrench bonks (2 per fused bulb), got \(bonks)")
    expect(engine.bulbs.allSatisfy { !$0.isFaulty && $0.isLit }, "Expected all 3 fused bulbs repaired and lit")
    expect(sawPass, "Expected grand passChord after fixing final fused bulb")
}

@main
struct TestRunner {
    static func main() {
        runTest("testConfigureClampsBulbCountAndCatenarySag", testConfigureClampsBulbCountAndCatenarySag)
        runTest("testStepClampsLargeDtAndBoundsAngles", testStepClampsLargeDtAndBoundsAngles)
        runTest("testCursorBrushStrumsAndRespectsCooldown", testCursorBrushStrumsAndRespectsCooldown)
        runTest("testWindowInertiaSwaysAllBulbs", testWindowInertiaSwaysAllBulbs)
        runTest("testRepairModeRunsFullAutoFixSequence", testRepairModeRunsFullAutoFixSequence)
        runTest("testLatchedFaultStaysFaultedUntilPass", testLatchedFaultStaysFaultedUntilPass)
        runTest("testDemoModeCompletes15SecondChoreography", testDemoModeCompletes15SecondChoreography)
        runTest("testSoundPCMHeadroomAndNonSilence", testSoundPCMHeadroomAndNonSilence)
        runTest("testTrackAntigravityMidScreenAddsHeadroomAndClearsTrafficLights", testTrackAntigravityMidScreenAddsHeadroomAndClearsTrafficLights)
        runTest("testTrackAntigravityMaximizedClampsBelowMenuBar", testTrackAntigravityMaximizedClampsBelowMenuBar)
        runTest("testOcclusionHidesOnlyWhenTopRimCovered", testOcclusionHidesOnlyWhenTopRimCovered)
        runTest("testPinScreenTopAlwaysVisible", testPinScreenTopAlwaysVisible)
        runTest("testDemoNeverTeleportsElfAndHopsImmediatelyOnPass", testDemoNeverTeleportsElfAndHopsImmediatelyOnPass)
        runTest("testBonkImpactStandDistanceReachesFaultBulb", testBonkImpactStandDistanceReachesFaultBulb)
        runTest("testSoundSynthHandlesConfigChangeGracefully", testSoundSynthHandlesConfigChangeGracefully)
        runTest("testStateFilePollerRetriesAfterTruncatedEmptyRead", testStateFilePollerRetriesAfterTruncatedEmptyRead)
        runTest("testBulbsStartOffByDefaultAndLightUpOnHover", testBulbsStartOffByDefaultAndLightUpOnHover)
        runTest("testMultiFuseQueueFixesAllThreeBulbsSequentially", testMultiFuseQueueFixesAllThreeBulbsSequentially)

        print("Summary: \(passedCount) passed, \(failedCount) failed")
        if failedCount > 0 {
            exit(1)
        }
    }
}
