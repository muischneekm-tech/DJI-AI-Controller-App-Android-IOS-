package de.droneguard.app.core

import org.json.JSONObject

object VisionAnalysisParser {
    fun parse(content: String?): VisionAnalysis? {
        val text = content?.trim().orEmpty()
        if (text.isEmpty()) return null

        val candidate = if (text.contains("```")) {
            val parts = text.split("```")
            if (parts.size >= 2) {
                var block = parts[1]
                if (block.lowercase().startsWith("json")) block = block.drop(4)
                block.trim()
            } else text
        } else text

        val start = candidate.indexOf('{')
        val end = candidate.lastIndexOf('}')
        if (start < 0 || end <= start) return null

        val json = try {
            JSONObject(candidate.substring(start, end + 1))
        } catch (_: Exception) {
            return null
        }

        val objects = ArrayList<LlmDetection>()
        json.optJSONArray("objects")?.let { arr ->
            for (i in 0 until arr.length()) {
                val raw = arr.optJSONObject(i) ?: continue
                val distance = raw.optFiniteDouble("distanceM") ?: continue
                if (distance <= 0) continue
                val confidence = (raw.optFiniteDouble("confidence") ?: 0.3).coerceIn(0.0, 1.0)
                objects.add(
                    LlmDetection(
                        label = raw.optString("label", "unknown").ifEmpty { "unknown" },
                        distanceM = distance,
                        realHeightM = raw.optFiniteDouble("realHeightM"),
                        confidence = confidence,
                        hazard = raw.optBoolean("hazard", true),
                        description = raw.optString("description", "")
                    )
                )
            }
        }

        val nearest = objects.minByOrNull { it.distanceM }
        val hazard = json.optBoolean("hazard", false) || (nearest?.hazard ?: false)
        val summary = json.optString("summary", "")

        return VisionAnalysis(objects, nearest, hazard, summary)
    }
}

private fun JSONObject.optFiniteDouble(key: String): Double? {
    if (!has(key) || isNull(key)) return null
    val value = optDouble(key)
    return if (value.isFinite()) value else null
}
