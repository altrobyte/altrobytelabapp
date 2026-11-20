package com.altrobyte.altron

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.view.View
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Jarvis on screen while he talks (founder, 21 Nov 2026: "transparent futuristic circular"): a see-through HUD orb.
 *  A glowing core, a ring of ticks and arcs turning against each other, cyan with the brand's radium green. Slow and dim
 *  while he listens or connects; faster, brighter and with a beating core while he speaks; red when something went wrong.
 *  Nothing is painted outside the rings, so the screen under it stays visible. */
class OrbView(context: Context) : View(context) {
    var speaking = false
        set(v) { field = v; invalidate() }
    var problem = false
        set(v) { field = v; invalidate() }

    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val box = RectF()
    private var energy = 0f            // eases between listening (0) and speaking (1)
    private val born = System.currentTimeMillis()

    private fun c(a: Int, r: Int, g: Int, b: Int) = Color.argb(a.coerceIn(0, 255), r, g, b)

    override fun onDraw(canvas: Canvas) {
        val d = resources.displayMetrics.density
        val cx = width / 2f
        val cy = height / 2f
        val r = min(width, height) / 2f - 3 * d
        val t = (System.currentTimeMillis() - born) / 1000f
        energy += ((if (speaking) 1f else 0f) - energy) * 0.08f
        val e = energy
        // cyan main, radium green accent; all red on a problem
        val (mr, mg, mb) = if (problem) Triple(255, 82, 82) else Triple(0, 229, 255)
        val (ar, ag, ab) = if (problem) Triple(255, 138, 128) else Triple(118, 255, 3)
        val bright = 0.55f + 0.45f * e

        // soft halo behind the rings, fading to nothing at the edge
        fill.shader = RadialGradient(cx, cy, r, intArrayOf(c((40 * bright).toInt(), mr, mg, mb), c(0, mr, mg, mb)), floatArrayOf(0.35f, 1f),
            Shader.TileMode.CLAMP)
        canvas.drawCircle(cx, cy, r, fill)
        fill.shader = null

        // outer ring of ticks, turning slowly clockwise
        val spin1 = t * (14f + 40f * e)
        stroke.strokeWidth = 1.2f * d
        for (i in 0 until 60) {
            val a = ((i * 6f + spin1) * PI / 180).toFloat()
            val long = i % 5 == 0
            val r0 = r * (if (long) 0.86f else 0.9f)
            stroke.color = c(((if (long) 210 else 110) * bright).toInt(), mr, mg, mb)
            canvas.drawLine(cx + r0 * cos(a), cy + r0 * sin(a), cx + r * 0.95f * cos(a), cy + r * 0.95f * sin(a), stroke)
        }

        // three broad arcs, turning the other way
        val r2 = r * 0.74f
        box.set(cx - r2, cy - r2, cx + r2, cy + r2)
        stroke.strokeWidth = 3f * d
        stroke.color = c((230 * bright).toInt(), mr, mg, mb)
        val spin2 = -t * (30f + 90f * e)
        for (k in 0 until 3) canvas.drawArc(box, spin2 + k * 120f, 70f, false, stroke)

        // a thin full circle with two short green arcs racing around it
        val r3 = r * 0.6f
        box.set(cx - r3, cy - r3, cx + r3, cy + r3)
        stroke.strokeWidth = 1f * d
        stroke.color = c((120 * bright).toInt(), mr, mg, mb)
        canvas.drawCircle(cx, cy, r3, stroke)
        stroke.strokeWidth = 2.4f * d
        stroke.color = c((255 * bright).toInt(), ar, ag, ab)
        val spin3 = t * (60f + 160f * e)
        canvas.drawArc(box, spin3, 28f, false, stroke)
        canvas.drawArc(box, spin3 + 180f, 28f, false, stroke)

        // the core: breathes while listening, beats while speaking
        val beat = if (e > 0.05f) (0.5f + 0.5f * sin(t * 9f) * sin(t * 3.7f)) * e else 0f
        val breathe = 0.5f + 0.5f * sin(t * 2f)
        val rc = r * (0.3f + 0.05f * breathe + 0.12f * beat)
        fill.shader = RadialGradient(cx, cy, rc, intArrayOf(c(255, 255, 255, 255),c((235 * bright).toInt(), mr, mg, mb), c(0, mr, mg, mb)),
            floatArrayOf(0f, 0.45f, 1f), Shader.TileMode.CLAMP)
        canvas.drawCircle(cx, cy, rc, fill)
        fill.shader = null
        stroke.strokeWidth = 1.5f * d
        stroke.color = c((200 * bright).toInt(), mr, mg, mb)
        canvas.drawCircle(cx, cy, r * 0.42f + 2 * d * beat, stroke)

        postInvalidateOnAnimation()
    }
}
