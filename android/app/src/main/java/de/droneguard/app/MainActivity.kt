package de.droneguard.app

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.RectF
import android.os.Bundle
import android.util.Log
import android.view.SurfaceHolder
import android.view.View
import android.widget.Button
import android.widget.TextView
import android.widget.Toast
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import de.droneguard.app.core.CameraPresetLoader
import de.droneguard.app.core.DroneProfile
import de.droneguard.app.core.OpenRouterClient
import de.droneguard.app.core.VisionAnalysis
import de.droneguard.app.dji.AntiCrashCoordinator
import de.droneguard.app.dji.CameraPresetExecutor
import de.droneguard.app.dji.DJIConnectionManager
import de.droneguard.app.dji.DroneGuardActivity
import de.droneguard.app.dji.FlightControlService
import de.droneguard.app.dji.GimbalService
import de.droneguard.app.dji.ObjectDetector
import de.droneguard.app.dji.VideoFeedService
import de.droneguard.app.ui.AlertBannerView
import de.droneguard.app.ui.CorridorOverlayView
import de.droneguard.app.ui.VirtualStickView
import dji.sdk.products.Aircraft
import java.util.concurrent.Executors

class MainActivity : DroneGuardActivity() {

    private lateinit var connectionManager: DJIConnectionManager
    private lateinit var flightControl: FlightControlService
    private lateinit var gimbal: GimbalService
    private lateinit var presets: CameraPresetExecutor
    private lateinit var videoFeed: VideoFeedService
    private lateinit var objectDetector: ObjectDetector
    private lateinit var antiCrash: AntiCrashCoordinator

    private lateinit var tvConnection: TextView
    private lateinit var tvSdkInfo: TextView
    private lateinit var tvDistance: TextView
    private lateinit var tvLevel: TextView
    private lateinit var alertBanner: AlertBannerView
    private lateinit var corridorOverlay: CorridorOverlayView
    private lateinit var surfaceHolder: SurfaceHolder

    private var aircraft: Aircraft? = null
    private val profile by lazy { DroneProfile.load(this) }
    private val openRouter by lazy {
        OpenRouterClient(
            apiKey = getString(R.string.openrouter_api_key),
            baseUrl = getString(R.string.openrouter_base_url),
            model = getString(R.string.openrouter_model)
        )
    }

    private val frameExecutor = Executors.newSingleThreadExecutor()
    private var lastFrameMs = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        tvConnection = findViewById(R.id.tvConnection)
        tvSdkInfo = findViewById(R.id.tvSdkInfo)
        tvDistance = findViewById(R.id.tvDistance)
        tvLevel = findViewById(R.id.tvLevel)
        alertBanner = findViewById(R.id.alertBanner)
        corridorOverlay = findViewById(R.id.corridorOverlay)

        val videoView = findViewById<android.view.SurfaceView>(R.id.videoView)
        surfaceHolder = videoView.holder
        surfaceHolder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) {
                videoFeed.setSurfaceHolder(holder)
            }
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}
            override fun surfaceDestroyed(holder: SurfaceHolder) {
                videoFeed.stop()
            }
        })

        flightControl = FlightControlService { aircraft }
        gimbal = GimbalService { aircraft }
        presets = CameraPresetExecutor { aircraft }
        videoFeed = VideoFeedService(this, { aircraft })
        objectDetector = ObjectDetector()

        antiCrash = AntiCrashCoordinator(
            thresholds = profile.thresholds,
            profileLookup = { DroneProfile.realHeightM(profile, it) ?: profile.thresholds.unknownObjectSizeM },
            isHazard = { DroneProfile.isHazard(profile, it) },
            onAlert = { level, reason, distance ->
                runOnUiThread {
                    tvLevel.text = level
                    tvDistance.text = distance?.let { String.format("%.1f m", it) } ?: "-- m"
                    when (level) {
                        "CRITICAL" -> {
                            tvLevel.setTextColor(getColor(R.color.dg_critical))
                            if (reason != null) alertBanner.show(reason, true) else alertBanner.hide()
                        }
                        "WARN" -> {
                            tvLevel.setTextColor(getColor(R.color.dg_warn))
                            if (reason != null) alertBanner.show(reason, false) else alertBanner.hide()
                        }
                        else -> {
                            tvLevel.setTextColor(getColor(R.color.dg_accent))
                            alertBanner.hide()
                        }
                    }
                }
            },
            onBrake = { brake ->
                runOnUiThread {
                    if (brake) {
                        flightControl.sendVirtualStick(0f, 0f, 0f, 0f) {}
                    }
                }
            },
            requestLlm = { jpeg, prompt, cb ->
                frameExecutor.execute {
                    try {
                        val analysis = openRouter.analyze(jpeg, prompt)
                        runOnUiThread { cb(analysis) }
                    } catch (e: Exception) {
                        Log.w("DroneGuard", "LLM failed: ")
                        runOnUiThread { cb(null) }
                    }
                }
            }
        )

        connectionManager = DJIConnectionManager(this) { connected, message, product ->
            runOnUiThread {
                tvConnection.text = if (connected) getString(R.string.connected) else getString(R.string.disconnected)
                tvSdkInfo.text = message
                val p = product
                if (p is Aircraft) {
                    aircraft = p
                    Toast.makeText(this@MainActivity, "Drohne verbunden", Toast.LENGTH_SHORT).show()
                }
            }
        }

        videoFeed.listener = object : VideoFeedService.Listener {
            override fun onFrame(bitmap: Bitmap, width: Int, height: Int) {}
            override fun onVideoData(data: ByteArray, size: Int) {
                val now = System.currentTimeMillis()
                if (now - lastFrameMs < profile.thresholds.minFrameIntervalMs) return
                lastFrameMs = now

                videoFeed.getBitmap { bmp ->
                    if (bmp == null) return@getBitmap
                    frameExecutor.execute {
                        objectDetector.detect(bmp, { detected ->
                            val boxes = objectDetector.toBoxes(detected, bmp)
                            antiCrash.processFrame(bmp, boxes, bmp.width, bmp.height)
                        }, { })
                    }
                }
            }
        }

        findViewById<VirtualStickView>(R.id.leftStick).listener = object : VirtualStickView.Listener {
            override fun onStick(x: Float, y: Float) {
            }
        }
        findViewById<VirtualStickView>(R.id.rightStick).listener = object : VirtualStickView.Listener {
            override fun onStick(x: Float, y: Float) {
            }
        }

        findViewById<Button>(R.id.btnPhoto).setOnClickListener { presets.shootPhoto {} }
        findViewById<Button>(R.id.btnGimbal).setOnClickListener { gimbal.rotatePitch(-45) {} }
        findViewById<Button>(R.id.btnRth).setOnClickListener {
            if (antiCrash.controller.lastDistanceM != null &&
                antiCrash.controller.lastDistanceM!! < profile.thresholds.rthDistM) {
                Toast.makeText(this@MainActivity, "RTH blockiert: Hindernis zu nah", Toast.LENGTH_SHORT).show()
            } else {
                flightControl.startGoHome {}
            }
        }
        findViewById<Button>(R.id.btnPresets).setOnClickListener {
            Toast.makeText(this@MainActivity, "Presets: ", Toast.LENGTH_SHORT).show()
        }
        findViewById<Button>(R.id.btnObjects).setOnClickListener {
            Toast.makeText(this@MainActivity, "Objekterkennung aktiv", Toast.LENGTH_SHORT).show()
        }

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.ACCESS_FINE_LOCATION), 1001)
        }

        connectionManager.register()
    }

    override fun onDestroy() {
        super.onDestroy()
        videoFeed.stop()
        frameExecutor.shutdown()
    }
}
