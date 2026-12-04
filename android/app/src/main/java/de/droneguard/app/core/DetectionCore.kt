package de.droneguard.app.core

import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.tan

enum class AlertLevel { CLEAR, WARN, CRITICAL }

data class Box(
    val left: Double,
    val top: Double,
    val width: Double,
    val height: Double
) {
    val right: Double get() = left + width
    val bottom: Double get() = top + height
    val centerX: Double get() = left + width / 2.0
    val centerY: Double get() = top + height / 2.0
}

data class LocalDetection(
    val label: String,
    val box: Box,
    val confidence: Double,
    val realHeightM: Double? = null
)

data class LlmDetection(
    val label: String,
    val distanceM: Double,
    val realHeightM: Double?,
    val confidence: Double,
    val hazard: Boolean,
    val description: String
)

data class VisionAnalysis(
    val objects: List<LlmDetection>,
    val nearest: LlmDetection?,
    val hazard: Boolean,
    val summary: String
)

data class Thresholds(
    var warnDistM: Double = 12.0,
    var criticalDistM: Double = 6.0,
    var rthDistM: Double = 3.0,
    var clearFactor: Double = 1.25,
    var criticalFrames: Int = 2,
    var minDistanceM: Double = 0.5,
    var maxDistanceM: Double = 200.0,
    var unknownObjectSizeM: Double = 1.0,
    var llmIntervalMs: Int = 1500,
    var llmIntervalCriticalMs: Int = 500,
    var minFrameIntervalMs: Int = 100,
    var maxBoxesPerFrame: Int = 8
)

data class AntiCrashResult(
    val level: AlertLevel,
    val braking: Boolean,
    val changed: Boolean,
    val brakeChanged: Boolean,
    val reason: String?,
    val distanceM: Double?
)

data class FusedDistance(
    val distanceM: Double,
    val source: String,
    val localM: Double?,
    val llmM: Double?,
    val discrepancy: Double
)

class AntiCrashController(val thresholds: Thresholds = Thresholds()) {

    var level: AlertLevel = AlertLevel.CLEAR
        private set
    var braking: Boolean = false
        private set
    @Volatile
    var lastDistanceM: Double? = null
        private set
    var lastReason: String? = null
        private set

    private var criticalStreak = 0

    fun update(distanceM: Double?, label: String? = null): AntiCrashResult {
        val previousLevel = level
        val previousBraking = braking

        if (distanceM == null || !distanceM.isFinite()) {
            // Zustand, Bremse und Streak halten: eine fehlende Messung beweist
            // nicht, dass der Weg frei ist. Ein Streak-Reset wuerde sonst beim
            // naechsten kritischen Frame die Bremse kurz loesen.
            lastReason = "keine Messung"
            return AntiCrashResult(level, braking, false, false, lastReason, lastDistanceM)
        }

        lastDistanceM = distanceM

        if (distanceM < thresholds.criticalDistM) criticalStreak += 1 else criticalStreak = 0

        when (level) {
            AlertLevel.CLEAR -> {
                if (distanceM < thresholds.criticalDistM) level = AlertLevel.CRITICAL
                else if (distanceM < thresholds.warnDistM) level = AlertLevel.WARN
            }
            AlertLevel.WARN -> {
                if (distanceM < thresholds.criticalDistM) level = AlertLevel.CRITICAL
                else if (distanceM > thresholds.warnDistM * thresholds.clearFactor) level = AlertLevel.CLEAR
            }
            AlertLevel.CRITICAL -> {
                if (distanceM > thresholds.criticalDistM * thresholds.clearFactor) {
                    level = if (distanceM < thresholds.warnDistM * thresholds.clearFactor) {
                        AlertLevel.WARN
                    } else {
                        AlertLevel.CLEAR
                    }
                }
            }
        }

        val shouldBrake = level == AlertLevel.CRITICAL && criticalStreak >= thresholds.criticalFrames
        braking = shouldBrake

        val reason: String? = when {
            shouldBrake -> "${label ?: "Hindernis"} ca. " +
                    "${formatMeters(distanceM)} m - Bremse aktiv"
            level == AlertLevel.WARN -> "${label ?: "Hindernis"} ca. ${formatMeters(distanceM)} m"
            else -> null
        }
        lastReason = reason

        return AntiCrashResult(
            level = level,
            braking = braking,
            changed = level != previousLevel,
            brakeChanged = braking != previousBraking,
            reason = reason,
            distanceM = lastDistanceM
        )
    }

    fun reset() {
        level = AlertLevel.CLEAR
        criticalStreak = 0
        braking = false
        lastDistanceM = null
        lastReason = null
    }

    private fun formatMeters(value: Double): String =
        String.format(Locale.GERMANY, "%.1f", value)
}

object DistanceEstimator {

    fun distanceFromBox(
        frameHeightPx: Double,
        vFovDeg: Double,
        boxHeightPx: Double,
        realHeightM: Double
    ): Double {
        if (frameHeightPx <= 0 || vFovDeg <= 0 || boxHeightPx <= 0 || realHeightM <= 0) {
            return Double.NaN
        }
        val focalPx = (frameHeightPx / 2.0) / tan(vFovDeg * Math.PI / 360.0)
        return focalPx * realHeightM / boxHeightPx
    }

    fun estimateDistance(
        box: Box,
        frameHeightPx: Double,
        vFovDeg: Double,
        realHeightM: Double,
        minM: Double = 0.5,
        maxM: Double = 200.0
    ): Double? {
        val raw = distanceFromBox(frameHeightPx, vFovDeg, box.height, realHeightM)
        if (!raw.isFinite()) return null
        return min(maxM, max(minM, raw)).takeIf { it.isFinite() }
    }

    fun fuseDistances(
        local: Pair<Double, Double>?,
        llm: Pair<Double, Double>?
    ): FusedDistance? {
        data class Candidate(val src: String, val d: Double, val c: Double)

        val candidates = ArrayList<Candidate>(2)
        if (local != null && local.first.isFinite()) {
            candidates.add(Candidate("local", local.first, local.second))
        }
        if (llm != null && llm.first.isFinite()) {
            candidates.add(Candidate("llm", llm.first, llm.second))
        }
        if (candidates.isEmpty()) return null

        fun score(x: Candidate): Double = x.c * 0.75 + 0.25

        val best = candidates.reduce { a, b -> if (score(b) > score(a)) b else a }
        val smallest = candidates.reduce { a, b -> if (b.d < a.d) b else a }

        val spread = if (candidates.size > 1) {
            val a = candidates[0].d
            val b = candidates[1].d
            abs(a - b) / max(a, b)
        } else {
            0.0
        }

        val chosen = if (candidates.size > 1 && spread > 0.4) smallest else best

        return FusedDistance(
            distanceM = chosen.d,
            source = chosen.src,
            localM = local?.first?.takeIf { it.isFinite() },
            llmM = llm?.first?.takeIf { it.isFinite() },
            discrepancy = spread
        )
    }
}

object FlightCorridor {

    fun rect(
        gimbalPitchDeg: Double,
        frameWidthPx: Double,
        frameHeightPx: Double,
        vFovDeg: Double
    ): Box {
        val vFov = if (vFovDeg > 0) vFovDeg else 44.3
        val down = min(90.0, max(0.0, -gimbalPitchDeg))

        val horizonY = 0.5 - down / vFov
        val nadirY = 0.5 + (90.0 - down) / vFov

        var top = max(0.0, min(1.0, horizonY - 0.15))
        var bottom = max(0.0, min(1.0, nadirY))
        if (bottom <= top) {
            top = 0.3
            bottom = 0.7
        }

        val left = 0.2
        val right = 0.8

        return Box(
            left = left * frameWidthPx,
            top = top * frameHeightPx,
            width = (right - left) * frameWidthPx,
            height = (bottom - top) * frameHeightPx
        )
    }
}

