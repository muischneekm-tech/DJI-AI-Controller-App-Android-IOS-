package de.droneguard.app.core

import android.content.Context
import org.json.JSONObject

data class PresetAction(
    val type: String,
    val value: Any?
)

data class PresetGroup(
    val id: String,
    val name: String,
    val icon: String
)

data class CameraPreset(
    val id: String,
    val name: String,
    val group: String,
    val description: String,
    val actions: List<PresetAction>
)

data class CameraPresetLibrary(
    val groups: List<PresetGroup>,
    val presets: List<CameraPreset>
) {
    fun presets(inGroup: String) = presets.filter { it.group == inGroup }
    fun preset(withId: String) = presets.firstOrNull { it.id == withId }
}

object CameraPresetLoader {

    fun load(context: Context): CameraPresetLibrary {
        val text = context.assets.open("camera-presets.json").bufferedReader().use { it.readText() }
        val json = JSONObject(text)
        val groups = ArrayList<PresetGroup>()
        val presets = ArrayList<CameraPreset>()

        json.optJSONArray("groups")?.let { arr ->
            for (i in 0 until arr.length()) {
                val g = arr.optJSONObject(i) ?: continue
                groups.add(PresetGroup(g.optString("id"), g.optString("name"), g.optString("icon")))
            }
        }

        json.optJSONArray("presets")?.let { arr ->
            for (i in 0 until arr.length()) {
                val p = arr.optJSONObject(i) ?: continue
                val actions = ArrayList<PresetAction>()
                p.optJSONArray("actions")?.let { actArr ->
                    for (j in 0 until actArr.length()) {
                        val a = actArr.optJSONObject(j) ?: continue
                        val value: Any? = when {
                            a.isNull("value") -> null
                            else -> a.opt("value")
                        }
                        actions.add(PresetAction(a.optString("type"), value))
                    }
                }
                presets.add(
                    CameraPreset(
                        id = p.optString("id"),
                        name = p.optString("name"),
                        group = p.optString("group"),
                        description = p.optString("description"),
                        actions = actions
                    )
                )
            }
        }

        return CameraPresetLibrary(groups, presets)
    }
}
