import Foundation
import DJISDK

/// Rueckmeldungen ueber Registrierung und Verbindung.
protocol DJIConnectionManagerDelegate: AnyObject {
    func djiRegistrationDidFinish(error: Error?)
    func djiProductDidConnect(product: DJIBaseProduct)
    func djiProductDidDisconnect()
    func djiProductDidChange(product: DJIBaseProduct?)
}

/// Verwaltet Registrierung, Verbindung und die Komponenten-Zugriffe.
///
/// Der App-Key steht in der Info.plist unter `DJISDKAppKey` - so wie es das
/// MSDK verlangt. Registration muss erfolgreich sein, bevor eine Drohne
/// angesprochen werden kann.
final class DJIConnectionManager: NSObject {

    weak var delegate: DJIConnectionManagerDelegate?

    /// Das verbundene Produkt, falls vorhanden.
    private(set) var product: DJIBaseProduct?

    /// Die Drohne (nil, wenn etwas anderes verbunden ist).
    var aircraft: DJIAircraft? { product as? DJIAircraft }

    /// Die Kamera der Drohne.
    var camera: DJICamera? { aircraft?.cameras?.first }

    /// Das Gimbal der Drohne.
    var gimbal: DJIGimbal? { aircraft?.gimbals?.first }

    /// Der Flugcontroller.
    var flightController: DJIFlightController? { aircraft?.flightController }

    /// Die Fernsteuerung (RC-N1).
    var remoteController: DJIRemoteController? { aircraft?.remoteController }

    /// `true`, wenn der Flugcontroller Virtual-Stick-Steuerung unterstuetzt.
    var supportsVirtualSticks: Bool {
        flightController?.isVirtualStickControlModeAvailable() ?? false
    }

    /// Erkennt, ob das verbundene Produkt zur Ziel-Drohne gehoert.
    ///
    /// Wichtig: MSDK V4 fuehrt die Mini 2 SE unter dem Produktnamen
    /// "DJI Mini 2". Es gibt keinen eigenen "Mini 2 SE"-Eintrag, deshalb wird
    /// auf die Modellnamen der Produktfamilie geprueft.
    var isTargetAircraft: Bool {
        guard let aircraft else { return false }
        let model = aircraft.model ?? ""
        if DroneProfile.supportedProductNames.contains(where: { model.contains($0) }) { return true }
        return model.contains("Mini 2")
    }

    /// Startet die Registrierung. Der Key kommt aus der Info.plist.
    func startRegistration() {
        DJISDKManager.registerApp(with: self)
    }

    /// Startet die Verbindung zur Drohne ueber die USB-Verbindung am RC-N1.
    @discardableResult
    func startConnection() -> Bool {
        DJISDKManager.startConnectionToProduct()
    }
}

// MARK: - DJISDKManagerDelegate

extension DJIConnectionManager: DJISDKManagerDelegate {

    func appRegisteredWithError(_ error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let error {
                NSLog("[DroneGuard] App-Registrierung fehlgeschlagen: \(error.localizedDescription)")
            } else {
                NSLog("[DroneGuard] App-Registrierung erfolgreich")
            }
            self.delegate?.djiRegistrationDidFinish(error: error)
        }
    }

    func productConnected(_ product: DJIBaseProduct?) {
        guard let product else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSLog("[DroneGuard] Produkt verbunden: \(product.model ?? "?")")
            self.product = product
            self.delegate?.djiProductDidConnect(product: product)
        }
    }

    func productDisconnected() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            NSLog("[DroneGuard] Produkt getrennt")
            self.product = nil
            self.delegate?.djiProductDidDisconnect()
        }
    }

    func productChanged(_ product: DJIBaseProduct?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.product = product
            self.delegate?.djiProductDidChange(product: product)
        }
    }

    func didUpdateDatabaseDownloadProgress(_ progress: Progress) {
        // Fortschrittsanzeige kann hier optional erfolgen
    }
}
