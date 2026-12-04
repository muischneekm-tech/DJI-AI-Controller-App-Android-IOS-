package de.droneguard.app.dji

import android.graphics.Bitmap
import android.graphics.RectF
import android.util.Log
import de.droneguard.app.core.AntiCrashController
import de.droneguard.app.core.AntiCrashResult
import de.droneguard.app.core.AlertLevel
import de.droneguard.app.core.Box
import de.droneguard.app.core.DistanceEstimator
import de.droneguard.app.core.DroneProfile
import de.droneguard.app.core.FlightCorridor
import de.droneguard.app.core.Thresholds
import de.droneguard.app.core.VisionAnalysis
import de.droneguard.app.core.VisionPromptBuilder
import de.droneguard.app.core.FrameEncoder
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Verbindet Bildauswertung und Flugsteuerung.
 *
 * Alle Zustandsaenderungen laufen auf dem seriellen Frame-Executor des
 * Aufrufers. LLM-Antworten werden auf genau diesem Executor ausgewertet,
 * damit eine spaete Antwort nie eine neuere Bremse wieder loesen kann.
 */
class AntiCrashCoordinator(
    private val thresholds: Thresholds,
    private val fov: DroneProfile.AspectFov,
    private val flightControl: FlightControlService,
    private val profileLookup: (String) -> Double?,
    private val isHazard: (String) -> Boolean,
    private val onAlert: (level: String, reason: String?, distanceM: Double?) -> Unit,
    private val onBrake: (brake: Boolean) -> Unit,
    private val requestLlm: (jpegBase64: String, prompt: String, cb: (VisionAnalysis?) -> Unit) -> Unit,
    private val onReturnHomeCancelled: (String) -> Unit = {}
) {
    val controller = AntiCrashController(thresholds)
    private val lastLlmRun = AtomicLong(0L)
    private val llmInFlight = AtomicBoolean(false)
    private var lastLocal: Pair<Double, Double>? = null
    private var gimbalPitchDeg: Double = 0.0

    @Volatile
    private var returningHome = false

    @Volatile
    private var lastRthCancelMs = 0L

    fun setGimbalPitch(pitch: Double) { gimbalPitchDeg = pitch }

    fun processFrame(bitmap: Bitmap, localBoxes: List<Pair<RectF, String>>, frameWidth: Int, frameHeight: Int) {
        if (frameWidth <= 0 || frameHeight <= 0) return

        val corridor = FlightCorridor.rect(
            gimbalPitchDeg, frameWidth.toDouble(), frameHeight.toDouble(), fov.vFovDeg
        )

        val inCorridor = localBoxes
            .take(thresholds.maxBoxesPerFrame)
            .filter { (rect, _) ->
                rect.intersects(
                    corridor.left.toFloat(), corridor.top.toFloat(),
                    (corridor.left + corridor.width).toFloat(), (corridor.top + corridor.height).toFloat()
                )
            }

        var bestLocal: Pair<Double, Double>? = null
        for ((rect, label) in inCorridor) {
            if (!isHazard(label)) continue
            val realH = profileLookup(label) ?: thresholds.unknownObjectSizeM
            val box = Box(rect.left.toDouble(), rect.top.toDouble(), rect.width().toDouble(), rect.height().toDouble())
            val d = DistanceEstimator.estimateDistance(
                box, frameHeight.toDouble(), fov.vFovDeg, realH,
                thresholds.minDistanceM, thresholds.maxDistanceM
            ) ?: continue
            if (bestLocal == null || d < bestLocal.first) bestLocal = d to 0.6
        }
        lastLocal = bestLocal

        val now = System.currentTimeMillis()
        val interval = if (controller.level == AlertLevel.CRITICAL) {
            thresholds.llmIntervalCriticalMs
        } else {
            thresholds.llmIntervalMs
        }
        val llmDue = now - lastLlmRun.get() >= interval
        val runLlm = llmDue && llmInFlight.compareAndSet(false, true)

        if (runLlm) {
            lastLlmRun.set(now)
            val prompt = VisionPromptBuilder.build(
                frameWidthPx = frameWidth,
                frameHeightPx = frameHeight,
                hFovDeg = fov.hFovDeg,
                vFovDeg = fov.vFovDeg,
                localBoxes = inCorridor.map { (r, _) ->
                    Box(r.left.toDouble(), r.top.toDouble(), r.width().toDouble(), r.height().toDouble())
                },
                corridor = corridor
            )
            val jpeg = FrameEncoder.toJpegBase64(bitmap, 55, 480)
            requestLlm(jpeg, prompt) { analysis ->
                try {
                    // Die lokale Messung des aktuellsten Frames verwenden, nicht
                    // die Momentaufnahme vom Zeitpunkt des LLM-Requests.
                    val llmDist = analysis?.nearest?.let { n ->
                        if (isHazard(n.label)) n.distanceM to n.confidence else null
                    }
                    val fused = DistanceEstimator.fuseDistances(lastLocal, llmDist)
                    val label = analysis?.nearest?.label ?: inCorridor.firstOrNull()?.second
                    evaluate(controller.update(fused?.distanceM, label), label)
                } finally {
                    llmInFlight.set(false)
                }
            }
        } else {
            val fused = DistanceEstimator.fuseDistances(bestLocal, null)
            val label = inCorridor.firstOrNull()?.second
            evaluate(controller.update(fused?.distanceM, label), label)
        }
    }

    private fun evaluate(result: AntiCrashResult, label: String?) {
        onAlert(result.level.name, result.reason, result.distanceM)
        onBrake(result.braking)

        // Rueckkehr bei Hindernis abbrechen - sowohl bei einer von der App
        // gestarteten Rueckkehr als auch bei RTH ueber die physische Fernbedienung.
        if (result.level == AlertLevel.CRITICAL &&
            (returningHome || flightControl.isGoingHome())
        ) {
            val now = System.currentTimeMillis()
            if (now - lastRthCancelMs >= RTH_CANCEL_COOLDOWN_MS) {
                lastRthCancelMs = now
                returningHome = false
                val meters = String.format(Locale.GERMANY, "%.1f", result.distanceM ?: 0.0)
                val text = "${label ?: "Hindernis"} ca. $meters m - Rueckkehr abgebrochen"
                Log.w("DroneGuard", text)
                flightControl.cancelGoHome { ok ->
                    if (!ok) Log.w("DroneGuard", "Rueckkehr konnte nicht abgebrochen werden")
                }
                onReturnHomeCancelled(text)
            }
        }
    }

    /** RTH starten; die Erkennung laeuft weiter und kann ihn jederzeit abbrechen. */
    fun startReturnHome(cb: (Boolean) -> Unit = {}) {
        returningHome = true
        flightControl.startGoHome { ok ->
            if (!ok) returningHome = false
            cb(ok)
        }
    }

    fun cancelReturnHome(cb: (Boolean) -> Unit = {}) {
        returningHome = false
        flightControl.cancelGoHome(cb)
    }

    companion object {
        private const val RTH_CANCEL_COOLDOWN_MS = 3000L
    }
}
