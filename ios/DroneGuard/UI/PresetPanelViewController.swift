import UIKit

/// Liste der Kamera-Presets.
///
/// Die Presets kommen aus `camera-presets.json` und sind nach Gruppen
/// sortiert (Video, Foto, Gimbal, ...). Ein Tipp auf einen Eintrag fuehrt das
/// Preset aus; der Hauptbildschirm meldet das Ergebnis zurueck.
final class PresetPanelViewController: UIViewController {

    /// Wird aufgerufen, wenn der Nutzer ein Preset waehlt.
    var onSelect: ((CameraPreset) -> Void)?

    /// Wird aufgerufen, wenn der Nutzer den Panel schliesst.
    var onClose: (() -> Void)?

    private let library: CameraPresetLibrary
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let emptyLabel = UILabel()

    /// Die aktuell laufende Preset-Ausfuehrung wird hier angezeigt.
    private var runningPresetId: String?

    init(library: CameraPresetLibrary) {
        self.library = library
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt.")
    }

    // MARK: - Aufbau

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(white: 0.08, alpha: 0.96)

        titleLabel.text = "Kamera-Presets"
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        titleLabel.textColor = .white

        closeButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeButton.tintColor = UIColor(white: 1, alpha: 0.7)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        tableView.backgroundColor = .clear
        tableView.separatorColor = UIColor(white: 1, alpha: 0.12)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "preset")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64

        emptyLabel.text = "Keine Presets gefunden.\n(camera-presets.json fehlt in der App)"
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.textColor = UIColor(white: 1, alpha: 0.6)
        emptyLabel.font = .systemFont(ofSize: 15)

        let header = UIStackView(arrangedSubviews: [titleLabel, closeButton])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = 12
        header.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(header)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            tableView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24),
        ])

        emptyLabel.isHidden = !library.presets.isEmpty
    }

    // MARK: - API

    /// Markiert ein Preset als laufend (wird beim Start verwendet).
    func markRunning(presetId: String) {
        runningPresetId = presetId
        tableView.reloadData()
    }

    /// Hebt die Markierung wieder auf.
    func clearRunning() {
        runningPresetId = nil
        tableView.reloadData()
    }

    @objc private func closeTapped() {
        onClose?()
    }
}

// MARK: - UITableViewDataSource

extension PresetPanelViewController: UITableViewDataSource {

    func numberOfSections(in tableView: UITableView) -> Int {
        max(library.groups.count, 1)
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard section < library.groups.count else { return nil }
        return library.groups[section].name
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard section < library.groups.count else { return 0 }
        return library.presets(inGroup: library.groups[section].id).count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "preset", for: indexPath)
        guard indexPath.section < library.groups.count else { return cell }

        let preset = library.presets(inGroup: library.groups[indexPath.section].id)[indexPath.row]

        var content = cell.defaultContentConfiguration()
        content.text = preset.name
        content.secondaryText = preset.description
        content.textProperties.color = .white
        content.secondaryTextProperties.color = UIColor(white: 1, alpha: 0.6)
        content.secondaryTextProperties.numberOfLines = 2
        cell.contentConfiguration = content

        let group = library.groups[indexPath.section]
        if let icon = UIImage(systemName: group.icon) {
            cell.imageView?.image = icon
        }

        // Das laufende Preset bekommt einen Haken.
        if preset.id == runningPresetId {
            let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
            check.tintColor = .systemGreen
            check.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
            cell.accessoryView = check
        } else {
            cell.accessoryView = nil
        }

        cell.backgroundColor = UIColor(white: 1, alpha: 0.06)
        return cell
    }
}

// MARK: - UITableViewDelegate

extension PresetPanelViewController: UITableViewDelegate {

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section < library.groups.count else { return }
        let preset = library.presets(inGroup: library.groups[indexPath.section].id)[indexPath.row]
        onSelect?(preset)
    }
}
