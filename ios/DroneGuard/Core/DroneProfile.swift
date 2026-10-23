import Foundation

/// Seitenverhaeltnis mit zugehoerigem Sichtfeld.
struct AspectFov {
    var widthPx: Int
    var heightPx: Int
    var hFovDeg: Double
    var vFovDeg: Double
}

/// Die feste Beschreibung des Zielsystems.
///
/// Geladen aus `drone-profile.json`, das auch die Android-App buendelt.
/// Wichtig: MSDK V4 fuehrt die Mini 2 SE unter dem Produktnamen
/// "DJI Mini 2" - es gibt keinen eigenen "Mini 2 SE"-Eintrag.
struct DroneProfile {

    let aircraftFamily: String
    let aircraftModel: String
    let remoteModel: String

    let focalLengthMm: Double
    let stillWidthPx: Int
    let stillHeightPx: Int
    let aspectFov: [String: AspectFov]

    let thresholds: Thresholds
    let objectSizePriorsM: [String: Double]
    let hazardClasses: [String: [String]]

    /// Namen der Produktfamilie, unter denen MSDK die Mini 2 SE fuehrt.
    static let supportedProductNames: Set<String> = [
        "DJI Mini 2",
        "DJI Mini 2 SE",
    ]

    static func load(from bundle: Bundle = .main) -> DroneProfile {
        let data = DroneProfile.loadJSON(named: "drone-profile", bundle: bundle)
        let thresholds = data?["thresholds"] as? [String: Any] ?? [:]
        let camera = data?["camera"] as? [String: Any] ?? [:]
        let aircraft = data?["aircraft"] as? [String: Any] ?? [:]

        var fov: [String: AspectFov] = [:]
        if let raw = camera["aspectFov"] as? [String: Any] {
            for (key, value) in raw {
                guard let entry = value as? [String: Any] else { continue }
                fov[key] = AspectFov(widthPx: entry["widthPx"] as? Int ?? 0,
                                     heightPx: entry["heightPx"] as? Int ?? 0,
                                     hFovDeg: entry["hFovDeg"] as? Double ?? 0,
                                     vFovDeg: entry["vFovDeg"] as? Double ?? 0)
            }
        }

        var priors: [String: Double] = [:]
        if let raw = data?["objectSizePriorsM"] as? [String: Any] {
            for (key, value) in raw where !key.hasPrefix("_") {
                if let d = value as? Double { priors[key] = d }
            }
        }

        var hazards: [String: [String]] = [:]
        if let raw = data?["hazardClasses"] as? [String: Any] {
            for (key, value) in raw where !key.hasPrefix("_") {
                if let list = value as? [String] { hazards[key] = list }
            }
        }

        var t = Thresholds()
        t.warnDistM = thresholds["warnDistM"] as? Double ?? t.warnDistM
        t.criticalDistM = thresholds["criticalDistM"] as? Double ?? t.criticalDistM
        t.rthDistM = thresholds["rthDistM"] as? Double ?? t.rthDistM
        t.minDistanceM = thresholds["minDistanceM"] as? Double ?? t.minDistanceM
        t.maxDistanceM = thresholds["maxDistanceM"] as? Double ?? t.maxDistanceM
        t.unknownObjectSizeM = thresholds["unknownObjectSizeM"] as? Double ?? t.unknownObjectSizeM
        t.llmIntervalMs = thresholds["llmIntervalMs"] as? Int ?? t.llmIntervalMs
        t.llmIntervalCriticalMs = thresholds["llmIntervalCriticalMs"] as? Int ?? t.llmIntervalCriticalMs
        t.minFrameIntervalMs = thresholds["minFrameIntervalMs"] as? Int ?? t.minFrameIntervalMs
        t.maxBoxesPerFrame = thresholds["maxBoxesPerFrame"] as? Int ?? t.maxBoxesPerFrame

        return DroneProfile(
            aircraftFamily: aircraft["family"] as? String ?? "DJI Mini 2",
            aircraftModel: aircraft["model"] as? String ?? "DJI Mini 2 SE",
            remoteModel: aircraft["remote"] as? String ?? "RC-N1",
            focalLengthMm: camera["focalLengthMm"] as? Double ?? 4.255,
            stillWidthPx: camera["stillWidthPx"] as? Int ?? 4000,
            stillHeightPx: camera["stillHeightPx"] as? Int ?? 3000,
            aspectFov: fov,
            thresholds: t,
            objectSizePriorsM: priors,
            hazardClasses: hazards
        )
    }

    private static func loadJSON(named name: String, bundle: Bundle) -> [String: Any]? {
        guard let url = bundle.url(forResource: name, withExtension: "json") else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Sichtfeld fuer das aktuell eingestellte Seitenverhaeltnis.
    /// Faellt auf 16:9 zurueck, weil die Live-Übertragung der Mini 2 SE
    /// immer 16:9 liefert.
    func fov(forAspectRatio aspect: String) -> AspectFov {
        if let match = aspectFov[aspect] { return match }
        return aspectFov["16:9"] ?? AspectFov(widthPx: 1920, heightPx: 1080,
                                              hFovDeg: 71.9, vFovDeg: 44.3)
    }

    /// Reale Hoehe eines Objekts in Metern, falls bekannt.
    func realHeightM(for label: String) -> Double? {
        objectSizePriorsM[label]
    }

    /// Gehoert die Klasse zu den kollisionsrelevanten Hindernissen?
    func isHazard(label: String) -> Bool {
        hazardClasses["critical"]?.contains(label) ?? false
    }
}
