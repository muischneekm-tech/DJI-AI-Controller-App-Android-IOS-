import UIKit

/// Das Pop-up, in dem der Anti-Crash-Automat seine Meldungen ausgibt.
///
/// Der Nutzer hat sich ausdruecklich fuer ein Pop-Up entschieden, deshalb
/// ist die Meldung nicht nur ein dezenter Statusbereich, sondern ein
/// deutlicher, farbiger Balken, der von oben einfahrt.
final class AlertBannerView: UIView {

    /// Die Stufe der Meldung.
    enum Style {
        case info
        case warn
        case critical

        var color: UIColor {
            switch self {
            case .info: return UIColor(white: 0.12, alpha: 0.94)
            case .warn: return UIColor.systemOrange
            case .critical: return UIColor.systemRed
            }
        }

        var symbolName: String {
            switch self {
            case .info: return "info.circle.fill"
            case .warn: return "exclamationmark.triangle.fill"
            case .critical: return "xmark.octagon.fill"
            }
        }

        var title: String {
            switch self {
            case .info: return "Hinweis"
            case .warn: return "Achtung"
            case .critical: return "Kritisch - Bremse aktiv"
            }
        }
    }

    /// Wird aufgerufen, wenn der Nutzer die Meldung wegklickt.
    var onDismiss: (() -> Void)?

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let stack = UIStackView()

    private var hideWorkItem: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        buildUI()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildUI()
    }

    // MARK: - Aufbau

    private func buildUI() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Style.info.color
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        clipsToBounds = true

        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = .white
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        titleLabel.font = .systemFont(ofSize: 15, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.adjustsFontForContentSizeCategory = true

        detailLabel.font = .systemFont(ofSize: 14, weight: .medium)
        detailLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        detailLabel.numberOfLines = 2
        detailLabel.adjustsFontForContentSizeCategory = true

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = UIColor.white.withAlphaComponent(0.8)
        closeButton.addTarget(self, action: #selector(dismissTapped), for: .touchUpInside)
        closeButton.setContentHuggingPriority(.required, for: .horizontal)

        let textStack = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(iconView)
        stack.addArrangedSubview(textStack)
        stack.addArrangedSubview(closeButton)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            iconView.widthAnchor.constraint(equalToConstant: 26),
            iconView.heightAnchor.constraint(equalToConstant: 26),
        ])

        // Startet ausgeblendet.
        alpha = 0
        isHidden = true
    }

    // MARK: - Anzeige

    /// Zeigt eine Meldung. `autoHideAfter` blendet sie nach der Zeit wieder
    /// aus; `nil` laesst sie stehen, bis der Nutzer sie wegklickt.
    func show(style: Style,
             title: String? = nil,
             detail: String,
             autoHideAfter seconds: TimeInterval? = nil) {

        hideWorkItem?.cancel()

        backgroundColor = style.color
        iconView.image = UIImage(systemName: style.symbolName)
        titleLabel.text = title ?? style.title
        detailLabel.text = detail

        isHidden = false
        transform = CGAffineTransform(translationX: 0, y: -120)

        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4) {
            self.alpha = 1
            self.transform = .identity
        }

        guard let seconds else { return }
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Blendet die Meldung aus.
    func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        UIView.animate(withDuration: 0.2) {
            self.alpha = 0
            self.transform = CGAffineTransform(translationX: 0, y: -120)
        } completion: { _ in
            self.isHidden = true
        }
    }

    @objc private func dismissTapped() {
        hide()
        onDismiss?()
    }
}
