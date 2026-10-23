import Foundation
import CoreVideo
import DJISDK

/// Verbindet die Bildauswertung mit der Flugsteuerung.
///
/// Ablauf pro Frame:
///
/// 1. Lokale Erkennung (Vision) liefert Kandidaten.
/// 2. Kandidaten im *Fluchtweg* werden herausgefiltert.
/// 3. Aus der Bildhoehe wird die Distanz geschaetzt (Pinhole-Modell).
/// 4. Regelmaessig fragt das LLM (OpenRouter) dieselbe Szene semantisch ab.
/// 5. Beide Distanzen werden zu einer sicheren Distanz verschmolzen.
/// 6. Der Zustandsautomat entscheidet ueber Warnung und Bremse.
///
/// Bei kritischem Abstand wird gebremst (die Drohne schwebt). Laeuft die
/// Rueckkehr und steht ein Hindernis im Weg, wird die Rueckkehr abgebrochen.
final class AntiCrashCoordinator {

    /// Der aktuelle Zustand, fuer die Anzeige.
    struct State {
        var level: AlertLevel = .clear
        var distanceM: Double?
        var label: String?
        var reason: String?
        var braking = false
        var llmSummary: String?
        var hazard = false
        /// Woher die Distanz stammt: "local" (Vision) oder "llm" (OpenRouter).
        var source: String?
    }

    /// Wird bei jeder Aenderung des Zustands aufgerufen.
    var onStateChange: ((State) -> Void)?

    /// Wird aufgerufen, wenn eine Warnung oder ein kritischer Alarm
    /// ausgegeben wird - das ist der Zeitpunkt fuer das Pop-up.
    var onAlert: ((State) -> Void)?

    /// Wird aufgerufen, wenn die Rueckkehr wegen eines Hindernisses
    /// abgebrochen wurde.
    var onReturnHomeCancelled: ((String) -> Void)?

    private let controller: AntiCrashController
    private let profile: DroneProfile
    private let detector: ObjectDetector
    private let flightControl: FlightControlService
    private let gimbalService: GimbalService
    private let llmClient: OpenRouterClient?

    private let queue = DispatchQueue(label: "de.droneguard.detection", qos: .userInitiated)
    private let lock = NSLock()

    private var lastFrameTime: CFAbsoluteTime = 0
    private var lastLLMRequest: CFAbsoluteTime = 0
    private var llmInFlight = false

    /// Die zuletzt gemeldete LLM-Erkennung (fuer die Klassen-Prior).
    private var lastLlmNearest: LlmDetection?
    private var lastLlmObjects: [LlmDetection] = []
    private var lastLlmSummary: String?

    /// Die zuletzt gemessene lokale Distanz, damit eine spaetere
    /// LLM-Antwort noch einmal ausgewertet werden kann.
    private struct LocalMeasurement {
        var distanceM: Double
        var confidence: Double
    }
    private var lastLocal: LocalMeasurement?

    private var returningHome = false

    /// `true`, solange die Drohne auf dem Rueckweg ist.
    ///
    /// Der Rueckweg kann von der Erkennung abgebrochen werden, deshalb wird
    /// der Zustand unter dem Lock gelesen und geschrieben.
    var isReturningHome: Bool {
        lock.lock(); defer { lock.unlock() }
        return returningHome
    }

    /// Der aktuelle Zustand fuer die Anzeige. Wird nur auf dem Main-Thread
    /// verändert.
    private(set) var state = State()

    init(profile: DroneProfile,
         flightControl: FlightControlService,
         gimbalService: GimbalService,
         llmClient: OpenRouterClient?,
         thresholds: Thresholds? = nil) {
        self.profile = profile
        self.controller = AntiCrashController(thresholds: thresholds ?? profile.thresholds)
        self.detector = ObjectDetector()
        self.flightControl = flightControl
        self.gimbalService = gimbalService
        self.llmClient = llmClient
    }

    // MARK: - Frame-Eingang

    /// Nimmt einen Frame aus dem Video-Feed entgegen.
    ///
    /// Der Aufrufer uebergibt das Eigentum am Buffer: wird der Frame
    /// verworfen (zu frueh), wird er hier freigegeben, sonst uebernimmt die
    /// Analyse-Queue.
    func handleFrame(_ buffer: CVPixelBuffer, width: Int32, height: Int32) {
        let now = CFAbsoluteTimeGetCurrent()
        let minInterval = Double(controller.thresholds.minFrameIntervalMs) / 1000

        lock.lock()
        let due = now - lastFrameTime >= minInterval
        if due { lastFrameTime = now }
        lock.unlock()

        guard due else {
            CVPixelBufferRelease(buffer)
            return
        }

        queue.async { [weak self] in
            defer { CVPixelBufferRelease(buffer) }
            self?.process(buffer: buffer, width: Int(width), height: Int(height))
        }
    }

    // MARK: - Verarbeitung

    private func process(buffer: CVPixelBuffer, width: Int, height: Int) {
        let detections = detector.detect(in: buffer, maxResults: controller.thresholds.maxBoxesPerFrame)
        let corridor = corridorRect(width: width, height: height)
        let relevant = detections.filter { isInCorridor($0, corridor: corridor) }

        lock.lock()
        let llm = lastLlmNearest
        lock.unlock()

        // Lokale Distanz aus dem groessten Kandidaten im Fluchtweg.
        var local: LocalMeasurement?
        if let best = relevant.first {
            let prior = sizePriorMeters()
            if let distance = DistanceEstimator.estimateDistance(box: best.box,
                                                                frameHeightPx: Double(height),
                                                                vFovDeg: profile.fov(forAspectRatio: "16:9").vFovDeg,
                                                                realHeightM: prior,
                                                                minM: controller.thresholds.minDistanceM,
                                                                maxM: controller.thresholds.maxDistanceM) {
                local = LocalMeasurement(distanceM: distance, confidence: best.confidence)
            }
        }

        lock.lock()
        lastLocal = local
        lock.unlock()

        evaluate(local: local, llm: llm)

        // LLM anfragen, wenn es faellig ist.
        requestLLMIfDue(buffer: buffer, width: width, height: height, detections: detections)
    }

    /// Verschmilzt die beiden Quellen und aktualisiert den Zustandsautomaten.
    ///
    /// Diese Methode laeuft ausschliesslich auf der Analyse-Queue: der
    /// Zustandsautomat ist nicht threadsicher.
    private func evaluate(local: LocalMeasurement?, llm: LlmDetection?) {
        let fused = DistanceEstimator.fuseDistances(
            local: local.map { (distanceM: $0.distanceM, confidence: $0.confidence) },
            llm: llm.map { (distanceM: $0.distanceM, confidence: $0.confidence) }
        )

        let label = llm?.label
        let result = controller.update(distanceM: fused?.distanceM, label: label)

        // Bremse setzen oder loesen.
        if result.brakeChanged {
            if result.braking {
                flightControl.startBraking()
            } else {
                flightControl.stopBraking()
            }
        }

        // Rueckkehr stoppen, wenn ein Hindernis im Weg steht.
        if isReturningHome && result.level == .critical {
            cancelReturnHomeForObstacle(label: label, distanceM: result.distanceM)
        }

        lock.lock()
        let summary = lastLlmSummary
        lock.unlock()

        let newState = State(level: result.level,
                             distanceM: result.distanceM,
                             label: label,
                             reason: result.reason,
                             braking: result.braking,
                             llmSummary: summary,
                             hazard: llm?.hazard ?? false,
                             source: fused?.source)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.state = newState
            self.onStateChange?(newState)
            if result.changed && newState.level != .clear {
                self.onAlert?(newState)
            }
        }
    }

    // MARK: - LLM

    private func requestLLMIfDue(buffer: CVPixelBuffer, width: Int, height: Int, detections: [LocalDetection]) {
        guard let client = llmClient, client.isConfigured else { return }

        lock.lock()
        if llmInFlight {
            lock.unlock()
            return
        }
        let now = CFAbsoluteTimeGetCurrent()
        let intervalMs = controller.level == .critical
            ? controller.thresholds.llmIntervalCriticalMs
            : controller.thresholds.llmIntervalMs
        guard now - lastLLMRequest >= Double(intervalMs) / 1000 else {
            lock.unlock()
            return
        }
        lastLLMRequest = now
        llmInFlight = true
        lock.unlock()

        guard let jpeg = FrameEncoder.jpegBase64(from: buffer) else {
            lock.lock(); llmInFlight = false; lock.unlock()
            return
        }

        let fov = profile.fov(forAspectRatio: "16:9")
        let prompt = VisionPromptBuilder.build(frameWidthPx: width,
                                               frameHeightPx: height,
                                               hFovDeg: fov.hFovDeg,
                                               vFovDeg: fov.vFovDeg,
                                               localBoxes: detections.map {
            (top: $0.box.minY, left: $0.box.minX, width: $0.box.width, height: $0.box.height)
        },
                                               corridor: corridorRect(width: width, height: height))

        Task { [weak self] in
            guard let self else { return }
            do {
                let analysis = try await client.analyze(jpegBase64: jpeg, prompt: prompt)
                // Der Zustandsautomat wird nur auf der Analyse-Queue
                // veraendert - die Antwort kommt aus einem beliebigen
                // Task-Kontext.
                self.queue.async { self.applyLLMResult(analysis) }
            } catch {
                NSLog("[DroneGuard] LLM-Anfrage fehlgeschlagen: \(error.localizedDescription)")
            }
            self.lock.lock()
            self.llmInFlight = false
            self.lock.unlock()
        }
    }

    private func applyLLMResult(_ analysis: VisionAnalysis) {
        lock.lock()
        lastLlmNearest = analysis.nearest
        lastLlmObjects = analysis.objects
        lastLlmSummary = analysis.summary.isEmpty ? nil : analysis.summary
        let llm = analysis.nearest
        let local = lastLocal
        lock.unlock()

        evaluate(local: local, llm: llm)
    }

    /// Die zuletzt vom LLM gemeldete Objekte (fuer die Anzeige).
    var knownObjects: [LlmDetection] {
        lock.lock(); defer { lock.unlock() }
        return lastLlmObjects
    }

    // MARK: - Rueckkehr

    /// Startet die Rueckkehr. Die Erkennung laeuft weiter und kann die
    /// Rueckkehr bei einem Hindernis abbrechen.
    func startReturnHome(completion: ((Error?) -> Void)? = nil) {
        setReturningHome(true)
        flightControl.startReturnHome { error in
            if error != nil { self.setReturningHome(false) }
            completion?(error)
        }
    }

    /// Bricht die Rueckkehr ab (Pilot oder Hindernis).
    func cancelReturnHome(completion: ((Error?) -> Void)? = nil) {
        setReturningHome(false)
        flightControl.cancelReturnHome(completion: completion)
    }

    private func setReturningHome(_ value: Bool) {
        lock.lock()
        returningHome = value
        lock.unlock()
    }

    private func cancelReturnHomeForObstacle(label: String?, distanceM: Double?) {
        setReturningHome(false)
        let text = "\(label ?? "Hindernis") ca. \(String(format: "%.1f", distanceM ?? 0)) m - Rueckkehr abgebrochen"
        flightControl.cancelReturnHome { error in
            if let error {
                NSLog("[DroneGuard] Rueckkehr konnte nicht abgebrochen werden: \(error.localizedDescription)")
            }
        }
        DispatchQueue.main.async { [weak self] in
            self?.onReturnHomeCancelled?(text)
        }
    }

    /// Setzt den Automaten zurueck, z. B. wenn der Pilot uebernimmt.
    func reset() {
        controller.reset()
        flightControl.stopBraking()
        lock.lock()
        lastLocal = nil
        lastLlmNearest = nil
        lastLlmObjects = []
        lock.unlock()
        state = State()
    }

    // MARK: - Geometrie

    /// Der Fluchtweg im Bild, abhaengig von der Gimbal-Neigung.
    ///
    /// Die Geometrie steht im gemeinsamen Kern (`FlightCorridor`), damit
    /// iOS und Android denselben Bereich berechnen.
    private func corridorRect(width: Int, height: Int) -> CGRect {
        let fov = profile.fov(forAspectRatio: "16:9")
        return FlightCorridor.rect(gimbalPitchDeg: gimbalService.pitchDegrees,
                                   frameWidthPx: Double(width),
                                   frameHeightPx: Double(height),
                                   vFovDeg: fov.vFovDeg)
    }

    /// Liegt die Erkennung im Fluchtweg?
    private func isInCorridor(_ detection: LocalDetection, corridor: CGRect) -> Bool {
        let center = CGPoint(x: detection.box.midX, y: detection.box.midY)
        if corridor.contains(center) { return true }

        // Oder ragt die Box weit genug in den Fluchtweg hinein?
        let intersection = detection.box.intersection(corridor)
        guard !intersection.isNull, detection.box.width * detection.box.height > 0 else { return false }
        let ratio = (intersection.width * intersection.height) / (detection.box.width * detection.box.height)
        return ratio > 0.25
    }

    /// Reale Objektgroesse fuer die Distanzschaetzung.
    ///
    /// Bevorzugt wird die Groesse, die das LLM zuletzt zum naechstgelegenen
    /// Objekt gemeldet hat. Ohne LLM-Antwort greift der Klassen-Prior der
    /// Profildatei, danach ein neutraler Wert.
    private func sizePriorMeters() -> Double {
        lock.lock()
        let nearest = lastLlmNearest
        lock.unlock()

        if let nearest {
            if let height = nearest.realHeightM, height > 0 { return height }
            if let height = profile.realHeightM(for: nearest.label) { return height }
        }
        return controller.thresholds.unknownObjectSizeM
    }
}
