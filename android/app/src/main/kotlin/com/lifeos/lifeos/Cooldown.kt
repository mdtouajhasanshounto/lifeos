package com.lifeos.lifeos

import android.app.Activity
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.util.Calendar

/**
 * সচেতন প্রবেশ — বেছে নেওয়া অ্যাপ খোলার আগে ছোট অপেক্ষা।
 * Config EventStore phonex_settings-এ (Flutter সেটিংস পেজ লেখে),
 * বিদ্যমান AppLockService-ই foreground দেখে এখানে পাঠায়।
 */
object CooldownLogic {

    fun isExcluded(context: Context, pkg: String): Boolean {
        if (pkg == "com.lifeos.lifeos" || pkg == "android") return true
        val exact = setOf(
            "com.android.systemui", "com.android.settings",
            "com.android.dialer", "com.google.android.dialer",
            "com.android.mms", "com.google.android.apps.messaging",
            "com.android.emergency", "com.android.packageinstaller",
            "com.google.android.packageinstaller",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller"
        )
        if (pkg in exact) return true
        if (pkg.contains(".launcher") || pkg.endsWith(".dialer") ||
            pkg.contains("emergency")
        ) return true
        // Default ফোন/মেসেজ/হোম অ্যাপ সবসময় বাদ।
        return try {
            val pm = context.packageManager
            val home = pm.resolveActivity(
                Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0
            )?.activityInfo?.packageName
            val dial = pm.resolveActivity(
                Intent(Intent.ACTION_DIAL), 0
            )?.activityInfo?.packageName
            pkg == home || pkg == dial
        } catch (_: Exception) {
            false
        }
    }

    private fun selectedApps(store: EventStore): Map<String, Int> {
        val raw = store.phonexSetting("cooldown_apps") ?: return emptyMap()
        return raw.split(",").mapNotNull { part ->
            val kv = part.split(":")
            if (kv.size == 2 && kv[0].isNotEmpty()) {
                kv[0] to (kv[1].toIntOrNull() ?: 0)
            } else null
        }.toMap()
    }

    /** এখন cooldown দেখাতে হবে কিনা (ছাড়ের সময়সহ)। */
    fun shouldTrigger(context: Context, pkg: String): Boolean {
        val store = EventStore.get(context)
        if (store.phonexSetting("cooldown_enabled") != "1") return false
        if (isExcluded(context, pkg)) return false
        val all = store.phonexSetting("cooldown_scope") == "all"
        if (!all && pkg !in selectedApps(store)) return false
        val graceMin =
            store.phonexSetting("cooldown_grace_min")?.toIntOrNull() ?: 5
        if (graceMin > 0) {
            val lastPass =
                store.phonexSetting("cooldown_pass_$pkg")?.toLongOrNull() ?: 0L
            if (System.currentTimeMillis() - lastPass < graceMin * 60000L) {
                return false
            }
        }
        return true
    }

    /** আজ কতবার খোলা (usage access থাকলে আসল হিসাব, নইলে নিজের গণনা)। */
    fun opensToday(context: Context, pkg: String): Int {
        val fromUsage = usageToday(context, pkg).second
        if (fromUsage >= 0) return fromUsage
        val store = EventStore.get(context)
        val key = "cooldown_opens_${todayKey()}_$pkg"
        return store.phonexSetting(key)?.toIntOrNull() ?: 0
    }

    fun noteOpen(context: Context, pkg: String) {
        val store = EventStore.get(context)
        val key = "cooldown_opens_${todayKey()}_$pkg"
        val next = (store.phonexSetting(key)?.toIntOrNull() ?: 0) + 1
        store.setPhonexSetting(key, next.toString())
    }

    private fun todayKey(): String {
        val cal = Calendar.getInstance()
        return "${cal.get(Calendar.YEAR)}${cal.get(Calendar.DAY_OF_YEAR)}"
    }

    /** (আজকের মোট মিলিসেকেন্ড, কতবার খোলা) — usage access না থাকলে (-1,-1)। */
    fun usageToday(context: Context, pkg: String): Pair<Long, Int> {
        return try {
            val cal = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
            }
            val um = context.getSystemService(
                Context.USAGE_STATS_SERVICE
            ) as UsageStatsManager
            val stats = um.queryUsageStats(
                UsageStatsManager.INTERVAL_DAILY,
                cal.timeInMillis, System.currentTimeMillis()
            )
            if (stats.isNullOrEmpty()) return -1L to -1
            val total = stats.filter { it.packageName == pkg }
                .sumOf { it.totalTimeInForeground }
            var opens = 0
            val events = um.queryEvents(
                cal.timeInMillis, System.currentTimeMillis()
            )
            val event = UsageEvents.Event()
            while (events.hasNextEvent()) {
                events.getNextEvent(event)
                if (event.packageName == pkg &&
                    event.eventType == UsageEvents.Event.MOVE_TO_FOREGROUND
                ) opens++
            }
            total to opens
        } catch (_: Exception) {
            -1L to -1
        }
    }

    /** অপেক্ষার সেকেন্ড — নিজের সময়, escalate ও সর্বোচ্চ সীমাসহ। */
    fun effectiveSeconds(context: Context, pkg: String): Int {
        val store = EventStore.get(context)
        val own = selectedApps(store)[pkg] ?: 0
        var base = if (own > 0) own else
            store.phonexSetting("cooldown_seconds")?.toIntOrNull() ?: 5
        if (store.phonexSetting("cooldown_escalate") == "1") {
            val opens = opensToday(context, pkg)
            if (opens >= 5) base += (opens / 5) * 2
        }
        val max =
            store.phonexSetting("cooldown_max_seconds")?.toIntOrNull() ?: 30
        return base.coerceIn(1, max)
    }

    fun launch(context: Context, pkg: String) {
        val i = Intent(context, CooldownActivity::class.java)
        i.putExtra("pkg", pkg)
        i.addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS or
                Intent.FLAG_ACTIVITY_NO_ANIMATION
        )
        context.startActivity(i)
    }
}

class CooldownActivity : Activity() {

    private var pkg: String = ""
    private var totalSeconds: Int = 5
    private var leftSeconds: Int = 5
    private lateinit var ring: RingView
    private lateinit var enterButton: TextView
    private val handler = Handler(Looper.getMainLooper())
    private var entered = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        pkg = intent.getStringExtra("pkg") ?: ""
        if (pkg.isEmpty()) { finish(); return }
        totalSeconds = CooldownLogic.effectiveSeconds(this, pkg)
        leftSeconds = totalSeconds
        buildUi()
        tick()
    }

    private fun tick() {
        handler.postDelayed({
            if (isFinishing) return@postDelayed
            leftSeconds--
            render()
            if (leftSeconds > 0) tick()
        }, 1000L)
    }

    private fun render() {
        ring.progress = if (totalSeconds == 0) 1f else
            1f - leftSeconds.toFloat() / totalSeconds
        ring.secondsLeft = leftSeconds
        ring.invalidate()
        val done = leftSeconds <= 0
        enterButton.text = if (done) "ঢুকুন" else "ঢুকুন ($leftSeconds)"
        enterButton.alpha = if (done) 1f else 0.45f
        enterButton.isEnabled = done
    }

    private fun buildUi() {
        val prefs = getSharedPreferences("lifeos_lock_theme", MODE_PRIVATE)
        val style = prefs.getString("style", "dark")
        val paper = prefs.getInt("paper", Color.parseColor("#FDF6E3"))
        val ink = prefs.getInt("ink", Color.parseColor("#3D2C1E"))
        val margin = prefs.getInt("margin", Color.parseColor("#DC7878"))
        val (bgTop, bgBottom, textCol, subCol) = when (style) {
            "notebook" -> listOf(paper, paper, ink, ink)
            "glass" -> listOf(
                Color.parseColor("#CFF7EF"), Color.parseColor("#FFF3C4"),
                Color.parseColor("#0F2832"), Color.parseColor("#46646E")
            )
            "dot" -> listOf(
                // Flutter dot pack-এর gradientTop/Bottom-এর একই রং।
                Color.parseColor("#2A1D20"), Color.parseColor("#1B1C21"),
                Color.WHITE, Color.parseColor("#A9ABB5")
            )
            else -> listOf(
                Color.parseColor("#000000"), Color.parseColor("#07070E"),
                Color.WHITE, Color.parseColor("#9AA0B4")
            )
        }
        window.statusBarColor = bgTop
        window.navigationBarColor = bgBottom

        val root = FrameLayout(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(bgTop, bgBottom)
            )
        }
        if (style == "dot") {
            root.addView(
                DotGridView(this),
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
        }
        if (style == "notebook") {
            root.addView(
                RuledView(this, margin),
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
        }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(40), dp(24), dp(32))
        }
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            addView(
                column, ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT
                )
            )
        }
        root.addView(
            scroll, FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )

        if (style == "dot") {
            // Flutter lock পর্দার মতো বিন্দু-লেখা LIFEOS, OS লাল।
            column.addView(
                DotMatrixView(
                    this, "LIFEOS", Color.WHITE,
                    accentColor = Color.parseColor("#FF7A6B"),
                    accentFrom = 4
                ),
                LinearLayout.LayoutParams(dp(150), dp(30)).apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                    bottomMargin = dp(18)
                }
            )
        }

        try {
            val icon = ImageView(this).apply {
                setImageDrawable(packageManager.getApplicationIcon(pkg))
            }
            column.addView(icon, dp(76), dp(76))
        } catch (_: Exception) {}

        column.addView(TextView(this).apply {
            text = appLabel(pkg)
            setTextColor(textCol)
            textSize = 21f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }, lp(top = 14))

        val (usedMs, opens) = CooldownLogic.usageToday(this, pkg)
        val usageLine = if (usedMs >= 0) {
            val minutes = usedMs / 60000
            val time = if (minutes >= 60) {
                "আজ ${minutes / 60} ঘণ্টা ${minutes % 60} মিনিট"
            } else "আজ $minutes মিনিট"
            "$time · $opens বার খুলেছে"
        } else {
            "আজ ${CooldownLogic.opensToday(this, pkg)} বার খুলেছে"
        }
        column.addView(TextView(this).apply {
            text = usageLine
            setTextColor(subCol)
            textSize = 13f
            gravity = Gravity.CENTER
        }, lp(top = 4))

        ring = RingView(this, textCol, subCol, dotStyle = style == "dot")
        column.addView(ring, LinearLayout.LayoutParams(dp(176), dp(176)).apply {
            topMargin = dp(34)
            gravity = Gravity.CENTER_HORIZONTAL
        })

        column.addView(TextView(this).apply {
            text = "তুমি কি সত্যিই ঢুকতে চাও?"
            setTextColor(textCol)
            textSize = 19f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }, lp(top = 34))

        enterButton = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            background = rounded(
                if (style == "dot") Color.parseColor("#FF7A6B")
                else Color.parseColor("#0E9F6E")
            )
            setPadding(dp(18), dp(14), dp(18), dp(14))
            setOnClickListener { if (leftSeconds <= 0) enter() }
        }
        column.addView(enterButton, LinearLayout.LayoutParams(
            dp(280), ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(18); gravity = Gravity.CENTER_HORIZONTAL })

        column.addView(TextView(this).apply {
            text = "না, ফিরে যাই"
            gravity = Gravity.CENTER
            setTextColor(
                if (style == "dot") Color.parseColor("#A9ABB5")
                else Color.WHITE
            )
            textSize = 16f
            typeface = Typeface.DEFAULT_BOLD
            background = if (style == "dot") {
                rounded(
                    Color.parseColor("#24252B"),
                    strokeColor = Color.parseColor("#34353D")
                )
            } else {
                rounded(Color.parseColor("#0E9F6E"))
            }
            setPadding(dp(18), dp(14), dp(18), dp(14))
            setOnClickListener { goHome() }
        }, LinearLayout.LayoutParams(
            dp(280), ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = dp(10); gravity = Gravity.CENTER_HORIZONTAL })

        setContentView(root)
        render()
    }

    private fun enter() {
        entered = true
        val store = EventStore.get(this)
        store.setPhonexSetting(
            "cooldown_pass_$pkg", System.currentTimeMillis().toString()
        )
        CooldownLogic.noteOpen(this, pkg)
        // Target অ্যাপ সামনেই আছে পেছনে — পর্দা সরালেই ঢোকা হবে।
        finish()
    }

    private fun goHome() {
        try {
            startActivity(Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
        } catch (_: Exception) {}
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Back দিলে অ্যাপ খুলবে না — হোমে ফেরত।
        goHome()
    }

    override fun onResume() {
        super.onResume()
        LockStateHolder.lockShowingPkg = pkg
    }

    override fun onPause() {
        if (LockStateHolder.lockShowingPkg == pkg) {
            LockStateHolder.lockShowingPkg = null
        }
        super.onPause()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun lp(top: Int) = LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT,
        ViewGroup.LayoutParams.WRAP_CONTENT
    ).apply { topMargin = dp(top) }

    private fun rounded(color: Int, strokeColor: Int = 0) =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = dp(10).toFloat()
            if (strokeColor != 0) setStroke(dp(1), strokeColor)
        }

    private fun appLabel(p: String): String = try {
        val info = packageManager.getApplicationInfo(p, 0)
        packageManager.getApplicationLabel(info).toString()
    } catch (_: Exception) { p }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    /// গোল ring countdown — মাঝখানে বাকি সেকেন্ড।
    /// কালো বিন্দুতে ring লাল, track গাঢ় কার্ড-রঙা আর
    /// সেকেন্ডের সংখ্যা বিন্দু দিয়ে আঁকা।
    private class RingView(
        context: Context,
        private val textColor: Int,
        private val subColor: Int,
        private val dotStyle: Boolean = false
    ) : View(context) {
        var progress: Float = 0f
        var secondsLeft: Int = 0
        private val density = resources.displayMetrics.density
        private val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 9f * density
            strokeCap = Paint.Cap.ROUND
            color = if (dotStyle) {
                Color.parseColor("#34353D")
            } else {
                Color.argb(
                    60, Color.red(subColor),
                    Color.green(subColor), Color.blue(subColor)
                )
            }
        }
        private val arc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 9f * density
            strokeCap = Paint.Cap.ROUND
            color = Color.parseColor(if (dotStyle) "#FF7A6B" else "#12B76A")
        }
        private val number = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = textColor
            textSize = 52f * density
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }
        private val caption = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = subColor
            textSize = 12f * density
            textAlign = Paint.Align.CENTER
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val inset = 8f * density
            val rect = RectF(inset, inset, width - inset, height - inset)
            canvas.drawArc(rect, -90f, 360f, false, track)
            canvas.drawArc(rect, -90f, 360f * progress, false, arc)
            if (dotStyle) {
                val label = secondsLeft.toString()
                val digitHeight = 44f * density
                val digitWidth = DotGlyphs.widthFor(label, digitHeight)
                DotGlyphs.draw(
                    canvas, label,
                    left = (width - digitWidth) / 2f,
                    top = height / 2f - 38f * density,
                    heightPx = digitHeight,
                    color = textColor
                )
            } else {
                canvas.drawText(
                    secondsLeft.toString(), width / 2f,
                    height / 2f + 8f * density, number
                )
            }
            canvas.drawText(
                "সেকেন্ড অপেক্ষা করো", width / 2f,
                height / 2f + 34f * density, caption
            )
        }
    }

    private class RuledView(context: Context, marginColor: Int) : View(context) {
        private val linePaint = Paint().apply {
            color = Color.argb(140, 170, 195, 220)
            strokeWidth = 1.2f * resources.displayMetrics.density
        }
        private val marginPaint = Paint().apply {
            color = Color.argb(
                205, Color.red(marginColor),
                Color.green(marginColor), Color.blue(marginColor)
            )
            strokeWidth = 1.8f * resources.displayMetrics.density
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val step = 34f * resources.displayMetrics.density
            var y = step * 1.6f
            while (y < height) {
                canvas.drawLine(0f, y, width.toFloat(), y, linePaint)
                y += step
            }
            val mx = 44f * resources.displayMetrics.density
            canvas.drawLine(mx, 0f, mx, height.toFloat(), marginPaint)
        }
    }
}
