import AppKit
import SwiftUI

@MainActor @Observable
private final class StatusPillState {
    var style: MenuBarPillStyle = .frosted
    var tint: Color = .accentColor
    var isDark = true
}

private struct StatusPillLiquidGlassView: View {
    let state: StatusPillState

    var body: some View {
        let shape = Capsule(style: .continuous)
        switch state.style {
        case .frosted:
            Color.clear
                .glassEffect(.regular, in: shape)
        case .accent:
            Color.clear
                .glassEffect(.regular.tint(state.tint.opacity(state.isDark ? 0.34 : 0.22)), in: shape)
        case .artwork:
            Color.clear
                .glassEffect(.regular.tint(state.tint.opacity(state.isDark ? 0.36 : 0.24)), in: shape)
        case .glass:
            Color.clear
        }
    }
}

/// Click-through macOS 26 Liquid Glass capsule backdrop aligned pixel-for-pixel with Portal's
/// StatusItemSelection. Replaces Portal 7.3.0's opaque gray multi-display capsule with native
/// `.glassEffect(.regular, in: Capsule(style: .continuous))` matching the panel below while
/// keeping `setIndicatorImage(_:)` active so secondary displays retain their album artwork.
@MainActor final class StatusPillBackdrop {
    private let window = NSWindow(
        contentRect: .zero,
        styleMask: .borderless,
        backing: .buffered,
        defer: false
    )
    private let state = StatusPillState()
    private let hostingView: NSHostingView<StatusPillLiquidGlassView>

    var isVisible: Bool { window.isVisible }
    var opacity: CGFloat { window.alphaValue }

    init() {
        hostingView = NSHostingView(rootView: StatusPillLiquidGlassView(state: state))
        hostingView.sizingOptions = []
        hostingView.setAccessibilityElement(false)

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        window.setAccessibilityElement(false)

        let root = NSView()
        root.addSubview(hostingView)
        window.contentView = root
    }

    func hide() {
        window.alphaValue = 0
        if window.isVisible {
            window.orderOut(nil)
        }
    }

    func update(
        button: NSStatusBarButton?,
        style: MenuBarPillStyle,
        progress: CGFloat,
        artworkPalette: ArtworkPalette?,
        isLiveActive: Bool
    ) {
        let clamped = progress.isFinite ? min(1, max(0, progress)) : 0
        guard style != .glass,
              clamped > 0.001,
              let button,
              let statusWindow = button.window,
              let screen = statusWindow.screen,
              statusWindow.isVisible else {
            hide()
            return
        }

        let thickness = NSStatusBar.system.thickness
        let scale = max(1, statusWindow.backingScaleFactor)
        let winFrame = statusWindow.frame
        let screenFrame = screen.frame
        guard thickness.isFinite, thickness > 0, winFrame.width > 0, winFrame.height > 0 else {
            hide()
            return
        }

        // Match Portal.StatusItemSelection.Layout pixel alignment exactly, with 2pt transparent
        // breathing room on the borderless window so NSGlassEffectView's edges never clip.
        let height = min(winFrame.height, thickness + 2)
        let width = min(screenFrame.width, winFrame.width + 4)
        func pixel(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let x = min(max(screenFrame.minX, winFrame.midX - width / 2), screenFrame.maxX - width)
        let y = winFrame.midY - height / 2
        let highlight = CGRect(x: pixel(x), y: pixel(y), width: pixel(width), height: pixel(height))
        let canvas = highlight.insetBy(dx: -2, dy: -2).integral

        window.appearance = button.effectiveAppearance
        // Sit at statusWindow.level + 1 — directly below Portal's slot panel (statusWindow.level + 2)
        // which renders chevron.up and receives clicks.
        window.level = NSWindow.Level(rawValue: statusWindow.level.rawValue + 1)
        if window.frame != canvas {
            window.setFrame(canvas, display: false)
        }

        let localRect = highlight.offsetBy(dx: -canvas.minX, dy: -canvas.minY)
        if hostingView.frame != localRect {
            hostingView.frame = localRect
        }

        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if state.isDark != dark { state.isDark = dark }
        if state.style != style { state.style = style }

        let resolvedTint: Color
        switch style {
        case .artwork where isLiveActive:
            resolvedTint = artworkPalette?.primary ?? Color(nsColor: .controlAccentColor)
        default:
            resolvedTint = Color(nsColor: .controlAccentColor)
        }
        if state.tint != resolvedTint { state.tint = resolvedTint }

        window.alphaValue = clamped
        if !window.isVisible {
            window.orderFrontRegardless()
        }
    }
}
