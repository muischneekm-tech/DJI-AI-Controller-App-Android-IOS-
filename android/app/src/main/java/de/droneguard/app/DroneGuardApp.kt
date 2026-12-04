package de.droneguard.app

import android.app.Application
import dji.sdk.sdkmanager.DJISDKManager

class DroneGuardApp : Application() {
    override fun onCreate() {
        super.onCreate()
        try {
            DJISDKManager.setAppKey(getString(R.string.dji_app_key))
        } catch (e: Exception) {
            android.util.Log.w("DroneGuard", "setAppKey failed: ${e.message}")
        }
    }
}
