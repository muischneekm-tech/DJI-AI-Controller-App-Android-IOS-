import Foundation

/// Eine einzelne, plattformneutrale Aktion innerhalb eines Presets.
struct PresetAction {
    enum Value {
        case string(String)
        case number(Double)
        case bool(Bool)

        var stringValue: String? {
            if case .string(let s) = self { return s }
            return nil
        }
        var numberValue: Double? {
            if case .number(let d) = self { return d }
            return nil
        }
    }

    let type: String
    let value: Value
}

/// Eine Preset-Gruppe (Video, Photo, QuickShot, ...).
struct PresetGroup {
    let id: String
    let name: String
    let icon: String
}

/// Ein Kamera-Preset.
struct CameraPreset {
    let id: String
    let name: String
    let group: String
    let description: String
    let actions: [PresetAction]
}

/// Die Preset-Liste, geladen aus `camera-presets.json`.
struct CameraPresetLibrary {

    let groups: [PresetGroup]
    let presets: [CameraPreset]

    static func load(from bundle: Bundle = .main) -> CameraPresetLibrary {
        let groups: [PresetGroup] = []
        var presets: [CameraPreset] = []

        if let url = bundle.url(forResource: "camera-presets", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {

            if let rawGroups = json["groups"] as? [[String: Any]] {
                for g in rawGroups {
                    groups.append(PresetGroup(id: g["id"] as? String ?? "",
                                              name: g["name"] as? String ?? "",
                                              icon: g["icon"] as? String ?? ""))
                }
            }

            if let rawPresets = json["presets"] as? [[String: Any]] {
                for p in rawPresets {
                    let actions = (p["actions"] as? [[String: Any]] ?? []).map { action -> PresetAction in
                        let type = action["type"] as? String ?? ""
                        let value: PresetAction.Value
                        if let s = action["value"] as? String {
                            value = .string(s)
                        } else if let n = action["value"] as? NSNumber {
                            // JSON konvertiert alle Zahlen zu NSNumber; booleans
                            // und Zahlen anhand des Objekttyps unterscheiden.
                            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                                value = .bool(n.boolValue)
                            } else {
                                value = .number(n.doubleValue)
                            }
                        } else {
                            value = .string("")
                        }
                        return PresetAction(type: type, value: value)
                    }
                    presets.append(CameraPreset(id: p["id"] as? String ?? "",
                                                name: p["name"] as? String ?? "",
                                                group: p["group"] as? String ?? "",
                                                description: p["description"] as? String ?? "",
                                                actions: actions))
                }
            }
        }

        return CameraPresetLibrary(groups: groups, presets: presets)
    }

    func presets(inGroup groupId: String) -> [CameraPreset] {
        presets.filter { $0.group == groupId }
    }

    func preset(withId id: String) -> CameraPreset? {
        presets.first { $0.id == id }
    }
}
