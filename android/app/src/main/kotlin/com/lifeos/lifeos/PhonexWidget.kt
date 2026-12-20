package com.lifeos.lifeos

import android.app.PendingIntent
import android.app.usage.UsageStatsManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Bundle
import android.widget.RemoteViews
import java.util.Calendar
import kotlin.concurrent.thread

/**
 * PhoneX home-screen widget — আজ ফোন কতক্ষণ চলেছে, বেশি ব্যবহারের
 * অ্যাপগুলো icon/সময়/barসহ। বড় আকারে ৪টা + গতকালের তুলনা,
 * ছোট আকারে ৩টা। Theme (Glass/গাঢ়/খাতা) lock theme bridge-এর
 * SharedPreferences থেকে পড়ে; theme বদলালে MainActivity refresh করে।
 * প্রতি ৩০ মিনিটে ও অ্যাপ খুললে হালনাগাদ।
 */
class PhonexWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray
    ) {
        for (id in ids) updateOne(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        newOptions: Bundle
    ) {
        updateOne(context, manager, id)
    }

    companion object {
        fun refreshAll(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, PhonexWidgetProvider::class.java)
                )
                for (id in ids) updateOne(context, manager, id)
            } catch (_: Exception) {
            }
        }

        private val barColors = intArrayOf(
            Color.parseColor("#1877F2"), Color.parseColor("#E62117"),
            Color.parseColor("#0E9F6E"), Color.parseColor("#F2B01E")
        )

        private fun bn(n: Long): String {
            val digits = "০১২৩৪৫৬৭৮৯"
            return n.toString().map { ch ->
                if (ch in '0'..'9') digits[ch - '0'] else ch
            }.joinToString("")
        }

        private fun fmtTime(ms: Long): String {
            val minutes = ms / 60000
            return if (minutes >= 60) {
                "${bn(minutes / 60)}ঘণ্টা ${bn(minutes % 60)}মিনিট"
            } else "${bn(minutes)}মিনিট"
        }

        private fun fmtShort(ms: Long): String {
            val minutes = ms / 60000
            return if (minutes >= 60) {
                "${bn(minutes / 60)}ঘণ্টা ${bn(minutes % 60)}মি"
            } else "${bn(minutes)}মি"
        }

        private data class Row(val pkg: String, val label: String, val ms: Long)

        /** (আজকের তালিকা, আজ মোট, গতকাল মোট) — usage access না থাকলে null। */
        private fun usage(
            context: Context
        ): Triple<List<Row>, Long, Long>? {
            return try {
                val um = context.getSystemService(
                    Context.USAGE_STATS_SERVICE
                ) as UsageStatsManager
                val today = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
                }
                val now = System.currentTimeMillis()
                val stats = um.queryUsageStats(
                    UsageStatsManager.INTERVAL_DAILY, today.timeInMillis, now
                )
                if (stats.isNullOrEmpty()) return null
                val byPkg = stats.groupBy { it.packageName }
                    .mapValues { (_, v) -> v.sumOf { it.totalTimeInForeground } }
                    .filter { it.value > 0 && it.key != "com.android.systemui" }
                val pm = context.packageManager
                val rows = byPkg.entries.sortedByDescending { it.value }
                    .take(4).map { (pkg, ms) ->
                        val label = try {
                            val info = pm.getApplicationInfo(pkg, 0)
                            pm.getApplicationLabel(info).toString()
                        } catch (_: Exception) { pkg }
                        Row(pkg, label, ms)
                    }
                val yesterdayStats = um.queryUsageStats(
                    UsageStatsManager.INTERVAL_DAILY,
                    today.timeInMillis - 86400000L, today.timeInMillis
                )
                val yesterday = yesterdayStats
                    ?.filter { it.packageName != "com.android.systemui" }
                    ?.groupBy { it.packageName }
                    ?.values?.sumOf { v -> v.sumOf { it.totalTimeInForeground } }
                    ?: 0L
                Triple(rows, byPkg.values.sum(), yesterday)
            } catch (_: Exception) {
                null
            }
        }

        private fun updateOne(
            context: Context,
            manager: AppWidgetManager,
            id: Int
        ) {
            // Usage হিসাব background-এ, ছবি বানিয়ে widget-এ বসানো হয়।
            thread {
                try {
                    val options = manager.getAppWidgetOptions(id)
                    val widthDp = options.getInt(
                        AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 320
                    ).coerceIn(180, 480)
                    val heightDp = options.getInt(
                        AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 220
                    ).coerceIn(140, 420)
                    val large = heightDp >= 210
                    val bitmap = render(context, widthDp, heightDp, large)
                    val views = RemoteViews(
                        context.packageName, R.layout.phonex_widget
                    )
                    views.setImageViewBitmap(R.id.phonex_widget_image, bitmap)
                    val intent = Intent(context, MainActivity::class.java)
                        .apply {
                            putExtra("open_phonex", true)
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_CLEAR_TOP
                        }
                    val pending = PendingIntent.getActivity(
                        context, 7, intent,
                        PendingIntent.FLAG_UPDATE_CURRENT or
                            PendingIntent.FLAG_IMMUTABLE
                    )
                    views.setOnClickPendingIntent(
                        R.id.phonex_widget_root, pending
                    )
                    manager.updateAppWidget(id, views)
                } catch (_: Exception) {
                }
            }
        }

        private fun render(
            context: Context,
            widthDp: Int,
            heightDp: Int,
            large: Boolean
        ): Bitmap {
            val density = context.resources.displayMetrics.density
            val w = (widthDp * density).toInt().coerceAtLeast(360)
            val h = (heightDp * density).toInt().coerceAtLeast(280)
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val prefs = context.getSharedPreferences(
                "lifeos_lock_theme", Context.MODE_PRIVATE
            )
            val style = prefs.getString("style", "dark")
            val paper = prefs.getInt("paper", Color.parseColor("#FDF6E3"))
            val ink = prefs.getInt("ink", Color.parseColor("#3D2C1E"))
            val margin = prefs.getInt("margin", Color.parseColor("#DC7878"))
            val (bg, text, sub, track) = when (style) {
                "notebook" -> listOf(
                    paper, ink, ink, Color.argb(50, 120, 90, 40)
                )
                "glass" -> listOf(
                    Color.parseColor("#F2FBF7"), Color.parseColor("#0F2832"),
                    Color.parseColor("#5A7A72"), Color.parseColor("#DCEEE6")
                )
                else -> listOf(
                    Color.parseColor("#0B1020"), Color.WHITE,
                    Color.parseColor("#9AA0B4"), Color.parseColor("#2A3048")
                )
            }
            fun dp(v: Float) = v * density
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = bg }
            canvas.drawRoundRect(
                RectF(0f, 0f, w.toFloat(), h.toFloat()),
                dp(18f), dp(18f), bgPaint
            )
            if (style == "notebook") {
                val line = Paint().apply {
                    color = Color.argb(140, 170, 195, 220)
                    strokeWidth = dp(1f)
                }
                var y = dp(34f)
                while (y < h) {
                    canvas.drawLine(0f, y, w.toFloat(), y, line)
                    y += dp(30f)
                }
                val mp = Paint().apply {
                    color = Color.argb(
                        205, Color.red(margin),
                        Color.green(margin), Color.blue(margin)
                    )
                    strokeWidth = dp(1.6f)
                }
                canvas.drawLine(dp(30f), 0f, dp(30f), h.toFloat(), mp)
            }

            val pad = dp(16f)
            val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sub
                textSize = dp(13f)
            }
            canvas.drawText("আজ ফোন চলেছে", pad, pad + dp(13f), titlePaint)
            // PhoneX chip
            val chipPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.parseColor("#0E9F6E")
            }
            val chipText = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE
                textSize = dp(12f)
                typeface = Typeface.DEFAULT_BOLD
                textAlign = Paint.Align.CENTER
            }
            val chipW = dp(72f)
            canvas.drawRoundRect(
                RectF(w - pad - chipW, pad - dp(2f), w - pad, pad + dp(22f)),
                dp(12f), dp(12f), chipPaint
            )
            canvas.drawText(
                "PhoneX", w - pad - chipW / 2, pad + dp(14f), chipText
            )

            val data = usage(context)
            val bigPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = text
                textSize = dp(30f)
                typeface = Typeface.DEFAULT_BOLD
            }
            if (data == null) {
                canvas.drawText("অনুমতি বাকি", pad, pad + dp(52f), bigPaint)
                val note = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = sub
                    textSize = dp(13f)
                }
                canvas.drawText(
                    "Usage access দিলে আসল হিসাব দেখাবে।",
                    pad, pad + dp(80f), note
                )
                canvas.drawText(
                    "চাপ দিয়ে PhoneX খুলে অনুমতি দিন।",
                    pad, pad + dp(100f), note
                )
                return bmp
            }
            val (rows, total, yesterday) = data
            canvas.drawText(fmtTime(total), pad, pad + dp(52f), bigPaint)

            val show = rows.take(if (large) 4 else 3)
            val maxMs = show.maxOfOrNull { it.ms } ?: 1L
            var y = pad + dp(76f)
            val rowH = dp(44f)
            val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = text
                textSize = dp(14f)
            }
            val timePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = sub
                textSize = dp(12.5f)
                textAlign = Paint.Align.RIGHT
            }
            show.forEachIndexed { i, row ->
                // আসল icon
                try {
                    val icon = context.packageManager
                        .getApplicationIcon(row.pkg)
                    icon.setBounds(
                        pad.toInt(), y.toInt(),
                        (pad + dp(30f)).toInt(), (y + dp(30f)).toInt()
                    )
                    icon.draw(canvas)
                } catch (_: Exception) {
                    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = barColors[i % barColors.size]
                    }
                    canvas.drawRoundRect(
                        RectF(pad, y, pad + dp(30f), y + dp(30f)),
                        dp(8f), dp(8f), p
                    )
                }
                val textX = pad + dp(40f)
                canvas.drawText(row.label, textX, y + dp(14f), labelPaint)
                canvas.drawText(fmtShort(row.ms), w - pad, y + dp(14f), timePaint)
                val barY = y + dp(22f)
                val barW = w - pad - textX
                val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = track
                }
                canvas.drawRoundRect(
                    RectF(textX, barY, textX + barW, barY + dp(6f)),
                    dp(3f), dp(3f), trackPaint
                )
                val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = barColors[i % barColors.size]
                }
                val fillW = barW * (row.ms.toFloat() / maxMs)
                canvas.drawRoundRect(
                    RectF(textX, barY, textX + fillW, barY + dp(6f)),
                    dp(3f), dp(3f), fillPaint
                )
                y += rowH
            }
            if (large && yesterday > 0) {
                val diffMin = (total - yesterday) / 60000
                val compare = when {
                    diffMin > 0 -> "গতকালের চেয়ে ${bn(diffMin)} মিনিট বেশি"
                    diffMin < 0 -> "গতকালের চেয়ে ${bn(-diffMin)} মিনিট কম"
                    else -> "গতকালের সমান"
                }
                val cp = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.parseColor("#0E9F6E")
                    textSize = dp(13f)
                    typeface = Typeface.DEFAULT_BOLD
                }
                canvas.drawText(compare, pad, y + dp(16f), cp)
            }
            return bmp
        }
    }
}
