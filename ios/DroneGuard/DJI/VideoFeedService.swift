import Foundation
import UIKit
import CoreVideo
import DJISDK

/// Liefert die Live-Bilder der Drohne an die Hindernis-Erkennung.
///
/// Aufbau (DJIWidget 1.6.8):
///
///     DJISDKManager.videoFeeder()
///         -> DJIVideoFeed            (rohe H264-Nutzdaten)
///             -> DJIVideoPreviewer    (Decoder + Anzeige)
///                 -> VideoFrameProcessor  <- unsere Bruecke
///                     -> CVPixelBuffer
///
/// Wichtig: Der Frame-Processor laeuft im Decoder-Thread und der
/// `CVPixelBuffer` ist nur waehrend des Aufrufs gueltig. Die Swift-Seite
/// retaint den Buffer deshalb, bevor sie ihn in die Analyse-Queue einreiht.
///
/// Der Decoder liefert YUV420 (planar oder semi-planar). Das Umsrechnen
/// passiert in Objective-C (`DGFrameBridge`), weil dort die
/// Speichersemantik der `VideoFrameYUV`-Struktur direkt aus dem Header
/// ablesbar ist.
final class VideoFeedService: NSObject {

    /// Wird aufgerufen, wenn ein neuer Frame zur Analyse ansteht.
    ///
    /// Der Empfaenger uebernimmt den Buffer und muss ihn freigeben.
    var onFrame: ((CVPixelBuffer, Int32, Int32) -> Void)?

    private var previewer: DJIVideoPreviewer?
    private var feed: DJIVideoFeed?
    private var bridge: DGFrameBridge?
    private var isRunning = false

    override init() {
        super.init()
        // `DJIVideoPreviewer` ist ein Singleton. Die Instanz muss existieren,
        // BEVOR `setView:` aufgerufen wird - sonst bleibt die Live-Ansicht
        // leer und es kommen keine Frames an.
        previewer = DJIVideoPreviewer.instance()
    }

    // MARK: - Lebenszyklus

    /// Bindet die Videoflaeche an die Live-Ansicht.
    ///
    /// Muss vor `start()` aufgerufen werden - der Previewer braucht die
    /// Zielansicht, bevor der Decoder laeuft.
    func attach(to view: UIView) {
        previewer?.setView(view)
    }

    /// Loest die Ansicht wieder vom Previewer.
    func detach() {
        previewer?.unSetView()
    }

    /// Startet Decoder, Feed-Listener und Frame-Erfassung.
    func start() {
        guard !isRunning else { return }
        isRunning = true

        let previewer = self.previewer

        // Der Encoder-Typ muss zum Geraet passen, sonst wird der Stream
        // gar nicht dekodiert. Die Mini 2 SE meldet sich als "DJI Mini 2".
        previewer?.encoderType = .rawDJIMini2

        // Rotation und Ausschnitt unveraendert lassen: das Bild bleibt
        // unverazerrt, damit die Distanzschaetzung stimmt.
        previewer?.rotation = .rawDefault
        previewer?.contentClipRect = CGRect(x: 0, y: 0, width: 1, height: 1)

        // Kein Fast-Upload: bei aktiviertem Fast-Upload sind `luma`,
        // `chromaB` und `chromaR` nil, und genau die brauchen wir fuer die
        // Umrechnung in einen Pixelbuffer.
        previewer?.enableFastUpload = false

        // Software-Dekoder: der liefert garantiert YUV420. Der
        // Hardware-Pfad ist je nach Geraet nicht verfuegbar und liefert
        // teils RGBA.
        previewer?.enableHardwareDecode = false

        // Mini 2 braucht den Decoder-Status-Rueckkanal.
        previewer?.frameControlHandler = self

        let bridge = DGFrameBridge { [weak self] buffer, width, height, _ in
            self?.handleFrame(buffer, width: width, height: height)
        }
        self.bridge = bridge
        previewer?.registFrameProcessor(bridge)

        // Rohdaten in den Previewer schieben.
        DJISDKManager.videoFeeder()?.add(self)
        let feed = DJISDKManager.videoFeeder()?.primaryVideoFeed
        self.feed = feed
        feed?.add(self, with: nil)

        previewer?.start()
    }

    /// Stoppt alles wieder und gibt den Decoder frei.
    func stop() {
        guard isRunning else { return }
        isRunning = false

        feed?.remove(self)
        feed = nil

        DJISDKManager.videoFeeder()?.remove(self)

        if let bridge {
            previewer?.unregistFrameProcessor(bridge)
        }
        bridge = nil

        previewer?.frameControlHandler = nil
        // Nur pausieren, nicht `close()`: der Decoder-Thread kann sonst
        // nicht wieder gestartet werden, wenn der Pilot in die App
        // zurueckwechselt.
        previewer?.pause()
    }

    // MARK: - Frame-Verarbeitung

    private func handleFrame(_ buffer: CVPixelBuffer, width: Int32, height: Int32) {
        guard let onFrame else { return }
        // Der Buffer ist nur waehrend dieses Aufrufs gueltig. Wir behalten
        // ihn fuer die Analyse-Queue.
        CVPixelBufferRetain(buffer)
        onFrame(buffer, width, height)
    }
}

// MARK: - DJIVideoFeedSourceListener

extension VideoFeedService: DJIVideoFeedSourceListener {

    func videoFeed(_ videoFeed: DJIVideoFeed, didChange physicalSource: DJIVideoFeedPhysicalSource) {
        NSLog("[DroneGuard] Video-Feed: Quelle \(physicalSource.rawValue)")
    }
}

// MARK: - DJIVideoFeedListener

extension VideoFeedService: DJIVideoFeedListener {

    func videoFeed(_ videoFeed: DJIVideoFeed, didUpdateVideoData videoData: Data) {
        guard let previewer else { return }
        // Der Previewer braucht die Nutzdaten unveraendert - deshalb wird
        // direkt auf dem Speicher gearbeitet, statt eine Kopie anzulegen.
        var videoData = videoData
        videoData.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            let buffer = base.assumingMemoryBound(to: UInt8.self)
            previewer.push(buffer, length: Int32(raw.count))
        }
    }
}

// MARK: - DJIVideoPreviewerFrameControlDelegate

extension VideoFeedService: DJIVideoPreviewerFrameControlDelegate {

    func parseDecodingAssistInfo(withBuffer buffer: UnsafeMutablePointer<UInt8>!,
                                 length: Int32,
                                 assistInfo: UnsafeMutablePointer<DJIDecodingAssistInfo>!) -> Bool {
        feed?.parseDecodingAssistInfo(withBuffer: buffer, length: length, assistInfo: assistInfo) ?? false
    }

    func decodingDidSucceed(withTimestamp timestamp: UInt32) {
        feed?.decodingDidSucceed(withTimestamp: UInt(timestamp))
    }

    func isNeedFitFrameWidth() -> Bool {
        false
    }

    func syncDecoderStatus(_ isNormal: Bool) {
        feed?.syncDecoderStatus(isNormal)
    }

    func decodingDidFail() {
        feed?.decodingDidFail()
    }
}
