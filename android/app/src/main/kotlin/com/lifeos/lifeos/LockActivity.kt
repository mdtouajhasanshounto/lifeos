package com.lifeos.lifeos

import android.app.Activity
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import java.util.concurrent.Executors
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.content.Intent
import android.view.Gravity
import android.view.WindowManager
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.GridLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.security.MessageDigest

class LockActivity : Activity() {

    private var pkg: String = ""
    private var mode: String = "pin"
    private val entered = StringBuilder()
    private var blocked = false
    private lateinit var dots: List<TextView>
    private lateinit var errorText: TextView
    private lateinit var palette: Palette

    /// Lock পর্দার রং — Flutter theme অনুযায়ী:
    /// খাতা pack → খাতা, কালো বিন্দু pack → কালো বিন্দু,
    /// হালকা Glass theme → গ্লাস হালকা,
    /// গাঢ় theme → অ্যাপল গাঢ়। পছন্দ SharedPreferences-এ থাকে
    /// (Flutter theme বদলালেই লিখে দেয়), এখানে পড়ে আঁকা হয়।
    private data class Palette(
        val style: String,
        val bgTop: Int,
        val bgBottom: Int,
        val text: Int,
        val sub: Int,
        val key: Int,
        val keyPressed: Int,
        val keyText: Int,
        val letters: Int,
        val dotFilled: Int,
        val dotStroke: Int,
        val homeBg: Int,
        val homeText: Int,
        val error: Int,
        val paper: Int = 0,
        val ink: Int = 0,
        val marginColor: Int = 0
    )

    private fun loadPalette(): Palette {
        val prefs = getSharedPreferences("lifeos_lock_theme", Context.MODE_PRIVATE)
        return when (prefs.getString("style", "dark")) {
            "notebook" -> {
                val paper = prefs.getInt("paper", Color.parseColor("#FDF6E3"))
                val ink = prefs.getInt("ink", Color.parseColor("#3D2C1E"))
                val margin = prefs.getInt("margin", Color.parseColor("#DC7878"))
                Palette(
                    style = "notebook",
                    bgTop = paper, bgBottom = paper,
                    text = ink,
                    sub = Color.argb(190, Color.red(ink), Color.green(ink), Color.blue(ink)),
                    key = Color.argb(235, 255, 255, 255),
                    keyPressed = Color.parseColor("#E9DCC0"),
                    keyText = ink,
                    letters = Color.argb(170, Color.red(ink), Color.green(ink), Color.blue(ink)),
                    dotFilled = ink, dotStroke = ink,
                    homeBg = Color.argb(235, 255, 255, 255), homeText = ink,
                    error = Color.parseColor("#C62828"),
                    paper = paper, ink = ink, marginColor = margin
                )
            }
            "dot" -> Palette(
                style = "dot",
                // Flutter dot pack-এর gradientTop/Bottom-এর একই রং।
                bgTop = Color.parseColor("#2A1D20"),
                bgBottom = Color.parseColor("#1B1C21"),
                text = Color.WHITE,
                sub = Color.parseColor("#A9ABB5"),
                key = Color.parseColor("#24252B"),
                keyPressed = Color.parseColor("#34353D"),
                keyText = Color.WHITE,
                letters = Color.parseColor("#A9ABB5"),
                dotFilled = Color.parseColor("#FF7A6B"),
                dotStroke = Color.parseColor("#45464E"),
                homeBg = Color.parseColor("#24252B"),
                homeText = Color.parseColor("#FF7A6B"),
                error = Color.parseColor("#FF7A6B")
            )
            "glass" -> Palette(
                style = "glass",
                bgTop = Color.parseColor("#CFF7EF"),
                bgBottom = Color.parseColor("#FFF3C4"),
                text = Color.parseColor("#0F2832"),
                sub = Color.parseColor("#46646E"),
                key = Color.argb(190, 255, 255, 255),
                keyPressed = Color.argb(255, 255, 255, 255),
                keyText = Color.parseColor("#0F2832"),
                letters = Color.parseColor("#6B8A94"),
                dotFilled = Color.parseColor("#0F2832"),
                dotStroke = Color.parseColor("#46646E"),
                homeBg = Color.argb(190, 255, 255, 255),
                homeText = Color.parseColor("#0F2832"),
                error = Color.parseColor("#C62828")
            )
            else -> Palette(
                style = "dark",
                bgTop = Color.parseColor("#000000"),
                bgBottom = Color.parseColor("#07070E"),
                text = Color.WHITE,
                sub = Color.parseColor("#9AA0B4"),
                key = Color.argb(215, 38, 38, 42),
                keyPressed = Color.argb(235, 84, 84, 88),
                keyText = Color.WHITE,
                letters = Color.parseColor("#C7C7CC"),
                dotFilled = Color.WHITE,
                dotStroke = Color.parseColor("#AEAEB2"),
                homeBg = Color.argb(215, 38, 38, 42),
                homeText = Color.WHITE,
                error = Color.parseColor("#FF6680")
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Recents/screenshot-এ lock পর্দার ছবি যাবে না।
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        pkg = intent.getStringExtra("pkg") ?: ""
        mode = intent.getStringExtra("mode") ?: "pin"
        if (pkg.isEmpty()) { finish(); return }
        val cfg = EventStore.get(this).lockConfig(pkg)
        if (cfg == null && mode == "pin") { finish(); return }
        buildUi(cfg ?: emptyMap())
    }

    private fun buildUi(cfg: Map<String, Any?>) {
        palette = loadPalette()
        window.statusBarColor = palette.bgTop
        window.navigationBarColor = palette.bgBottom

        // Background সব ধাঁচেই পুরোপুরি opaque — পেছনের locked অ্যাপের
        // content যেন আবছাভাবেও দেখা না যায় (privacy)।
        val root = FrameLayout(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(palette.bgTop, palette.bgBottom)
            )
        }
        if (palette.style == "dot") {
            root.addView(
                DotGridView(this),
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
            )
        }
        if (palette.style == "notebook") {
            root.addView(
                RuledPaperView(this, palette.marginColor),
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
        // ছোট স্ক্রিনে উচ্চতা কম হলে scroll হবে, কিছু কেটে যাবে না।
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            addView(column, ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT
            ))
        }
        root.addView(scroll, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT
        ))

        if (palette.style == "dot") {
            // Flutter lock পর্দার মতো বিন্দু-লেখা LIFEOS, OS লাল।
            column.addView(
                DotMatrixView(
                    this, "LIFEOS", Color.WHITE,
                    accentColor = palette.dotFilled, accentFrom = 4
                ),
                LinearLayout.LayoutParams(dp(150), dp(30)).apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                    bottomMargin = dp(18)
                }
            )
        }

        try {
            val icon = ImageView(this).apply { setImageDrawable(packageManager.getApplicationIcon(pkg)) }
            column.addView(icon, dp(84), dp(84))
        } catch (_: Exception) {}

        column.addView(TextView(this).apply {
            text = appLabel(pkg)
            setTextColor(palette.text)
            textSize = 20f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(14)
        })

        column.addView(TextView(this).apply {
            text = when (mode) {
                "focus" -> "Focus সময় চলছে — এই অ্যাপ এখন বন্ধ"
                "limit" -> "আজকের সীমা শেষ — এই অ্যাপ এখন বন্ধ"
                else -> "LifeOS দিয়ে লক করা"
            }
            setTextColor(palette.sub)
            textSize = 13f
            gravity = Gravity.CENTER
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(4)
        })

        val dotRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        column.addView(dotRow, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(30)
        })
        // PIN dot ৪টা — per-app PIN ৪ অঙ্কেরই বসানো হয়
        // (app_lock_screen.dart)। কালো বিন্দুতে Flutter lock-এর
        // মতো 16dp, ভরলে লাল, খালি থাকলে কালো কার্ড-রঙা ভরাট।
        val pinDotDp = if (palette.style == "dot") 16 else 13
        val pinDotMarginDp = if (palette.style == "dot") 6 else 10
        dots = List(4) {
            TextView(this).apply { background = dotDrawable(false) }
        }
        dots.forEach { d ->
            dotRow.addView(
                d,
                LinearLayout.LayoutParams(dp(pinDotDp), dp(pinDotDp)).apply {
                    marginStart = dp(pinDotMarginDp)
                    marginEnd = dp(pinDotMarginDp)
                }
            )
        }

        errorText = TextView(this).apply {
            text = ""
            setTextColor(palette.error)
            textSize = 13f
            gravity = Gravity.CENTER
        }
        column.addView(errorText, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(14)
        })

        // Keypad Apple iPhone passcode ধাঁচে: গোল আবছা গাঢ় ধূসর বোতাম,
        // মাঝখানে সংখ্যা, নিচে ছোট অক্ষর (2 ABC, 3 DEF…)। নিচের সারিতে
        // বাঁয়ে fingerprint (থাকলে), মাঝে 0, ডানে backspace।
        // মাপ স্ক্রিনের প্রস্থ অনুযায়ী হিসাব হয় — কোনো ফোনেই বোতাম
        // স্ক্রিনের বাইরে যাবে না, বড় স্ক্রিনে মাঝখানে থাকবে।
        val screenWidthDp = resources.configuration.screenWidthDp
        val availableDp = (screenWidthDp - 48).coerceAtLeast(220)
        val gapDp = 24
        val keyDp = minOf(76, (availableDp - gapDp * 2) / 3).coerceAtLeast(56)
        val keypadWidthDp = keyDp * 3 + gapDp * 2

        val grid = GridLayout(this).apply { columnCount = 3 }
        column.addView(grid, LinearLayout.LayoutParams(
            dp(keypadWidthDp), ViewGroup.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = dp(16)
            gravity = Gravity.CENTER_HORIZONTAL
        })

        val keys = listOf(
            "1" to "", "2" to "ABC", "3" to "DEF",
            "4" to "GHI", "5" to "JKL", "6" to "MNO",
            "7" to "PQRS", "8" to "TUV", "9" to "WXYZ",
            "fingerprint" to "", "0" to "", "⌫" to ""
        )
        keys.forEachIndexed { idx, (label, letters) ->
            val cell: View = when (label) {
                "fingerprint" ->
                    if (mode == "pin" && biometricAvailable()) {
                        fingerprintButton()
                    } else {
                        View(this)
                    }
                "⌫" -> circleButton("⌫", 24f) {
                    if (!blocked) onDigit("⌫")
                }
                else -> keyButton(label, letters) {
                    if (!blocked) onDigit(label)
                }
            }
            val params = GridLayout.LayoutParams().apply {
                rowSpec = GridLayout.spec(idx / 3)
                columnSpec = GridLayout.spec(idx % 3)
                width = dp(keyDp)
                // কালো বিন্দুতে Flutter keypad-এর মতো 76×62 কার্ড।
                height = if (palette.style == "dot") dp(62) else dp(keyDp)
                marginStart = if (idx % 3 == 0) 0 else dp(gapDp / 2)
                marginEnd = if (idx % 3 == 2) 0 else dp(gapDp / 2)
                val rowMarginDp = if (palette.style == "dot") 5 else 9
                topMargin = dp(rowMarginDp); bottomMargin = dp(rowMarginDp)
            }
            grid.addView(cell, params)
        }

        column.addView(TextView(this).apply {
            text = "⌂  হোমে যাও"
            setTextColor(palette.homeText)
            textSize = 15f
            gravity = Gravity.CENTER
            background = rounded(
                palette.homeBg, dp(10),
                strokeColor = if (palette.style == "dot") {
                    Color.parseColor("#34353D")
                } else 0
            )
            setPadding(dp(18), dp(12), dp(18), dp(12))
            setOnClickListener { goHome() }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = dp(22); gravity = Gravity.CENTER_HORIZONTAL
        })

        setContentView(root)

        val fails = EventStore.get(this).failedAttempts(pkg)
        if (fails >= 4) beginBlock()
    }

    private fun onDigit(n: String) {
        when (n) {
            "⌫" -> { if (entered.isNotEmpty()) entered.deleteCharAt(entered.length - 1) }
            "0","1","2","3","4","5","6","7","8","9" -> {
                if (entered.length < 4) entered.append(n)
            }
        }
        renderDots()
        if (entered.length == 4) verify()
    }

    private fun verify() {
        val store = EventStore.get(this)
        val hash = store.lockConfig(pkg)?.get("pin_hash") as? String
        if (hash == null) { finish(); return }
        if (sha256("lifeos::$entered") == hash) {
            unlock()
        } else {
            store.addAttempt(pkg, System.currentTimeMillis(), false)
            entered.setLength(0)
            renderDots()
            errorText.text = "ভুল PIN — আবার চেষ্টা করুন"
            if (store.phonexSetting("intruder_photo") == "1") {
                IntruderCapture.capture(this, pkg)
            }
            if (store.failedAttempts(pkg) >= 4) beginBlock()
        }
    }

    /// PIN বা fingerprint — দুটোতেই একই unlock পথ।
    private fun unlock() {
        val store = EventStore.get(this)
        store.addAttempt(pkg, System.currentTimeMillis(), true)
        val smart = (store.lockConfig(pkg)?.get("smart_minutes") as? Int) ?: 0
        val win = if (smart <= 0) 1 else smart
        LockStateHolder.unlockUntil[pkg] = System.currentTimeMillis() + (win * 60000L)
        store.markUnlock(pkg, System.currentTimeMillis())
        store.clearAttempts(pkg)
        // PIN-এর পর সচেতন প্রবেশ — দুটো গুলিয়ে যাবে না।
        if (CooldownLogic.shouldTrigger(this, pkg)) {
            CooldownLogic.launch(this, pkg)
        }
        finish()
    }

    private fun biometricAvailable(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
        return try {
            val manager =
                getSystemService(Context.BIOMETRIC_SERVICE) as BiometricManager
            manager.canAuthenticate(
                BiometricManager.Authenticators.BIOMETRIC_WEAK
            ) == BiometricManager.BIOMETRIC_SUCCESS
        } catch (_: Exception) {
            false
        }
    }

    private fun authenticateFingerprint() {
        if (blocked || !biometricAvailable()) return
        try {
            val prompt = BiometricPrompt.Builder(this)
                .setTitle("LifeOS")
                .setSubtitle("${appLabel(pkg)} খুলতে আঙুলের ছাপ দিন")
                .setNegativeButton(
                    "PIN দেব",
                    Executors.newSingleThreadExecutor()
                ) { _, _ -> }
                .build()
            prompt.authenticate(
                CancellationSignal(),
                Executors.newSingleThreadExecutor(),
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        result: BiometricPrompt.AuthenticationResult?
                    ) {
                        runOnUiThread { unlock() }
                    }

                    override fun onAuthenticationError(
                        errorCode: Int,
                        errString: CharSequence?
                    ) {
                        // বাতিল/ভুল হলে PIN পর্দাই থাকে।
                    }

                    override fun onAuthenticationFailed() {
                        // ভুল আঙুল — prompt খোলা থাকে, আবার চেষ্টা করা যায়।
                    }
                }
            )
        } catch (_: Exception) {}
    }

    private fun beginBlock() {
        blocked = true
        errorText.text = "অনেকবার ভুল হয়েছে। ৩০ সেকেন্ড পরে চেষ্টা করুন।"
        Handler(Looper.getMainLooper()).postDelayed({
            blocked = false
            errorText.text = ""
            EventStore.get(this).clearAttempts(pkg)
        }, 30000L)
    }

    private fun renderDots() {
        dots.forEachIndexed { i, dot ->
            dot.background = dotDrawable(i < entered.length)
        }
    }

    private fun dotDrawable(filled: Boolean): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            if (filled) {
                setColor(palette.dotFilled)
            } else if (palette.style == "dot") {
                // Flutter lock-এর খালি বিন্দু: #24252B ভরাট,
                // 1.6dp #45464E কিনারা।
                setColor(Color.parseColor("#24252B"))
                setStroke(
                    (1.6f * resources.displayMetrics.density).toInt()
                        .coerceAtLeast(1),
                    palette.dotStroke
                )
            } else {
                setColor(Color.TRANSPARENT)
                setStroke(dp(1), palette.dotStroke)
            }
        }

    /// গোল বোতামের background; চাপলে হালকা হয়ে ওঠে (Apple ধাঁচে)।
    private fun keyBackground(): StateListDrawable {
        fun shape(color: Int) = GradientDrawable().apply {
            if (palette.style == "dot") {
                // কালো বিন্দু: কালো কার্ড, হালকা কিনারা, হালকা গোল কোণ।
                cornerRadius = dp(10).toFloat()
                setStroke(dp(1), Color.parseColor("#34353D"))
            } else {
                this.shape = GradientDrawable.OVAL
            }
            setColor(color)
        }
        return StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), shape(palette.keyPressed))
            addState(intArrayOf(), shape(palette.key))
        }
    }

    /// সংখ্যার বোতাম — মাঝখানে সংখ্যা, নিচে ছোট অক্ষর।
    /// কালো বিন্দুতে সংখ্যা বিন্দু দিয়ে আঁকা (Flutter lock-এর মতো
    /// 26dp উঁচু), অক্ষর থাকে না।
    private fun keyButton(label: String, letters: String, onClick: () -> Unit): View =
        LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = keyBackground()
            isClickable = true
            isFocusable = true
            contentDescription = label
            if (palette.style == "dot") {
                addView(
                    DotMatrixView(context, label, palette.keyText),
                    LinearLayout.LayoutParams(dp(19), dp(26))
                )
                setOnClickListener { onClick() }
                return@apply
            }
            addView(TextView(context).apply {
                text = label
                textSize = 30f
                gravity = Gravity.CENTER
                setTextColor(palette.keyText)
                includeFontPadding = false
            })
            if (letters.isNotEmpty()) {
                addView(TextView(context).apply {
                    text = letters
                    textSize = 9f
                    gravity = Gravity.CENTER
                    setTextColor(palette.letters)
                    letterSpacing = 0.25f
                    includeFontPadding = false
                })
            }
            setOnClickListener { onClick() }
        }

    /// শুধু চিহ্নের গোল বোতাম (backspace)।
    private fun circleButton(symbol: String, sizeSp: Float, onClick: () -> Unit): View =
        TextView(this).apply {
            text = symbol
            textSize = sizeSp
            gravity = Gravity.CENTER
            // কালো বিন্দুতে Flutter lock-এর মতো ধূসর backspace।
            setTextColor(
                if (palette.style == "dot") palette.sub else palette.keyText
            )
            background = keyBackground()
            setOnClickListener { onClick() }
        }

    /// Fingerprint গোল বোতাম — চাপলে আঙুলের ছাপে unlock।
    private fun fingerprintButton(): View =
        FrameLayout(this).apply {
            background = keyBackground()
            isClickable = true
            isFocusable = true
            addView(
                // কালো বিন্দুতে Flutter lock-এর মতো লাল fingerprint।
                FingerprintIconView(
                    context,
                    if (palette.style == "dot") palette.dotFilled
                    else palette.keyText
                ),
                FrameLayout.LayoutParams(dp(36), dp(36), Gravity.CENTER)
            )
            setOnClickListener { authenticateFingerprint() }
        }

    /// আঙুলের ছাপের মতো বাঁকা রেখার icon।
    private class FingerprintIconView(context: Context, color: Int) : View(context) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            style = Paint.Style.STROKE
            strokeWidth = 2.2f * resources.displayMetrics.density
            strokeCap = Paint.Cap.ROUND
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = height / 2f
            val maxR = minOf(width, height) / 2f - paint.strokeWidth
            // মাঝখান থেকে বাইরে কয়েকটা বাঁক — ছাপের রেখার মতো।
            val arcs = listOf(
                0.30f to -200f, 0.52f to -215f, 0.74f to -230f, 0.96f to -245f
            )
            for ((f, start) in arcs) {
                val r = maxR * f
                canvas.drawArc(
                    RectF(cx - r, cy - r, cx + r, cy + r),
                    start, 235f, false, paint
                )
            }
            canvas.drawCircle(cx, cy, paint.strokeWidth * 0.9f, Paint(paint).apply {
                style = Paint.Style.FILL
            })
        }
    }

    /// খাতা ধাঁচের টানা লাইন ও লাল মার্জিন (opaque কাগজের ওপরে)।
    private class RuledPaperView(context: Context, marginColor: Int) : View(context) {
        private val linePaint = Paint().apply {
            color = Color.argb(140, 170, 195, 220)
            strokeWidth = 1.2f * resources.displayMetrics.density
        }
        private val marginPaint = Paint().apply {
            color = Color.argb(205, Color.red(marginColor), Color.green(marginColor), Color.blue(marginColor))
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

    private fun rounded(
        color: Int,
        radiusPx: Int,
        strokeColor: Int = 0
    ): GradientDrawable =
        GradientDrawable().apply {
            setColor(color)
            cornerRadius = radiusPx.toFloat()
            if (strokeColor != 0) setStroke(dp(1), strokeColor)
        }

    private fun appLabel(p: String): String {
        return try {
            val info = packageManager.getApplicationInfo(p, 0)
            packageManager.getApplicationLabel(info).toString()
        } catch (_: Exception) { p }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun sha256(s: String): String {
        val bytes = MessageDigest.getInstance("SHA-256").digest(s.toByteArray())
        return bytes.joinToString("") { "%02x".format(it) }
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

    private fun goHome() {
        try {
            val home = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(home)
        } catch (_: Exception) {}
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Back দিয়ে target অ্যাপে ফেরা যাবে না — সোজা হোমে।
        goHome()
    }
}