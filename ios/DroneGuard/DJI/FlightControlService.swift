import Foundation
import DJISDK

/// Steuerung der Drohne ueber Virtual Sticks.
///
/// Enthaelt die drei Bewegungen, die die App braucht:
/// - **Schweben/Bremsen** (Anti-Crash): Virtual Sticks mit Nullgeschwindigkeit.
/// - **Manuelle Steuerung** (virtueller Joystick im UI).
/// - **Rueckkehr** (RTH) ueber den SDK-Befehl.
///
/// Wichtige Einschraenkung: Am RC-N1 haben die physischen Sticks Vorrang.
/// Solange der Pilot die Sticks bewegt, koennen die Virtual Sticks der App
/// die Drohne nicht stoppen. Die Bremse wirkt also nur, wenn der Pilot gerade
/// nicht aktiv steuert - das ist in der Dokumentation ausdruecklich vermerkt.
final class FlightControlService: NSObject {

    /// Frequenz, mit der Virtual-Stick-Befehle gesendet werden.
    /// Das MSDK erwartet 10-20 Hz; darunter wird die Verbindung abgebrochen.
    private let tickRate: TimeInterval = 1.0 / 20.0

    private weak var flightController: DJIFlightController?
    private var timer: Timer?
    private var pending = DJIVirtualStickFlightControlData()

    /// `true`, wenn gerade gebremst wird (Anti-Crash aktiv).
    private(set) var isBraking = false

    /// `true`, wenn Virtual-Stick-Modus aktiviert ist.
    private(set) var virtualStickEnabled = false

    /// Aktuelle Sticks des Piloten, -1...1 pro Achse.
    private(set) var manualPitch: Float = 0
    private(set) var manualRoll: Float = 0
    private(set) var manualYaw: Float = 0
    private(set) var manualThrottle: Float = 0

    /// Ob der Pilot gerade manuell steuert.
    private var manualActive = false

    init(flightController: DJIFlightController?) {
        self.flightController = flightController
        super.init()
    }

    // MARK: - Virtual-Stick-Modus

    /// Aktiviert den Virtual-Stick-Modus und stellt die Steuerarten ein.
    ///
    /// Geschwindigkeit statt Winkel: nur so bedeutet "0" wirklich "stehen
    /// bleiben" - im Winkelmodus wuerde die Drohne in die angegebene Richtung
    /// drehen statt zu schweben.
    func enableVirtualSticks(completion: ((Error?) -> Void)? = nil) {
        guard let controller = flightController else {
            completion?(FlightControlError.noFlightController)
            return
        }
        guard controller.isVirtualStickControlModeAvailable() else {
            completion?(FlightControlError.virtualSticksUnsupported)
            return
        }

        controller.verticalControlMode = .rawVelocity
        controller.rollPitchControlMode = .rawVelocity
        controller.yawControlMode = .rawAngularVelocity

        controller.setVirtualStickModeEnabled(true) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if error == nil { self.virtualStickEnabled = true }
                completion?(error)
            }
        }
    }

    /// Deaktiviert den Virtual-Stick-Modus wieder.
    func disableVirtualSticks(completion: ((Error?) -> Void)? = nil) {
        guard let controller = flightController else {
            completion?(FlightControlError.noFlightController)
            return
        }
        controller.setVirtualStickModeEnabled(false) { [weak self] error in
            DispatchQueue.main.async {
                self?.virtualStickEnabled = false
                self?.stopTimer()
                completion?(error)
            }
        }
    }

    // MARK: - Bremsen und Schweben

    /// Startet die Bremse: die Drohne bremst ab und schwebt an Ort und Stelle.
    ///
    /// Umgesetzt als "Nullgeschwindigkeit kommandieren" im Velocity-Modus.
    func startBraking() {
        guard !isBraking else { return }
        isBraking = true
        manualActive = false
        pending = DJIVirtualStickFlightControlData()
        pending.pitch = 0
        pending.roll = 0
        pending.yaw = 0
        pending.verticalThrottle = 0
        startTimer()
        NSLog("[DroneGuard] Anti-Crash: Bremse aktiv")
    }

    /// Beendet die Bremse. Die Drohne schwebt weiter, bis der Pilot steuert.
    func stopBraking() {
        guard isBraking else { return }
        isBraking = false
        pending = DJIVirtualStickFlightControlData()
        NSLog("[DroneGuard] Anti-Crash: Bremse geloest")
    }

    // MARK: - Manuelle Steuerung

    /// Setzt die Stickposition des Piloten. Wertebereich -1...1.
    ///
    /// `throttle` ist die vertikale Achse: negativ sinkt, positiv steigt.
    func setManualInput(pitch: Float, roll: Float, yaw: Float, throttle: Float) {
        manualPitch = pitch
        manualRoll = roll
        manualYaw = yaw
        manualThrottle = throttle
        manualActive = true
        // Die Bremse hat Vorrang, solange sie laeuft.
        if isBraking { return }
        pending.pitch = pitch
        pending.roll = roll
        pending.yaw = yaw
        pending.verticalThrottle = throttle
        startTimer()
    }

    /// Setzt alle Sticks auf Null (z. B. wenn der Finger den Bildschirm verlässt).
    func releaseManualInput() {
        manualPitch = 0
        manualRoll = 0
        manualYaw = 0
        manualThrottle = 0
        manualActive = false
        if !isBraking {
            pending = DJIVirtualStickFlightControlData()
        }
    }

    // MARK: - Rueckkehr

    /// Startet die Rueckkehr zum Startpunkt.
    ///
    /// Die Erkennung laeuft dabei weiter: steht ein Hindernis im Weg, kann die
    /// App den Rueckflug anhalten (siehe `AntiCrashCoordinator`).
    func startReturnHome(completion: ((Error?) -> Void)? = nil) {
        guard let controller = flightController else {
            completion?(FlightControlError.noFlightController)
            return
        }
        DroneGuardCompat.startGoHome(controller: controller) { error in
            DispatchQueue.main.async { completion?(error) }
        }
    }

    /// Bricht die Rueckkehr ab. Die Drohne schwebt an Ort und Stelle.
    func cancelReturnHome(completion: ((Error?) -> Void)? = nil) {
        guard let controller = flightController else {
            completion?(FlightControlError.noFlightController)
            return
        }
        DroneGuardCompat.cancelGoHome(controller: controller) { error in
            DispatchQueue.main.async { completion?(error) }
        }
    }

    /// Setzt die Rueckkehrhoehe in Metern.
    func setReturnHomeHeight(meters: Int, completion: ((Error?) -> Void)? = nil) {
        guard let controller = flightController else {
            completion?(FlightControlError.noFlightController)
            return
        }
        controller.setGoHomeHeightInMeters(UInt(meters)) { error in
            DispatchQueue.main.async { completion?(error) }
        }
    }

    // MARK: - Timer

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: tickRate, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard virtualStickEnabled, let controller = flightController else { return }
        var data = pending
        if !isBraking && !manualActive {
            // Ohne Bremse und ohne Piloteneingabe weiter null senden, damit die
            // Verbindung zum Flugcontroller nicht abreißt.
            data = DJIVirtualStickFlightControlData()
        }
        // Der Name geht ueber die Kompatibilitaetsschicht: der Swift-Importer
        // wuerde aus `sendVirtualStickFlightControlData:` ein `send(_:)` machen.
        DroneGuardCompat.sendVirtualStick(data: data, to: controller) { _ in }
    }
}

/// Fehler der Flugsteuerung.
enum FlightControlError: LocalizedError {
    case noFlightController
    case virtualSticksUnsupported

    var errorDescription: String? {
        switch self {
        case .noFlightController:
            return "Kein Flugcontroller verbunden."
        case .virtualSticksUnsupported:
            return "Diese Drohne unterstuetzt keine Virtual-Stick-Steuerung."
        }
    }
}
