import Foundation
import DJISDK

/// Steuerung des Gimbal der Mini 2 SE.
///
/// Das Gimbal ist fuer die Hindernis-Erkennung wichtig, weil davon abhaengt,
/// welcher Teil des Bildes ueberhaupt der Fluchtweg ist: der Boden vor der
/// Drohne verschiebt sich im Bild, wenn die Kamera geneigt wird. Die genaue
/// Rechnung steht in `FlightCorridor` (gemeinsamer Kern).
final class GimbalService: NSObject {

    /// Fehler der Gimbal-Steuerung.
    enum GimbalError: LocalizedError {
        case noGimbal

        var errorDescription: String? {
            switch self {
            case .noGimbal:
                return "Kein Gimbal verbunden."
            }
        }
    }

    /// Aktuelle Neigung in Grad. 0 = waagerecht, -90 = senkrecht nach unten.
    private(set) var pitchDegrees: Double = 0

    /// Der aktuelle Gimbal-Modus.
    private(set) var currentMode: DJIGimbalMode?

    /// Wird bei jeder Aenderung der Neigung aufgerufen.
    var onPitchChanged: ((Double) -> Void)?

    private weak var gimbal: DJIGimbal?

    init(gimbal: DJIGimbal?) {
        self.gimbal = gimbal
        super.init()
    }

    /// Beginnt, den Gimbal-Zustand zu beobachten.
    func start() {
        gimbal?.delegate = self
    }

    /// Beendet die Beobachtung.
    func stop() {
        if gimbal?.delegate === self {
            gimbal?.delegate = nil
        }
    }

    // MARK: - Modi

    /// stellt den Gimbal-Modus ein (Free, FPV, YawFollow).
    func setMode(_ mode: DJIGimbalMode, completion: ((Error?) -> Void)? = nil) {
        guard let gimbal else {
            completion?(GimbalError.noGimbal)
            return
        }
        gimbal.setMode(mode) { error in
            DispatchQueue.main.async {
                if error == nil { self.currentMode = mode }
                completion?(error)
            }
        }
    }

    /// "Nur Gier folgt der Drohne" - der Standard fuer den Flugbetrieb.
    /// Das Gimbal richtet sich nach der Flugrichtung aus, die Neigung
    /// bleibt, wo der Pilot sie gestellt hat.
    func enableYawFollow(completion: ((Error?) -> Void)? = nil) {
        setMode(.rawYawFollow, completion: completion)
    }

    /// Der Pilot steuert das Gimbal selbst ueber die RC.
    func enableFreeMode(completion: ((Error?) -> Void)? = nil) {
        setMode(.rawFree, completion: completion)
    }

    // MARK: - Neigung

    /// Neigt das Gimbal so, dass es in eine feste absolute Lage schaut?
    ///
    /// - Parameter degrees: Zielneigung in Grad (0 = waagerecht,
    ///   -90 = senkrecht nach unten).
    /// - Parameter duration: Dauer der Bewegung in Sekunden.
    func setAbsolutePitch(degrees: Double, duration: TimeInterval = 1.5, completion: ((Error?) -> Void)? = nil) {
        guard let gimbal else {
            completion?(GimbalError.noGimbal)
            return
        }

        let rotation = DroneGuardCompat.makeGimbalRotation(
            pitch: NSNumber(value: degrees),
            roll: nil,
            yaw: nil,
            time: duration,
            mode: DJIGimbalRotationMode.rawAbsoluteAngle.rawValue,
            ignore: true
        )

        DroneGuardCompat.rotate(gimbal: gimbal, rotation: rotation) { error in
            DispatchQueue.main.async { completion?(error) }
        }
    }

    /// Faengt den aktuellen Blickwinkel fuer die Flugrichtung ein.
    ///
    /// - Returns: `true`, wenn das Gimbal nach unten schaut.
    var isLookingDown: Bool { pitchDegrees <= -20 }
}

// MARK: - DJIGimbalDelegate

extension GimbalService: DJIGimbalDelegate {

    func gimbal(_ gimbal: DJIGimbal, didUpdateState state: DJIGimbalState) {
        let pitch = Double(state.attitudeInDegrees.pitch)
        guard abs(pitch - pitchDegrees) > 0.5 else { return }
        pitchDegrees = pitch
        currentMode = state.mode

        DispatchQueue.main.async { [weak self] in
            self?.onPitchChanged?(pitch)
        }
    }
}
