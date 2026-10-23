package de.droneguard.app.dji

import android.graphics.Bitmap
import android.graphics.RectF
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.objects.DetectedObject
import com.google.mlkit.vision.objects.ObjectDetection
import com.google.mlkit.vision.objects.defaults.ObjectDetectorOptions

class ObjectDetector {

    private val detector = ObjectDetection.getClient(
        ObjectDetectorOptions.Builder()
            .setDetectorMode(ObjectDetectorOptions.STREAM_MODE)
            .enableMultipleObjects()
            .enableClassification()
            .build()
    )

    fun detect(bitmap: Bitmap, onResult: (List<DetectedObject>) -> Unit, onError: (Exception) -> Unit = {}) {
        val image = InputImage.fromBitmap(bitmap, 0)
        detector.process(image)
            .addOnSuccessListener { onResult(it) }
            .addOnFailureListener { onError(it) }
    }

    fun toBoxes(objects: List<DetectedObject>, bitmap: Bitmap): List<Pair<RectF, String>> {
        return objects.map { obj ->
            val r = obj.boundingBox
            val rect = RectF(r.left.toFloat(), r.top.toFloat(), r.right.toFloat(), r.bottom.toFloat())
            val label = obj.labels.firstOrNull()?.text ?: "unknown"
            rect to label
        }
    }
}
