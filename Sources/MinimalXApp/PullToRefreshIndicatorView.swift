import AppKit
import QuartzCore
import MinimalXCore

/// Minimal 22pt native macOS pull-to-refresh ring centered under the titlebar.
/// Non-interactive (`hitTest` returns `nil`) and honors macOS Reduce Motion.
@MainActor
final class PullToRefreshIndicatorView: NSView {
    private let ringSize: CGFloat = 22
    private let containerLayer = CALayer()
    private let trackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()
    private var isSpinning = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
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
        let originX = (bounds.width - ringSize) / 2
        let originY = (bounds.height - ringSize) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        containerLayer.frame = CGRect(x: originX, y: originY, width: ringSize, height: ringSize)
        trackLayer.frame = containerLayer.bounds
        progressLayer.frame = containerLayer.bounds
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    func update(state: PullToRefreshVisualState, isRefreshing: Bool) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if isRefreshing {
            isHidden = false
            alphaValue = 0.92
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            progressLayer.strokeStart = 0.08
            progressLayer.strokeEnd = 0.78
            CATransaction.commit()
            startSpinningIfNeeded(reduceMotion: reduceMotion)
            return
        }

        stopSpinning()

        guard state.isTracking && state.progress > 0.03 else {
            alphaValue = 0
            isHidden = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            progressLayer.strokeStart = 0
            progressLayer.strokeEnd = 0
            CATransaction.commit()
            return
        }

        isHidden = false
        alphaValue = min(1.0, 0.25 + state.progress * 0.75)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressLayer.strokeStart = 0
        progressLayer.strokeEnd = state.progress
        if !reduceMotion {
            let scale: CGFloat = state.isArmed ? 1.08 : (0.9 + 0.1 * state.progress)
            containerLayer.transform = CATransform3DMakeScale(scale, scale, 1)
        } else {
            containerLayer.transform = CATransform3DIdentity
        }
        CATransaction.commit()
    }

    private func setupLayers() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
        alphaValue = 0

        let circleRect = CGRect(x: 2, y: 2, width: ringSize - 4, height: ringSize - 4)
        let circlePath = CGPath(ellipseIn: circleRect, transform: nil)

        trackLayer.path = circlePath
        trackLayer.fillColor = nil
        trackLayer.lineWidth = 2.0

        progressLayer.path = circlePath
        progressLayer.fillColor = nil
        progressLayer.lineWidth = 2.2
        progressLayer.lineCap = .round
        progressLayer.strokeStart = 0
        progressLayer.strokeEnd = 0

        containerLayer.addSublayer(trackLayer)
        containerLayer.addSublayer(progressLayer)
        layer?.addSublayer(containerLayer)

        applyColors()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.trackLayer.strokeColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
            self.progressLayer.strokeColor = NSColor.labelColor.withAlphaComponent(0.85).cgColor
        }
    }

    private func startSpinningIfNeeded(reduceMotion: Bool) {
        guard !isSpinning else { return }
        isSpinning = true
        containerLayer.transform = CATransform3DIdentity

        if reduceMotion {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.45
            pulse.toValue = 1.0
            pulse.duration = 0.7
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            containerLayer.add(pulse, forKey: "minimalx.refresh")
        } else {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -CGFloat.pi * 2
            spin.duration = 0.85
            spin.repeatCount = .infinity
            containerLayer.add(spin, forKey: "minimalx.refresh")
        }
    }

    private func stopSpinning() {
        guard isSpinning else { return }
        isSpinning = false
        containerLayer.removeAnimation(forKey: "minimalx.refresh")
        containerLayer.transform = CATransform3DIdentity
    }
}
