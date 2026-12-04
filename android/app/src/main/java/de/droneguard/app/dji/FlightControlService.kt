package de.droneguard.app.dji

import dji.common.error.DJIError
import dji.common.flightcontroller.FlightControllerState
import dji.common.flightcontroller.virtualstick.FlightControlData
import dji.common.flightcontroller.virtualstick.RollPitchControlMode
import dji.common.flightcontroller.virtualstick.VerticalControlMode
import dji.common.flightcontroller.virtualstick.YawControlMode
import dji.common.util.CommonCallbacks
import dji.sdk.flightcontroller.FlightController
import dji.sdk.products.Aircraft
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Steuerung der Drohne ueber Virtual Sticks.
 *
 * Das MSDK erwartet Virtual-Stick-Befehle mit 10-20 Hz. Ein einzelner
 * Null-Befehl (wie frueher beim Bremsen) wird verworfen bzw. laeuft nach
 * kurzer Zeit ins Timeout - die Bremse war damit faktisch wirkungslos.
 * Deshalb laeuft hier ein eigener 20-Hz-Ticker, solange der Modus aktiv ist.
 *
 * Einschraenkung: Am RC-N1 haben die physischen Sticks Vorrang. Die Bremse
 * wirkt nur, wenn der Pilot gerade nicht aktiv steuert.
 */
class FlightControlService(private val aircraftProvider: () -> Aircraft?) {

    companion object {
        private const val TICK_INTERVAL_MS = 50L
    }

    private val tickExecutor: ScheduledExecutorService =
        Executors.newSingleThreadScheduledExecutor { r ->
            Thread(r, "droneguard-virtual-stick").apply { isDaemon = true }
        }

    private val pendingLock = Any()
    private var pendingData = floatArrayOf(0f, 0f, 0f, 0f)
    private var tickFuture: ScheduledFuture<*>? = null

    @Volatile
    var virtualStickEnabled: Boolean = false
        private set

    @Volatile
    var isBraking: Boolean = false
        private set

    @Volatile
    private var manualActive: Boolean = false

    fun flightController(): FlightController? = aircraftProvider()?.flightController

    fun state(): FlightControllerState? = flightController()?.state

    fun isGoingHome(): Boolean = state()?.isGoingHome ?: false

    /** Aktiviert Virtual Sticks und stellt die Geschwindigkeits-Modi ein.
     *  Nur im Velocity-Modus bedeutet "0" wirklich "stehen bleiben". */
    fun enableVirtualSticks(cb: (Boolean) -> Unit = {}) {
        val fc = flightController()
        if (fc == null) {
            cb(false)
            return
        }
        if (!fc.isVirtualStickControlModeAvailable) {
            cb(false)
            return
        }

        fc.setVerticalControlMode(VerticalControlMode.VELOCITY)
        fc.setRollPitchControlMode(RollPitchControlMode.VELOCITY)
        fc.setYawControlMode(YawControlMode.ANGULAR_VELOCITY)

        fc.setVirtualStickModeEnabled(true, CommonCallbacks.CompletionCallback<DJIError> { error ->
            if (error == null) {
                virtualStickEnabled = true
                startTicker()
            }
            cb(error == null)
        })
    }

    fun disableVirtualSticks(cb: (Boolean) -> Unit = {}) {
        val fc = flightController()
        if (fc == null) {
            cb(false)
            return
        }
        fc.setVirtualStickModeEnabled(false, CommonCallbacks.CompletionCallback<DJIError> { error ->
            virtualStickEnabled = false
            stopTicker()
            cb(error == null)
        })
    }

    /** Bremse aktiv: 20 Hz Nullgeschwindigkeit, bis [stopBraking] gerufen wird. */
    fun startBraking() {
        if (isBraking) return
        isBraking = true
        manualActive = false
        synchronized(pendingLock) { pendingData = floatArrayOf(0f, 0f, 0f, 0f) }
        startTicker()
    }

    fun stopBraking() {
        if (!isBraking) return
        isBraking = false
        synchronized(pendingLock) { pendingData = floatArrayOf(0f, 0f, 0f, 0f) }
    }

    /** Manuelle Eingabe des virtuellen Joysticks, Werte -1..1. Bremse hat Vorrang. */
    fun setManualInput(pitch: Float, roll: Float, yaw: Float, throttle: Float) {
        manualActive = true
        if (isBraking) return
        synchronized(pendingLock) { pendingData = floatArrayOf(pitch, roll, yaw, throttle) }
        startTicker()
    }

    /** Alle Sticks loslassen. */
    fun releaseManualInput() {
        manualActive = false
        if (!isBraking) {
            synchronized(pendingLock) { pendingData = floatArrayOf(0f, 0f, 0f, 0f) }
        }
    }

    fun sendVirtualStick(
        pitch: Float,
        roll: Float,
        yaw: Float,
        verticalThrottle: Float,
        cb: (Boolean) -> Unit = {}
    ) {
        val fc = flightController()
        if (fc == null) {
            cb(false)
            return
        }
        fc.sendVirtualStickFlightControlData(
            FlightControlData(pitch, roll, yaw, verticalThrottle),
            CommonCallbacks.CompletionCallback<DJIError> { error -> cb(error == null) }
        )
    }

    fun startGoHome(cb: (Boolean) -> Unit = {}) {
        val fc = flightController()
        if (fc == null) {
            cb(false)
            return
        }
        fc.startGoHome(CommonCallbacks.CompletionCallback<DJIError> { error -> cb(error == null) })
    }

    fun cancelGoHome(cb: (Boolean) -> Unit = {}) {
        val fc = flightController()
        if (fc == null) {
            cb(false)
            return
        }
        fc.cancelGoHome(CommonCallbacks.CompletionCallback<DJIError> { error -> cb(error == null) })
    }

    fun setGoHomeHeight(meters: Int, cb: (Boolean) -> Unit = {}) {
        val fc = flightController()
        if (fc == null) {
            cb(false)
            return
        }
        fc.setGoHomeHeightInMeters(meters, CommonCallbacks.CompletionCallback<DJIError> { error -> cb(error == null) })
    }

    private fun startTicker() {
        if (tickFuture != null) return
        tickFuture = tickExecutor.scheduleAtFixedRate({ tick() }, 0, TICK_INTERVAL_MS, TimeUnit.MILLISECONDS)
    }

    private fun stopTicker() {
        tickFuture?.cancel(false)
        tickFuture = null
    }

    private fun tick() {
        if (!virtualStickEnabled) return
        val d = synchronized(pendingLock) {
            if (isBraking || manualActive) pendingData.copyOf() else floatArrayOf(0f, 0f, 0f, 0f)
        }
        sendVirtualStick(d[0], d[1], d[2], d[3]) { }
    }

    fun shutdown() {
        stopTicker()
        tickExecutor.shutdownNow()
    }
}
