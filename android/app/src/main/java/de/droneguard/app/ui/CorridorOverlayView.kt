package de.droneguard.app.ui

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.util.AttributeSet
import android.view.View

class CorridorOverlayView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = 0
) : View(context, attrs, defStyleAttr) {

    private val corridorPaint = Paint().apply {
        color = Color.argb(40, 50, 211, 180)
        style = Paint.Style.FILL
    }
    private val corridorStroke = Paint().apply {
        color = Color.argb(160, 50, 211, 180)
        style = Paint.Style.STROKE
        strokeWidth = 2f
    }
    private val boxPaint = Paint().apply {
        color = Color.argb(200, 232, 163, 61)
        style = Paint.Style.STROKE
        strokeWidth = 3f
    }
    private val warnPaint = Paint().apply {
        color = Color.argb(220, 229, 72, 77)
        style = Paint.Style.STROKE
        strokeWidth = 4f
    }

    private var corridorRect: RectF? = null
    private var boxes: List<Pair<RectF, Boolean>> = emptyList()

    fun setCorridor(rect: RectF?) {
        corridorRect = rect
        invalidate()
    }

    fun setBoxes(list: List<Pair<RectF, Boolean>>) {
        boxes = list
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        corridorRect?.let {
            canvas.drawRect(it, corridorPaint)
            canvas.drawRect(it, corridorStroke)
        }
        for ((rect, critical) in boxes) {
            canvas.drawRect(rect, if (critical) warnPaint else boxPaint)
        }
    }
}
