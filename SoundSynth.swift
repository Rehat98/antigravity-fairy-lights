import Foundation
import AVFoundation

public enum SoundPCMGenerator {
    public static let sampleRate: Double = 44100.0

    // Cozy C-major pentatonic holiday glass-chime notes (C6..E7)
    private static let pentatonicHz: [Double] = [
        1046.50, // C6
        1174.66, // D6
        1318.51, // E6
        1567.98, // G6
        1760.00, // A6
        2093.00, // C7
        2349.32, // D7
        2637.02, // E7
    ]

    public static func bulbChimeSamples(index: Int, total: Int, intensity: Double) -> [Float] {
        let clampedTotal = max(1, total)
        let norm = Double(max(0, min(clampedTotal - 1, index))) / Double(max(1, clampedTotal - 1))
        let noteIdx = min(pentatonicHz.count - 1, Int(round(norm * Double(pentatonicHz.count - 1))))
        let f0 = pentatonicHz[noteIdx]
        let f1 = f0 * 2.756 // delicate glass/bell harmonic
        let amp = min(0.32, max(0.08, 0.24 * intensity))

        let duration = 0.36
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        let twoPi = 2.0 * Double.pi

        for n in 0..<count {
            let t = Double(n) / sampleRate
            let attack = min(1.0, t / 0.003)
            let env1 = exp(-t * 10.5)
            let env2 = exp(-t * 22.0)
            let s = attack * amp * (0.78 * sin(twoPi * f0 * t) * env1 + 0.22 * sin(twoPi * f1 * t) * env2)
            out[n] = clampSample(s)
        }
        return out
    }

    public static func faultSputterSamples() -> [Float] {
        let duration = 0.28
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        var rng: UInt64 = 0xFA01_7B01_2026_0001
        let twoPi = 2.0 * Double.pi

        for n in 0..<count {
            let t = Double(n) / sampleRate
            // Two short electric stutter bursts
            let burst1 = exp(-pow((t - 0.045) / 0.028, 2.0))
            let burst2 = exp(-pow((t - 0.165) / 0.042, 2.0))
            let env = (burst1 + 0.85 * burst2) * min(1.0, t / 0.002)

            rng ^= rng >> 12
            rng ^= rng << 25
            rng ^= rng >> 27
            let noise = (Double(rng & 0xFFFF) / 32768.0) - 1.0
            let buzz = sin(twoPi * 195.0 * t) * 0.55 + sin(twoPi * 620.0 * t) * 0.25 + noise * 0.55
            out[n] = clampSample(0.24 * env * buzz)
        }
        return out
    }

    public static func wrenchBonkSamples(strike: Int) -> [Float] {
        let duration = 0.22
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        let baseFreq = strike <= 1 ? 660.0 : 880.0
        let ringFreq = strike <= 1 ? 1980.0 : 2460.0
        let twoPi = 2.0 * Double.pi

        for n in 0..<count {
            let t = Double(n) / sampleRate
            let attack = min(1.0, t / 0.0015)
            // Crisp comic wooden-metallic "bonk-tink"
            let thumpFreq = baseFreq * exp(-t * 9.0) + 180.0
            let thump = sin(twoPi * thumpFreq * t) * exp(-t * 28.0)
            let tink = sin(twoPi * ringFreq * t) * exp(-t * 16.0)
            let s = attack * 0.34 * (0.58 * thump + 0.42 * tink)
            out[n] = clampSample(s)
        }
        return out
    }

    public static func passChordSamples() -> [Float] {
        // Warm shimmering Cmaj9 holiday celesta arpeggio (C5, E5, G5, B5, D6, G6)
        let notes: [(freq: Double, start: Double)] = [
            (523.25, 0.00),
            (659.25, 0.055),
            (783.99, 0.11),
            (987.77, 0.165),
            (1174.66, 0.22),
            (1567.98, 0.28),
        ]
        let duration = 1.15
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        let twoPi = 2.0 * Double.pi

        for n in 0..<count {
            let t = Double(n) / sampleRate
            var mix = 0.0
            for note in notes {
                let lt = t - note.start
                if lt < 0 { continue }
                let attack = min(1.0, lt / 0.004)
                let decay = exp(-lt * 3.8)
                let overtone = 0.20 * sin(twoPi * note.freq * 2.0 * lt) * exp(-lt * 9.0)
                mix += attack * 0.11 * (sin(twoPi * note.freq * lt) * decay + overtone)
            }
            out[n] = clampSample(mix)
        }
        return out
    }

    private static func clampSample(_ value: Double) -> Float {
        if !value.isFinite { return 0 }
        return Float(max(-0.48, min(0.48, value)))
    }
}

public final class SoundSynth {
    public var isEnabled: Bool = true
    public private(set) var needsEngineRestart: Bool = false

    private var engine: AVAudioEngine?
    private var players: [AVAudioPlayerNode] = []
    private var nextVoiceIndex: Int = 0
    private var format: AVAudioFormat?
    private var configObserver: NSObjectProtocol?

    public init() {}

    deinit {
        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    public func handleConfigurationChange() {
        needsEngineRestart = true
        engine?.stop()
    }

    public func play(_ cue: SoundCue) {
        guard isEnabled else { return }
        ensureEngineReady()
        guard let engine = engine, engine.isRunning, let format = format, !players.isEmpty else {
            return
        }

        let samples: [Float]
        switch cue {
        case .bulbChime(let index, let total, let intensity):
            samples = SoundPCMGenerator.bulbChimeSamples(index: index, total: total, intensity: intensity)
        case .faultSputter:
            samples = SoundPCMGenerator.faultSputterSamples()
        case .wrenchBonk(let strike):
            samples = SoundPCMGenerator.wrenchBonkSamples(strike: strike)
        case .passChord:
            samples = SoundPCMGenerator.passChordSamples()
        }

        let frameCount = AVAudioFrameCount(samples.count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channelData = buffer.floatChannelData else { return }
        buffer.frameLength = frameCount
        samples.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress {
                channelData[0].update(from: base, count: samples.count)
            }
        }

        let player = players[nextVoiceIndex % players.count]
        nextVoiceIndex += 1
        if !player.isPlaying {
            player.play()
        }
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    private func ensureEngineReady() {
        if let existing = engine, !needsEngineRestart {
            if !existing.isRunning {
                try? existing.start()
            }
            return
        }

        if let obs = configObserver {
            NotificationCenter.default.removeObserver(obs)
            configObserver = nil
        }
        engine?.stop()
        engine = nil
        players.removeAll()
        needsEngineRestart = false

        guard let monoFormat = AVAudioFormat(standardFormatWithSampleRate: SoundPCMGenerator.sampleRate, channels: 1) else {
            return
        }
        let audioEngine = AVAudioEngine()
        var nodes: [AVAudioPlayerNode] = []
        for _ in 0..<4 {
            let p = AVAudioPlayerNode()
            audioEngine.attach(p)
            audioEngine.connect(p, to: audioEngine.mainMixerNode, format: monoFormat)
            nodes.append(p)
        }
        audioEngine.mainMixerNode.outputVolume = 0.85

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            self?.handleConfigurationChange()
        }

        do {
            try audioEngine.start()
            self.engine = audioEngine
            self.players = nodes
            self.format = monoFormat
        } catch {
            // Gracefully stay silent if audio device unavailable
        }
    }
}
