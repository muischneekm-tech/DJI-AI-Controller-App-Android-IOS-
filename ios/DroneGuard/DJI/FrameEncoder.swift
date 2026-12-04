import Foundation
import CoreImage
import CoreVideo
import UIKit

/// Erzeugt aus einem Video-Frame ein JPEG, das als Base64 an das LLM
/// geschickt werden kann.
///
/// Der Frame wird vorher verkleinert: das spart Tokens (das Bild wird ja
/// als Text kodiert uebertragen) und beschleunigt die Analyse. Fuer die
/// Entfernungsfrage reicht eine Aufloesung von rund 700 Pixeln Breite
/// voellig aus - die Distanz wird aus der relativen Groesse im Bild
/// geschaetzt, nicht aus Details.
enum FrameEncoder {

    /// Gemeinsamer Core-Image-Kontext. Eigene Kontexte sind teuer.
    private static let context: CIContext = {
        CIContext(options: [.cacheIntermediates: false])
    }()

    /// Kodiert den Frame als Base64-kodiertes JPEG.
    ///
    /// - Parameters:
    ///   - pixelBuffer: Der YUV420-Frame aus dem VideoPreviewer.
    ///   - maxDimension: Laengste Kante des Ergebnisbildes in Pixeln.
    ///   - quality: JPEG-Qualitaet (0...1).
    /// - Returns: Base64 ohne Praefix, oder `nil` wenn die Kodierung
    ///   fehlschlaegt.
    static func jpegBase64(from pixelBuffer: CVPixelBuffer,
                           maxDimension: CGFloat = 768,
                           quality: CGFloat = 0.6) -> String? {
        guard let data = jpegData(from: pixelBuffer, maxDimension: maxDimension, quality: quality) else {
            return nil
        }
        return data.base64EncodedString()
    }

    /// Kodiert den Frame als JPEG-Daten.
    static func jpegData(from pixelBuffer: CVPixelBuffer,
                          maxDimension: CGFloat = 768,
                          quality: CGFloat = 0.6) -> Data? {
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        guard image.extent.width > 1, image.extent.height > 1 else { return nil }

        // Verkleinern, falls noetig.
        let longest = max(image.extent.width, image.extent.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1.0
        let scaled = scale < 1.0
            ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : image

        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        let uiImage = UIImage(cgImage: cgImage)
        return uiImage.jpegData(compressionQuality: quality)
    }
}
