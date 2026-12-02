import AppKit
import QuartzCore

/// Subtle 2pt Safari-style loading progress hairline pinned to the top edge of the web container.
@MainActor
final class ProgressHairlineView: NSView {
    private let barLayer = CALayer()
    private var currentProgress: Double = 0
    private var fadeOutTask: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        alphaValue = 0
        isHidden = true
        layer?.addSublayer(barLayer)
        applyColor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        updateBarFrame(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColor()
    }

    func update(progress: Double, isLoading: Bool) {
        let clamped = min(1.0, max(0.0, progress))
        currentProgress = clamped

        if !isLoading && (clamped == 0 || clamped >= 0.999) {
            scheduleFadeOut()
            return
        }

        fadeOutTask?.cancel()
        fadeOutTask = nil

        if clamped <= 0.01 && !isLoading {
            isHidden = true
            alphaValue = 0
            return
        }

        isHidden = false
        alphaValue = 1
        updateBarFrame(animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)

        if clamped >= 0.999 {
            scheduleFadeOut()
        }
    }

    private func scheduleFadeOut() {
        fadeOutTask?.cancel()
        fadeOutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self else { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2
                self.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.alphaValue <= 0.01 else { return }
                    self.isHidden = true
                    self.currentProgress = 0
                    self.updateBarFrame(animated: false)
                }
            }
        }
    }

    private func updateBarFrame(animated: Bool) {
        let targetWidth = bounds.width * CGFloat(currentProgress)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.15)
        barLayer.frame = CGRect(x: 0, y: 0, width: targetWidth, height: bounds.height)
        CATransaction.commit()
    }

    private func applyColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.barLayer.backgroundColor = NSColor.labelColor.withAlphaComponent(0.55).cgColor
        }
    }
}
