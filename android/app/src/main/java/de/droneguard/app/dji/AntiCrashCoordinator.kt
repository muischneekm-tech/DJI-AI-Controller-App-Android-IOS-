package de.droneguard.app.dji

import android.graphics.Bitmap
import android.graphics.RectF
import de.droneguard.app.core.AntiCrashController
import de.droneguard.app.core.Box
import de.droneguard.app.core.DistanceEstimator
import de.droneguard.app.core.FlightCorridor
import de.droneguard.app.core.Thresholds
import de.droneguard.app.core.VisionAnalysis
import de.droneguard.app.core.VisionPromptBuilder
import de.droneguard.app.core.FrameEncoder
import java.util.concurrent.atomic.AtomicLong

class AntiCrashCoordinator(
    private val thresholds: Thresholds,
    private val profileLookup: (String) -> Double?,
    private val isHazard: (String) -> Boolean,
    private val onAlert: (level: String, reason: String?, distanceM: Double?) -> Unit,
    private val onBrake: (brake: Boolean) -> Unit,
    private val requestLlm: (jpegBase64: String, prompt: String, cb: (VisionAnalysis?) -> Unit) -> Unit
) {
    val controller = AntiCrashController(thresholds)
    private val lastLlmRun = AtomicLong(0L)
    private var gimbalPitchDeg: Double = 0.0

    fun setGimbalPitch(pitch: Double) { gimbalPitchDeg = pitch }

    fun processFrame(bitmap: Bitmap, localBoxes: List<Pair<RectF, String>>, frameWidth: Int, frameHeight: Int) {
        if (frameWidth <= 0 || frameHeight <= 0) return

        val fov = 44.3
        val corridor = FlightCorridor.rect(gimbalPitchDeg, frameWidth.toDouble(), frameHeight.toDouble(), fov)

        val inCorridor = localBoxes.filter { (rect, _) ->
            rect.intersects(corridor.left.toFloat(), corridor.top.toFloat(), (corridor.left + corridor.width).toFloat(), (corridor.top + corridor.height).toFloat())
        }

        var bestLocal: Pair<Double, Double>? = null
        for ((rect, label) in inCorridor) {
            if (!isHazard(label)) continue
            val realH = profileLookup(label) ?: thresholds.unknownObjectSizeM
            val box = Box(rect.left.toDouble(), rect.top.toDouble(), rect.width().toDouble(), rect.height().toDouble())
            val d = DistanceEstimator.estimateDistance(box, frameHeight.toDouble(), fov, realH, thresholds.minDistanceM, thresholds.maxDistanceM)
                ?: continue
            if (bestLocal == null || d < bestLocal!!.first) bestLocal = d to 0.6
        }

        val now = System.currentTimeMillis()
        val interval = if (controller.level == de.droneguard.app.core.AlertLevel.CRITICAL) thresholds.llmIntervalCriticalMs else thresholds.llmIntervalMs
        val runLlm = now - lastLlmRun.get() >= interval

        if (runLlm) {
            lastLlmRun.set(now)
            val prompt = VisionPromptBuilder.build(
                frameWidthPx = frameWidth,
                frameHeightPx = frameHeight,
                hFovDeg = 71.9,
                vFovDeg = fov,
                localBoxes = inCorridor.map { (r, _) -> Box(r.left.toDouble(), r.top.toDouble(), r.width().toDouble(), r.height().toDouble()) },
                corridor = corridor
            )
            val jpeg = FrameEncoder.toJpegBase64(bitmap, 55, 480)
            requestLlm(jpeg, prompt) { analysis ->
                val llmDist = analysis?.nearest?.let { n ->
                    if (isHazard(n.label)) n.distanceM to n.confidence else null
                }
                val fused = DistanceEstimator.fuseDistances(bestLocal, llmDist)
                val dist = fused?.distanceM
                val label = analysis?.nearest?.label ?: inCorridor.firstOrNull()?.second
                val res = controller.update(dist, label)
                onAlert(res.level.name, res.reason, res.distanceM)
                onBrake(res.braking)
            }
        } else {
            val fused = DistanceEstimator.fuseDistances(bestLocal, null)
            val dist = fused?.distanceM
            val label = inCorridor.firstOrNull()?.second
            val res = controller.update(dist, label)
            onAlert(res.level.name, res.reason, res.distanceM)
            onBrake(res.braking)
        }
    }
}


