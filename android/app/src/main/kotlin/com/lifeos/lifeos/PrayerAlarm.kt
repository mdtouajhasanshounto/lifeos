package com.lifeos.lifeos

import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat

/**
 * Full-screen prayer alarm + auto-silent, scheduled from Dart through the
 * "lifeos/alarm" channel. One receiver handles every event kind (waqt,
 * forbidden time, sehri, iftar, silent start/end) so Ramadan reuses the
 * same machinery.
 */
object PrayerAlarm {
    const val ACTION_FIRE = "com.lifeos.lifeos.PRAYER_ALARM_FIRE"
    private const val PREFS = "prayer_alarm"
    private const val CHANNEL = "lifeos_prayer_alarm"

    fun schedule(
        context: Context,
        id: Int,
        epochMillis: Long,
        title: String,
        body: String,
        fullScreen: Boolean,
        kind: String,
        mission: String = "none",
        snoozeMin: Int = 5,
        escalate: Boolean = false
    ) {
        val intent = Intent(context, PrayerAlarmReceiver::class.java).apply {
            action = ACTION_FIRE
            putExtra("id", id)
            putExtra("title", title)
            putExtra("body", body)
            putExtra("fullScreen", fullScreen)
            putExtra("kind", kind)
            putExtra("mission", mission)
            putExtra("snoozeMin", snoozeMin)
            putExtra("escalate", escalate)
        }
        val pending = PendingIntent.getBroadcast(
            context, id, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                !manager.canScheduleExactAlarms()
            ) {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP, epochMillis, pending
                )
            } else {
                manager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP, epochMillis, pending
                )
            }
        } catch (e: Exception) {
            // Never crash the app over an alarm.
        }
    }

    fun cancel(context: Context, id: Int) {
        val intent = Intent(context, PrayerAlarmReceiver::class.java).apply {
            action = ACTION_FIRE
        }
        val pending = PendingIntent.getBroadcast(
            context, id, intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        ) ?: return
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        manager.cancel(pending)
        pending.cancel()
    }

    /** mode: "vibrate" or "silent". Remembers the previous ringer mode. */
    fun applySilent(context: Context, mode: String) {
        // PhoneX prayer-focus: auto-silent চলাকালীন বেছে নেওয়া অ্যাপ লক।
        try {
            EventStore.get(context).setPhonexSetting(
                "prayer_focus_until",
                (System.currentTimeMillis() + 3 * 60 * 60 * 1000L).toString()
            )
        } catch (_: Exception) {}
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains("prevRinger")) {
            prefs.edit().putInt("prevRinger", audio.ringerMode).apply()
        }
        try {
            audio.ringerMode = if (mode == "silent") {
                AudioManager.RINGER_MODE_SILENT
            } else {
                AudioManager.RINGER_MODE_VIBRATE
            }
        } catch (e: Exception) {
            // Needs Do Not Disturb access on some devices; fail quietly.
        }
    }

    fun restoreSilent(context: Context) {
        try { EventStore.get(context).setPhonexSetting("prayer_focus_until", null) } catch (_: Exception) {}
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains("prevRinger")) return
        val prev = prefs.getInt("prevRinger", AudioManager.RINGER_MODE_NORMAL)
        prefs.edit().remove("prevRinger").apply()
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        try {
            audio.ringerMode = prev
        } catch (e: Exception) {
        }
    }

    fun dndAccessGranted(context: Context): Boolean {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.isNotificationPolicyAccessGranted
    }

    fun openDndSettings(context: Context) {
        try {
            context.startActivity(
                Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (e: Exception) {
        }
    }

    fun fullScreenAllowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 34) return true
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.canUseFullScreenIntent()
    }

    fun openFullScreenSettings(context: Context) {
        if (Build.VERSION.SDK_INT < 34) return
        try {
            context.startActivity(
                Intent(
                    Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                    android.net.Uri.parse("package:${context.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (e: Exception) {
        }
    }

    fun exactAlarmAllowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val manager =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return manager.canScheduleExactAlarms()
    }

    fun openExactAlarmSettings(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        try {
            context.startActivity(
                Intent(
                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    android.net.Uri.parse("package:${context.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (e: Exception) {
        }
    }

    /** true হলে ব্যাটারি সাশ্রয় অ্যালার্ম দেরি করাতে পারে। */
    fun batteryOptimized(context: Context): Boolean {
        val power =
            context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return !power.isIgnoringBatteryOptimizations(context.packageName)
    }

    fun openBatterySettings(context: Context) {
        try {
            context.startActivity(
                Intent(
                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    android.net.Uri.parse("package:${context.packageName}")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (e: Exception) {
            try {
                context.startActivity(
                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (e2: Exception) {
            }
        }
    }

    fun showHeadsUp(context: Context, id: Int, title: String, body: String) {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL, "নামাজের অ্যালার্ম", NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "ওয়াক্ত, নিষিদ্ধ সময়, সেহরি ও ইফতারের স্মরণ"
                enableVibration(true)
            }
            manager.createNotificationChannel(channel)
        }
        val open = PendingIntent.getActivity(
            context, id,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        try {
            manager.notify(id, notification)
        } catch (e: Exception) {
        }
    }
}

class PrayerAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val kind = intent.getStringExtra("kind") ?: "waqt"
        when (kind) {
            "silentStart" -> {
                PrayerAlarm.applySilent(
                    context, intent.getStringExtra("title") ?: "vibrate"
                )
                return
            }
            "silentEnd" -> {
                PrayerAlarm.restoreSilent(context)
                return
            }
        }
        val id = intent.getIntExtra("id", 0)
        val title = intent.getStringExtra("title") ?: "নামাজের সময়"
        val body = intent.getStringExtra("body") ?: ""
        val fullScreen = intent.getBooleanExtra("fullScreen", true)
        if (fullScreen) {
            val alarm = Intent(context, PrayerAlarmActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                )
                putExtra("title", title)
                putExtra("body", body)
                putExtra("id", id)
                putExtra("kind", kind)
                putExtra("mission", intent.getStringExtra("mission") ?: "none")
                putExtra("snoozeMin", intent.getIntExtra("snoozeMin", 5))
                putExtra("escalate", intent.getBooleanExtra("escalate", false))
            }
            try {
                context.startActivity(alarm)
                return
            } catch (e: Exception) {
                // Background-start blocked on some devices: fall back.
            }
        }
        PrayerAlarm.showHeadsUp(context, id, title, body)
    }
}

/**
 * Full-screen alarm: wake-up mission শেষ না হলে বন্ধ হয় না
 * (mission "none" হলে সরাসরি বন্ধ)। Snooze আবার schedule করে,
 * escalate চালু থাকলে শব্দ ধাপে ধাপে জোরালো হয়।
 */
class PrayerAlarmActivity : Activity() {
    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null
    private val handler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private var missionDone = false
    private var zikrCount = 0
    private var mathAnswer = 0
    private var prevAlarmVolume = -1

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val title = intent.getStringExtra("title") ?: "নামাজের সময়"
        val body = intent.getStringExtra("body") ?: ""
        val mission = intent.getStringExtra("mission") ?: "none"
        val snoozeMin = intent.getIntExtra("snoozeMin", 5)
        missionDone = mission == "none"

        val bg = Color.parseColor("#1B1C21")
        val card = Color.parseColor("#24252B")
        val accent = Color.parseColor("#FF7A6B")
        val soft = Color.parseColor("#A9ABB5")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(64, 110, 64, 64)
            setBackgroundColor(bg)
        }
        val icon = ImageView(this).apply {
            setImageResource(R.mipmap.ic_launcher)
            layoutParams = LinearLayout.LayoutParams(260, 260).apply {
                topMargin = 40
                bottomMargin = 56
            }
        }
        root.addView(icon)
        root.addView(TextView(this).apply {
            text = title
            textSize = 36f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        })
        root.addView(TextView(this).apply {
            text = body
            textSize = 16f
            setTextColor(soft)
            gravity = Gravity.CENTER
            setPadding(24, 24, 24, 0)
        })

        val stop = Button(this).apply {
            text = "🔕  বন্ধ করুন"
            textSize = 19f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                cornerRadius = 90f
                setColor(if (missionDone) accent else Color.parseColor("#45464E"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 170
            ).apply { topMargin = 70 }
            setOnClickListener { if (missionDone) finish() }
        }

        fun completeMission() {
            missionDone = true
            stop.background = GradientDrawable().apply {
                cornerRadius = 90f
                setColor(accent)
            }
            stop.text = "🔕  বন্ধ করুন ✓"
        }

        when (mission) {
            "zikr" -> {
                val label = TextView(this).apply {
                    text = "সুবহানাল্লাহ ৩৩ বার চাপ দিন\n0 / 33"
                    textSize = 20f
                    setTextColor(Color.WHITE)
                    gravity = Gravity.CENTER
                    setPadding(0, 60, 0, 0)
                }
                val tap = Button(this).apply {
                    text = "সুবহানাল্লাহ"
                    textSize = 22f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(Color.WHITE)
                    background = GradientDrawable().apply {
                        shape = GradientDrawable.OVAL
                        setColor(card)
                        setStroke(4, accent)
                    }
                    layoutParams = LinearLayout.LayoutParams(420, 420).apply {
                        topMargin = 44
                    }
                    setOnClickListener {
                        if (zikrCount < 33) zikrCount++
                        label.text =
                            "সুবহানাল্লাহ ৩৩ বার চাপ দিন\n$zikrCount / 33"
                        if (zikrCount >= 33) completeMission()
                    }
                }
                root.addView(label)
                root.addView(tap)
            }
            "math" -> {
                val a = (12..49).random()
                val b = (7..39).random()
                mathAnswer = a + b
                root.addView(TextView(this).apply {
                    text = "যোগফল লিখুন:  $a + $b = ?"
                    textSize = 24f
                    typeface = Typeface.DEFAULT_BOLD
                    setTextColor(Color.WHITE)
                    gravity = Gravity.CENTER
                    setPadding(0, 60, 0, 0)
                })
                val input = android.widget.EditText(this).apply {
                    inputType = android.text.InputType.TYPE_CLASS_NUMBER
                    textSize = 24f
                    setTextColor(Color.WHITE)
                    gravity = Gravity.CENTER
                    hint = "উত্তর"
                    setHintTextColor(soft)
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, 170
                    ).apply { topMargin = 40 }
                }
                val check = Button(this).apply {
                    text = "যাচাই করুন"
                    textSize = 18f
                    setTextColor(Color.WHITE)
                    background = GradientDrawable().apply {
                        cornerRadius = 36f
                        setColor(card)
                        setStroke(3, accent)
                    }
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, 150
                    ).apply { topMargin = 30 }
                    setOnClickListener {
                        if (input.text.toString().trim().toIntOrNull() ==
                            mathAnswer
                        ) {
                            completeMission()
                            text = "সঠিক ✓"
                        } else {
                            text = "ভুল — আবার চেষ্টা করুন"
                            input.text.clear()
                        }
                    }
                }
                root.addView(input)
                root.addView(check)
            }
            "ayah" -> {
                root.addView(TextView(this).apply {
                    text = "قُلْ هُوَ ٱللَّهُ أَحَدٌ"
                    textSize = 34f
                    setTextColor(Color.WHITE)
                    gravity = Gravity.CENTER
                    setPadding(0, 60, 0, 0)
                })
                root.addView(TextView(this).apply {
                    text = "বলুন, তিনি আল্লাহ, এক। (সূরা ইখলাস ১)\nমন দিয়ে পড়ুন…"
                    textSize = 16f
                    setTextColor(soft)
                    gravity = Gravity.CENTER
                    setPadding(24, 24, 24, 0)
                })
                val read = Button(this).apply {
                    text = "পড়ছি…"
                    textSize = 18f
                    setTextColor(Color.WHITE)
                    isEnabled = false
                    background = GradientDrawable().apply {
                        cornerRadius = 36f
                        setColor(Color.parseColor("#45464E"))
                    }
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT, 150
                    ).apply { topMargin = 44 }
                    setOnClickListener { completeMission() }
                }
                // পড়ার সময় দিতে ৮ সেকেন্ড পর বোতাম চালু।
                handler.postDelayed({
                    read.isEnabled = true
                    read.text = "পড়েছি ✓"
                    read.background = GradientDrawable().apply {
                        cornerRadius = 36f
                        setColor(card)
                        setStroke(3, accent)
                    }
                }, 8_000)
                root.addView(read)
            }
        }

        root.addView(stop)
        val snooze = Button(this).apply {
            text = "⏰  $snoozeMin মিনিট পরে আবার"
            textSize = 16f
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply {
                cornerRadius = 36f
                setColor(Color.TRANSPARENT)
                setStroke(2, Color.parseColor("#34353D"))
            }
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 150
            ).apply { topMargin = 32 }
            setOnClickListener {
                PrayerAlarm.schedule(
                    this@PrayerAlarmActivity,
                    intent.getIntExtra("id", 0),
                    System.currentTimeMillis() + snoozeMin * 60_000L,
                    title,
                    body,
                    true,
                    intent.getStringExtra("kind") ?: "custom",
                    mission,
                    snoozeMin,
                    intent.getBooleanExtra("escalate", false)
                )
                finish()
            }
        }
        root.addView(snooze)
        setContentView(root)

        startSoundAndVibration(intent.getBooleanExtra("escalate", false))
        // কখনোই অনন্তকাল বাজবে না: ৫ মিনিটে নিজে থামে।
        handler.postDelayed({ finish() }, 5 * 60_000)
    }

    private fun startSoundAndVibration(escalate: Boolean) {
        try {
            val power = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = power.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK, "lifeos:prayer-alarm"
            ).apply { acquire(5 * 60_000 + 10_000L) }
        } catch (e: Exception) {
        }
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (escalate) {
            // ধাপে জোরালো: কম থেকে শুরু, প্রতি ২০ সেকেন্ডে বাড়ে,
            // শেষে আগের volume ফিরিয়ে দেওয়া হয়।
            try {
                prevAlarmVolume = audio.getStreamVolume(AudioManager.STREAM_ALARM)
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                var step = (max * 0.3).toInt().coerceAtLeast(1)
                audio.setStreamVolume(AudioManager.STREAM_ALARM, step, 0)
                val ramp = object : Runnable {
                    override fun run() {
                        step = (step + (max * 0.2).toInt().coerceAtLeast(1))
                            .coerceAtMost(max)
                        try {
                            audio.setStreamVolume(
                                AudioManager.STREAM_ALARM, step, 0
                            )
                        } catch (e: Exception) {
                        }
                        if (step < max) handler.postDelayed(this, 20_000)
                    }
                }
                handler.postDelayed(ramp, 20_000)
            } catch (e: Exception) {
            }
        }
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            ringtone = RingtoneManager.getRingtone(this, uri)?.apply {
                audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    isLooping = true
                }
                play()
            }
        } catch (e: Exception) {
        }
        try {
            vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE)
                    as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val pattern = longArrayOf(0, 600, 400, 600, 400)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator?.vibrate(
                    VibrationEffect.createWaveform(pattern, 0)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator?.vibrate(pattern, 0)
            }
        } catch (e: Exception) {
        }
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        try {
            ringtone?.stop()
        } catch (e: Exception) {
        }
        try {
            vibrator?.cancel()
        } catch (e: Exception) {
        }
        if (prevAlarmVolume >= 0) {
            try {
                val audio =
                    getSystemService(Context.AUDIO_SERVICE) as AudioManager
                audio.setStreamVolume(
                    AudioManager.STREAM_ALARM, prevAlarmVolume, 0
                )
            } catch (e: Exception) {
            }
        }
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (e: Exception) {
        }
        super.onDestroy()
    }
}
