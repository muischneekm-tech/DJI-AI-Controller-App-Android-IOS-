package de.droneguard.app.dji

import android.content.Context
import android.graphics.Bitmap
import android.view.SurfaceHolder
import dji.common.util.CommonCallbacks
import dji.sdk.codec.DJICodecManager
import dji.sdk.codec.DJICodecManager.OnGetBitmapListener
import dji.sdk.products.Aircraft
import dji.sdk.camera.VideoFeeder

class VideoFeedService(
    private val context: Context,
    private val aircraftProvider: () -> Aircraft?
) {

    interface Listener {
        fun onFrame(bitmap: Bitmap, width: Int, height: Int)
        fun onVideoData(data: ByteArray, size: Int)
    }

    var listener: Listener? = null

    private var codecManager: DJICodecManager? = null
    private var videoFeed: VideoFeeder.VideoFeed? = null
    private val videoDataListener = VideoFeeder.VideoDataListener { data, size ->
        listener?.onVideoData(data, size)
        codecManager?.sendDataToDecoder(data, size)
    }

    fun setSurfaceHolder(holder: SurfaceHolder?) {
        holder?.let {
            codecManager = DJICodecManager(context, it, 1920, 1080)
            setupFeed()
        }
    }

    private fun setupFeed() {
        val feed = VideoFeeder.getInstance().primaryVideoFeed
        videoFeed = feed
        feed?.addVideoDataListener(videoDataListener, false)
    }

    fun getBitmap(cb: (Bitmap?) -> Unit) {
        codecManager?.getBitmap(object : OnGetBitmapListener {
            override fun onGetBitmap(bmp: Bitmap?) {
                cb(bmp)
            }
        })
    }

    fun stop() {
        videoFeed?.removeVideoDataListener(videoDataListener)
        codecManager?.destroyCodec()
        codecManager = null
    }
}
