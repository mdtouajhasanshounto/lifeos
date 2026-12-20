package com.lifeos.lifeos

import android.accessibilityservice.AccessibilityService
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.view.accessibility.AccessibilityEvent
import java.util.Calendar

object LockStateHolder {
    val unlockUntil = mutableMapOf<String, Long>()

    /** LockActivity এখন সামনে আছে কিনা — একই lock বারবার খোলা ঠেকাতে। */
    @Volatile var lockShowingPkg: String? = null
    @Volatile var lastLaunchAt: Long = 0L
}

class AppLockService : AccessibilityService() {

    private val handler = android.os.Handler(android.os.Looper.getMainLooper())

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Smart Clipboard: অন্য অ্যাপে "Copy" চাপলে একটু পরে clipboard পড়ে জমা।
        if (event?.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED) {
            val texts = mutableListOf<String>()
            event.text?.forEach { texts.add(it?.toString() ?: "") }
            event.contentDescription?.let { texts.add(it.toString()) }
            if (event.packageName?.toString() != "com.lifeos.lifeos" &&
                ClipboardCapture.looksLikeCopyAction(texts)
            ) {
                handler.postDelayed({ ClipboardCapture.captureNow(this) }, 350)
            }
            return
        }
        if (event?.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            event?.eventType != AccessibilityEvent.TYPE_WINDOWS_CHANGED
        ) return
        val pkg = event.packageName?.toString() ?: return
        if (pkg == "com.lifeos.lifeos") return
        // System UI (recents/home) এলে lock আবার সামনে আনি না; কিন্তু
        // target অ্যাপে ফিরলেই নিচের check আবার চলবে — আগের lastPkg
        // suppression-এর কারণে back/recents দিয়ে bypass হতো, সেটা সরানো।
        if (pkg == "com.android.systemui") return
        maybeLock(pkg)
    }

    private fun maybeLock(pkg: String) {
        try {
            val now = System.currentTimeMillis()
            if ((LockStateHolder.unlockUntil[pkg] ?: 0L) > now) return
            if (LockStateHolder.lockShowingPkg == pkg) return
            // একই মুহূর্তে অনেক event এলে একবারই launch।
            if (now - LockStateHolder.lastLaunchAt < 600) return

            val store = EventStore.get(this)
            // ক্রম: Focus/সীমা → PIN → সচেতন প্রবেশ। PIN খোলার পর
            // LockActivity নিজে cooldown পর্দা তুলবে।
            val mode: String? = when {
                isPrayerFocusActive(store, pkg, now) -> "focus"
                isFocusActive(store, pkg, now) -> "focus"
                isLimitExceeded(store, pkg) -> "limit"
                store.lockConfig(pkg) != null -> "pin"
                CooldownLogic.shouldTrigger(this, pkg) -> "cooldown"
                else -> null
            }
            if (mode == null) return
            LockStateHolder.lastLaunchAt = now
            if (mode == "cooldown") {
                CooldownLogic.launch(this, pkg)
                return
            }

            val i = Intent(this, LockActivity::class.java)
            i.putExtra("pkg", pkg)
            i.putExtra("mode", mode)
            i.addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION
            )
            startActivity(i)
        } catch (_: Exception) {}
    }

    private fun isFocusActive(store: EventStore, pkg: String, now: Long): Boolean {
        val cal = Calendar.getInstance().apply { timeInMillis = now }
        val minute = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        // Calendar: রবি=1..শনি=7 → mask bit 0=রবি
        val dayBit = 1 shl (cal.get(Calendar.DAY_OF_WEEK) - 1)
        return store.focusRules().any { r ->
            if (r["pkg"] != pkg || r["enabled"] != true) return@any false
            val days = (r["daysMask"] as? Int) ?: 127
            if (days and dayBit == 0) return@any false
            val start = (r["startMin"] as? Int) ?: return@any false
            val end = (r["endMin"] as? Int) ?: return@any false
            if (start == end) true
            else if (start < end) minute in start until end
            else minute >= start || minute < end // রাত পেরোনো focus
        }
    }

    private fun isPrayerFocusActive(store: EventStore, pkg: String, now: Long): Boolean {
        // নামাজের auto-silent চললে PrayerAlarm এই setting বসায়/মোছে।
        val until = store.phonexSetting("prayer_focus_until")?.toLongOrNull() ?: return false
        if (until <= now) return false
        val pkgs = store.phonexSetting("prayer_focus_pkgs") ?: return false
        return pkgs.split(",").any { it.trim() == pkg }
    }

    private fun isLimitExceeded(store: EventStore, pkg: String): Boolean {
        val limit = store.appLimit(pkg) ?: return false
        if (limit["action"] != "lock") return false
        val minutes = (limit["minutes"] as? Int) ?: return false
        if (minutes <= 0) return false
        return try {
            val cal = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
            }
            val um = getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
            val stats = um.queryUsageStats(
                UsageStatsManager.INTERVAL_DAILY,
                cal.timeInMillis,
                System.currentTimeMillis()
            )
            val usedMs = stats.filter { it.packageName == pkg }
                .sumOf { it.totalTimeInForeground }
            usedMs >= minutes * 60000L
        } catch (_: Exception) {
            false // usage access না থাকলে ভুয়া lock নয়
        }
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        super.onDestroy()
        LockStateHolder.unlockUntil.clear()
        LockStateHolder.lockShowingPkg = null
    }
}
