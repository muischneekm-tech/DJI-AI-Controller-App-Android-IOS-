import Foundation
import CoreVideo
import Vision

/// Lokale, auf dem Geraet laufende Objekt-Erkennung.
///
/// Ziel ist nicht, Objekte zu *classifizieren* - das macht das LLM. Der
/// lokale Detektor liefert schnell Kandidaten: Rechtecke (Strukturen wie
/// Baeume, Waende, Gebaeude) und auffaellige Vordergrundregionen. Aus
/// Groesse und Position im Bild wird die Entfernung geschaetzt.
///
/// Verwendet werden zwei Vision-Requests, weil Vision kein fertiges
/// Objektmodell liefert:
///
/// - `VNDetectRectanglesRequest` findet geometrisch klar abgegrenzte
///   Strukturen.
/// - `VNGenerateObjectnessBasedSaliencyImageRequest` findet Regionen, die
///   sich vom Hintergrund abheben - das faengt Objekte ab, die keine
///   Rechteckform haben (Personen, Tiere, Fahrzeuge).
///
/// Beide Requests liefern nur Bounding-Boxen, keine Klassen. Die
/// semantische Zuordnung kommt spaeter vom LLM.
final class ObjectDetector {

    /// Mindestkonfidenz, ab der ein Rechteck weitergegeben wird.
    private let minimumRectangleConfidence: Float = 0.45

    /// Konfidenz, mit der Saliency-Regionen gewertet werden.
    ///
    /// Bewusst niedrig: Saliency ist ein Hinweis, kein Beweis. Die
    /// eigentliche Entfernungsguete kommt erst durch die Verschmelzung mit
    /// dem LLM zustande.
    private let saliencyConfidence: Double = 0.35

    private let rectangleRequest: VNDetectRectanglesRequest
    private let saliencyRequest: VNGenerateObjectnessBasedSaliencyImageRequest

    init() {
        let rectangle = VNDetectRectanglesRequest()
        rectangle.maximumObservations = 12
        rectangle.minimumConfidence = minimumRectangleConfidence
        // Seitenverhaeltnis ist immer <= 1 (kurze zu lange Seite).
        rectangle.minimumAspectRatio = 0.2
        rectangle.maximumAspectRatio = 1.0
        // Mindestens 3 % der Bildflaeche, sonst sind es Rauschkanten.
        rectangle.minimumSize = 0.03
        rectangle.quadratureTolerance = 30
        self.rectangleRequest = rectangle

        self.saliencyRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
    }

    /// Erkennt Kandidaten in einem Frame.
    ///
    /// - Parameter pixelBuffer: YUV420 bi-planar aus dem VideoPreviewer.
    /// - Returns: Die Kandidaten, sortiert von gross nach klein. Die
    ///   Bounding-Boxen liegen in Pixeln mit Ursprung oben links.
    func detect(in pixelBuffer: CVPixelBuffer, maxResults: Int = 8) -> [LocalDetection] {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        guard width > 0, height > 0 else { return [] }

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        var results: [LocalDetection] = []

        // 1. Rechtecke
        do {
            try handler.perform([rectangleRequest])
            for observation in (rectangleRequest.results ?? []) {
                let box = Self.pixelRect(from: observation.boundingBox, width: width, height: height)
                guard box.width > 1, box.height > 1 else { continue }
                results.append(LocalDetection(label: "structure",
                                              box: box,
                                              confidence: Double(observation.confidence),
                                              realHeightM: nil))
            }
        } catch {
            NSLog("[DroneGuard] Rechteck-Erkennung fehlgeschlagen: \(error.localizedDescription)")
        }

        // 2. Saliency
        do {
            try handler.perform([saliencyRequest])
            if let salient = saliencyRequest.results?.first {
                for observation in (salient.salientObjects ?? []) {
                    let box = Self.pixelRect(from: observation.boundingBox, width: width, height: height)
                    guard box.width > 1, box.height > 1 else { continue }
                    results.append(LocalDetection(label: "object",
                                                  box: box,
                                                  confidence: saliencyConfidence,
                                                  realHeightM: nil))
                }
            }
        } catch {
            NSLog("[DroneGuard] Saliency-Erkennung fehlgeschlagen: \(error.localizedDescription)")
        }

        // Groessere Objekte zuerst: sie sind nah am Objekt und damit
        // relevanter als kleine Dinge am Bildrand.
        results.sort { $0.box.height > $1.box.height }
        return Array(results.prefix(maxResults))
    }

    /// Rechnet eine normalisierte Vision-Box in Pixelkoordinaten um.
    ///
    /// Vision liefert die Box mit Ursprung unten links, Pixelkoordinaten
    /// haben den Ursprung oben links. `VNImageRectForNormalizedRect`
    /// erledigt genau diese Umrechnung.
    private static func pixelRect(from normalized: CGRect, width: Int, height: Int) -> CGRect {
        VNImageRectForNormalizedRect(normalized, width, height)
    }
}
