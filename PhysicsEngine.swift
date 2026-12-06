import Foundation
import CoreGraphics

public enum StrandMode: String, Equatable {
    case idle
    case thinking
    case repair
    case fault
    case pass
    case demo
}

public enum ElfPose: Equatable {
    case sitting
    case walking
    case sprinting
    case bonking(strikeIndex: Int, progress: Double)
    case celebrating
    case tinkering
}

public enum SoundCue: Equatable {
    case bulbChime(index: Int, total: Int, intensity: Double)
    case faultSputter
    case wrenchBonk(strike: Int)
    case passChord
}

public enum SparkKind: Equatable {
    case electric
    case bonkStar
    case passGlitter
}

public struct SparkParticle {
    public var x: CGFloat
    public var y: CGFloat
    public var vx: CGFloat
    public var vy: CGFloat
    public var life: Double
    public var maxLife: Double
    public var kind: SparkKind

    public init(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, life: Double, maxLife: Double, kind: SparkKind) {
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.life = life
        self.maxLife = maxLife
        self.kind = kind
    }
}

public struct BulbState {
    public let index: Int
    public var anchorX: CGFloat
    public var anchorY: CGFloat
    public var angle: Double
    public var angularVelocity: Double
    public var colorIndex: Int
    public var isLit: Bool
    public var litProgress: Double
    public var brightness: Double
    public var isFaulty: Bool
    public var passGlow: Double
    public var chimeCooldown: Double

    public init(
        index: Int,
        anchorX: CGFloat,
        anchorY: CGFloat,
        angle: Double = 0,
        angularVelocity: Double = 0,
        colorIndex: Int = 0,
        isLit: Bool = false,
        litProgress: Double = 0.0,
        brightness: Double = 0.0,
        isFaulty: Bool = false,
        passGlow: Double = 0,
        chimeCooldown: Double = 0
    ) {
        self.index = index
        self.anchorX = anchorX
        self.anchorY = anchorY
        self.angle = angle
        self.angularVelocity = angularVelocity
        self.colorIndex = colorIndex
        self.isLit = isLit
        self.litProgress = litProgress
        self.brightness = brightness
        self.isFaulty = isFaulty
        self.passGlow = passGlow
        self.chimeCooldown = chimeCooldown
    }
}

public struct ElfState {
    public var x: CGFloat
    public var y: CGFloat
    public var facingRight: Bool
    public var pose: ElfPose
    public var walkPhase: Double
    public var hopOffsetY: CGFloat
    public var blinkTimer: Double
    public var isBlinking: Bool

    public init(
        x: CGFloat,
        y: CGFloat,
        facingRight: Bool = true,
        pose: ElfPose = .sitting,
        walkPhase: Double = 0,
        hopOffsetY: CGFloat = 0,
        blinkTimer: Double = 2.4,
        isBlinking: Bool = false
    ) {
        self.x = x
        self.y = y
        self.facingRight = facingRight
        self.pose = pose
        self.walkPhase = walkPhase
        self.hopOffsetY = hopOffsetY
        self.blinkTimer = blinkTimer
        self.isBlinking = isBlinking
    }
}

public final class PhysicsEngine {
    public private(set) var width: CGFloat
    public private(set) var cordBaseY: CGFloat
    public private(set) var mode: StrandMode = .idle
    public private(set) var bulbs: [BulbState] = []
    public private(set) var elf: ElfState
    public private(set) var sparks: [SparkParticle] = []
    public private(set) var time: Double = 0

    // Internal deterministic sub-state
    private var modeElapsed: Double = 0
    private var faultBulbIndex: Int?
    private var repairQueue: [Int] = []
    private var repairPhase: RepairSubPhase = .none
    private var repairPhaseElapsed: Double = 0
    private var pendingCues: [SoundCue] = []
    private var sparkAccumulator: Double = 0
    private var patrolDirection: CGFloat = 1
    private var demoStage: Int = 0
    private var rngState: UInt64 = 0x5A17_C0DE_2026_1205
    private var bonk1HitEmitted = false
    private var bonk2HitEmitted = false
    private var tinkerTapTimer: Double = 0
    private var passOriginIndex: Int = 0
    private var demoPassStartTime: Double = 0
    private var repairStandOffset: CGFloat = -18.0

    private enum RepairSubPhase {
        case none
        case panic
        case sprint
        case bonk1
        case pauseBetweenBonks
        case bonk2
    }

    private let marginX: CGFloat = 16
    private let bulbLength: CGFloat = 14
    private let maxAngle: Double = 1.25
    private let maxAngularVelocity: Double = 14.0
    private let chimeCooldownDuration: Double = 0.16

    public init(width: CGFloat = 1100, cordBaseY: CGFloat = 46) {
        self.width = max(240, width)
        self.cordBaseY = cordBaseY
        self.elf = ElfState(x: max(240, width) * 0.24, y: cordBaseY)
        rebuildBulbs(preserveDynamics: false)
        self.elf.y = cordY(at: elf.x)
    }

    public func configure(width newWidth: CGFloat, cordBaseY newCordBaseY: CGFloat) {
        let clampedW = max(240, newWidth)
        let widthChanged = abs(clampedW - width) > 1.0
        let yChanged = abs(newCordBaseY - cordBaseY) > 0.5
        guard widthChanged || yChanged else { return }

        let oldFraction = width > 0 ? elf.x / width : 0.24
        width = clampedW
        cordBaseY = newCordBaseY
        elf.x = min(max(marginX + 24, oldFraction * width), width - marginX - 24)
        rebuildBulbs(preserveDynamics: true)
        if let fIdx = faultBulbIndex, fIdx >= bulbs.count {
            faultBulbIndex = bulbs.count / 2
            bulbs[bulbs.count / 2].isFaulty = true
        }
        elf.y = cordY(at: elf.x)
    }

    private var swoopCount: Int {
        return width >= 1320 ? 4 : 3
    }

    public func cordY(at x: CGFloat) -> CGFloat {
        let span = max(1.0, width - marginX * 2)
        let clampedX = min(max(x, marginX), width - marginX)
        let u = (clampedX - marginX) / span
        let swoops = CGFloat(swoopCount)
        let scaled = u * swoops
        let localT = scaled - floor(scaled)
        let sagAmplitude: CGFloat = 22.0
        let baseSag = sagAmplitude * sin(CGFloat.pi * localT)

        // Subtle local dip right beneath the Elf's boots
        let dxElf = clampedX - elf.x
        let sigma: CGFloat = 46.0
        let elfWeightFactor: CGFloat = elf.hopOffsetY > 1.0 ? max(0, 1.0 - elf.hopOffsetY / 14.0) : 1.0
        let elfDip = 5.5 * elfWeightFactor * exp(-(dxElf * dxElf) / (2 * sigma * sigma))

        return cordBaseY + baseSag + elfDip
    }

    public func setMode(_ newMode: StrandMode) {
        mode = newMode
        modeElapsed = 0
        sparkAccumulator = 0
        demoStage = 0
        repairPhase = .none
        repairPhaseElapsed = 0
        bonk1HitEmitted = false
        bonk2HitEmitted = false
        tinkerTapTimer = 0
        elf.hopOffsetY = 0

        clearAllFaults()

        switch newMode {
        case .idle:
            elf.pose = .sitting
            for i in bulbs.indices {
                bulbs[i].passGlow = 0
            }
        case .thinking:
            elf.pose = .walking
            patrolDirection = elf.x > width * 0.5 ? -1 : 1
            elf.facingRight = patrolDirection > 0
        case .repair:
            startFaultOnCentralBulb(latched: false)
        case .fault:
            startFaultOnCentralBulb(latched: true)
        case .pass:
            enterPassCelebration(originIndex: faultBulbIndex ?? (bulbs.count / 2))
        case .demo:
            elf.pose = .sitting
            elf.x = marginX + (width - marginX * 2) * 0.22
            elf.facingRight = true
            for i in bulbs.indices {
                bulbs[i].passGlow = 0
            }
        }
    }

    @discardableResult
    public func fuseBulb(at index: Int, autoDispatch: Bool = true) -> [SoundCue] {
        guard !bulbs.isEmpty else { return [] }
        let idx = max(0, min(bulbs.count - 1, index))
        bulbs[idx].isFaulty = true
        bulbs[idx].isLit = true
        bulbs[idx].passGlow = 0
        bulbs[idx].angularVelocity = clampVelocity(bulbs[idx].angularVelocity + 3.6)
        spawnElectricSparks(around: idx, count: 8)

        if !repairQueue.contains(idx) {
            repairQueue.append(idx)
        }

        if autoDispatch && mode != .repair {
            mode = .repair
            modeElapsed = 0
            selectNextQueuedFault(usePanicPause: true)
        } else if faultBulbIndex == nil {
            selectNextQueuedFault(usePanicPause: true)
        }
        return [.faultSputter]
    }

    public func turnAllLightsOff() {
        clearAllFaults()
        mode = .idle
        modeElapsed = 0
        elf.pose = .sitting
        elf.hopOffsetY = 0
        for i in bulbs.indices {
            bulbs[i].isLit = false
            bulbs[i].passGlow = 0
        }
    }

    public func turnAllLightsOn() {
        for i in bulbs.indices {
            bulbs[i].isLit = true
        }
    }

    @discardableResult
    public func applyExternalCommand(_ raw: String) -> Bool {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch token {
        case "idle":
            setMode(.idle)
            return true
        case "off":
            turnAllLightsOff()
            return true
        case "on":
            turnAllLightsOn()
            return true
        case "thinking":
            setMode(.thinking)
            return true
        case "repair":
            setMode(.repair)
            return true
        case "fault":
            setMode(.fault)
            return true
        case "pass":
            setMode(.pass)
            return true
        case "demo":
            setMode(.demo)
            return true
        case "strum":
            let cues = strumAll()
            pendingCues.append(contentsOf: cues)
            return true
        default:
            return false
        }
    }

    public func applyCursorMove(localPoint: CGPoint, velocityX: CGFloat) -> [SoundCue] {
        var cues: [SoundCue] = []
        let clampedVelX = max(-1600, min(1600, velocityX))
        let effectiveSpeed = abs(clampedVelX) < 60 ? (clampedVelX >= 0 ? 180.0 : -180.0) : Double(clampedVelX)
        let hadUnlitBefore = bulbs.contains(where: { !$0.isLit })
        var lastNewlyLitIndex: Int?

        for i in bulbs.indices {
            let b = bulbs[i]
            let tipX = b.anchorX + CGFloat(sin(b.angle)) * bulbLength
            let tipY = b.anchorY + CGFloat(cos(b.angle)) * bulbLength
            let dx = localPoint.x - tipX
            let dy = localPoint.y - tipY
            let distSq = dx * dx + dy * dy
            if distSq <= 32.0 * 32.0 {
                let turnedOnNow = !bulbs[i].isLit
                if turnedOnNow {
                    bulbs[i].isLit = true
                    lastNewlyLitIndex = i
                    spawnPassGlitter(around: i, count: 4)
                }

                // Impart spring impulse proportional to horizontal sweep
                let impulse = max(-7.5, min(7.5, effectiveSpeed * 0.011))
                bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + impulse)
                if turnedOnNow || bulbs[i].chimeCooldown <= 0 {
                    bulbs[i].chimeCooldown = chimeCooldownDuration
                    let intensity = min(1.0, max(0.32, abs(effectiveSpeed) / 900.0))
                    cues.append(.bulbChime(index: i, total: bulbs.count, intensity: intensity))
                }
            }
        }

        if hadUnlitBefore,
           let originIdx = lastNewlyLitIndex,
           !bulbs.isEmpty,
           mode != .repair,
           !bulbs.contains(where: { $0.isFaulty }),
           bulbs.allSatisfy({ $0.isLit }) {
            enterPassCelebration(originIndex: originIdx)
            cues.append(.passChord)
            // Consume the duplicate passChord queued in pendingCues so it plays once cleanly
            pendingCues.removeAll(where: { $0 == .passChord })
        }

        return cues
    }

    public func applyWindowDeltaX(_ dx: CGFloat) {
        guard abs(dx) > 0.25 else { return }
        let clampedDx = max(-90, min(90, Double(dx)))
        let impulse = -clampedDx * 0.14
        for i in bulbs.indices {
            bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + impulse)
        }
    }

    public func strumAll() -> [SoundCue] {
        var cues: [SoundCue] = []
        for i in bulbs.indices {
            let phaseFactor = 0.6 + 0.4 * sin(Double(i) * 0.7)
            bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + 4.8 * phaseFactor)
            if i % 3 == 0 && bulbs[i].chimeCooldown <= 0 {
                bulbs[i].chimeCooldown = chimeCooldownDuration
                cues.append(.bulbChime(index: i, total: bulbs.count, intensity: 0.65))
            }
        }
        return cues
    }

    public func step(dt rawDt: Double) -> [SoundCue] {
        let dt = min(max(rawDt, 0.0), 1.0 / 30.0)
        time += dt
        modeElapsed += dt

        var cues = pendingCues
        pendingCues.removeAll(keepingCapacity: true)

        updateBlink(dt: dt)
        updateModeAndElf(dt: dt, cues: &cues)
        updateBulbAnchorsAndSprings(dt: dt)
        updateBulbBrightness(dt: dt)
        updateSparks(dt: dt)

        elf.y = cordY(at: elf.x)
        return cues
    }

    // MARK: - Private helpers

    private func rebuildBulbs(preserveDynamics: Bool) {
        let span = max(120, width - marginX * 2)
        let targetCount = min(24, max(8, Int(round(span / 68.0))))
        let oldBulbs = bulbs
        var next: [BulbState] = []
        next.reserveCapacity(targetCount)

        for i in 0..<targetCount {
            let t = CGFloat(i + 1) / CGFloat(targetCount + 1)
            let ax = marginX + span * t
            let ay = cordY(at: ax)
            var b = BulbState(
                index: i,
                anchorX: ax,
                anchorY: ay,
                colorIndex: i % 5
            )
            if preserveDynamics, i < oldBulbs.count {
                b.angle = oldBulbs[i].angle
                b.angularVelocity = oldBulbs[i].angularVelocity
                b.isLit = oldBulbs[i].isLit
                b.litProgress = oldBulbs[i].litProgress
                b.brightness = oldBulbs[i].brightness
                b.isFaulty = oldBulbs[i].isFaulty
                b.passGlow = oldBulbs[i].passGlow
                b.chimeCooldown = oldBulbs[i].chimeCooldown
            }
            next.append(b)
        }
        bulbs = next
    }

    private func clearAllFaults() {
        for i in bulbs.indices {
            bulbs[i].isFaulty = false
        }
        faultBulbIndex = nil
        repairQueue.removeAll()
    }

    private func selectNextQueuedFault(usePanicPause: Bool) {
        repairQueue.removeAll { $0 < 0 || $0 >= bulbs.count || !bulbs[$0].isFaulty }
        guard let nextIdx = repairQueue.min(by: { abs(bulbs[$0].anchorX - elf.x) < abs(bulbs[$1].anchorX - elf.x) }) else {
            faultBulbIndex = nil
            return
        }
        faultBulbIndex = nextIdx
        passOriginIndex = nextIdx
        repairStandOffset = elf.x <= bulbs[nextIdx].anchorX ? -18.0 : 18.0
        repairPhase = usePanicPause ? .panic : .sprint
        repairPhaseElapsed = 0
        bonk1HitEmitted = false
        bonk2HitEmitted = false
        elf.facingRight = bulbs[nextIdx].anchorX >= elf.x
    }

    private func startFaultOnCentralBulb(latched: Bool) {
        // Pick an inner bulb naturally distant from elf.x so he sprints smoothly without teleporting
        let candidates = [
            max(1, min(bulbs.count - 2, bulbs.count / 2)),
            max(1, min(bulbs.count - 2, bulbs.count / 3)),
            max(1, min(bulbs.count - 2, (bulbs.count * 2) / 3)),
        ]
        var idx = candidates[0]
        if !latched {
            if let best = candidates.max(by: { abs(bulbs[$0].anchorX - elf.x) < abs(bulbs[$1].anchorX - elf.x) }) {
                idx = best
            }
        }
        faultBulbIndex = idx
        repairQueue = [idx]
        passOriginIndex = idx
        bulbs[idx].isFaulty = true
        bulbs[idx].angularVelocity = clampVelocity(bulbs[idx].angularVelocity + 3.2)
        repairPhase = .panic
        repairPhaseElapsed = 0
        bonk1HitEmitted = false
        bonk2HitEmitted = false
        tinkerTapTimer = 0
        repairStandOffset = elf.x <= bulbs[idx].anchorX ? -18.0 : 18.0
        pendingCues.append(.faultSputter)
        spawnElectricSparks(around: idx, count: 7)
        elf.facingRight = bulbs[idx].anchorX >= elf.x
    }

    private func enterPassCelebration(originIndex: Int) {
        clearAllFaults()
        mode = .pass
        modeElapsed = 0
        passOriginIndex = max(0, min(bulbs.count - 1, originIndex))
        elf.pose = .celebrating
        elf.hopOffsetY = 0
        pendingCues.append(.passChord)
        for i in bulbs.indices {
            bulbs[i].isLit = true
            bulbs[i].passGlow = 1.0
            let sign: Double = i % 2 == 0 ? 1.0 : -1.0
            bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + sign * 2.2)
        }
        spawnPassGlitter(around: passOriginIndex, count: 16)
    }

    private func updateBlink(dt: Double) {
        elf.blinkTimer -= dt
        if elf.isBlinking {
            if elf.blinkTimer <= 0 {
                elf.isBlinking = false
                elf.blinkTimer = 2.2 + nextRand() * 2.6
            }
        } else if elf.blinkTimer <= 0 {
            elf.isBlinking = true
            elf.blinkTimer = 0.14
        }
    }

    private func updateModeAndElf(dt: Double, cues: inout [SoundCue]) {
        switch mode {
        case .idle:
            elf.pose = .sitting
            elf.walkPhase += dt * 2.8
            elf.hopOffsetY = 0
            // Subtle ambient winter breeze on bulbs
            for i in bulbs.indices {
                let breeze = sin(time * 1.15 + Double(i) * 0.55) * 0.42
                bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + breeze * dt)
            }

        case .thinking:
            elf.pose = .walking
            elf.hopOffsetY = 0
            let speed: CGFloat = 110.0
            elf.x += patrolDirection * speed * CGFloat(dt)
            elf.walkPhase += dt * 7.5
            let minX = marginX + 44
            let maxX = width - marginX - 44
            if elf.x <= minX {
                elf.x = minX
                patrolDirection = 1
            } else if elf.x >= maxX {
                elf.x = maxX
                patrolDirection = -1
            }
            elf.facingRight = patrolDirection > 0
            // Elf lights up dark bulbs as he tightrope-walks over them
            for i in bulbs.indices where !bulbs[i].isLit && abs(bulbs[i].anchorX - elf.x) < 28 {
                bulbs[i].isLit = true
                spawnPassGlitter(around: i, count: 3)
            }

        case .repair:
            stepRepairSequence(dt: dt, latched: false, cues: &cues)

        case .fault:
            stepRepairSequence(dt: dt, latched: true, cues: &cues)

        case .pass:
            stepPassCelebration(dt: dt)
            if modeElapsed >= 2.8 {
                mode = .idle
                modeElapsed = 0
                elf.pose = .sitting
                elf.hopOffsetY = 0
            }

        case .demo:
            stepDemoChoreography(dt: dt, cues: &cues)
        }
    }

    private func stepRepairSequence(dt: Double, latched: Bool, cues: inout [SoundCue]) {
        guard let fIdx = faultBulbIndex, fIdx < bulbs.count else {
            mode = .idle
            elf.pose = .sitting
            return
        }
        let targetBulbX = bulbs[fIdx].anchorX
        let standX = min(width - marginX - 36, max(marginX + 36, targetBulbX + repairStandOffset))

        // Periodic electric sparks across all currently fused bulbs
        sparkAccumulator += dt
        if sparkAccumulator >= 0.22 {
            sparkAccumulator = 0
            for idx in bulbs.indices where bulbs[idx].isFaulty {
                spawnElectricSparks(around: idx, count: 3)
                bulbs[idx].angularVelocity = clampVelocity(bulbs[idx].angularVelocity + (nextRand() - 0.5) * 2.6)
            }
        }

        repairPhaseElapsed += dt

        switch repairPhase {
        case .none, .panic:
            elf.pose = .sitting
            elf.facingRight = targetBulbX >= elf.x
            if repairPhaseElapsed >= 0.30 {
                repairPhase = .sprint
                repairPhaseElapsed = 0
            }

        case .sprint:
            elf.pose = .sprinting
            let dx = standX - elf.x
            elf.facingRight = dx >= 0
            let sprintSpeed: CGFloat = 370.0
            let stepDist = sprintSpeed * CGFloat(dt)
            elf.walkPhase += dt * 16.5
            if abs(dx) <= max(stepDist, 8.0) {
                elf.x = standX
                elf.facingRight = targetBulbX >= elf.x
                repairPhase = .bonk1
                repairPhaseElapsed = 0
                bonk1HitEmitted = false
                bonk2HitEmitted = false
            } else {
                elf.x += (dx > 0 ? 1 : -1) * stepDist
            }

        case .bonk1:
            if latched {
                // In latched fault mode, Elf stays tinkering beside the sputtering bulb until external pass/idle
                elf.pose = .tinkering
                elf.walkPhase += dt * 4.5
                tinkerTapTimer += dt
                if tinkerTapTimer >= 1.15 {
                    tinkerTapTimer = 0
                    bulbs[fIdx].angularVelocity = clampVelocity(bulbs[fIdx].angularVelocity + 3.2)
                    spawnElectricSparks(around: fIdx, count: 4)
                }
                return
            }

            let dur = 0.38
            let progress = min(1.0, repairPhaseElapsed / dur)
            elf.pose = .bonking(strikeIndex: 1, progress: progress)
            if progress >= 0.55 && !bonk1HitEmitted {
                bonk1HitEmitted = true
                cues.append(.wrenchBonk(strike: 1))
                bulbs[fIdx].angularVelocity = clampVelocity(bulbs[fIdx].angularVelocity + 6.8)
                spawnBonkStars(around: fIdx, count: 7)
            }
            if repairPhaseElapsed >= dur {
                repairPhase = .pauseBetweenBonks
                repairPhaseElapsed = 0
            }

        case .pauseBetweenBonks:
            elf.pose = .tinkering
            if repairPhaseElapsed >= 0.18 {
                repairPhase = .bonk2
                repairPhaseElapsed = 0
            }

        case .bonk2:
            let dur = 0.40
            let progress = min(1.0, repairPhaseElapsed / dur)
            elf.pose = .bonking(strikeIndex: 2, progress: progress)
            if progress >= 0.55 && !bonk2HitEmitted {
                bonk2HitEmitted = true
                cues.append(.wrenchBonk(strike: 2))
                bulbs[fIdx].angularVelocity = clampVelocity(bulbs[fIdx].angularVelocity - 7.8)
                spawnBonkStars(around: fIdx, count: 11)
            }
            if repairPhaseElapsed >= dur {
                // Fix this bulb cleanly!
                bulbs[fIdx].isFaulty = false
                bulbs[fIdx].isLit = true
                bulbs[fIdx].passGlow = 0.85
                spawnPassGlitter(around: fIdx, count: 10)
                repairQueue.removeAll(where: { $0 == fIdx })

                // If more fused bulbs remain in the queue, sprint immediately to the next one!
                if !repairQueue.isEmpty && repairQueue.contains(where: { $0 >= 0 && $0 < bulbs.count && bulbs[$0].isFaulty }) {
                    selectNextQueuedFault(usePanicPause: false)
                    return
                }

                // All fused bulbs repaired!
                if mode == .demo {
                    clearAllFaults()
                    demoStage = 3
                    demoPassStartTime = modeElapsed
                    passOriginIndex = fIdx
                    elf.pose = .celebrating
                    elf.hopOffsetY = 0
                    cues.append(.passChord)
                    for i in bulbs.indices {
                        bulbs[i].isLit = true
                        bulbs[i].passGlow = 1.0
                        bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + (i % 2 == 0 ? 2.4 : -2.4))
                    }
                    spawnPassGlitter(around: fIdx, count: 18)
                } else {
                    enterPassCelebration(originIndex: fIdx)
                }
            }
        }
    }

    private func stepPassCelebration(dt: Double) {
        elf.pose = .celebrating
        elf.walkPhase += dt * 9.0
        // Two joyful airborne victory hops over 2.8s
        let hopCycle = modeElapsed.truncatingRemainder(dividingBy: 0.72) / 0.72
        if modeElapsed < 1.44 {
            elf.hopOffsetY = CGFloat(sin(hopCycle * Double.pi)) * 10.0
        } else {
            elf.hopOffsetY = max(0, elf.hopOffsetY - CGFloat(dt * 45.0))
        }
        sparkAccumulator += dt
        if sparkAccumulator >= 0.14 && modeElapsed < 2.1 {
            sparkAccumulator = 0
            let randIdx = Int(nextRand() * Double(bulbs.count)) % max(1, bulbs.count)
            spawnPassGlitter(around: randIdx, count: 3)
        }
        for i in bulbs.indices {
            bulbs[i].passGlow = max(0, bulbs[i].passGlow - dt * 0.34)
        }
    }

    private func stepDemoChoreography(dt: Double, cues: inout [SoundCue]) {
        // 0.0-3.5s: Cozy idle + gentle strum wave at 1.1s
        if modeElapsed < 3.5 {
            elf.pose = .sitting
            elf.walkPhase += dt * 2.8
            if demoStage == 0 && modeElapsed >= 1.1 {
                demoStage = 1
                let strumCues = strumAll()
                cues.append(contentsOf: strumCues)
            }
            return
        }

        // 3.5-6.5s: Thinking golden chase + Elf tightrope patrol
        if modeElapsed < 6.5 {
            elf.pose = .walking
            elf.hopOffsetY = 0
            let speed: CGFloat = 118.0
            elf.x += patrolDirection * speed * CGFloat(dt)
            elf.walkPhase += dt * 8.0
            let minX = marginX + 44
            let maxX = width - marginX - 44
            if elf.x <= minX { elf.x = minX; patrolDirection = 1 }
            if elf.x >= maxX { elf.x = maxX; patrolDirection = -1 }
            elf.facingRight = patrolDirection > 0
            for i in bulbs.indices where !bulbs[i].isLit && abs(bulbs[i].anchorX - elf.x) < 28 {
                bulbs[i].isLit = true
                spawnPassGlitter(around: i, count: 3)
            }
            return
        }

        // 6.5-11.5s: Fault + Elf sprint + double wrench bonk
        if demoStage < 2 {
            demoStage = 2
            startFaultOnCentralBulb(latched: false)
        }
        if demoStage == 2 {
            stepRepairSequence(dt: dt, latched: false, cues: &cues)
            return
        }

        // Emerald-gold pass celebration synced immediately to bonk2 completion
        let passTime = max(0, modeElapsed - demoPassStartTime)
        elf.pose = .celebrating
        elf.walkPhase += dt * 9.0
        if passTime < 1.44 {
            let hopCycle = passTime.truncatingRemainder(dividingBy: 0.72) / 0.72
            elf.hopOffsetY = CGFloat(sin(hopCycle * Double.pi)) * 10.0
        } else {
            elf.hopOffsetY = max(0, elf.hopOffsetY - CGFloat(dt * 45.0))
        }
        sparkAccumulator += dt
        if sparkAccumulator >= 0.16 && passTime < 2.6 {
            sparkAccumulator = 0
            let randIdx = Int(nextRand() * Double(bulbs.count)) % max(1, bulbs.count)
            spawnPassGlitter(around: randIdx, count: 3)
        }
        for i in bulbs.indices {
            bulbs[i].passGlow = max(0, bulbs[i].passGlow - dt * 0.30)
        }

        if passTime >= 3.2 || modeElapsed >= 15.0 {
            mode = .idle
            modeElapsed = 0
            demoStage = 0
            elf.pose = .sitting
            elf.hopOffsetY = 0
        }
    }

    private func updateBulbAnchorsAndSprings(dt: Double) {
        let count = bulbs.count
        guard count > 0 else { return }

        let oldAngles = bulbs.map { $0.angle }
        let stiffness = 34.0
        let damping = 2.6

        for i in 0..<count {
            bulbs[i].anchorY = cordY(at: bulbs[i].anchorX)
            if bulbs[i].chimeCooldown > 0 {
                bulbs[i].chimeCooldown = max(0, bulbs[i].chimeCooldown - dt)
            }

            // Coupled pendulum spring acceleration
            var neighborPull = 0.0
            if i > 0 {
                neighborPull += (oldAngles[i - 1] - oldAngles[i]) * 2.8
            }
            if i + 1 < count {
                neighborPull += (oldAngles[i + 1] - oldAngles[i]) * 2.8
            }

            let accel = -stiffness * oldAngles[i] - damping * bulbs[i].angularVelocity + neighborPull
            bulbs[i].angularVelocity = clampVelocity(bulbs[i].angularVelocity + accel * dt)
            let nextAngle = oldAngles[i] + bulbs[i].angularVelocity * dt
            if nextAngle > maxAngle {
                bulbs[i].angle = maxAngle
                bulbs[i].angularVelocity *= -0.35
            } else if nextAngle < -maxAngle {
                bulbs[i].angle = -maxAngle
                bulbs[i].angularVelocity *= -0.35
            } else {
                bulbs[i].angle = nextAngle
            }
        }
    }

    private func updateBulbBrightness(dt: Double) {
        let isThinkingBeat = mode == .thinking || (mode == .demo && modeElapsed >= 3.5 && modeElapsed < 6.5)
        let wavePos = (time * 5.2).truncatingRemainder(dividingBy: Double(max(1, bulbs.count)))

        for i in bulbs.indices {
            let targetLit = bulbs[i].isLit ? 1.0 : 0.0
            if bulbs[i].litProgress < targetLit {
                bulbs[i].litProgress = min(1.0, bulbs[i].litProgress + dt * 8.5)
            } else if bulbs[i].litProgress > targetLit {
                bulbs[i].litProgress = max(0.0, bulbs[i].litProgress - dt * 7.0)
            }

            if bulbs[i].isFaulty {
                // Erratic harsh red sputter
                let flicker = sin(time * 41.0) * sin(time * 19.0)
                bulbs[i].brightness = flicker > -0.15 ? (0.45 + 0.55 * abs(flicker)) : 0.08
            } else if bulbs[i].passGlow > 0.01 {
                let dist = abs(Double(i - passOriginIndex))
                let ripple = 0.85 + 0.25 * sin(time * 9.0 - dist * 0.65)
                bulbs[i].brightness = min(1.3, (ripple + bulbs[i].passGlow * 0.25) * max(bulbs[i].litProgress, bulbs[i].passGlow))
            } else if isThinkingBeat {
                let d = abs(Double(i) - wavePos)
                let wrappedD = min(d, Double(bulbs.count) - d)
                let pulse = exp(-(wrappedD * wrappedD) / 3.2)
                bulbs[i].brightness = (0.52 + 0.65 * pulse) * bulbs[i].litProgress
            } else {
                // Cozy subtle vintage filament breathing when lit; crisp 0.0 when unlit
                let breath = 0.86 + 0.14 * sin(time * 1.9 + Double(i) * 0.85)
                bulbs[i].brightness = breath * bulbs[i].litProgress
            }
        }
    }

    private func updateSparks(dt: Double) {
        var i = 0
        while i < sparks.count {
            sparks[i].life -= dt
            if sparks[i].life <= 0 {
                sparks.remove(at: i)
                continue
            }
            let gravity: CGFloat = sparks[i].kind == .passGlitter ? 26.0 : 190.0
            sparks[i].vy += gravity * CGFloat(dt)
            sparks[i].x += sparks[i].vx * CGFloat(dt)
            sparks[i].y += sparks[i].vy * CGFloat(dt)
            i += 1
        }
        if sparks.count > 120 {
            sparks.removeFirst(sparks.count - 120)
        }
    }

    private func spawnElectricSparks(around index: Int, count: Int) {
        guard index >= 0 && index < bulbs.count else { return }
        let b = bulbs[index]
        let cx = b.anchorX + CGFloat(sin(b.angle)) * bulbLength
        let cy = b.anchorY + CGFloat(cos(b.angle)) * bulbLength
        for _ in 0..<count {
            let theta = nextRand() * Double.pi * 2
            let speed = 55.0 + nextRand() * 95.0
            let life = 0.24 + nextRand() * 0.22
            sparks.append(SparkParticle(
                x: cx,
                y: cy,
                vx: CGFloat(cos(theta) * speed),
                vy: CGFloat(sin(theta) * speed - 35.0),
                life: life,
                maxLife: life,
                kind: .electric
            ))
        }
    }

    private func spawnBonkStars(around index: Int, count: Int) {
        guard index >= 0 && index < bulbs.count else { return }
        let b = bulbs[index]
        let cx = b.anchorX + CGFloat(sin(b.angle)) * (bulbLength * 0.6)
        let cy = b.anchorY + CGFloat(cos(b.angle)) * (bulbLength * 0.6)
        for _ in 0..<count {
            let theta = -Double.pi * (0.15 + nextRand() * 0.7)
            let speed = 75.0 + nextRand() * 115.0
            let life = 0.38 + nextRand() * 0.28
            sparks.append(SparkParticle(
                x: cx,
                y: cy,
                vx: CGFloat(cos(theta) * speed),
                vy: CGFloat(sin(theta) * speed),
                life: life,
                maxLife: life,
                kind: .bonkStar
            ))
        }
    }

    private func spawnPassGlitter(around index: Int, count: Int) {
        guard index >= 0 && index < bulbs.count else { return }
        let b = bulbs[index]
        let cx = b.anchorX
        let cy = b.anchorY + bulbLength
        for _ in 0..<count {
            let vx = (nextRand() - 0.5) * 60.0
            let vy = -15.0 - nextRand() * 35.0
            let life = 0.65 + nextRand() * 0.55
            sparks.append(SparkParticle(
                x: cx + CGFloat((nextRand() - 0.5) * 18.0),
                y: cy,
                vx: CGFloat(vx),
                vy: CGFloat(vy),
                life: life,
                maxLife: life,
                kind: .passGlitter
            ))
        }
    }

    private func clampVelocity(_ v: Double) -> Double {
        return max(-maxAngularVelocity, min(maxAngularVelocity, v))
    }

    private func nextRand() -> Double {
        // Deterministic xorshift64*
        rngState ^= rngState >> 12
        rngState ^= rngState << 25
        rngState ^= rngState >> 27
        let out = rngState &* 2685821657736338717
        return Double(out & 0xFFFF_FFFF) / Double(UInt32.max)
    }
}
