package de.droneguard.app.core

import android.content.Context
import org.json.JSONObject

object DroneProfile {

    data class AspectFov(
        val widthPx: Int,
        val heightPx: Int,
        val hFovDeg: Double,
        val vFovDeg: Double
    )

    data class Profile(
        val aircraftFamily: String,
        val aircraftModel: String,
        val remoteModel: String,
        val focalLengthMm: Double,
        val stillWidthPx: Int,
        val stillHeightPx: Int,
        val aspectFov: Map<String, AspectFov>,
        val thresholds: Thresholds,
        val objectSizePriorsM: Map<String, Double>,
        val hazardClasses: Map<String, List<String>>,
        val supportedProductNames: Set<String>
    )

    fun load(context: Context): Profile {
        val text = context.assets.open("drone-profile.json").bufferedReader().use { it.readText() }
        val data = JSONObject(text)
        val aircraft = data.optJSONObject("aircraft") ?: JSONObject()
        val camera = data.optJSONObject("camera") ?: JSONObject()
        val thresholdsRaw = data.optJSONObject("thresholds") ?: JSONObject()

        val fov = LinkedHashMap<String, AspectFov>()
        camera.optJSONObject("aspectFov")?.let { raw ->
            val keys = raw.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                val entry = raw.optJSONObject(key) ?: continue
                fov[key] = AspectFov(
                    widthPx = entry.optInt("widthPx", 0),
                    heightPx = entry.optInt("heightPx", 0),
                    hFovDeg = entry.optDouble("hFovDeg", 0.0),
                    vFovDeg = entry.optDouble("vFovDeg", 0.0)
                )
            }
        }

        val priors = LinkedHashMap<String, Double>()
        data.optJSONObject("objectSizePriorsM")?.let { raw ->
            val keys = raw.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                if (key.startsWith("_")) continue
                val value = raw.optDouble(key, Double.NaN)
                if (value.isFinite()) priors[key] = value
            }
        }

        val hazards = LinkedHashMap<String, List<String>>()
        data.optJSONObject("hazardClasses")?.let { raw ->
            val keys = raw.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                if (key.startsWith("_")) continue
                val arr = raw.optJSONArray(key)
                val list = ArrayList<String>()
                if (arr != null) {
                    for (i in 0 until arr.length()) list.add(arr.optString(i))
                }
                hazards[key] = list
            }
        }

        var t = Thresholds()
        t.warnDistM = thresholdsRaw.optDouble("warnDistM", t.warnDistM)
        t.criticalDistM = thresholdsRaw.optDouble("criticalDistM", t.criticalDistM)
        t.rthDistM = thresholdsRaw.optDouble("rthDistM", t.rthDistM)
        t.minDistanceM = thresholdsRaw.optDouble("minDistanceM", t.minDistanceM)
        t.maxDistanceM = thresholdsRaw.optDouble("maxDistanceM", t.maxDistanceM)
        t.unknownObjectSizeM = thresholdsRaw.optDouble("unknownObjectSizeM", t.unknownObjectSizeM)
        t.llmIntervalMs = thresholdsRaw.optInt("llmIntervalMs", t.llmIntervalMs)
        t.llmIntervalCriticalMs = thresholdsRaw.optInt("llmIntervalCriticalMs", t.llmIntervalCriticalMs)
        t.minFrameIntervalMs = thresholdsRaw.optInt("minFrameIntervalMs", t.minFrameIntervalMs)
        t.maxBoxesPerFrame = thresholdsRaw.optInt("maxBoxesPerFrame", t.maxBoxesPerFrame)

        return Profile(
            aircraftFamily = aircraft.optString("family", "DJI Mini 2"),
            aircraftModel = aircraft.optString("model", "DJI Mini 2 SE"),
            remoteModel = aircraft.optString("remote", "RC-N1"),
            focalLengthMm = camera.optDouble("focalLengthMm", 4.255),
            stillWidthPx = camera.optInt("stillWidthPx", 4000),
            stillHeightPx = camera.optInt("stillHeightPx", 3000),
            aspectFov = fov,
            thresholds = t,
            objectSizePriorsM = priors,
            hazardClasses = hazards,
            supportedProductNames = setOf("DJI Mini 2", "DJI Mini 2 SE")
        )
    }

    fun fov(profile: Profile, aspect: String): AspectFov {
        return profile.aspectFov[aspect]
            ?: profile.aspectFov["16:9"]
            ?: AspectFov(1920, 1080, 71.9, 44.3)
    }

    fun realHeightM(profile: Profile, label: String): Double? =
        profile.objectSizePriorsM[label]

    fun isHazard(profile: Profile, label: String): Boolean =
        profile.hazardClasses["critical"]?.contains(label) ?: false
}
