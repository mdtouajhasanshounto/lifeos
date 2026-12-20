package com.lifeos.lifeos

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.widget.RemoteViews
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * নতুন feature bundle-এর native অংশ:
 *  - fingerprint যাচাই (framework BiometricPrompt, API 28+; পুরনো ফোনে
 *    শুধু PIN চলবে — Dart দিকে সেটা জানানো হয়)
 *  - home screen widget-এর তথ্য রাখা ও হালনাগাদ
 */
object LifeToolsNative {
    const val PREFS = "lifeos_widget"

    fun install(activity: Activity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "lifeos/biometric")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "available" -> result.success(biometricAvailable(activity))
                    "authenticate" -> authenticate(
                        activity,
                        call.argument<String>("reason") ?: "যাচাই করো",
                        result
                    )
                    else -> result.notImplemented()
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "lifeos/widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        saveWidgetData(activity, call.arguments as? Map<*, *>)
                        LifeOSWidgetProvider.refreshAll(activity)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun biometricAvailable(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        return try {
            val manager =
                context.getSystemService(Context.BIOMETRIC_SERVICE) as BiometricManager
            manager.canAuthenticate(
                BiometricManager.Authenticators.BIOMETRIC_WEAK
            ) == BiometricManager.BIOMETRIC_SUCCESS
        } catch (e: Exception) {
            false
        }
    }

    private fun authenticate(
        activity: Activity,
        reason: String,
        result: MethodChannel.Result
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P ||
            !biometricAvailable(activity)
        ) {
            result.success(false)
            return
        }
        try {
            val prompt = BiometricPrompt.Builder(activity)
                .setTitle("LifeOS")
                .setSubtitle(reason)
                .setNegativeButton(
                    "PIN দেব",
                    Executors.newSingleThreadExecutor()
                ) { _, _ ->
                    activity.runOnUiThread { result.success(false) }
                }
                .build()
            prompt.authenticate(
                CancellationSignal(),
                Executors.newSingleThreadExecutor(),
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        authResult: BiometricPrompt.AuthenticationResult?
                    ) {
                        activity.runOnUiThread { result.success(true) }
                    }

                    override fun onAuthenticationError(
                        errorCode: Int,
                        errString: CharSequence?
                    ) {
                        activity.runOnUiThread { result.success(false) }
                    }

                    override fun onAuthenticationFailed() {
                        // ভুল আঙুল — prompt খোলা থাকে, আবার চেষ্টা করা যায়।
                    }
                }
            )
        } catch (e: Exception) {
            result.success(false)
        }
    }

    private fun saveWidgetData(context: Context, args: Map<*, *>?) {
        if (args == null) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        editor.putString("waqt", args["waqt"] as? String ?: "")
        editor.putLong(
            "waqtEndsAt",
            (args["waqtEndsAt"] as? Number)?.toLong() ?: 0L
        )
        editor.putString("nextWaqt", args["nextWaqt"] as? String ?: "")
        editor.putLong(
            "nextWaqtAt",
            (args["nextWaqtAt"] as? Number)?.toLong() ?: 0L
        )
        editor.putInt("tasksLeft", (args["tasksLeft"] as? Number)?.toInt() ?: 0)
        editor.putInt(
            "tasbihToday",
            (args["tasbihToday"] as? Number)?.toInt() ?: 0
        )
        editor.putLong(
            "updatedAt",
            (args["updatedAt"] as? Number)?.toLong() ?: 0L
        )
        editor.apply()
    }
}

/** Home screen widget: এখন কোন ওয়াক্ত, শেষ হতে কত বাকি,
 *  আজকের বাকি কাজ ও তাসবিহ। প্রতি মিনিটে নিজে হালনাগাদ হয়। */
class LifeOSWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray
    ) {
        for (id in ids) updateOne(context, manager, id)
    }

    companion object {
        fun refreshAll(context: Context) {
            try {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, LifeOSWidgetProvider::class.java)
                )
                for (id in ids) updateOne(context, manager, id)
            } catch (e: Exception) {
            }
        }

        private fun bn(n: Long): String {
            val digits = "০১২৩৪৫৬৭৮৯"
            return n.toString().map { ch ->
                if (ch in '0'..'9') digits[ch - '0'] else ch
            }.joinToString("")
        }

        private fun updateOne(
            context: Context,
            manager: AppWidgetManager,
            id: Int
        ) {
            val prefs = context.getSharedPreferences(
                LifeToolsNative.PREFS,
                Context.MODE_PRIVATE
            )
            val waqt = prefs.getString("waqt", "") ?: ""
            val endsAt = prefs.getLong("waqtEndsAt", 0L)
            val nextWaqt = prefs.getString("nextWaqt", "") ?: ""
            val tasksLeft = prefs.getInt("tasksLeft", 0)
            val tasbih = prefs.getInt("tasbihToday", 0)

            val views = RemoteViews(context.packageName, R.layout.lifeos_widget)
            val now = System.currentTimeMillis()
            val title: String
            val subtitle: String
            if (waqt.isNotEmpty() && endsAt > now) {
                val leftMin = (endsAt - now) / 60000
                title = "🕌 $waqt"
                subtitle =
                    "শেষ হতে ${bn(leftMin / 60)} ঘণ্টা ${bn(leftMin % 60)} মিনিট বাকি" +
                        if (nextWaqt.isNotEmpty()) " · এরপর $nextWaqt" else ""
            } else if (nextWaqt.isNotEmpty()) {
                title = "🕌 এরপর $nextWaqt"
                subtitle = "LifeOS খুললে সময় হালনাগাদ হবে"
            } else {
                title = "🕌 LifeOS"
                subtitle = "অ্যাপ খুললে নামাজের সময় আসবে"
            }
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            views.setTextViewText(
                R.id.widget_footer,
                "✅ বাকি কাজ ${bn(tasksLeft.toLong())}টা · 📿 তাসবিহ ${bn(tasbih.toLong())}"
            )
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pending = android.app.PendingIntent.getActivity(
                context,
                0,
                intent,
                android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                    android.app.PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            manager.updateAppWidget(id, views)
        }
    }
}
