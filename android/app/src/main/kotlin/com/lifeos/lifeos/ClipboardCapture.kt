package com.lifeos.lifeos

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONArray

/**
 * অ্যাপের বাইরে copy ধরা।
 *
 * Android ১০+ থেকে বন্ধ অ্যাপ clipboard পড়তে পারে না। Accessibility
 * service চালু থাকলে "Copy" বোতাম চাপা ধরে (AppLockService থেকে) একটু
 * পরে clipboard পড়া যায় — তখন লেখা এখানে জমা হয়, notification-এ
 * জানানো হয়, আর অ্যাপে ঢুকলে Dart pollCaptured দিয়ে নিয়ে নেয়।
 *
 * সীমা: সব অ্যাপে Copy বোতামের লেখা একরকম নয়, তাই মাঝে মাঝে ধরা
 * নাও পড়তে পারে; তখন অ্যাপে ঢুকলেই জমা হওয়ার fallback আছে।
 * গোপন লেখা notification-এ দেখানো হয় না।
 */
object ClipboardCapture {
    private const val PREFS = "clipboard_capture"
    private const val KEY_QUEUE = "queue"
    private const val KEY_LAST = "last"
    private const val CHANNEL_ID = "lifeos_clipboard"
    private const val NOTIF_ID = 470001

    private val copyWords = listOf(
        "copy", "কপি", "copy text", "copy link", "কপি করুন", "অনুলিপি"
    )

    fun looksLikeCopyAction(texts: List<String>): Boolean {
        return texts.any { t ->
            val s = t.trim().lowercase()
            s.isNotEmpty() && copyWords.any { s == it || s.startsWith("$it ") }
        }
    }

    /** Copy চাপার পর ডাকা হয় — clipboard পড়ে জমা + notification। */
    fun captureNow(context: Context) {
        try {
            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE)
                    as ClipboardManager
            val clip: ClipData = cm.primaryClip ?: return
            if (clip.itemCount == 0) return
            val text = clip.getItemAt(0).coerceToText(context)?.toString()
                ?.trim() ?: return
            if (text.isEmpty()) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            if (prefs.getString(KEY_LAST, null) == text) return
            prefs.edit().putString(KEY_LAST, text).apply()
            enqueue(context, text)
            notifyCaptured(context)
        } catch (_: Exception) {
        }
    }

    private fun enqueue(context: Context, text: String) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(prefs.getString(KEY_QUEUE, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }
        arr.put(text)
        // সারি ছোট রাখা — সর্বশেষ ৫০টা।
        while (arr.length() > 50) arr.remove(0)
        prefs.edit().putString(KEY_QUEUE, arr.toString()).apply()
    }

    /** Dart থেকে ডাকা হয় — জমা লেখাগুলো দিয়ে সারি খালি করে। */
    fun poll(context: Context): List<String> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = try {
            JSONArray(prefs.getString(KEY_QUEUE, "[]"))
        } catch (_: Exception) {
            JSONArray()
        }
        val out = mutableListOf<String>()
        for (i in 0 until arr.length()) out.add(arr.optString(i))
        prefs.edit().putString(KEY_QUEUE, "[]").apply()
        return out.filter { it.isNotEmpty() }
    }

    private fun notifyCaptured(context: Context) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                    as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "Smart Clipboard",
                        NotificationManager.IMPORTANCE_LOW
                    ).apply {
                        description = "বাইরে copy করা লেখা জমা হলে জানায়"
                    }
                )
            }
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val pending = PendingIntent.getActivity(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val notif = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_menu_edit)
                .setContentTitle("📋 কপি জমা হয়েছে")
                .setContentText("Smart Clipboard-এ রাখা হয়েছে")
                .setContentIntent(pending)
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
            nm.notify(NOTIF_ID, notif)
        } catch (_: Exception) {
        }
    }
}
