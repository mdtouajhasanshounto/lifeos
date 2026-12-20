package com.lifeos.lifeos

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.view.View

/// কালো বিন্দু pack-এর native বিন্দু-উপাদান — Flutter-এর
/// lib/widgets/dot_matrix.dart-এর একই ৫×৭ ছাঁচ, যাতে native
/// LockActivity/Cooldown পর্দা Flutter lock পর্দার মতোই দেখায়।
object DotGlyphs {
    private val glyphs: Map<Char, List<String>> = mapOf(
        '0' to listOf(".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."),
        '1' to listOf("..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."),
        '2' to listOf(".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"),
        '3' to listOf(".###.", "#...#", "....#", "..##.", "....#", "#...#", ".###."),
        '4' to listOf("...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."),
        '5' to listOf("#####", "#....", "####.", "....#", "....#", "#...#", ".###."),
        '6' to listOf("..##.", ".#...", "#....", "####.", "#...#", "#...#", ".###."),
        '7' to listOf("#####", "....#", "...#.", "..#..", "..#..", "..#..", "..#.."),
        '8' to listOf(".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."),
        '9' to listOf(".###.", "#...#", "#...#", ".####", "....#", "...#.", ".##.."),
        'L' to listOf("#....", "#....", "#....", "#....", "#....", "#....", "#####"),
        'I' to listOf(".###.", "..#..", "..#..", "..#..", "..#..", "..#..", ".###."),
        'F' to listOf("#####", "#....", "#....", "####.", "#....", "#....", "#...."),
        'E' to listOf("#####", "#....", "#....", "####.", "#....", "#....", "#####"),
        'O' to listOf(".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."),
        'S' to listOf(".####", "#....", "#....", ".###.", "....#", "....#", "####.")
    )

    private val blank = List(7) { "....." }

    fun rowsFor(ch: Char): List<String> = glyphs[ch] ?: blank

    /// [heightPx] উচ্চতায় [text] আঁকলে কত চওড়া হবে (Flutter-এর
    /// DotMatrixText.widthFor-এর একই হিসাব)।
    fun widthFor(text: String, heightPx: Float): Float {
        if (text.isEmpty()) return 0f
        return (heightPx / 7f) * (text.length * 6 - 1)
    }

    /// বাঁ-ওপরের কোণা ([left], [top]) থেকে বিন্দু দিয়ে লেখা আঁকো।
    /// [accentFrom] থেকে শেষের অক্ষরগুলো [accentColor]-এ
    /// (যেমন LIFE**OS**)।
    fun draw(
        canvas: Canvas,
        text: String,
        left: Float,
        top: Float,
        heightPx: Float,
        color: Int,
        accentColor: Int = color,
        accentFrom: Int = text.length
    ) {
        if (text.isEmpty() || heightPx <= 0f) return
        val pitch = heightPx / 7f
        val radius = pitch * 0.38f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        text.forEachIndexed { i, ch ->
            paint.color = if (i >= accentFrom) accentColor else color
            val rows = rowsFor(ch)
            for (row in 0 until 7) {
                for (col in 0 until 5) {
                    if (rows[row][col] != '#') continue
                    canvas.drawCircle(
                        left + (i * 6 + col + 0.5f) * pitch,
                        top + (row + 0.5f) * pitch,
                        radius,
                        paint
                    )
                }
            }
        }
    }
}

/// বিন্দু দিয়ে লেখা সংখ্যা/শিরোনাম (ইংরেজি বড় হাতের + সংখ্যা)।
/// মাপ layout থেকেই আসে — উচ্চতা ধরে বিন্দু বসে, লেখা মাঝখানে থাকে।
class DotMatrixView(
    context: Context,
    private val text: String,
    private val color: Int,
    private val accentColor: Int = color,
    private val accentFrom: Int = text.length
) : View(context) {

    init {
        contentDescription = text
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val textWidth = DotGlyphs.widthFor(text, height.toFloat())
        DotGlyphs.draw(
            canvas, text,
            left = (width - textWidth) / 2f,
            top = 0f,
            heightPx = height.toFloat(),
            color = color,
            accentColor = accentColor,
            accentFrom = accentFrom
        )
    }
}

/// কালো বিন্দু ধাঁচের হালকা বিন্দু-জালি (opaque কালোর ওপরে)।
/// Flutter-এর DotGridPainter-এর একই মাপ: spacing 28dp,
/// radius 1.1dp, সাদা alpha 20।
class DotGridView(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.argb(20, 255, 255, 255)
        style = Paint.Style.FILL
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val step = 28f * resources.displayMetrics.density
        val r = 1.1f * resources.displayMetrics.density
        var y = step / 2
        while (y < height) {
            var x = step / 2
            while (x < width) {
                canvas.drawCircle(x, y, r, paint)
                x += step
            }
            y += step
        }
    }
}
