import UIKit

/// Ein virtueller Joystick fuer die manuelle Steuerung.
///
/// Zwei Achsen, -1...1:
/// - `x` ist rechts positiv,
/// - `y` ist oben positiv.
///
/// Wird der Finger losgelassen, springt der Stick in die Mitte zurueck und
/// `onRelease` wird aufgerufen - die Drohne soll dann wieder schweben, nicht
/// in der letzten Position weiterfliegen.
final class VirtualStickView: UIView {

    /// Wird bei jeder Bewegung aufgerufen: (x, y) in -1...1.
    var onChange: ((Float, Float) -> Void)?

    /// Wird aufgerufen, wenn der Finger den Stick verlaesst.
    var onRelease: (() -> Void)?

    /// Radius, in dem der Stick bewegt werden kann (Punkt).
    private let stickRadius: CGFloat = 60

    private let baseLayer = CAShapeLayer()
    private let knob = UIView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    // MARK: - Aufbau

    private func buildUI() {
        backgroundColor = .clear
        isMultipleTouchEnabled = false

        baseLayer.fillColor = UIColor(white: 1, alpha: 0.10).cgColor
        baseLayer.strokeColor = UIColor(white: 1, alpha: 0.35).cgColor
        baseLayer.lineWidth = 1.5
        layer.addSublayer(baseLayer)

        knob.backgroundColor = UIColor(white: 1, alpha: 0.75)
        knob.layer.cornerRadius = 26
        knob.layer.cornerCurve = .continuous
        knob.isUserInteractionEnabled = false
        addSubview(knob)

        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = UIColor(white: 1, alpha: 0.8)
        label.textAlignment = .center
        label.numberOfLines = 2
        label.text = "STICK"
        addSubview(label)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        baseLayer.frame = bounds
        baseLayer.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).cgPath

        let knobSize: CGFloat = 52
        knob.bounds = CGRect(x: 0, y: 0, width: knobSize, height: knobSize)
        knob.center = CGPoint(x: bounds.midX, y: bounds.midY)
        knob.layer.cornerRadius = knobSize / 2

        label.frame = CGRect(x: 0, y: bounds.maxY - 28, width: bounds.width, height: 28)
    }

    // MARK: - Eingabe

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let location = recognizer.location(in: self)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)

        var dx = (location.x - center.x) / stickRadius
        var dy = -(location.y - center.y) / stickRadius

        // Laenge auf 1 begrenzen, damit der Stick den Kreis nicht verlaesst.
        let length = sqrt(dx * dx + dy * dy)
        if length > 1 {
            dx /= length
            dy /= length
        }

        knob.center = CGPoint(x: center.x + dx * stickRadius,
                               y: center.y - dy * stickRadius)

        switch recognizer.state {
        case .began, .changed:
            onChange?(Float(dx), Float(dy))
        case .ended, .cancelled, .failed:
            UIView.animate(withDuration: 0.15) {
                self.knob.center = center
            }
            onChange?(0, 0)
            onRelease?()
        default:
            break
        }
    }
}
