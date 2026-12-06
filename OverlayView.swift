import Foundation
import AppKit
import CoreGraphics

public final class OverlayView: NSView {
    private let engine: PhysicsEngine

    private struct RGB {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
    }

    // Cozy Scandinavian vintage holiday glass palette (distinct from flat primary neon)
    private let bulbPalette: [RGB] = [
        RGB(r: 1.00, g: 0.79, b: 0.39), // Warm Amber Gold (#FFCA64)
        RGB(r: 1.00, g: 0.36, b: 0.42), // Soft Rose-Crimson (#FF5C6C)
        RGB(r: 0.30, g: 0.88, b: 0.66), // Pine-Mint Emerald (#4CE0A8)
        RGB(r: 0.49, g: 0.83, b: 1.00), // Frosted Glacier Cyan (#7CD4FF)
        RGB(r: 1.00, g: 0.94, b: 0.76), // Champagne Cream (#FFF0C2)
    ]

    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { false }

    public init(engine: PhysicsEngine) {
        self.engine = engine
        super.init(frame: .zero)
        wantsLayer = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        drawScene(in: ctx, size: bounds.size, includeDarkPreviewBackdrop: false, clearBackground: true)
    }

    public func drawSceneInContext(_ ctx: CGContext, size: CGSize) {
        drawScene(in: ctx, size: size, includeDarkPreviewBackdrop: false, clearBackground: false)
    }

    public func renderToImage(size: CGSize, includeDarkPreviewBackdrop: Bool = true) -> NSImage {
        let scale: CGFloat = 2.0
        let pixelW = max(1, Int(size.width * scale))
        let pixelH = max(1, Int(size.height * scale))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: pixelW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: size)
        }

        // Flip to match NSView isFlipped == true (origin top-left)
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: scale, y: -scale)

        drawScene(in: ctx, size: size, includeDarkPreviewBackdrop: includeDarkPreviewBackdrop)

        if let cgImage = ctx.makeImage() {
            return NSImage(cgImage: cgImage, size: size)
        }
        return NSImage(size: size)
    }

    // MARK: - Scene Drawing

    private func drawScene(in ctx: CGContext, size: CGSize, includeDarkPreviewBackdrop: Bool, clearBackground: Bool = true) {
        ctx.saveGState()
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        if includeDarkPreviewBackdrop {
            // Antigravity dark workbench backdrop for QA snapshot clarity
            ctx.setFillColor(CGColor(srgbRed: 0.059, green: 0.067, blue: 0.082, alpha: 1.0))
            ctx.fill(CGRect(origin: .zero, size: size))
            // Subtle simulated window top edge hairline right at cordBaseY
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.09))
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: 0, y: engine.cordBaseY))
            ctx.addLine(to: CGPoint(x: size.width, y: engine.cordBaseY))
            ctx.strokePath()
        } else if clearBackground {
            ctx.clear(CGRect(origin: .zero, size: size))
        }

        drawCord(in: ctx)
        for bulb in engine.bulbs {
            drawBulb(bulb, in: ctx)
        }
        drawElf(engine.elf, in: ctx)
        drawSparks(in: ctx)

        ctx.restoreGState()
    }

    private func drawCord(in ctx: CGContext) {
        let startX: CGFloat = 16
        let endX = max(startX + 40, engine.width - 16)
        let steps = max(48, Int((endX - startX) / 8))

        let path = CGMutablePath()
        for s in 0...steps {
            let t = CGFloat(s) / CGFloat(steps)
            let x = startX + (endX - startX) * t
            let y = engine.cordY(at: x)
            if s == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }

        // Subtle soft shadow under cord
        ctx.saveGState()
        ctx.translateBy(x: 0, y: 1.5)
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45))
        ctx.setLineWidth(3.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()

        // Main dark braided copper-bronze cord
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(srgbRed: 0.23, green: 0.20, blue: 0.18, alpha: 0.96))
        ctx.setLineWidth(2.1)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()

        // Fine warm metallic twist highlight
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(srgbRed: 0.62, green: 0.48, blue: 0.34, alpha: 0.42))
        ctx.setLineWidth(0.85)
        ctx.setLineDash(phase: 0, lengths: [3.0, 4.0])
        ctx.strokePath()
        ctx.restoreGState()

        // Tiny brass mounting pins at each swoop anchor
        let swoops = engine.width >= 1320 ? 4 : 3
        for k in 0...swoops {
            let x = startX + (endX - startX) * (CGFloat(k) / CGFloat(swoops))
            let y = engine.cordY(at: x)
            ctx.setFillColor(CGColor(srgbRed: 0.72, green: 0.56, blue: 0.31, alpha: 0.92))
            ctx.fillEllipse(in: CGRect(x: x - 2.3, y: y - 2.3, width: 4.6, height: 4.6))
            ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.90, blue: 0.68, alpha: 0.85))
            ctx.fillEllipse(in: CGRect(x: x - 1.0, y: y - 1.3, width: 1.8, height: 1.8))
        }
    }

    private func bulbColor(for bulb: BulbState) -> RGB {
        if bulb.isFaulty {
            return RGB(r: 1.00, g: 0.17, b: 0.22) // Urgent sputtering crimson
        }
        let base = bulbPalette[bulb.colorIndex % bulbPalette.count]
        if bulb.passGlow > 0.01 {
            let target = bulb.index % 2 == 0
                ? RGB(r: 0.28, g: 0.93, b: 0.65) // Celebration emerald
                : RGB(r: 1.00, g: 0.84, b: 0.42) // Celebration champagne gold
            let k = CGFloat(min(1.0, bulb.passGlow))
            return RGB(
                r: base.r + (target.r - base.r) * k,
                g: base.g + (target.g - base.g) * k,
                b: base.b + (target.b - base.b) * k
            )
        }
        return base
    }

    private func drawBulb(_ bulb: BulbState, in ctx: CGContext) {
        let color = bulbColor(for: bulb)
        let glow = CGFloat(max(0.0, min(1.35, bulb.brightness)))
        let litMix = CGFloat(max(0.0, min(1.0, bulb.isFaulty ? max(0.3, bulb.brightness) : bulb.brightness)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        ctx.saveGState()
        ctx.translateBy(x: bulb.anchorX, y: bulb.anchorY)
        ctx.rotate(by: CGFloat(-bulb.angle))

        let bulbCenter = CGPoint(x: 0, y: 15.5)

        // 1. Soft wide volumetric bloom halo (only when lit or faulty)
        if glow > 0.02 {
            let outerRadius: CGFloat = bulb.isFaulty ? (26.0 + 8.0 * glow) : (28.0 + 6.0 * glow)
            let outerAlpha = min(0.42, 0.24 * glow)
            let outerColors = [
                CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: outerAlpha),
                CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: outerAlpha * 0.32),
                CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 0.0),
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: outerColors, locations: [0.0, 0.45, 1.0]) {
                ctx.drawRadialGradient(grad, startCenter: bulbCenter, startRadius: 1.0, endCenter: bulbCenter, endRadius: outerRadius, options: [])
            }

            // 2. Tight hot inner core glow
            let innerAlpha = min(0.68, 0.45 * glow)
            let innerColors = [
                CGColor(srgbRed: 1.0, green: 0.98, blue: 0.92, alpha: innerAlpha),
                CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: innerAlpha * 0.45),
                CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 0.0),
            ] as CFArray
            if let innerGrad = CGGradient(colorsSpace: colorSpace, colors: innerColors, locations: [0.0, 0.5, 1.0]) {
                ctx.drawRadialGradient(innerGrad, startCenter: bulbCenter, startRadius: 0.5, endCenter: bulbCenter, endRadius: 12.5, options: [])
            }
        }

        // 3. Tiny cord drop stem + ribbed warm-brass socket cap
        ctx.setFillColor(CGColor(srgbRed: 0.20, green: 0.18, blue: 0.17, alpha: 1.0))
        ctx.fill(CGRect(x: -1.4, y: -1.0, width: 2.8, height: 3.6))

        let capRect = CGRect(x: -3.2, y: 2.2, width: 6.4, height: 4.8)
        let capPath = CGPath(roundedRect: capRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
        ctx.addPath(capPath)
        ctx.setFillColor(CGColor(srgbRed: 0.64, green: 0.49, blue: 0.27, alpha: 1.0))
        ctx.fillPath()
        // Brass specular highlight & rib line
        ctx.setFillColor(CGColor(srgbRed: 0.90, green: 0.76, blue: 0.48, alpha: 0.75))
        ctx.fill(CGRect(x: -2.0, y: 2.8, width: 1.5, height: 3.6))
        ctx.setStrokeColor(CGColor(srgbRed: 0.34, green: 0.24, blue: 0.12, alpha: 0.7))
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: -3.0, y: 4.6))
        ctx.addLine(to: CGPoint(x: 3.0, y: 4.6))
        ctx.strokePath()

        // 4. Vintage teardrop Edison glass shell
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: -2.6, y: 6.8))
        glass.addCurve(to: CGPoint(x: -6.0, y: 16.0), control1: CGPoint(x: -3.2, y: 10.0), control2: CGPoint(x: -6.4, y: 12.4))
        glass.addCurve(to: CGPoint(x: 0.0, y: 23.2), control1: CGPoint(x: -5.6, y: 20.6), control2: CGPoint(x: -2.8, y: 23.2))
        glass.addCurve(to: CGPoint(x: 6.0, y: 16.0), control1: CGPoint(x: 2.8, y: 23.2), control2: CGPoint(x: 5.6, y: 20.6))
        glass.addCurve(to: CGPoint(x: 2.6, y: 6.8), control1: CGPoint(x: 6.4, y: 12.4), control2: CGPoint(x: 3.2, y: 10.0))
        glass.closeSubpath()

        ctx.saveGState()
        ctx.addPath(glass)
        ctx.clip()

        // Blend cleanly from cool dark smoked-glass (unlit) to luminous vintage tinted glass (lit)
        let darkR: CGFloat = 0.17, darkG: CGFloat = 0.19, darkB: CGFloat = 0.23
        let tintR = darkR + (color.r - darkR) * litMix
        let tintG = darkG + (color.g - darkG) * litMix
        let tintB = darkB + (color.b - darkB) * litMix
        let coreR = 0.26 + (min(1.0, color.r * 0.55 + 0.45) - 0.26) * litMix
        let coreG = 0.28 + (min(1.0, color.g * 0.55 + 0.45) - 0.28) * litMix
        let coreB = 0.33 + (min(1.0, color.b * 0.55 + 0.45) - 0.33) * litMix

        let glassFillAlpha = 0.72 + 0.22 * litMix
        let shellColors = [
            CGColor(srgbRed: coreR, green: coreG, blue: coreB, alpha: glassFillAlpha),
            CGColor(srgbRed: tintR, green: tintG, blue: tintB, alpha: glassFillAlpha * 0.90),
            CGColor(srgbRed: tintR * 0.65, green: tintG * 0.65, blue: tintB * 0.65, alpha: glassFillAlpha * 0.88),
        ] as CFArray
        if let shellGrad = CGGradient(colorsSpace: colorSpace, colors: shellColors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawRadialGradient(shellGrad, startCenter: CGPoint(x: 0, y: 14.5), startRadius: 0.5, endCenter: CGPoint(x: 0, y: 15.8), endRadius: 8.5, options: [.drawsAfterEndLocation])
        }

        // Hairpin inner filament: muted tungsten wire when unlit -> white-hot glowing filament when lit
        let filR = 0.62 + 0.38 * litMix
        let filG = 0.58 + 0.41 * litMix
        let filB = 0.52 + 0.41 * litMix
        let filamentAlpha = 0.38 + 0.62 * litMix
        ctx.setStrokeColor(CGColor(srgbRed: filR, green: filG, blue: filB, alpha: filamentAlpha))
        ctx.setLineWidth(0.95 + 0.2 * litMix)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: -1.4, y: 7.4))
        ctx.addLine(to: CGPoint(x: -1.9, y: 15.6))
        ctx.addQuadCurve(to: CGPoint(x: 1.9, y: 15.6), control: CGPoint(x: 0.0, y: 18.6))
        ctx.addLine(to: CGPoint(x: 1.4, y: 7.4))
        ctx.strokePath()

        // Crisp curved glass specular highlight on left shoulder (always visible so unlit bulbs look like real glass)
        ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.34 + 0.24 * litMix))
        ctx.setLineWidth(1.1)
        ctx.move(to: CGPoint(x: -3.5, y: 11.4))
        ctx.addQuadCurve(to: CGPoint(x: -3.2, y: 18.2), control: CGPoint(x: -4.7, y: 15.0))
        ctx.strokePath()
        ctx.restoreGState()

        // Delicate outer glass rim stroke
        ctx.addPath(glass)
        ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.22 + 0.08 * litMix))
        ctx.setLineWidth(0.75)
        ctx.strokePath()

        ctx.restoreGState()
    }

    // MARK: - Nimble Emerald Workshop Elf

    private func drawElf(_ elf: ElfState, in ctx: CGContext) {
        ctx.saveGState()
        let baseY = elf.y - elf.hopOffsetY
        ctx.translateBy(x: elf.x, y: baseY)

        if !elf.facingRight {
            ctx.scaleBy(x: -1, y: 1)
        }

        let isSitting = elf.pose == .sitting
        let isRunning = elf.pose == .walking || elf.pose == .sprinting
        let isCelebrating = elf.pose == .celebrating

        // Gentle lean when walking/sprinting or crouching during bonk
        var torsoTilt: CGFloat = 0
        var crouchY: CGFloat = 0
        switch elf.pose {
        case .sitting:
            torsoTilt = CGFloat(sin(engine.time * 2.0)) * 0.04
            crouchY = 3.0
        case .walking:
            torsoTilt = 0.09
            crouchY = abs(CGFloat(sin(elf.walkPhase))) * -1.8
        case .sprinting:
            torsoTilt = 0.20
            crouchY = abs(CGFloat(sin(elf.walkPhase))) * -2.6
        case .bonking(_, let progress):
            torsoTilt = progress < 0.45 ? -0.14 : 0.26
            crouchY = 2.5
        case .tinkering:
            torsoTilt = 0.16
            crouchY = 2.0
        case .celebrating:
            torsoTilt = CGFloat(sin(elf.walkPhase * 0.8)) * 0.10
            crouchY = -1.0
        }

        // Subtle warm elf ground shadow on wire when near cord
        if elf.hopOffsetY < 12 {
            let shadowAlpha = max(0, 0.35 * (1.0 - elf.hopOffsetY / 14.0))
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: shadowAlpha))
            ctx.fillEllipse(in: CGRect(x: -8, y: elf.hopOffsetY - 1.5, width: 16, height: 3.5))
        }

        // Legs + Striped Stockings + Curled Pointed Elf Boots
        drawElfLegs(elf: elf, isSitting: isSitting, isRunning: isRunning, isCelebrating: isCelebrating, in: ctx)

        ctx.saveGState()
        ctx.translateBy(x: 0, y: -9.5 + crouchY)
        ctx.rotate(by: torsoTilt)

        // Back arm (balance arm or raised celebration arm)
        drawElfBackArm(elf: elf, in: ctx)

        // Forest-Emerald Tunic (slim triangular flared elf coat with jagged hem)
        let tunic = CGMutablePath()
        tunic.move(to: CGPoint(x: -5.5, y: -11.5))
        tunic.addLine(to: CGPoint(x: 5.5, y: -11.5))
        tunic.addLine(to: CGPoint(x: 8.2, y: 1.5))
        tunic.addLine(to: CGPoint(x: 4.0, y: -0.5))
        tunic.addLine(to: CGPoint(x: 0.0, y: 2.2))
        tunic.addLine(to: CGPoint(x: -4.0, y: -0.5))
        tunic.addLine(to: CGPoint(x: -8.2, y: 1.5))
        tunic.closeSubpath()
        ctx.addPath(tunic)
        ctx.setFillColor(CGColor(srgbRed: 0.09, green: 0.56, blue: 0.37, alpha: 1.0)) // Forest Emerald
        ctx.fillPath()
        ctx.addPath(tunic)
        ctx.setStrokeColor(CGColor(srgbRed: 0.05, green: 0.34, blue: 0.22, alpha: 0.8))
        ctx.setLineWidth(0.8)
        ctx.strokePath()

        // Dark leather belt + warm brass buckle
        ctx.setFillColor(CGColor(srgbRed: 0.14, green: 0.11, blue: 0.10, alpha: 1.0))
        ctx.fill(CGRect(x: -6.6, y: -4.2, width: 13.2, height: 2.8))
        ctx.setStrokeColor(CGColor(srgbRed: 0.96, green: 0.78, blue: 0.32, alpha: 1.0))
        ctx.setLineWidth(1.2)
        ctx.stroke(CGRect(x: -1.8, y: -4.4, width: 3.8, height: 3.2))

        // Mint-cream pointy elf collar
        let collar = CGMutablePath()
        collar.move(to: CGPoint(x: -6.2, y: -11.5))
        collar.addLine(to: CGPoint(x: -3.2, y: -7.8))
        collar.addLine(to: CGPoint(x: 0.0, y: -10.0))
        collar.addLine(to: CGPoint(x: 3.4, y: -7.8))
        collar.addLine(to: CGPoint(x: 6.2, y: -11.5))
        collar.closeSubpath()
        ctx.addPath(collar)
        ctx.setFillColor(CGColor(srgbRed: 0.87, green: 0.97, blue: 0.91, alpha: 1.0))
        ctx.fillPath()

        // Head, Pointed Ears, Expressive Face & Floppy Jingle Hat
        drawElfHeadAndHat(elf: elf, in: ctx)

        // Front arm + Candy-Cane Wrench
        drawElfFrontArmAndWrench(elf: elf, in: ctx)

        ctx.restoreGState()
        ctx.restoreGState()
    }

    private func drawElfLegs(elf: ElfState, isSitting: Bool, isRunning: Bool, isCelebrating: Bool, in ctx: CGContext) {
        if isSitting {
            // Dangling striped legs kicking gently beneath the wire
            let kickL = CGFloat(sin(elf.walkPhase)) * 0.22
            let kickR = CGFloat(sin(elf.walkPhase + 1.6)) * 0.22
            drawSingleLeg(origin: CGPoint(x: -3.2, y: -5.5), angle: kickL - 0.12, length: 9.5, in: ctx)
            drawSingleLeg(origin: CGPoint(x: 3.2, y: -5.5), angle: kickR + 0.16, length: 9.5, in: ctx)
        } else if isRunning {
            let stride: CGFloat = elf.pose == .sprinting ? 0.55 : 0.36
            let a1 = CGFloat(sin(elf.walkPhase)) * stride
            let a2 = CGFloat(sin(elf.walkPhase + Double.pi)) * stride
            drawSingleLeg(origin: CGPoint(x: -2.2, y: -9.5), angle: a1, length: 9.2, in: ctx)
            drawSingleLeg(origin: CGPoint(x: 2.2, y: -9.5), angle: a2, length: 9.2, in: ctx)
        } else if isCelebrating {
            drawSingleLeg(origin: CGPoint(x: -3.2, y: -9.5), angle: -0.35, length: 8.8, in: ctx)
            drawSingleLeg(origin: CGPoint(x: 3.2, y: -9.5), angle: 0.35, length: 8.8, in: ctx)
        } else {
            // Planted athletic stance for bonking / tinkering
            drawSingleLeg(origin: CGPoint(x: -3.5, y: -8.5), angle: -0.22, length: 8.5, in: ctx)
            drawSingleLeg(origin: CGPoint(x: 3.5, y: -8.5), angle: 0.20, length: 8.5, in: ctx)
        }
    }

    private func drawSingleLeg(origin: CGPoint, angle: CGFloat, length: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.rotate(by: angle)

        // Cream stocking base + festive crimson stripes
        let legRect = CGRect(x: -2.0, y: 0, width: 4.0, height: length)
        ctx.setFillColor(CGColor(srgbRed: 0.98, green: 0.95, blue: 0.90, alpha: 1.0))
        ctx.fill(legRect)
        ctx.setFillColor(CGColor(srgbRed: 0.85, green: 0.22, blue: 0.28, alpha: 1.0))
        ctx.fill(CGRect(x: -2.0, y: 1.6, width: 4.0, height: 1.8))
        ctx.fill(CGRect(x: -2.0, y: 5.0, width: 4.0, height: 1.8))

        // Curled pointed dark-emerald elf boot
        let boot = CGMutablePath()
        boot.move(to: CGPoint(x: -2.4, y: length - 1.5))
        boot.addLine(to: CGPoint(x: 2.6, y: length - 1.5))
        boot.addQuadCurve(to: CGPoint(x: 6.2, y: length - 0.6), control: CGPoint(x: 5.2, y: length + 1.4))
        boot.addQuadCurve(to: CGPoint(x: 4.2, y: length + 1.6), control: CGPoint(x: 5.6, y: length + 1.6))
        boot.addLine(to: CGPoint(x: -2.6, y: length + 1.4))
        boot.closeSubpath()
        ctx.addPath(boot)
        ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.34, blue: 0.23, alpha: 1.0))
        ctx.fillPath()

        ctx.restoreGState()
    }

    private func drawElfBackArm(elf: ElfState, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: -4.8, y: -9.8)
        let armAngle: CGFloat
        switch elf.pose {
        case .sitting: armAngle = -0.35
        case .walking, .sprinting: armAngle = -0.35 + CGFloat(sin(elf.walkPhase)) * 0.22
        case .bonking(_, let p): armAngle = -0.7 - CGFloat(sin(p * Double.pi)) * 0.4
        case .tinkering: armAngle = 0.3
        case .celebrating: armAngle = -2.05
        }
        ctx.rotate(by: armAngle)
        ctx.setStrokeColor(CGColor(srgbRed: 0.08, green: 0.49, blue: 0.32, alpha: 1.0))
        ctx.setLineWidth(3.0)
        ctx.setLineCap(.round)
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: -7.5, y: 2.5))
        ctx.strokePath()
        // Tiny warm mitten
        ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.80, blue: 0.66, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: -9.5, y: 0.8, width: 3.6, height: 3.6))
        ctx.restoreGState()
    }

    private func drawElfHeadAndHat(elf: ElfState, in ctx: CGContext) {
        let headCenter = CGPoint(x: 0.3, y: -17.0)

        // Pointed elf ears peeking out on both sides
        let leftEar = CGMutablePath()
        leftEar.move(to: CGPoint(x: headCenter.x - 5.2, y: headCenter.y - 1.0))
        leftEar.addLine(to: CGPoint(x: headCenter.x - 10.2, y: headCenter.y - 3.6))
        leftEar.addLine(to: CGPoint(x: headCenter.x - 5.0, y: headCenter.y + 2.2))
        leftEar.closeSubpath()
        ctx.addPath(leftEar)
        ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.80, blue: 0.67, alpha: 1.0))
        ctx.fillPath()

        let rightEar = CGMutablePath()
        rightEar.move(to: CGPoint(x: headCenter.x + 5.2, y: headCenter.y - 1.0))
        rightEar.addLine(to: CGPoint(x: headCenter.x + 9.4, y: headCenter.y - 3.4))
        rightEar.addLine(to: CGPoint(x: headCenter.x + 4.8, y: headCenter.y + 2.0))
        rightEar.closeSubpath()
        ctx.addPath(rightEar)
        ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.80, blue: 0.67, alpha: 1.0))
        ctx.fillPath()

        // Warm rosy face
        ctx.setFillColor(CGColor(srgbRed: 0.99, green: 0.83, blue: 0.71, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: headCenter.x - 6.6, y: headCenter.y - 6.2, width: 13.2, height: 12.4))

        // Soft peach-pink cheek blush
        ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.50, blue: 0.53, alpha: 0.45))
        ctx.fillEllipse(in: CGRect(x: headCenter.x - 4.8, y: headCenter.y + 0.6, width: 3.0, height: 2.0))
        ctx.fillEllipse(in: CGRect(x: headCenter.x + 2.6, y: headCenter.y + 0.6, width: 3.0, height: 2.0))

        // Expressive eyes
        if elf.isBlinking {
            ctx.setStrokeColor(CGColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1.0))
            ctx.setLineWidth(1.2)
            ctx.move(to: CGPoint(x: headCenter.x - 3.0, y: headCenter.y - 0.8))
            ctx.addLine(to: CGPoint(x: headCenter.x - 0.8, y: headCenter.y - 0.8))
            ctx.move(to: CGPoint(x: headCenter.x + 1.8, y: headCenter.y - 0.8))
            ctx.addLine(to: CGPoint(x: headCenter.x + 4.0, y: headCenter.y - 0.8))
            ctx.strokePath()
        } else {
            ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.13, blue: 0.18, alpha: 1.0))
            ctx.fillEllipse(in: CGRect(x: headCenter.x - 2.9, y: headCenter.y - 2.1, width: 2.3, height: 2.5))
            ctx.fillEllipse(in: CGRect(x: headCenter.x + 2.0, y: headCenter.y - 2.1, width: 2.3, height: 2.5))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95))
            ctx.fillEllipse(in: CGRect(x: headCenter.x - 2.3, y: headCenter.y - 1.8, width: 0.9, height: 0.9))
            ctx.fillEllipse(in: CGRect(x: headCenter.x + 2.6, y: headCenter.y - 1.8, width: 0.9, height: 0.9))
        }

        // Cute smile (or determined little 'o' mouth during bonking)
        ctx.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.22, blue: 0.20, alpha: 0.9))
        ctx.setLineWidth(1.0)
        if case .bonking = elf.pose {
            ctx.strokeEllipse(in: CGRect(x: headCenter.x + 0.2, y: headCenter.y + 1.9, width: 2.0, height: 2.0))
        } else {
            ctx.move(to: CGPoint(x: headCenter.x - 1.2, y: headCenter.y + 2.4))
            ctx.addQuadCurve(to: CGPoint(x: headCenter.x + 2.8, y: headCenter.y + 2.2), control: CGPoint(x: headCenter.x + 0.8, y: headCenter.y + 4.2))
            ctx.strokePath()
        }

        // Long floppy forest-emerald Elf Hat with swaying brass jingle-bell tip
        let sway = CGFloat(sin(engine.time * 3.8 + elf.walkPhase * 0.5)) * 2.4
        let tipX = headCenter.x - 13.5 + sway
        let tipY = headCenter.y - 11.2 + abs(sway) * 0.5

        let hat = CGMutablePath()
        hat.move(to: CGPoint(x: headCenter.x - 7.4, y: headCenter.y - 3.6))
        hat.addQuadCurve(to: CGPoint(x: tipX, y: tipY), control: CGPoint(x: headCenter.x - 4.0, y: headCenter.y - 17.5))
        hat.addQuadCurve(to: CGPoint(x: headCenter.x + 7.2, y: headCenter.y - 4.0), control: CGPoint(x: headCenter.x + 3.0, y: headCenter.y - 15.0))
        hat.closeSubpath()
        ctx.addPath(hat)
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.52, blue: 0.35, alpha: 1.0))
        ctx.fillPath()

        // Subtle crimson hat stripe band
        ctx.setStrokeColor(CGColor(srgbRed: 0.88, green: 0.25, blue: 0.30, alpha: 0.95))
        ctx.setLineWidth(1.8)
        ctx.move(to: CGPoint(x: headCenter.x - 6.8, y: headCenter.y - 5.2))
        ctx.addQuadCurve(to: CGPoint(x: headCenter.x + 6.6, y: headCenter.y - 5.4), control: CGPoint(x: headCenter.x, y: headCenter.y - 7.0))
        ctx.strokePath()

        // Fluffy cream-mint hat brim
        let brim = CGPath(roundedRect: CGRect(x: headCenter.x - 7.6, y: headCenter.y - 5.2, width: 15.2, height: 3.4), cornerWidth: 1.7, cornerHeight: 1.7, transform: nil)
        ctx.addPath(brim)
        ctx.setFillColor(CGColor(srgbRed: 0.92, green: 0.98, blue: 0.94, alpha: 1.0))
        ctx.fillPath()

        // Tiny gleaming gold jingle bell at the floppy hat tip
        ctx.setFillColor(CGColor(srgbRed: 0.98, green: 0.80, blue: 0.28, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: tipX - 2.6, y: tipY - 2.4, width: 5.2, height: 5.2))
        ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.96, blue: 0.78, alpha: 0.9))
        ctx.fillEllipse(in: CGRect(x: tipX - 1.3, y: tipY - 1.5, width: 1.8, height: 1.8))
    }

    private func drawElfFrontArmAndWrench(elf: ElfState, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: 4.5, y: -9.8)

        let armAngle: CGFloat
        var showMotionArc = false
        switch elf.pose {
        case .sitting:
            armAngle = 0.65
        case .walking, .sprinting:
            armAngle = -0.15 - CGFloat(sin(elf.walkPhase)) * 0.24
        case .bonking(_, let progress):
            // Dramatic overhead wind-up -> crisp steep downward strike onto the bulb at progress == 0.55 -> rebound
            if progress < 0.38 {
                let u = progress / 0.38
                armAngle = CGFloat(-0.35 - 1.35 * u)
            } else if progress < 0.58 {
                let u = (progress - 0.38) / 0.20
                armAngle = CGFloat(-1.70 + 2.65 * u)
                showMotionArc = u > 0.25 && u < 0.98
            } else {
                let u = (progress - 0.58) / 0.42
                armAngle = CGFloat(0.95 - 1.10 * u)
            }
        case .tinkering:
            armAngle = CGFloat(0.15 + sin(elf.walkPhase * 2.0) * 0.42)
        case .celebrating:
            armAngle = -0.88 + CGFloat(sin(elf.walkPhase * 1.4)) * 0.16
        }

        // Optional cartoon motion swoosh during downward wrench strike
        if showMotionArc {
            ctx.saveGState()
            ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.92, blue: 0.58, alpha: 0.78))
            ctx.setLineWidth(2.2)
            ctx.setLineCap(.round)
            ctx.addArc(center: .zero, radius: 16.0, startAngle: -1.35, endAngle: 0.85, clockwise: false)
            ctx.strokePath()
            ctx.restoreGState()
        }

        ctx.rotate(by: armAngle)

        // Emerald sleeve
        ctx.setStrokeColor(CGColor(srgbRed: 0.11, green: 0.62, blue: 0.41, alpha: 1.0))
        ctx.setLineWidth(3.1)
        ctx.setLineCap(.round)
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: 7.5, y: 1.2))
        ctx.strokePath()

        // Hand
        ctx.setFillColor(CGColor(srgbRed: 0.99, green: 0.83, blue: 0.71, alpha: 1.0))
        ctx.fillEllipse(in: CGRect(x: 6.2, y: -0.6, width: 3.6, height: 3.6))

        // Candy-cane striped mini wrench (held prominently during bonking, tinkering, celebrating, sprinting)
        if elf.pose != .sitting {
            ctx.saveGState()
            ctx.translateBy(x: 8.2, y: 1.0)
            let wrenchTilt: CGFloat
            if case .bonking = elf.pose {
                wrenchTilt = 0.20
            } else {
                wrenchTilt = -0.35
            }
            ctx.rotate(by: wrenchTilt)

            // Wrench shaft (white base + diagonal crimson candy-cane stripes)
            let shaftRect = CGRect(x: -1.5, y: -1.6, width: 12.5, height: 3.2)
            let shaftPath = CGPath(roundedRect: shaftRect, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)
            ctx.saveGState()
            ctx.addPath(shaftPath)
            ctx.clip()
            ctx.setFillColor(CGColor(srgbRed: 0.99, green: 0.97, blue: 0.95, alpha: 1.0))
            ctx.fill(shaftRect)
            ctx.setStrokeColor(CGColor(srgbRed: 0.90, green: 0.20, blue: 0.26, alpha: 1.0))
            ctx.setLineWidth(1.8)
            for sx in stride(from: -1.0, through: 11.0, by: 3.6) {
                ctx.move(to: CGPoint(x: sx, y: -2.5))
                ctx.addLine(to: CGPoint(x: sx + 2.2, y: 2.5))
            }
            ctx.strokePath()
            ctx.restoreGState()

            // Gleaming brass open-end wrench jaw
            let jaw = CGMutablePath()
            jaw.move(to: CGPoint(x: 9.8, y: -3.2))
            jaw.addLine(to: CGPoint(x: 14.6, y: -3.6))
            jaw.addLine(to: CGPoint(x: 15.2, y: -1.5))
            jaw.addLine(to: CGPoint(x: 12.2, y: -1.2))
            jaw.addLine(to: CGPoint(x: 12.2, y: 1.2))
            jaw.addLine(to: CGPoint(x: 15.2, y: 1.5))
            jaw.addLine(to: CGPoint(x: 14.6, y: 3.6))
            jaw.addLine(to: CGPoint(x: 9.8, y: 3.2))
            jaw.closeSubpath()
            ctx.addPath(jaw)
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.78, blue: 0.34, alpha: 1.0))
            ctx.fillPath()
            ctx.addPath(jaw)
            ctx.setStrokeColor(CGColor(srgbRed: 0.56, green: 0.39, blue: 0.14, alpha: 0.85))
            ctx.setLineWidth(0.7)
            ctx.strokePath()

            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    // MARK: - Sparks & Glitter

    private func drawSparks(in ctx: CGContext) {
        for sp in engine.sparks {
            let alpha = CGFloat(max(0, min(1, sp.life / max(0.01, sp.maxLife))))
            switch sp.kind {
            case .electric:
                ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.82, blue: 0.25, alpha: alpha))
                ctx.setLineWidth(1.5)
                ctx.move(to: CGPoint(x: sp.x, y: sp.y))
                ctx.addLine(to: CGPoint(x: sp.x - sp.vx * 0.032, y: sp.y - sp.vy * 0.032))
                ctx.strokePath()
                ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.97, blue: 0.86, alpha: alpha))
                ctx.fillEllipse(in: CGRect(x: sp.x - 1.3, y: sp.y - 1.3, width: 2.6, height: 2.6))

            case .bonkStar:
                drawFourPointStar(
                    center: CGPoint(x: sp.x, y: sp.y),
                    radius: 4.8 * (0.5 + 0.5 * alpha),
                    color: CGColor(srgbRed: 1.0, green: 0.90, blue: 0.42, alpha: alpha),
                    in: ctx
                )

            case .passGlitter:
                let isEmerald = Int(abs(sp.vx)) % 2 == 0
                let col = isEmerald
                    ? CGColor(srgbRed: 0.35, green: 0.95, blue: 0.70, alpha: alpha * 0.9)
                    : CGColor(srgbRed: 1.0, green: 0.91, blue: 0.55, alpha: alpha * 0.9)
                drawFourPointStar(
                    center: CGPoint(x: sp.x, y: sp.y),
                    radius: 3.4 * (0.4 + 0.6 * alpha),
                    color: col,
                    in: ctx
                )
            }
        }
    }

    private func drawFourPointStar(center: CGPoint, radius: CGFloat, color: CGColor, in ctx: CGContext) {
        let inner = radius * 0.32
        let star = CGMutablePath()
        star.move(to: CGPoint(x: center.x, y: center.y - radius))
        star.addLine(to: CGPoint(x: center.x + inner, y: center.y - inner))
        star.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        star.addLine(to: CGPoint(x: center.x + inner, y: center.y + inner))
        star.addLine(to: CGPoint(x: center.x, y: center.y + radius))
        star.addLine(to: CGPoint(x: center.x - inner, y: center.y + inner))
        star.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        star.addLine(to: CGPoint(x: center.x - inner, y: center.y - inner))
        star.closeSubpath()
        ctx.addPath(star)
        ctx.setFillColor(color)
        ctx.fillPath()
    }
}
