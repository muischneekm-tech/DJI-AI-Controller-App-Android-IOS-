import Foundation

/// Sicherheitsrelevante Zustaende des Anti-Crash-Automaten.
enum AlertLevel: String {
    case clear
    case warn
    case critical
}

/// Ein Erkennungsergebnis eines lokalen Detektors (Vision-Framework).
struct LocalDetection {
    var label: String
    var box: CGRect          // in Pixeln, Ursprung oben links
    var confidence: Double
    var realHeightM: Double? // falls der Detektor die Klasse kennt
}

/// Ein Erkennungsergebnis des LLM (OpenRouter).
struct LlmDetection {
    var label: String
    var distanceM: Double
    var realHeightM: Double?
    var confidence: Double
    var hazard: Bool
    var description: String
}

/// Ergebnis einer LLM-Analyse.
struct VisionAnalysis {
    var objects: [LlmDetection]
    var nearest: LlmDetection?
    var hazard: Bool
    var summary: String
}

/// Schwellen und Parameter des Anti-Crash-Systems.
struct Thresholds {
    var warnDistM: Double = 12.0
    var criticalDistM: Double = 6.0
    var rthDistM: Double = 3.0
    var clearFactor: Double = 1.25
    var criticalFrames: Int = 2
    var minDistanceM: Double = 0.5
    var maxDistanceM: Double = 200.0
    var unknownObjectSizeM: Double = 1.0
    var llmIntervalMs: Int = 1500
    var llmIntervalCriticalMs: Int = 500
    var minFrameIntervalMs: Int = 100
    var maxBoxesPerFrame: Int = 8
}

/// Ergebnis eines Schritts des Anti-Crash-Automaten.
struct AntiCrashResult {
    var level: AlertLevel
    var braking: Bool
    var changed: Bool
    var brakeChanged: Bool
    var reason: String?
    var distanceM: Double?
}

/// Anti-Crash-Kern.
///
/// Swift-Port von `drone-guardian/core/detection-core.js`. Die Logik ist
/// identisch; die JS-Fassung ist durch Unit-Tests abgesichert und dient als
/// Referenz fuer beide Ports.
///
/// Wichtig fuer die Sicherheit: Der Zustandsautomat haelt seine Stufe, solange
/// keine Messung vorliegt. Ein Detectorausfall darf die Bremse nicht loesen.
final class AntiCrashController {

    let thresholds: Thresholds

    private(set) var level: AlertLevel = .clear
    private(set) var braking = false
    private(set) var lastDistanceM: Double?
    private(set) var lastReason: String?

    private var criticalStreak = 0

    init(thresholds: Thresholds = Thresholds()) {
        self.thresholds = thresholds
    }

    /// Fuettert eine Distanzmessung ein und liefert den neuen Zustand.
    @discardableResult
    func update(distanceM: Double?, label: String? = nil) -> AntiCrashResult {
        let previousLevel = level
        let previousBraking = braking

        guard let distanceM, distanceM.isFinite else {
            // Keine Messung: Zustand, Bremse und Streak halten. Ein Reset des
            // Streaks wuerde beim naechsten kritischen Frame die Bremse kurz
            // loesen, ohne dass der Weg frei ist.
            lastReason = "keine Messung"
            return AntiCrashResult(level: level,
                                   braking: braking,
                                   changed: false,
                                   brakeChanged: false,
                                   reason: lastReason,
                                   distanceM: lastDistanceM)
        }

        lastDistanceM = distanceM

        if distanceM < thresholds.criticalDistM {
            criticalStreak += 1
        } else {
            criticalStreak = 0
        }

        // Aufloesen braucht mehr Abstand als das Ausloesen (Hysterese).
        switch level {
        case .clear:
            if distanceM < thresholds.criticalDistM { level = .critical }
            else if distanceM < thresholds.warnDistM { level = .warn }
        case .warn:
            if distanceM < thresholds.criticalDistM { level = .critical }
            else if distanceM > thresholds.warnDistM * thresholds.clearFactor { level = .clear }
        case .critical:
            if distanceM > thresholds.criticalDistM * thresholds.clearFactor {
                level = distanceM < thresholds.warnDistM * thresholds.clearFactor ? .warn : .clear
            }
        }

        // Erst ab dem zweiten aufeinanderfolgenden kritischen Frame bremsen -
        // ein einzelner Fehltreffer (Reflexion, Rauschen) soll nicht ausloesen.
        let shouldBrake = level == .critical && criticalStreak >= thresholds.criticalFrames
        braking = shouldBrake

        var reason: String?
        if shouldBrake {
            reason = "\(label ?? "Hindernis") ca. \(String(format: "%.1f", distanceM)) m - Bremse aktiv"
        } else if level == .warn {
            reason = "\(label ?? "Hindernis") ca. \(String(format: "%.1f", distanceM)) m"
        }
        lastReason = reason

        return AntiCrashResult(level: level,
                               braking: braking,
                               changed: level != previousLevel,
                               brakeChanged: braking != previousBraking,
                               reason: reason,
                               distanceM: lastDistanceM)
    }

    /// Setzt den Automaten zurueck, z. B. wenn der Pilot die Steuerung uebernimmt.
    func reset() {
        level = .clear
        criticalStreak = 0
        braking = false
        lastDistanceM = nil
        lastReason = nil
    }
}

/// Geometrie-Werkzeuge fuer die monokulare Distanzschaetzung.
enum DistanceEstimator {

    /// Pinhole-Modell: Distanz eines Objekts aus seiner Bildhoehe.
    ///
    ///   f_px = (H_px / 2) / tan(vFov / 2)
    ///   d    = f_px * H_m / h_px
    static func distanceFromBox(frameHeightPx: Double,
                                 vFovDeg: Double,
                                 boxHeightPx: Double,
                                 realHeightM: Double) -> Double {
        guard frameHeightPx > 0, vFovDeg > 0, boxHeightPx > 0, realHeightM > 0 else {
            return .nan
        }
        let focalPx = (frameHeightPx / 2) / tan(vFovDeg * .pi / 360)
        return (focalPx * realHeightM) / boxHeightPx
    }

    /// Schaetzt die Distanz eines Detektor-Treffers und klemmt auf Min/Max.
    static func estimateDistance(box: CGRect,
                                 frameHeightPx: Double,
                                 vFovDeg: Double,
                                 realHeightM: Double,
                                 minM: Double = 0.5,
                                 maxM: Double = 200) -> Double? {
        let raw = distanceFromBox(frameHeightPx: frameHeightPx,
                                  vFovDeg: vFovDeg,
                                  boxHeightPx: box.height,
                                  realHeightM: realHeightM)
        guard raw.isFinite else { return nil }
        return min(maxM, max(minM, raw))
    }

    /// Verschmilzt lokale und LLM-Distanz zu einer *sicheren* Distanz.
    ///
    /// Im Zweifel gewinnt die kleinere Distanz: ein Objekt, das zu weit weg
    /// eingeschuetzt wird, ist gefaehrlicher als eines, das zu nah eingeschuetzt
    /// wird - im zweiten Fall bremst die Drohne nur unnoetig.
    static func fuseDistances(local: (distanceM: Double, confidence: Double)?,
                               llm: (distanceM: Double, confidence: Double)?) -> (distanceM: Double, source: String)? {
        struct Candidate { let src: String; let d: Double; let c: Double }
        var candidates: [Candidate] = []
        if let local, local.distanceM.isFinite {
            candidates.append(Candidate(src: "local", d: local.distanceM, c: local.confidence))
        }
        if let llm, llm.distanceM.isFinite {
            candidates.append(Candidate(src: "llm", d: llm.distanceM, c: llm.confidence))
        }
        guard !candidates.isEmpty else { return nil }

        // Mindestens 0.25, damit ein schlecht kalibriertes LLM nicht alles dominiert.
        func score(_ x: Candidate) -> Double { x.c * 0.75 + 0.25 }

        let best = candidates.max { score($0) < score($1) }!
        let smallest = candidates.min { $0.d < $1.d }!

        let spread: Double
        if candidates.count > 1 {
            let a = candidates[0].d, b = candidates[1].d
            spread = abs(a - b) / max(a, b)
        } else {
            spread = 0
        }

        let chosen = (candidates.count > 1 && spread > 0.4) ? smallest : best
        return (chosen.d, chosen.src)
    }
}

/// Der *Fluchtweg* im Bild - der Bereich, in dem ein Hindernis die Drohne
/// treffen wuerde.
///
/// Der Gimbal dreht die Kamera, und damit verschiebt sich der Boden vor der
/// Drohne im Bild:
///
/// - Der Bildpunkt des Horizonts (also der Flugrichtung) liegt um den
///   Neigungswinkel `theta` *oberhalb* der Bildmitte.
/// - Der Punkt direkt unter der Drohne (Nadir) liegt um `90 - theta`
///   *unterhalb* der Bildmitte.
///
/// Dazwischen liegt der Boden *vor* der Drohne - das ist der Fluchtweg.
/// Waagerecht ist zusaetzlich ein Rand ueber dem Horizont wichtig: dort
/// stehen die weit entfernten Hindernisse.
///
/// Port von `corridorRect()` in `drone-guardian/core/detection-core.js`.
enum FlightCorridor {

    /// - Parameter gimbalPitchDeg: Neigung des Gimbal, 0 = waagerecht,
    ///   -90 = senkrecht nach unten.
    /// - Returns: Der Fluchtweg in Pixeln (Ursprung oben links).
    static func rect(gimbalPitchDeg: Double,
                     frameWidthPx: Double,
                     frameHeightPx: Double,
                     vFovDeg: Double) -> CGRect {
        let vFov = vFovDeg > 0 ? vFovDeg : 44.3
        // Neigung nach unten in Grad, 0...90.
        let down = min(90, max(0, -gimbalPitchDeg))

        let horizonY = 0.5 - down / vFov        // Bildzeile des Horizonts
        let nadirY = 0.5 + (90 - down) / vFov   // Bildzeile unter der Drohne

        // Rand ueber dem Horizont: dort stehen die weit entfernten Hindernisse.
        var top = max(0, min(1, horizonY - 0.15))
        var bottom = max(0, min(1, nadirY))
        if bottom <= top {
            // Sollte nicht vorkommen, aber ein leerer Fluchtweg waere gefaehrlich.
            top = 0.3
            bottom = 0.7
        }

        // Nur der mittlere Bildteil: seitlich davon liegt der Boden neben
        // der Flugrichtung, nicht in ihr.
        let left = 0.2
        let right = 0.8

        return CGRect(x: left * frameWidthPx,
                      y: top * frameHeightPx,
                      width: (right - left) * frameWidthPx,
                      height: (bottom - top) * frameHeightPx)
    }
}
