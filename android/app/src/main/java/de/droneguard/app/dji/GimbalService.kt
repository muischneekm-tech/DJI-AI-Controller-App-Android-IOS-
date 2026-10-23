package de.droneguard.app.dji

import dji.common.gimbal.GimbalMode
import dji.common.util.CommonCallbacks
import dji.sdk.gimbal.Gimbal
import dji.sdk.products.Aircraft

class GimbalService(private val aircraftProvider: () -> Aircraft?) {

    fun gimbal(): Gimbal? {
        val aircraft = aircraftProvider() ?: return null
        return try { aircraft.gimbal } catch (_: Exception) { aircraft.gimbals?.firstOrNull() }
    }

    fun currentPitch(): Double {
        return 0.0
    }

    fun setMode(mode: GimbalMode, cb: (Boolean) -> Unit = {}) {
        gimbal()?.setMode(mode, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error ->
            cb(error == null)
        })
    }

    fun rotatePitch(pitchDeg: Int, cb: (Boolean) -> Unit = {}) {
        gimbal()?.rotate(
            dji.common.gimbal.Rotation.Builder()
                .mode(dji.common.gimbal.RotationMode.ABSOLUTE_ANGLE)
                .pitch(pitchDeg.toFloat())
                .roll(0f)
                .yaw(0f)
                .time(0.5)
                .build(),
            CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { error -> cb(error == null) }
        )
    }
}
