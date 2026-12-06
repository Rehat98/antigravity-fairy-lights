import Foundation
import AppKit

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = PhysicsEngine(width: 1100, cordBaseY: 56)
    private let soundSynth = SoundSynth()
    private let tracker = WindowTracker()
    private var hotkeyManager: HotkeyManager?

    private var panel: NSPanel!
    private var overlayView: OverlayView!
    private var statusItem: NSStatusItem!
    private var soundMenuItem: NSMenuItem!
    private var trackModeMenuItem: NSMenuItem!
    private var pinModeMenuItem: NSMenuItem!

    private var trackingMode: TrackingMode = .trackAntigravity
    private var timer: Timer?
    private var lastTickTime: CFTimeInterval = CACurrentMediaTime()
    private var lastWindowOriginX: CGFloat?
    private var lastMouseScreenPoint: NSPoint?
    private var lastFileCheckTime: CFTimeInterval = 0
    private var stateFilePoller = StateFilePoller()

    private let stateFilePath: String = (NSHomeDirectory() as NSString).appendingPathComponent(".antigravity-fairy-state")

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // If Antigravity isn't open when a user first tries this, pin to top of screen so lights appear immediately
        if !tracker.currentPlacement(mode: .trackAntigravity).isVisible {
            trackingMode = .pinScreenTop
        }
        setupOverlayPanel()
        setupStatusBar()
        setupHotkeys()
        syncPlacement(applyInertia: false)
        startLoop()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        hotkeyManager?.unregisterAll()
    }

    // MARK: - UI Setup

    private func setupOverlayPanel() {
        let initialRect = NSRect(x: 120, y: 700, width: 1100, height: 156)
        panel = NSPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        overlayView = OverlayView(engine: engine)
        overlayView.frame = NSRect(origin: .zero, size: initialRect.size)
        overlayView.autoresizingMask = [.width, .height]
        panel.contentView = overlayView
        panel.orderFrontRegardless()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "🎄"
            button.toolTip = "Antigravity Fairy Lights"
        }

        let menu = NSMenu()
        menu.addItem(makeItem("Play 15s Demo Sequence  ⌃⌥⇧D", action: #selector(triggerDemo)))
        menu.addItem(makeItem("Trigger Bug & Elf Repair  ⌃⌥⇧E", action: #selector(triggerRepair)))
        menu.addItem(makeItem("Fuse 3 Bulbs (Elf Rush)", action: #selector(triggerMultiFuse)))
        menu.addItem(makeItem("Agent Thinking Pulse  ⌃⌥⇧T", action: #selector(triggerThinking)))
        menu.addItem(makeItem("Celebration Shimmer  ⌃⌥⇧G", action: #selector(triggerPass)))
        menu.addItem(makeItem("Strum All Lights  ⌃⌥⇧S", action: #selector(triggerStrum)))
        menu.addItem(.separator())
        menu.addItem(makeItem("Turn All Lights Off  ⌃⌥⇧R", action: #selector(triggerAllOff)))
        menu.addItem(makeItem("Turn All Lights On", action: #selector(triggerAllOn)))
        menu.addItem(.separator())

        soundMenuItem = makeItem("Sound Effects", action: #selector(toggleSound))
        soundMenuItem.state = soundSynth.isEnabled ? .on : .off
        menu.addItem(soundMenuItem)

        trackModeMenuItem = makeItem("Track Antigravity Window", action: #selector(selectTrackMode))
        pinModeMenuItem = makeItem("Pin to Top of Screen", action: #selector(selectPinMode))
        menu.addItem(trackModeMenuItem)
        menu.addItem(pinModeMenuItem)
        refreshModeCheckmarks()

        menu.addItem(.separator())
        menu.addItem(makeItem("Quit Antigravity Fairy Lights", action: #selector(quitApp)))
        statusItem.menu = menu
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func refreshModeCheckmarks() {
        trackModeMenuItem.state = trackingMode == .trackAntigravity ? .on : .off
        pinModeMenuItem.state = trackingMode == .pinScreenTop ? .on : .off
    }

    private func setupHotkeys() {
        let manager = HotkeyManager { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .demo: self.triggerDemo()
            case .repair: self.triggerRepair()
            case .thinking: self.triggerThinking()
            case .pass: self.triggerPass()
            case .strum: self.triggerStrum()
            case .resetOff: self.triggerAllOff()
            }
        }
        manager.registerAll()
        hotkeyManager = manager
    }

    // MARK: - Actions

    @objc private func triggerDemo() { engine.setMode(.demo) }
    @objc private func triggerRepair() { engine.setMode(.repair) }
    @objc private func triggerMultiFuse() {
        let n = engine.bulbs.count
        guard n >= 6 else { engine.setMode(.repair); return }
        engine.turnAllLightsOn()
        let picks = [max(1, n / 5), n / 2, min(n - 2, (n * 4) / 5)]
        for (i, idx) in picks.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.45) { [weak self] in
                guard let self = self else { return }
                let cues = self.engine.fuseBulb(at: idx, autoDispatch: true)
                for c in cues { self.soundSynth.play(c) }
            }
        }
    }
    @objc private func triggerThinking() { engine.setMode(.thinking) }
    @objc private func triggerPass() { engine.setMode(.pass) }
    @objc private func triggerAllOff() { engine.turnAllLightsOff() }
    @objc private func triggerAllOn() { engine.turnAllLightsOn() }

    @objc private func triggerStrum() {
        let cues = engine.strumAll()
        for c in cues { soundSynth.play(c) }
    }

    @objc private func toggleSound() {
        soundSynth.isEnabled.toggle()
        soundMenuItem.state = soundSynth.isEnabled ? .on : .off
    }

    @objc private func selectTrackMode() {
        trackingMode = .trackAntigravity
        lastWindowOriginX = nil
        refreshModeCheckmarks()
        syncPlacement(applyInertia: false)
    }

    @objc private func selectPinMode() {
        trackingMode = .pinScreenTop
        lastWindowOriginX = nil
        refreshModeCheckmarks()
        syncPlacement(applyInertia: false)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - 60fps Update Loop

    private func startLoop() {
        lastTickTime = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = now - lastTickTime
        lastTickTime = now

        syncPlacement(applyInertia: true)
        if now - lastFileCheckTime >= 0.25 {
            lastFileCheckTime = now
            pollStateFile()
        }

        if panel.isVisible {
            handleCursorPhysics(dt: max(dt, 1.0 / 120.0))
        }

        let cues = engine.step(dt: dt)
        for c in cues {
            soundSynth.play(c)
        }
        if panel.isVisible {
            overlayView.needsDisplay = true
        }
    }

    private func syncPlacement(applyInertia: Bool) {
        let placement = tracker.currentPlacement(mode: trackingMode)
        if !placement.isVisible {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            lastWindowOriginX = nil
            return
        }

        if applyInertia, let prevX = lastWindowOriginX {
            let dx = placement.windowOriginX - prevX
            if abs(dx) > 0.5 {
                engine.applyWindowDeltaX(dx)
            }
        }
        lastWindowOriginX = placement.windowOriginX

        if abs(panel.frame.origin.x - placement.frame.origin.x) > 0.5 ||
            abs(panel.frame.origin.y - placement.frame.origin.y) > 0.5 ||
            abs(panel.frame.width - placement.frame.width) > 0.5 ||
            abs(panel.frame.height - placement.frame.height) > 0.5 {
            panel.setFrame(placement.frame, display: false)
            overlayView.frame = NSRect(origin: .zero, size: placement.frame.size)
        }
        engine.configure(width: placement.frame.width, cordBaseY: placement.cordBaseY)

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func handleCursorPhysics(dt: Double) {
        let mouseScreen = NSEvent.mouseLocation
        defer { lastMouseScreenPoint = mouseScreen }
        guard let prev = lastMouseScreenPoint else { return }

        let dx = mouseScreen.x - prev.x
        let dy = mouseScreen.y - prev.y
        if dx * dx + dy * dy < 0.25 { return }

        guard panel.frame.contains(mouseScreen) else { return }

        // Convert AppKit bottom-left screen coords into OverlayView flipped top-left coords
        let localX = mouseScreen.x - panel.frame.origin.x
        let localY = panel.frame.maxY - mouseScreen.y
        let velX = dx / CGFloat(max(dt, 0.008))
        let cues = engine.applyCursorMove(localPoint: CGPoint(x: localX, y: localY), velocityX: velX)
        for c in cues {
            soundSynth.play(c)
        }
    }

    private func pollStateFile() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: stateFilePath),
              let attrs = try? fm.attributesOfItem(atPath: stateFilePath),
              let mtime = attrs[.modificationDate] as? Date,
              let raw = try? String(contentsOfFile: stateFilePath, encoding: .utf8) else {
            return
        }
        if let command = stateFilePoller.consumeIfNew(mtime: mtime, content: raw) {
            _ = engine.applyExternalCommand(command)
        }
    }
}
