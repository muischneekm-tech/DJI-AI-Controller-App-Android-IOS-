package de.droneguard.app.dji

import android.util.Log
import dji.common.camera.SettingsDefinitions
import dji.common.util.CommonCallbacks
import dji.sdk.camera.Camera
import dji.sdk.products.Aircraft

class CameraPresetExecutor(private val aircraftProvider: () -> Aircraft?) {

    private fun camera(): Camera? = aircraftProvider()?.camera

    fun execute(actionType: String, value: Any?, cb: (Boolean) -> Unit = {}) {
        val cam = camera() ?: run { cb(false); return }
        when (actionType) {
            "cameraMode" -> {
                val mode = when (value?.toString()) {
                    "video" -> SettingsDefinitions.CameraMode.RECORD_VIDEO
                    "photo" -> SettingsDefinitions.CameraMode.SHOOT_PHOTO
                    else -> SettingsDefinitions.CameraMode.RECORD_VIDEO
                }
                cam.setMode(mode, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) })
            }
            "photoMode" -> {
                val mode = when (value?.toString()) {
                    "single" -> SettingsDefinitions.ShootPhotoMode.SINGLE
                    "aeb" -> SettingsDefinitions.ShootPhotoMode.AEB
                    "timed" -> SettingsDefinitions.ShootPhotoMode.INTERVAL
                    "panorama_wide" -> SettingsDefinitions.ShootPhotoMode.PANORAMA
                    "panorama_sphere" -> SettingsDefinitions.ShootPhotoMode.PANORAMA
                    else -> SettingsDefinitions.ShootPhotoMode.SINGLE
                }
                cam.setShootPhotoMode(mode, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) })
            }
            "photoFormat" -> {
                val format = when (value?.toString()) {
                    "jpeg" -> SettingsDefinitions.PhotoFileFormat.JPEG
                    "raw" -> SettingsDefinitions.PhotoFileFormat.RAW
                    else -> SettingsDefinitions.PhotoFileFormat.JPEG
                }
                cam.setPhotoFileFormat(format, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) })
            }
            "timedShotCountdown" -> {
                val seconds = (value as? Number)?.toInt() ?: 10
                cam.setPhotoTimeIntervalSettings(
                    SettingsDefinitions.PhotoTimeIntervalSettings(seconds, 1),
                    CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) }
                )
            }
            "exposureMode" -> {
                val mode = when (value?.toString()) {
                    "manual" -> SettingsDefinitions.ExposureMode.MANUAL
                    else -> SettingsDefinitions.ExposureMode.PROGRAM
                }
                cam.setExposureMode(mode, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) })
            }
            "iso" -> {
                val iso = (value as? Number)?.toInt() ?: 100
                val isoEnum = SettingsDefinitions.ISO.ISO_100
                cam.setISO(isoEnum, CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) })
            }
            else -> cb(true)
        }
    }

    fun shootPhoto(cb: (Boolean) -> Unit = {}) {
        camera()?.startShootPhoto(CommonCallbacks.CompletionCallback<dji.common.error.DJIError> { cb(it == null) })
    }
}
