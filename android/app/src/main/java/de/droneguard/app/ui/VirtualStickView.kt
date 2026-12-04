package de.droneguard.app.ui

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.View

class VirtualStickView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = 0
) : View(context, attrs, defStyleAttr) {

    interface Listener {
        fun onStick(x: Float, y: Float)
    }

    var listener: Listener? = null

    private val basePaint = Paint().apply {
        color = Color.argb(120, 255, 255, 255)
        style = Paint.Style.STROKE
        strokeWidth = 3f
    }
    private val knobPaint = Paint().apply {
        color = Color.argb(220, 255, 255, 255)
        style = Paint.Style.FILL
    }

    private var knobX = 0f
    private var knobY = 0f

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        knobX = w / 2f
        knobY = h / 2f
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val cx = width / 2f
        val cy = height / 2f
        val r = minOf(width, height) / 2f - 6f
        canvas.drawCircle(cx, cy, r, basePaint)
        canvas.drawCircle(knobX, knobY, r * 0.32f, knobPaint)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> {
                val cx = width / 2f
                val cy = height / 2f
                val r = minOf(width, height) / 2f - 6f
                var dx = event.x - cx
                var dy = event.y - cy
                val dist = kotlin.math.hypot(dx, dy)
                if (dist > r) {
                    dx = dx * r / dist
                    dy = dy * r / dist
                }
                knobX = cx + dx
                knobY = cy + dy
                listener?.onStick(dx / r, dy / r)
                invalidate()
                return true
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                knobX = width / 2f
                knobY = height / 2f
                listener?.onStick(0f, 0f)
                invalidate()
                return true
            }
        }
        return super.onTouchEvent(event)
    }
}
