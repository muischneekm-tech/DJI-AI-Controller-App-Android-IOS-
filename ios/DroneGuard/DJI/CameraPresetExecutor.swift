import Foundation
import DJISDK

/// Fuehrt die Kamera-Presets aus.
///
/// Die Presets sind in `camera-presets.json` als plattformneutrale Aktions-
/// listen beschrieben. Dieser Executor uebersetzt sie in MSDK-Aufrufe.
///
/// Zwei Kamera-Wege werden bedient:
///
/// - **Flat Mode** (neuere Kameras): `setFlatMode:` setzt den Modus in
///   einem Aufruf.
/// - **Classic Mode** (aeltere Kameras wie der Mini 2): zuerst
///   `setMode:`, dann `setShootPhotoMode:`.
///
/// Welcher Weg passt, entscheidet `isFlatCameraModeSupported()`.
final class CameraPresetExecutor {

    /// Fehler beim Ausfuehren eines Presets.
    enum PresetError: LocalizedError {
        case noCamera
        case unsupported(String)
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .noCamera:
                return "Keine Kamera verbunden."
            case .unsupported(let what):
                return "\(what) wird von dieser Kamera nicht unterstuetzt."
            case .failed(let what):
                return "\(what) fehlgeschlagen."
            }
        }
    }

    private weak var camera: DJICamera?
    private weak var gimbalService: GimbalService?
    private let missionControl: DJIMissionControl?

    /// Der zuletzt ausgefuehrte Preset-Name (fuer die Anzeige).
    private(set) var activePresetName: String?

    init(camera: DJICamera?, gimbalService: GimbalService?, missionControl: DJIMissionControl? = nil) {
        self.camera = camera
        self.gimbalService = gimbalService
        self.missionControl = missionControl ?? DJISDKManager.missionControl()
    }

    /// Fuehrt alle Aktionen eines Presets nacheinander aus.
    ///
    /// - Parameter completion: Wird mit einer Fehlermeldung aufgerufen, wenn
    ///   etwas schiefgeht, sonst mit `nil`.
    func apply(_ preset: CameraPreset, completion: @escaping (String?) -> Void) {
        activePresetName = preset.name
        var index = 0

        func step() {
            guard index < preset.actions.count else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let action = preset.actions[index]
            index += 1

            perform(action) { error in
                if let error {
                    DispatchQueue.main.async { completion(error.localizedDescription) }
                    return
                }
                step()
            }
        }

        step()
    }

    // MARK: - Einzelaktionen

    private func perform(_ action: PresetAction, completion: @escaping (Error?) -> Void) {
        switch action.type {

        case "cameraMode":
            applyCameraMode(action.value.stringValue ?? "video", completion: completion)

        case "videoResolution":
            guard let resolution = Self.resolution(for: action.value.stringValue ?? "") else {
                completion(PresetError.unsupported("Aufloesung \(action.value.stringValue ?? "")"))
                return
            }
            // Die Bildrate wird mit der Aufloesung gemeinsam gesetzt. Hier
            // wird ein Platzhalter benutzt, wenn die Bildrate nicht
            // mitkommt - die eigentliche Bildrate setzt die naechste Aktion.
            let frameRate = Self.frameRate(for: "30") ?? .raw30
            let settings = DJICameraVideoResolutionAndFrameRate(resolution: resolution, frameRate: frameRate)
            withCamera({ camera in
                camera.setVideoResolutionAndFrameRate(settings) { error in
                    completion(error)
                }
            }, completion: completion)

        case "videoFrameRate":
            guard let frameRate = Self.frameRate(for: action.value.stringValue ?? "") else {
                completion(PresetError.unsupported("Bildrate \(action.value.stringValue ?? "")"))
                return
            }
            // Die aktuelle Aufloesung wird nicht ausgelesen - der
            // Preset-Aufbau setzt die Aufloesung direkt davor. 2.7K ist der
            // Default der Mini 2 SE.
            let resolution = Self.resolution(for: "2720x1530")!
            let settings = DJICameraVideoResolutionAndFrameRate(resolution: resolution, frameRate: frameRate)
            withCamera({ camera in
                camera.setVideoResolutionAndFrameRate(settings) { error in
                    completion(error)
                }
            }, completion: completion)

        case "photoMode":
            applyPhotoMode(action.value.stringValue ?? "single", completion: completion)

        case "photoFormat":
            guard action.value.stringValue == "jpeg" else {
                completion(PresetError.unsupported("Format \(action.value.stringValue ?? "")"))
                return
            }
            withCamera({ camera in
                camera.setPhotoFileFormat(.rawJPEG) { error in
                    completion(error)
                }
            }, completion: completion)

        case "timedShotCountdown":
            let seconds = action.value.numberValue ?? 10
            // `DJICameraPhotoTimeIntervalSettings` ist eine C-Struktur:
            // `captureCount` ist uint8_t, `timeIntervalInSeconds` ist uint16_t.
            var settings = DJICameraPhotoTimeIntervalSettings()
            // Der MSDK akzeptiert fuer captureCount nur 2...255 - 2 ist das
            // kleinste zulaessige Intervall, die Kamera nimmt also zwei Bilder
            // im Abstand des Intervalls auf.
            settings.captureCount = 2
            settings.timeIntervalInSeconds = UInt16(max(1, seconds))
            withCamera({ camera in
                camera.setPhotoTimeIntervalSettings(settings) { error in
                    completion(error)
                }
            }, completion: completion)

        case "quickshotType":
            applyQuickShot(action.value.stringValue ?? "circle", completion: completion)

        case "gimbalMode":
            applyGimbalMode(action.value.stringValue ?? "yaw_follow", completion: completion)

        case "gimbalPitch":
            let degrees = action.value.numberValue ?? 0
            guard let gimbalService else {
                completion(PresetError.failed("Gimbal"))
                return
            }
            gimbalService.setAbsolutePitch(degrees: degrees) { error in
                completion(error)
            }

        case "exposureMode":
            let mode: DJICameraExposureMode = (action.value.stringValue == "manual") ? .rawManual : .rawProgram
            withCamera({ camera in
                camera.setExposureMode(mode) { error in
                    completion(error)
                }
            }, completion: completion)

        case "iso":
            guard let iso = Self.iso(for: action.value.numberValue ?? 100) else {
                completion(PresetError.unsupported("ISO \(action.value.numberValue ?? 0)"))
                return
            }
            withCamera({ camera in
                camera.setISO(iso) { error in
                    completion(error)
                }
            }, completion: completion)

        case "shutterSpeed":
            guard let speed = Self.shutterSpeed(for: action.value.stringValue ?? "") else {
                completion(PresetError.unsupported("Belichtungszeit \(action.value.stringValue ?? "")"))
                return
            }
            withCamera({ camera in
                camera.setShutterSpeed(speed) { error in
                    completion(error)
                }
            }, completion: completion)

        case "whiteBalance":
            guard action.value.stringValue == "auto",
                  let whiteBalance = DJICameraWhiteBalance(preset: .rawAuto) else {
                completion(PresetError.unsupported("Weissabgleich \(action.value.stringValue ?? "")"))
                return
            }
            withCamera({ camera in
                camera.setWhiteBalance(whiteBalance) { error in
                    completion(error)
                }
            }, completion: completion)

        case "exposureCompensation":
            guard let compensation = Self.exposureCompensation(for: action.value.numberValue ?? 0) else {
                completion(PresetError.unsupported("Belichtungskorrektur"))
                return
            }
            withCamera({ camera in
                camera.setExposureCompensation(compensation) { error in
                    completion(error)
                }
            }, completion: completion)

        default:
            // Unbekannte Aktionen werden ignoriert: die Preset-Datei ist
            // plattformneutral und darf mehr enthalten, als eine App
            // umsetzt.
            completion(nil)
        }
    }

    // MARK: - Hilfsfunktionen

    private func withCamera(_ body: @escaping (DJICamera) -> Void, completion: @escaping (Error?) -> Void) {
        guard let camera else {
            completion(PresetError.noCamera)
            return
        }
        body(camera)
    }

    private func applyCameraMode(_ mode: String, completion: @escaping (Error?) -> Void) {
        withCamera({ camera in
            switch mode {
            case "photo":
                if camera.isFlatCameraModeSupported() {
                    // Im Flat Mode setzt `setFlatMode:` Modus *und*
                    // Aufnahmemodus in einem Aufruf.
                    camera.setFlatMode(.rawPhotoSingle) { error in
                        completion(error)
                    }
                } else {
                    camera.setMode(.rawShootPhoto) { error in
                        completion(error)
                    }
                }
            default:
                // Video und QuickShot (ein Flugmanoever) filmen.
                camera.setMode(.rawRecordVideo) { error in
                    completion(error)
                }
            }
        }, completion: completion)
    }

    private func applyPhotoMode(_ mode: String, completion: @escaping (Error?) -> Void) {
        withCamera({ camera in
            let flat = camera.isFlatCameraModeSupported()

            if flat {
                let flatMode: DJIFlatCameraMode
                switch mode {
                case "aeb": flatMode = .rawPhotoAEB
                case "timed": flatMode = .rawPhotoInterval
                case "panorama_wide", "panorama_sphere": flatMode = .rawPhotoPanorama
                default: flatMode = .rawPhotoSingle
                }
                camera.setFlatMode(flatMode) { error in
                    completion(error)
                }
                return
            }

            // Classic Mode: erst in den Foto-Modus, dann den Aufnahmemodus.
            camera.setMode(.rawShootPhoto) { error in
                if let error {
                    completion(error)
                    return
                }

                let shootMode: DJICameraShootPhotoMode
                switch mode {
                case "aeb": shootMode = .rawAEB
                case "timed": shootMode = .rawInterval
                case "panorama_wide", "panorama_sphere": shootMode = .rawPanorama
                default: shootMode = .rawSingle
                }

                camera.setShootPhotoMode(shootMode) { error in
                    if let error {
                        completion(error)
                        return
                    }
                    // Panorama-Art und AEB-Zahl gehoeren zum Aufnahmemodus.
                    if mode == "panorama_wide" {
                        camera.setPhotoPanoramaMode(.raw3x1) { error in
                            completion(error)
                        }
                    } else if mode == "panorama_sphere" {
                        camera.setPhotoPanoramaMode(.rawSphere) { error in
                            completion(error)
                        }
                    } else if mode == "aeb" {
                        camera.setPhotoAEBCount(.raw3) { error in
                            completion(error)
                        }
                    } else {
                        completion(nil)
                    }
                }
            }
        }, completion: completion)
    }

    private func applyGimbalMode(_ mode: String, completion: @escaping (Error?) -> Void) {
        guard let gimbalService else {
            completion(PresetError.failed("Gimbal"))
            return
        }
        switch mode {
        case "locked":
            // FPV-Modus: das Gimbal ist starr mit der Drohne verbunden.
            gimbalService.setMode(.rawFPV) { error in
                completion(error)
            }
        default:
            gimbalService.setMode(.rawYawFollow) { error in
                completion(error)
            }
        }
    }

    private func applyQuickShot(_ type: String, completion: @escaping (Error?) -> Void) {
        guard let trackOperator = missionControl?.activeTrackMissionOperator() else {
            completion(PresetError.unsupported("QuickShot"))
            return
        }

        let mission = DJIActiveTrackMission()
        mission.mode = .rawQuickShot
        switch type {
        case "rocket": mission.quickShotMode = .rawRocket
        case "dronie": mission.quickShotMode = .rawDronie
        case "helix": mission.quickShotMode = .rawHelix
        default: mission.quickShotMode = .rawCircle
        }

        // Ohne Ziel gibt der Operator einen Fehler zurueck - das ist eine
        // normale Situation, kein Absturz.
        if let reason = trackOperator.canStart(mission) {
            completion(PresetError.unsupported("QuickShot (\(reason.localizedDescription))"))
            return
        }

        trackOperator.start(mission) { error in
            completion(error)
        }
    }

    // MARK: - Wertzuordnungen

    static func resolution(for value: String) -> DJICameraVideoResolution? {
        switch value {
        case "2720x1530": return .raw2720x1530
        case "1920x1080": return .raw1920x1080
        default: return nil
        }
    }

    static func frameRate(for value: String) -> DJICameraVideoFrameRate? {
        switch value {
        case "25": return .raw25
        case "30": return .raw30
        case "60": return .raw60
        default: return nil
        }
    }

    static func iso(for value: Double) -> DJICameraISO? {
        switch Int(value) {
        case 100: return .raw100
        case 200: return .raw200
        case 400: return .raw400
        case 800: return .raw800
        case 1600: return .raw1600
        case 3200: return .raw3200
        case 6400: return .raw6400
        default: return nil
        }
    }

    static func shutterSpeed(for value: String) -> DJICameraShutterSpeed? {
        switch value {
        case "1/1000": return .raw1_1000
        case "1/250": return .raw1_250
        default: return nil
        }
    }

    /// Bildet eine EV-Angabe auf den naechsten MSDK-Wert ab.
    ///
    /// Das MSDK kennt nur diskrete Stufen (N50 ... P50 in Schritten von
    /// etwa 0.3 EV). Deshalb wird der naechstgelegene Wert gewaehlt.
    static func exposureCompensation(for ev: Double) -> DJICameraExposureCompensation? {
        switch ev {
        case ..<(-0.4): return .rawN50
        case ..<(-0.2): return .rawN33
        case ..<0.05: return .rawN00
        case ..<0.8: return .rawP13
        case ..<1.1: return .rawP23
        case ..<1.6: return .rawP33
        case ..<2.4: return .rawP50
        default: return nil
        }
    }
}
