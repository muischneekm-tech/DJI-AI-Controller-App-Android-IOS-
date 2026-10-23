package de.droneguard.app.dji

import dji.common.flightcontroller.FlightControllerState
import dji.common.flightcontroller.virtualstick.FlightControlData
import dji.common.util.CommonCallbacks
import dji.sdk.flightcontroller.FlightController
import dji.sdk.products.Aircraft

class FlightControlService(private val aircraftProvider: () -> Aircraft?) {

    fun flightController(): FlightController? = aircraftProvider()?.flightController

    fun state(): FlightControllerState? = flightController()?.state

    fun isGoingHome(): Boolean = state()?.isGoingHome ?: false

    fun sendVirtualStick(pitch: Float, roll: Float, yaw: Float, verticalThrottle: Float, cb: (Boolean) -> Unit = {}) {
        val fc = flightController() ?: run { cb(false); return }
        fc.sendVirtualStickFlightControlData(
            FlightControlData(pitch, roll, yaw, verticalThrottle),
            CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error -> cb(error == null) }
        )
    }

    fun enableVirtualStick(enabled: Boolean, cb: (Boolean) -> Unit = {}) {
        flightController()?.setVirtualStickModeEnabled(enabled, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error ->
            cb(error == null)
        })
    }

    fun startGoHome(cb: (Boolean) -> Unit = {}) {
        flightController()?.startGoHome(CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error -> cb(error == null) })
    }

    fun cancelGoHome(cb: (Boolean) -> Unit = {}) {
        flightController()?.cancelGoHome(CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error -> cb(error == null) })
    }

    fun setGoHomeHeight(meters: Int, cb: (Boolean) -> Unit = {}) {
        flightController()?.setGoHomeHeightInMeters(meters, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error -> cb(error == null) })
    }
}
