import UIKit
import DJISDK

/// Der Hauptbildschirm der App.
///
/// Aufbau (Querformat ist der Flugbetrieb, Hochformat funktioniert aber auch):
///
/// ```
/// +--------------------------------------------------+
/// | [Meldungsbanner]                                 |
/// | [Verbindung] [Distanz] [Status]                  |
/// |                                                  |
/// |            Live-Bild der Drohne                   |
/// |                                                  |
/// | [Stick links]   [Foto][Gimbal][RTH]   [Stick r.] |
/// |                [Presets][Objekte]               |
/// +--------------------------------------------------+
/// ```
///
/// Der Bildschirm verdrahtet die vier Baugruppen:
/// `DJIConnectionManager` (Verbindung), `VideoFeedService` (Live-Bild),
/// `AntiCrashCoordinator` (Sicherheit) und `CameraPresetExecutor` (Presets).
final class MainViewController: UIViewController {

    // MARK: - Baugruppen

    private let connection = DJIConnectionManager()
    private let videoFeed = VideoFeedService()
    private let profile = DroneProfile.load()
    private let presetLibrary = CameraPresetLibrary.load()

    private var flightControl: FlightControlService?
    private var gimbalService: GimbalService?
    private var coordinator: AntiCrashCoordinator?
    private var presetExecutor: CameraPresetExecutor?

    // MARK: - Oberflaeche

    private let videoView = UIView()
    private let overlay = UIView()
    private let banner = AlertBannerView()
    private let connectionPill = StatusPill()
    private let distancePill = StatusPill()
    private let levelPill = StatusPill()
    private let leftStick = VirtualStickView()
    private let rightStick = VirtualStickView()

    private let rthButton = UIButton(type: .system)
    private let photoButton = UIButton(type: .system)
    private let gimbalButton = UIButton(type: .system)
    private let presetsButton = UIButton(type: .system)
    private let objectsButton = UIButton(type: .system)

    private var presetPanel: PresetPanelViewController?

    // MARK: - Lebenszyklus

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildUI()

        connection.delegate = self

        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidEnterBackground),
            name: .droneGuardAppDidEnterBackground, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillEnterForeground),
            name: .droneGuardAppWillEnterForeground, object: nil)

        setConnectionState(.idle, text: "Verbinde …")
        connection.startRegistration()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Aufbau der Oberflaeche

    private func buildUI() {
        // Das Live-Bild liegt ganz hinten.
        videoView.backgroundColor = .black
        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)

        overlay.backgroundColor = .clear
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)

        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        buildTopBar()
        buildBottomBar()
    }

    private func buildTopBar() {
        let topBar = UIStackView(arrangedSubviews: [connectionPill, distancePill, levelPill])
        topBar.axis = .horizontal
        topBar.spacing = 8
        topBar.alignment = .center
        topBar.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(topBar)

        banner.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(banner)

        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 8),
            banner.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 12),
            banner.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -12),

            topBar.topAnchor.constraint(equalTo: banner.bottomAnchor, constant: 10),
            topBar.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 12),
        ])

        setConnectionState(.idle, text: "Startet …")
        distancePill.set(text: "-- m", color: .white)
        levelPill.set(text: "Klar", color: .systemGreen)
    }

    private func buildBottomBar() {
        configure(rthButton, symbol: "arrow.uturn.backward.circle.fill", title: "RTH", action: #selector(rthTapped))
        configure(photoButton, symbol: "camera.fill", title: "Foto", action: #selector(photoTapped))
        configure(gimbalButton, symbol: "arrow.down.circle.fill", title: "Gimbal", action: #selector(gimbalTapped))
        configure(presetsButton, symbol: "slider.horizontal.3", title: "Presets", action: #selector(presetsTapped))
        configure(objectsButton, symbol: "eye.fill", title: "Objekte", action: #selector(objectsTapped))

        let buttonRows = UIStackView(arrangedSubviews: [
            UIStackView(arrangedSubviews: [photoButton, gimbalButton, rthButton]),
            UIStackView(arrangedSubviews: [presetsButton, objectsButton]),
        ])
        buttonRows.axis = .vertical
        buttonRows.spacing = 10
        buttonRows.alignment = .center
        buttonRows.distribution = .fillEqually

        let bottomBar = UIStackView(arrangedSubviews: [leftStick, buttonRows, rightStick])
        bottomBar.axis = .horizontal
        bottomBar.alignment = .bottom
        bottomBar.spacing = 16
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(bottomBar)

        for stick in [leftStick, rightStick] {
            stick.translatesAutoresizingMaskIntoConstraints = false
            stick.widthAnchor.constraint(equalToConstant: 128).isActive = true
            stick.heightAnchor.constraint(equalToConstant: 128).isActive = true
        }

        NSLayoutConstraint.activate([
            bottomBar.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: 16),
            bottomBar.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -16),
            bottomBar.bottomAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.bottomAnchor, constant: -12),
        ])

        // Linker Stick: Schub (y) und Gier (x).
        // Rechter Stick: Nickung (y) und Roll (x).
        // Das entspricht dem Mode-2-Schema des RC-N1.
        leftStick.onChange = { [weak self] x, y in
            self?.flightControl?.setManualInput(pitch: 0, roll: 0, yaw: x, throttle: y)
        }
        leftStick.onRelease = { [weak self] in
            self?.flightControl?.releaseManualInput()
        }
        rightStick.onChange = { [weak self] x, y in
            self?.flightControl?.setManualInput(pitch: y, roll: x, yaw: 0, throttle: 0)
        }
        rightStick.onRelease = { [weak self] in
            self?.flightControl?.releaseManualInput()
        }
    }

    private func configure(_ button: UIButton, symbol: String, title: String, action: Selector) {
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: symbol)
        configuration.title = title
        configuration.imagePlacement = .top
        configuration.imagePadding = 4
        configuration.baseBackgroundColor = UIColor(white: 0.15, alpha: 0.85)
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .medium
        button.configuration = configuration
        button.addTarget(self, action: action, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 82).isActive = true
        button.heightAnchor.constraint(equalToConstant: 72).isActive = true
    }

    // MARK: - Zustandsanzeige

    private enum ConnectionState {
        case idle
        case registered
        case connected
        case failed(String)
    }

    private func setConnectionState(_ state: ConnectionState, text: String) {
        switch state {
        case .idle:
            connectionPill.set(text: text, color: .systemGray)
        case .registered:
            connectionPill.set(text: text, color: .systemOrange)
        case .connected:
            connectionPill.set(text: text, color: .systemGreen)
        case .failed:
            connectionPill.set(text: text, color: .systemRed)
        }
    }

    /// Uebersetzt den Zustand des Anti-Crash-Automaten in die Anzeige.
    private func apply(antiCrashState: AntiCrashCoordinator.State) {
        if let distance = antiCrashState.distanceM {
            distancePill.set(text: String(format: "%.1f m", distance), color: .white)
        } else {
            distancePill.set(text: "-- m", color: .white)
        }

        switch antiCrashState.level {
        case .clear:
            levelPill.set(text: antiCrashState.braking ? "Bremse" : "Klar",
                         color: antiCrashState.braking ? .systemOrange : .systemGreen)
        case .warn:
            levelPill.set(text: "Warnung", color: .systemOrange)
        case .critical:
            levelPill.set(text: "Kritisch", color: .systemRed)
        }
    }

    // MARK: - Aktionen

    @objc private func rthTapped() {
        guard let coordinator else {
            showMessage(title: "Keine Verbindung", detail: "Die Drohne ist nicht verbunden.")
            return
        }

        if coordinator.isReturningHome {
            coordinator.cancelReturnHome { [weak self] error in
                guard let self else { return }
                self.rthButton.configuration?.baseBackgroundColor = UIColor(white: 0.15, alpha: 0.85)
                if let error {
                    self.showMessage(title: "Rueckkehr nicht abbrechbar", detail: error.localizedDescription)
                } else {
                    self.banner.show(style: .info, title: "Rueckkehr abgebrochen",
                                     detail: "Die Drohne schwebt an Ort und Stelle.", autoHideAfter: 3)
                }
            }
        } else {
            coordinator.startReturnHome { [weak self] error in
                guard let self else { return }
                if let error {
                    self.showMessage(title: "Rueckkehr nicht moeglich", detail: error.localizedDescription)
                } else {
                    self.rthButton.configuration?.baseBackgroundColor = .systemOrange
                    self.banner.show(style: .info, title: "Rueckkehr gestartet",
                                     detail: "Die Hindernis-Erkennung laeuft weiter und bricht den Rueckflug bei Bedarf ab.",
                                     autoHideAfter: 4)
                }
            }
        }
    }

    @objc private func photoTapped() {
        guard let camera = connection.camera else {
            showMessage(title: "Keine Kamera", detail: "Die Drohne ist nicht verbunden.")
            return
        }
        // Die Mini 2 liefert den Live-Stream nur im Foto- oder Videomodus.
        camera.setMode(.rawShootPhoto) { [weak self] error in
            guard let self else { return }
            if let error {
                self.showMessage(title: "Foto fehlgeschlagen", detail: error.localizedDescription)
                return
            }
            DroneGuardCompat.startShootPhoto(camera: camera) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.showMessage(title: "Foto fehlgeschlagen", detail: error.localizedDescription)
                } else {
                    self.banner.show(style: .info, title: "Foto aufgenommen",
                                     detail: "Das Bild liegt auf der SD-Karte der Drohne.", autoHideAfter: 2.5)
                }
                // Zurueck in den Videomodus, damit der Live-Stream laeuft.
                camera.setMode(.rawRecordVideo) { _ in }
            }
        }
    }

    @objc private func gimbalTapped() {
        guard let gimbalService else {
            showMessage(title: "Kein Gimbal", detail: "Die Drohne ist nicht verbunden.")
            return
        }
        // Das Gimbal wird nach unten gestellt: dann liegt der Boden vor der
        // Drohne im Bild, und die Distanzschaetzung bekommt etwas zu sehen.
        gimbalService.enableYawFollow { [weak self] error in
            guard let self else { return }
            if let error {
                self.showMessage(title: "Gimbal nicht umstellbar", detail: error.localizedDescription)
                return
            }
            gimbalService.setAbsolutePitch(degrees: -45) { [weak self] error in
                if let error {
                    self?.showMessage(title: "Gimbal nicht umstellbar", detail: error.localizedDescription)
                }
            }
        }
    }

    @objc private func presetsTapped() {
        let panel = PresetPanelViewController(library: presetLibrary)
        panel.onSelect = { [weak self] preset in
            self?.run(preset: preset, panel: panel)
        }
        panel.onClose = { [weak self] in
            self?.dismiss(animated: true)
        }
        presetPanel = panel

        let navigation = UINavigationController(rootViewController: panel)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(navigation, animated: true)
    }

    @objc private func objectsTapped() {
        guard let coordinator else {
            showMessage(title: "Keine Verbindung", detail: "Die Drohne ist nicht verbunden.")
            return
        }
        let objects = coordinator.knownObjects
        guard !objects.isEmpty else {
            showMessage(title: "Keine Objekte erkannt",
                        detail: "Die Erkennung laeuft erst, sobald das Live-Bild der Drohne kommt.")
            return
        }
        let text = objects
            .map { "\($0.label) - ca. \(String(format: "%.1f", $0.distanceM)) m\( $0.hazard ? " (Gefahr)" : "")" }
            .joined(separator: "\n")
        showMessage(title: "Erkannte Objekte", detail: text)
    }

    private func run(preset: CameraPreset, panel: PresetPanelViewController) {
        guard let presetExecutor else {
            showMessage(title: "Keine Verbindung", detail: "Die Drohne ist nicht verbunden.")
            return
        }
        panel.markRunning(presetId: preset.id)
        presetExecutor.apply(preset) { [weak self] error in
            guard let self else { return }
            panel.clearRunning()
            if let error {
                self.showMessage(title: "Preset fehlgeschlagen", detail: error)
            } else {
                self.banner.show(style: .info, title: preset.name,
                                 detail: "Preset ausgefuehrt.", autoHideAfter: 2.5)
            }
        }
    }

    // MARK: - Meldungen

    private func showMessage(title: String, detail: String) {
        let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    // MARK: - App-Lebenszyklus

    @objc private func appDidEnterBackground() {
        // Im Hintergrund wird nicht weiter decodiert - das spart Strom und
        // der Pilot hat die Drohne ohnehin am RC im Griff.
        videoFeed.stop()
    }

    @objc private func appWillEnterForeground() {
        guard coordinator != nil else { return }
        videoFeed.attach(to: videoView)
        videoFeed.start()
    }
}

// MARK: - DJIConnectionManagerDelegate

extension MainViewController: DJIConnectionManagerDelegate {

    func djiRegistrationDidFinish(error: Error?) {
        if let error {
            setConnectionState(.failed(error.localizedDescription), text: "Registrierung fehlgeschlagen")
            banner.show(style: .critical, title: "Registrierung fehlgeschlagen",
                        detail: "Der DJI App-Key fehlt oder ist falsch. Bitte 'DJISDKAppKey' in der Info.plist pruefen.")
            return
        }
        setConnectionState(.registered, text: "Verbinde …")
        connection.startConnection()
    }

    func djiProductDidConnect(product: DJIBaseProduct) {
        setConnectionState(.connected, text: product.model ?? "Verbunden")
        setupServices()
    }

    func djiProductDidDisconnect() {
        setConnectionState(.idle, text: "Getrennt")
        teardownServices()
    }

    func djiProductDidChange(product: DJIBaseProduct?) {
        guard let product else { return }
        setConnectionState(.connected, text: product.model ?? "Verbunden")
    }

    // MARK: - Verdrahtung

    private func setupServices() {
        let flightControl = FlightControlService(flightController: connection.flightController)
        let gimbalService = GimbalService(gimbal: connection.gimbal)
        let llmClient = Self.makeLLMClient()

        let coordinator = AntiCrashCoordinator(profile: profile,
                                               flightControl: flightControl,
                                               gimbalService: gimbalService,
                                               llmClient: llmClient)
        coordinator.onStateChange = { [weak self] state in
            self?.apply(antiCrashState: state)
        }
        coordinator.onAlert = { [weak self] state in
            self?.showAlert(for: state)
        }
        coordinator.onReturnHomeCancelled = { [weak self] reason in
            guard let self else { return }
            self.rthButton.configuration?.baseBackgroundColor = UIColor(white: 0.15, alpha: 0.85)
            self.banner.show(style: .critical, title: "Rueckkehr abgebrochen", detail: reason)
        }

        self.flightControl = flightControl
        self.gimbalService = gimbalService
        self.coordinator = coordinator
        self.presetExecutor = CameraPresetExecutor(camera: connection.camera, gimbalService: gimbalService)

        // Live-Bild starten.
        videoFeed.onFrame = { [weak coordinator] buffer, width, height in
            coordinator?.handleFrame(buffer, width: width, height: height)
        }
        videoFeed.attach(to: videoView)
        videoFeed.start()

        // Das Gimbal beobachten, damit der Fluchtweg berechnet werden kann.
        gimbalService.start()

        // Virtual Sticks einschalten, damit die App ueberhaupt steuern kann.
        flightControl.enableVirtualSticks { [weak self] error in
            guard let self else { return }
            if let error {
                self.banner.show(style: .warn, title: "Keine Steuerung moeglich",
                                 detail: error.localizedDescription)
            }
        }

        // Die Mini 2 sendet den Live-Stream nur im Foto- oder Videomodus.
        connection.camera?.setMode(.rawRecordVideo) { _ in }
    }

    private func teardownServices() {
        videoFeed.stop()
        videoFeed.onFrame = nil
        gimbalService?.stop()
        flightControl?.disableVirtualSticks { _ in }
        flightControl = nil
        gimbalService = nil
        coordinator = nil
        presetExecutor = nil
        distancePill.set(text: "-- m", color: .white)
        levelPill.set(text: "Klar", color: .systemGreen)
    }

    private func showAlert(for state: AntiCrashCoordinator.State) {
        let object = state.label ?? "Hindernis"
        let distance = state.distanceM.map { String(format: "%.1f m", $0) } ?? "unbekannte Entfernung"

        switch state.level {
        case .clear:
            break
        case .warn:
            banner.show(style: .warn, title: "Achtung: \(object)",
                        detail: "Hindernis in ca. \(distance). Bremse vorbereitet.", autoHideAfter: 5)
        case .critical:
            banner.show(style: .critical, title: "Kritisch: \(object)",
                        detail: "Hindernis in ca. \(distance). Die Drohne bremst und schwebt.")
            let alert = UIAlertController(
                title: "Kritisch: \(object)",
                message: "Hindernis in ca. \(distance). Die Drohne hat gebremst und schwebt an Ort und Stelle.",
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Verstanden", style: .default))
            present(alert, animated: true)
        }
    }

    /// Liest die OpenRouter-Konfiguration aus der Info.plist.
    ///
    /// Ist kein Key hinterlegt, laeuft die App rein lokal (Vision-Framework);
    /// die semantische Stufe faellt dann aus. Der Key wird nie im Quelltext
    /// abgelegt und nicht von der App ausgelesen, sondern nur benutzt.
    private static func makeLLMClient() -> OpenRouterClient? {
        let info = Bundle.main.infoDictionary ?? [:]
        let key = (info["OpenRouterAPIKey"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !key.isEmpty else { return nil }
        let baseURL = (info["OpenRouterBaseURL"] as? String) ?? "https://openrouter.ai/api/v1"
        let model = (info["OpenRouterModel"] as? String) ?? "google/gemini-2.0-flash-001"
        return OpenRouterClient(apiKey: key, baseURL: baseURL, model: model)
    }
}

// MARK: - StatusPill

/// Eine kleine, abgerundete Anzeige fuer einen Statuswert.
final class StatusPill: UIView {

    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.08, alpha: 0.7)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous

        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) wird nicht benutzt.")
    }

    func set(text: String, color: UIColor) {
        label.text = text
        label.textColor = color
    }
}
