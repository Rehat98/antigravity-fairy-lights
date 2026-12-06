import Foundation
import AppKit
import CoreGraphics

public enum TrackingMode: String {
    case trackAntigravity
    case pinScreenTop
}

public struct OverlayPlacement: Equatable {
    public let frame: NSRect
    public let cordBaseY: CGFloat
    public let isVisible: Bool
    public let windowOriginX: CGFloat

    public init(frame: NSRect, cordBaseY: CGFloat, isVisible: Bool, windowOriginX: CGFloat) {
        self.frame = frame
        self.cordBaseY = cordBaseY
        self.isVisible = isVisible
        self.windowOriginX = windowOriginX
    }
}

public struct TrackedWindowInfo {
    public let ownerName: String
    public let ownerPID: pid_t
    public let boundsTopLeft: CGRect
    public let layer: Int
    public let alpha: Double

    public init(ownerName: String, ownerPID: pid_t, boundsTopLeft: CGRect, layer: Int, alpha: Double) {
        self.ownerName = ownerName
        self.ownerPID = ownerPID
        self.boundsTopLeft = boundsTopLeft
        self.layer = layer
        self.alpha = alpha
    }
}

public final class WindowTracker {
    private static let panelHeight: CGFloat = 156.0
    private static let defaultHeadroom: CGFloat = 56.0
    private static let leftTrafficLightClearance: CGFloat = 78.0
    private static let rightEdgeMargin: CGFloat = 16.0

    private static let ignoredOcclusionOwners: Set<String> = [
        "Window Server",
        "Control Center",
        "SystemUIServer",
        "Screenshot",
        "screencaptureui",
        "Notification Center",
        "Dock",
        "Antigravity Fairy Lights",
        "AntigravitySantaOverlay",
    ]

    public init() {}

    public static func computePlacement(
        mode: TrackingMode,
        windows: [TrackedWindowInfo],
        ownPID: pid_t,
        screens: [NSRect],
        visibleScreenFrames: [NSRect]
    ) -> OverlayPlacement {
        let primaryScreen = screens.first ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let primaryVisible = visibleScreenFrames.first ?? NSRect(x: 0, y: 0, width: primaryScreen.width, height: primaryScreen.height - 32)

        if mode == .pinScreenTop {
            let panelTop = primaryVisible.maxY
            let frame = NSRect(
                x: primaryVisible.minX,
                y: panelTop - panelHeight,
                width: primaryVisible.width,
                height: panelHeight
            )
            return OverlayPlacement(frame: frame, cordBaseY: defaultHeadroom, isVisible: true, windowOriginX: frame.origin.x)
        }

        // Find the top-most normal-layer Antigravity window
        guard let agIndex = windows.firstIndex(where: { win in
            let nameLower = win.ownerName.lowercased()
            let matchesName = nameLower == "antigravity" || nameLower.contains("antigravity")
            return matchesName && win.ownerPID != ownPID && win.layer == 0 && win.alpha > 0.05 && win.boundsTopLeft.width >= 300 && win.boundsTopLeft.height >= 200
        }) else {
            return OverlayPlacement(frame: .zero, cordBaseY: defaultHeadroom, isVisible: false, windowOriginX: 0)
        }

        let ag = windows[agIndex]
        let topRimStrip = CGRect(
            x: ag.boundsTopLeft.minX + leftTrafficLightClearance,
            y: ag.boundsTopLeft.minY,
            width: max(1, ag.boundsTopLeft.width - leftTrafficLightClearance - rightEdgeMargin),
            height: 44.0
        )

        // Check higher z-order windows (indices before agIndex) for occlusion of the top rim
        var coveredXIntervals: [(CGFloat, CGFloat)] = []
        for idx in 0..<agIndex {
            let other = windows[idx]
            if other.ownerPID == ownPID || other.ownerPID == ag.ownerPID { continue }
            if other.layer != 0 || other.alpha < 0.2 { continue }
            if ignoredOcclusionOwners.contains(other.ownerName) { continue }
            let inter = other.boundsTopLeft.intersection(topRimStrip)
            if !inter.isNull && inter.width > 4 && inter.height >= 18 {
                coveredXIntervals.append((inter.minX, inter.maxX))
            }
        }
        if coveredFraction(intervals: coveredXIntervals, totalSpan: topRimStrip.width) > 0.50 {
            return OverlayPlacement(frame: .zero, cordBaseY: defaultHeadroom, isVisible: false, windowOriginX: ag.boundsTopLeft.minX)
        }

        // Convert Quartz top-left coordinates to AppKit bottom-left coordinates
        let primaryHeight = primaryScreen.height
        let appKitWinTop = primaryHeight - ag.boundsTopLeft.minY
        let appKitWinCenterX = ag.boundsTopLeft.midX
        let appKitWinCenterY = primaryHeight - ag.boundsTopLeft.midY

        // Pick the display containing the Antigravity window
        var matchedVisible = primaryVisible
        for (i, s) in screens.enumerated() where i < visibleScreenFrames.count {
            if s.contains(NSPoint(x: appKitWinCenterX, y: appKitWinCenterY)) {
                matchedVisible = visibleScreenFrames[i]
                break
            }
        }

        let desiredTop = appKitWinTop + defaultHeadroom
        let clampedTop = min(desiredTop, matchedVisible.maxY)

        // Keep full 56pt internal headroom above cord peaks even when clamped at the menu bar
        let cordBaseY: CGFloat = defaultHeadroom

        let overlayX = ag.boundsTopLeft.minX + leftTrafficLightClearance
        let overlayWidth = max(240, ag.boundsTopLeft.width - leftTrafficLightClearance - rightEdgeMargin)
        let frame = NSRect(
            x: overlayX,
            y: clampedTop - panelHeight,
            width: overlayWidth,
            height: panelHeight
        )
        return OverlayPlacement(frame: frame, cordBaseY: cordBaseY, isVisible: true, windowOriginX: ag.boundsTopLeft.minX)
    }

    public func currentPlacement(mode: TrackingMode) -> OverlayPlacement {
        let screens = NSScreen.screens.map { $0.frame }
        let visibleFrames = NSScreen.screens.map { $0.visibleFrame }
        let ownPID = ProcessInfo.processInfo.processIdentifier

        var tracked: [TrackedWindowInfo] = []
        if let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            tracked.reserveCapacity(rawList.count)
            for item in rawList {
                guard let ownerName = item[kCGWindowOwnerName as String] as? String,
                      let ownerPID = item[kCGWindowOwnerPID as String] as? pid_t,
                      let layer = item[kCGWindowLayer as String] as? Int,
                      let boundsDict = item[kCGWindowBounds as String] as? [String: Any],
                      let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                    continue
                }
                let alpha = (item[kCGWindowAlpha as String] as? Double) ?? 1.0
                tracked.append(TrackedWindowInfo(
                    ownerName: ownerName,
                    ownerPID: ownerPID,
                    boundsTopLeft: bounds,
                    layer: layer,
                    alpha: alpha
                ))
            }
        }

        return WindowTracker.computePlacement(
            mode: mode,
            windows: tracked,
            ownPID: ownPID,
            screens: screens,
            visibleScreenFrames: visibleFrames
        )
    }

    private static func coveredFraction(intervals: [(CGFloat, CGFloat)], totalSpan: CGFloat) -> CGFloat {
        guard !intervals.isEmpty, totalSpan > 0 else { return 0 }
        let sorted = intervals.sorted { $0.0 < $1.0 }
        var mergedStart = sorted[0].0
        var mergedEnd = sorted[0].1
        var covered: CGFloat = 0
        for iv in sorted.dropFirst() {
            if iv.0 <= mergedEnd {
                mergedEnd = max(mergedEnd, iv.1)
            } else {
                covered += max(0, mergedEnd - mergedStart)
                mergedStart = iv.0
                mergedEnd = iv.1
            }
        }
        covered += max(0, mergedEnd - mergedStart)
        return covered / totalSpan
    }
}

public struct StateFilePoller {
    private var lastConsumedMtime: Date?
    private var lastConsumedText: String?

    public init() {}

    public mutating func consumeIfNew(mtime: Date, content: String) -> String? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            // Do not cache mtime on an empty/truncated read; retry on next poll
            return nil
        }
        if let prevMtime = lastConsumedMtime, mtime <= prevMtime, lastConsumedText == trimmed {
            return nil
        }
        lastConsumedMtime = mtime
        lastConsumedText = trimmed
        return content
    }
}
