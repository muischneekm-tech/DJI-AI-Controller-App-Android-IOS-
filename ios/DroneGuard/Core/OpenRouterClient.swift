import Foundation

/// Fehler des OpenRouter-Zugriffs.
enum OpenRouterError: LocalizedError {
    case notConfigured
    case invalidBaseURL
    case badResponse(Int, String)
    case invalidPayload
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Kein OpenRouter-Schluessel hinterlegt."
        case .invalidBaseURL:
            return "OpenRouter-Basis-URL ist ungueltig."
        case .badResponse(let code, let body):
            return "OpenRouter antwortete mit HTTP \(code): \(body.prefix(200))"
        case .invalidPayload:
            return "OpenRouter-Antwort war kein gueltiges JSON."
        case .emptyResponse:
            return "OpenRouter-Antwort war leer."
        }
    }
}

/// Minimaler OpenRouter-Client fuer Vision-Anfragen.
///
/// Warum kein vollstaendiger Client: Die App braucht genau eine Operation -
/// ein Bild plus einen Prompt schicken und JSON zurueckbekommen. Der Rest
/// (Modellrotation, Key-Fallback) liegt im Relay-Server, damit der
/// API-Schluessel nicht auf dem Geraet liegen muss.
///
/// Wire-Format (OpenAI-kompatibel):
///   POST https://openrouter.ai/api/v1/chat/completions
///   messages[].content = [ {type:"text"}, {type:"image_url", image_url:{url:"data:image/jpeg;base64,..."}} ]
final class OpenRouterClient {

    private let apiKey: String
    private let baseURL: String
    private let model: String
    private let siteURL: String?
    private let appName: String?
    private let session: URLSession
    private let timeout: TimeInterval

    init(apiKey: String,
         baseURL: String = "https://openrouter.ai/api/v1",
         model: String = "google/gemini-2.5-flash",
         siteURL: String? = nil,
         appName: String? = "DroneGuard",
         timeout: TimeInterval = 20) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.model = model
        self.siteURL = siteURL
        self.appName = appName
        self.timeout = timeout

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        self.session = URLSession(configuration: configuration)
    }

    /// `true`, wenn ein Schluessel hinterlegt ist.
    var isConfigured: Bool { !apiKey.isEmpty }

    /// Schickt ein JPEG (Base64) plus Prompt an OpenRouter und liefert die
    /// geparste Analyse.
    func analyze(jpegBase64: String,
                 prompt: String,
                 imageMimeType: String = "image/jpeg") async throws -> VisionAnalysis {
        guard isConfigured else { throw OpenRouterError.notConfigured }

        let body: [String: Any] = [
            "model": model,
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "text", "text": prompt],
                    ["type": "image_url",
                     "image_url": ["url": "data:\(imageMimeType);base64,\(jpegBase64)"]],
                ],
            ]],
            "temperature": 0.1,
            "max_tokens": 700,
            "response_format": ["type": "json_object"],
        ]

        guard let endpoint = URL(string: "\(baseURL)/chat/completions") else {
            throw OpenRouterError.invalidBaseURL
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        if let siteURL { request.setValue(siteURL, forHTTPHeaderField: "HTTP-Referer") }
        if let appName { request.setValue(appName, forHTTPHeaderField: "X-Title") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OpenRouterError.invalidPayload }
        guard (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw OpenRouterError.badResponse(http.statusCode, text)
        }

        guard let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let choices = envelope["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw OpenRouterError.emptyResponse
        }

        guard let analysis = VisionAnalysisParser.parse(content) else {
            throw OpenRouterError.invalidPayload
        }
        return analysis
    }
}

/// Parst und validiert die LLM-Antwort.
///
/// Die Antwort ist Text, also muss defensiv geparst werden: Modelle haengen
/// gerne Code-Fences an oder stellen Prosa voran. Defekte Antworten werden
/// verworfen, damit ein Modellfehler den Flug nie beeinflusst.
enum VisionAnalysisParser {

    static func parse(_ content: String) -> VisionAnalysis? {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let candidate: String
        if let fenced = firstFencedBlock(in: text) {
            candidate = fenced
        } else {
            candidate = text
        }

        guard let start = candidate.firstIndex(of: "{"),
              let end = candidate.lastIndex(of: "}"),
              start < end else { return nil }

        let slice = String(candidate[start...end])
        guard let data = slice.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        var objects: [LlmDetection] = []
        for raw in (json["objects"] as? [[String: Any]] ?? []) {
            guard let distance = (raw["distanceM"] as? NSNumber)?.doubleValue, distance > 0 else { continue }
            let confidence = min(1, max(0, (raw["confidence"] as? NSNumber)?.doubleValue ?? 0.3))
            objects.append(LlmDetection(
                label: raw["label"] as? String ?? "unknown",
                distanceM: distance,
                realHeightM: (raw["realHeightM"] as? NSNumber)?.doubleValue,
                confidence: confidence,
                hazard: (raw["hazard"] as? Bool) ?? true,
                description: raw["description"] as? String ?? ""))
        }

        let nearest = objects.min { $0.distanceM < $1.distanceM }
        let hazard = (json["hazard"] as? Bool) ?? (nearest?.hazard ?? false)
        let summary = json["summary"] as? String ?? ""

        return VisionAnalysis(objects: objects, nearest: nearest, hazard: hazard, summary: summary)
    }

    private static func firstFencedBlock(in text: String) -> String? {
        guard text.contains("```") else { return nil }
        let parts = text.components(separatedBy: "```")
        // parts[1] ist der Inhalt des ersten Code-Blocks; ein fuehrendes
        // "json" wird entfernt.
        guard parts.count >= 2 else { return nil }
        var block = parts[1]
        if block.lowercased().hasPrefix("json") {
            block = String(block.dropFirst(4))
        }
        return block.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Baut den Vision-Prompt.
///
/// Port von `buildVisionPrompt()` in `drone-guardian/core/detection-core.js`.
enum VisionPromptBuilder {

    static func build(frameWidthPx: Int,
                      frameHeightPx: Int,
                      hFovDeg: Double,
                      vFovDeg: Double,
                      localBoxes: [(top: Double, left: Double, width: Double, height: Double)],
                      corridor: CGRect? = nil) -> String {
        let boxes = localBoxes.enumerated().map { index, box -> String in
            let cx = Int((box.left + box.width / 2).rounded())
            let cy = Int((box.top + box.height / 2).rounded())
            return "  \(index + 1): Box (x=\(Int(box.left.rounded())), y=\(Int(box.top.rounded())), w=\(Int(box.width.rounded())), h=\(Int(box.height.rounded()))) - Mitte bei (\(cx), \(cy))"
        }.joined(separator: "\n")

        let corridorText: String
        if let corridor {
            corridorText = """
            Der aktuelle Fluchtweg - der Bildbereich, in dem die Drohne gerade fliegt - ist das
               Rechteck x=\(Int(corridor.minX.rounded())), y=\(Int(corridor.minY.rounded())), w=\(Int(corridor.width.rounded())), h=\(Int(corridor.height.rounded())) (Ursprung oben links).
            """
        } else {
            corridorText = "Der Fluchtweg ist die Bildmitte."
        }

        return """
        Du bist das Hindernis-Erkennungsmodul einer Drohne.
        Du bekommst ein Einzelbild aus der Kamera einer DJI Mini 2 SE.

        Kamera (DJI Mini 2 SE, 1/2.3" CMOS, 24 mm equivalent):
          - Bildaufloesung: \(frameWidthPx) x \(frameHeightPx) Pixel
          - Horizontales Sichtfeld: \(hFovDeg) Grad
          - Vertikales Sichtfeld: \(vFovDeg) Grad

        Lokaler Detektor hat folgende Kandidaten gefunden:
        \(boxes.isEmpty ? "  (keine)" : boxes)

        \(corridorText)
        Objekte ausserhalb des Fluchtwegs sind fuer den aktuellen Flug nicht relevant.

        Aufgaben:
        1. Identifiziere das wichtigste Hindernis im Fluchtweg.
        2. Schaetze die Entfernung in Metern. Nutze die Groessenverhaeltnisse im Bild und
           die bekannten realen Groessen typischer Objekte als Ankerpunkt.
        3. Bewerte die Gefahr: ist es ein Hindernis, in das die Drohne fliegen wuerde,
           oder harmlos im Hintergrund?

        Antworte ausschliesslich mit JSON in genau dieser Form:
        {
          "objects": [
            { "label": "person|car|tree|building|wall|fence|wire|animal|unknown",
              "distanceM": 12.5,
              "realHeightM": 1.7,
              "confidence": 0.0,
              "hazard": true,
              "description": "kurze Beschreibung auf Deutsch" }
          ],
          "nearest": { "label": "...", "distanceM": 0.0, "realHeightM": 0.0, "confidence": 0.0, "hazard": true, "description": "..." },
          "hazard": true,
          "summary": "ein Satz auf Deutsch"
        }
        """
    }
}
