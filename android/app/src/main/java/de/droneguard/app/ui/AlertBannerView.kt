package de.droneguard.app.ui

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.util.AttributeSet
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.TextView

class AlertBannerView @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = 0
) : LinearLayout(context, attrs, defStyleAttr) {

    private val text = TextView(context).apply {
        setTextColor(Color.WHITE)
        textSize = 14f
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        setPadding(24, 12, 24, 12)
    }

    init {
        orientation = HORIZONTAL
        background = GradientDrawable().apply {
            cornerRadius = 24f
            setColor(Color.argb(220, 229, 72, 77))
        }
        addView(text)
    }

    fun show(message: String, critical: Boolean) {
        text.text = message
        val bg = background as GradientDrawable
        bg.setColor(if (critical) Color.argb(220, 229, 72, 77) else Color.argb(200, 232, 163, 61))
        visibility = VISIBLE
    }

    fun hide() {
        visibility = GONE
    }
}
