package de.droneguard.app.dji

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import dji.common.error.DJIError
import dji.sdk.base.BaseProduct
import dji.sdk.products.Aircraft
import dji.sdk.sdkmanager.DJISDKInitEvent
import dji.sdk.sdkmanager.DJISDKManager

class DJIConnectionManager(
    private val context: Context,
    private val onState: (connected: Boolean, message: String, product: BaseProduct?) -> Unit
) {
    private val handler = Handler(Looper.getMainLooper())
    private var registered = false

    fun register() {
        if (registered) return
        registered = true
        DJISDKManager.getInstance().registerApp(context, object : DJISDKManager.SDKManagerCallback {
            override fun onRegister(error: DJIError?) {
                val ok = error == null || (error.errorCode == 0)
                if (ok) {
                    handler.post { onState(false, "SDK registriert - verbinde Produkt...", null) }
                    DJISDKManager.getInstance().startConnectionToProduct()
                } else {
                    handler.post { onState(false, "SDK-Registrierung fehlgeschlagen: ${error?.description}", null) }
                }
            }

            override fun onProductDisconnect() {
                handler.post { onState(false, "Produkt getrennt", null) }
            }

            override fun onProductConnect(product: BaseProduct) {
                handler.post { onState(true, "Verbunden: ${product.model?.name ?: product.model}", product) }
            }

            override fun onProductChanged(product: BaseProduct) {
                handler.post { onState(true, "Produkt gewechselt: ${product.model?.name ?: product.model}", product) }
            }

            override fun onComponentChange(
                componentKey: BaseProduct.ComponentKey?,
                oldComponent: dji.sdk.base.BaseComponent?,
                newComponent: dji.sdk.base.BaseComponent?
            ) {
                // no-op
            }

            override fun onInitProcess(event: DJISDKInitEvent?, progress: Int) {
                handler.post { onState(false, "SDK init $progress%", null) }
            }

            override fun onDatabaseDownloadProgress(current: Long, total: Long) {
                // no-op
            }
        })
    }

    fun product(): BaseProduct? = DJISDKManager.getInstance().product

    fun isAircraft(): Boolean = product() is Aircraft

    fun aircraft(): Aircraft? = product() as? Aircraft

    companion object {
        private const val TAG = "DJIConnectionManager"
    }
}
