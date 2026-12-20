package com.lifeos.lifeos

import android.app.Activity
import android.app.usage.UsageEvents
import android.app.usage.UsageStats
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.CallLog
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import android.app.usage.NetworkStats
import android.app.usage.NetworkStatsManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.net.ConnectivityManager
import android.os.Environment
import android.os.StatFs
import android.provider.MediaStore
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.File
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors

object DeviceApi {

    const val CHANNEL = "lifeos/device"

    // ভারী কাজ (সব অ্যাপের icon, usage হিসাব, ফাইল খোঁজা) main
    // thread-এ চললে পর্দা আটকে যেত — এখন background-এ চলে,
    // উত্তর main thread-এ ফেরত আসে।
    private val bg = Executors.newFixedThreadPool(3)
    private val mainHandler = Handler(Looper.getMainLooper())

    private fun bgResult(result: MethodChannel.Result, work: () -> Any?) {
        bg.execute {
            try {
                val value = work()
                mainHandler.post { result.success(value) }
            } catch (e: Exception) {
                mainHandler.post { result.error("DEVICE_API", e.message, null) }
            }
        }
    }

    // অ্যাপের তালিকা+icon cache (৫ মিনিট) — PhoneX/App Lock বারবার
    // খুললে প্রতিবার সব icon আবার বানাতে হবে না।
    @Volatile private var appsCache: List<Map<String, Any?>>? = null
    @Volatile private var appsCacheAt: Long = 0L

    fun install(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            val activity = currentActivity()
            try {
                when (call.method) {
                    "startMonitor" -> {
                        DeviceMonitorService.start(activity)
                        result.success(true)
                    }
                    "stopMonitor" -> {
                        DeviceMonitorService.stop(activity)
                        result.success(true)
                    }
                    "serviceRunning" -> result.success(isServiceRunning(activity))
                    "batteryNow" -> result.success(batteryNow(activity))
                    "deviceInfo" -> result.success(deviceInfo())
                    "events" -> {
                        val from = call.argument<Number>("from")?.toLong() ?: 0L
                        val to = call.argument<Number>("to")?.toLong() ?: System.currentTimeMillis()
                        bgResult(result) { EventStore.get(activity).query(from, to) }
                    }
                    "callLog" -> {
                        val from = call.argument<Number>("from")?.toLong() ?: 0L
                        bgResult(result) { callLog(activity, from) }
                    }
                    "usageStats" -> {
                        val from = call.argument<Number>("from")?.toLong() ?: 0L
                        val to = call.argument<Number>("to")?.toLong()
                        bgResult(result) { usageStats(activity, from, to) }
                    }
                    "installedApps" -> {
                        val force = call.argument<Boolean>("force") ?: false
                        bgResult(result) { installedAppsCached(activity, force) }
                    }
                    "clearEvents" -> {
                        EventStore.get(activity).clearAllEvents()
                        result.success(true)
                    }
                    "lockConfig" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        result.success(EventStore.get(activity).lockConfig(pkg))
                    }
                    "setLock" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        val pin = call.argument<Int>("pin") ?: 0
                        val smart = call.argument<Int>("smartMinutes") ?: 0
                        val hash = sha256("lifeos::$pin")
                        EventStore.get(activity).setLock(pkg, hash, smart)
                        result.success(true)
                    }
                    "removeLock" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        EventStore.get(activity).removeLock(pkg)
                        result.success(true)
                    }
                    "lockedApps" -> result.success(EventStore.get(activity).lockedPackages())
                    "lastUnlock" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        result.success(EventStore.get(activity).lastUnlock(pkg))
                    }
                    "failedAttempts" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        result.success(EventStore.get(activity).failedAttempts(pkg))
                    }
                    "usageAccessGranted" -> result.success(hasUsageAccess(activity))
                    "notifListenerEnabled" -> result.success(notifListenerEnabled(activity))
                    "accessibilityEnabled" -> result.success(accessibilityEnabled(activity))
                    "unlockNow" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        val minutes = call.argument<Int>("minutes") ?: 1
                        val ts = System.currentTimeMillis()
                        EventStore.get(activity).markUnlock(pkg, ts)
                        LockStateHolder.unlockUntil[pkg] = ts + (minutes * 60000L)
                        result.success(true)
                    }
                    "openUsageSettings" -> {
                        activity.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                        result.success(true)
                    }
                    "openNotifSettings" -> {
                        activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(true)
                    }
                    "openAccessibilitySettings" -> {
                        activity.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(true)
                    }
                    "launchApp" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        launchApp(activity, pkg)
                        result.success(true)
                    }

                    "appLimits" -> result.success(EventStore.get(activity).appLimits())
                    "setAppLimit" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        val minutes = call.argument<Int>("minutes") ?: 0
                        val action = call.argument<String>("action") ?: "warn"
                        EventStore.get(activity).setAppLimit(pkg, minutes, action)
                        result.success(true)
                    }
                    "focusRules" -> result.success(EventStore.get(activity).focusRules())
                    "addFocusRule" -> {
                        val id = EventStore.get(activity).addFocusRule(
                            call.argument<String>("pkg") ?: "",
                            call.argument<Int>("startMin") ?: 0,
                            call.argument<Int>("endMin") ?: 0,
                            call.argument<Int>("daysMask") ?: 127,
                            call.argument<String>("label")
                        )
                        result.success(id)
                    }
                    "setFocusRuleEnabled" -> {
                        EventStore.get(activity).setFocusRuleEnabled(
                            call.argument<Number>("id")?.toLong() ?: -1L,
                            call.argument<Boolean>("enabled") ?: true
                        )
                        result.success(true)
                    }
                    "removeFocusRule" -> {
                        EventStore.get(activity).removeFocusRule(call.argument<Number>("id")?.toLong() ?: -1L)
                        result.success(true)
                    }
                    "phonexSettings" -> result.success(EventStore.get(activity).phonexSettings())
                    "setPhonexSetting" -> {
                        EventStore.get(activity).setPhonexSetting(
                            call.argument<String>("key") ?: "",
                            call.argument<String>("value")
                        )
                        result.success(true)
                    }
                    "permissionRisks" -> bgResult(result) { permissionRisks(activity) }
                    "storageInfo" -> bgResult(result) { storageInfo(activity) }
                    "largeDownloads" -> bgResult(result) { largeDownloads(activity) }
                    "dataUsage" -> {
                        val from = call.argument<Number>("from")?.toLong() ?: 0L
                        val to = call.argument<Number>("to")?.toLong() ?: System.currentTimeMillis()
                        bgResult(result) { dataUsage(activity, from, to) }
                    }
                    "intruderPhotos" -> bgResult(result) { IntruderCapture.list(activity) }
                    "clearIntruderPhotos" -> { IntruderCapture.clear(activity); result.success(true) }
                    "openAppSettings" -> {
                        val pkg = call.argument<String>("pkg") ?: ""
                        try {
                            activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                data = android.net.Uri.parse("package:$pkg")
                            })
                        } catch (_: Exception) {}
                        result.success(true)
                    }
                    "openStorageSettings" -> {
                        try { activity.startActivity(Intent(Settings.ACTION_INTERNAL_STORAGE_SETTINGS)) } catch (_: Exception) {}
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("DEVICE_API", e.message, null)
            }
        }
    }

    private fun currentActivity(): Activity {
        return AppHolder.activity
    }

    private fun isServiceRunning(context: Context): Boolean {
        val sp = context.getSharedPreferences("lifeos_monitor", Context.MODE_PRIVATE)
        return sp.getBoolean("running", false)
    }

    private fun batteryNow(context: Context): Map<String, Any?> {
        val i = context.registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = i?.getIntExtra(android.os.BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = i?.getIntExtra(android.os.BatteryManager.EXTRA_SCALE, 100) ?: 100
        val tempC = (i?.getIntExtra(android.os.BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0
        val status = i?.getIntExtra(android.os.BatteryManager.EXTRA_STATUS, -1) ?: -1
        val plugged = i?.getIntExtra(android.os.BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val charging = status == android.os.BatteryManager.BATTERY_STATUS_CHARGING ||
            status == android.os.BatteryManager.BATTERY_STATUS_FULL
        return mapOf(
            "level" to level,
            "scale" to scale,
            "percent" to if (scale > 0) level * 100 / scale else -1,
            "tempC" to tempC,
            "charging" to charging,
            "plugged" to plugged,
            "health" to (i?.getIntExtra(android.os.BatteryManager.EXTRA_HEALTH, -1) ?: -1),
            "voltageMv" to (i?.getIntExtra(android.os.BatteryManager.EXTRA_VOLTAGE, -1) ?: -1),
            "technology" to (i?.getStringExtra(android.os.BatteryManager.EXTRA_TECHNOLOGY) ?: "")
        )
    }

    private fun deviceInfo(): Map<String, Any?> {
        return mapOf(
            "brand" to Build.BRAND,
            "model" to Build.MODEL,
            "manufacturer" to Build.MANUFACTURER,
            "sdk" to Build.VERSION.SDK_INT,
            "android" to Build.VERSION.RELEASE
        )
    }

    private fun callLog(context: Context, from: Long): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        if (checkCallLog(context)) {
            try {
                val cursor = context.contentResolver.query(
                    CallLog.Calls.CONTENT_URI,
                    arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.TYPE, CallLog.Calls.DURATION, CallLog.Calls.DATE),
                    "${CallLog.Calls.DATE} >= ?",
                    arrayOf(from.toString()),
                    "${CallLog.Calls.DATE} ASC"
                )
                cursor?.use {
                    while (it.moveToNext()) {
                        out.add(
                            mapOf(
                                "number" to it.getString(0),
                                "type" to it.getInt(1),
                                "duration" to it.getLong(2),
                                "date" to it.getLong(3)
                            )
                        )
                    }
                }
            } catch (_: Exception) {}
        }
        return out
    }

    private fun usageStats(context: Context, from: Long, toArg: Long? = null): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        if (hasUsageAccess(context)) {
            try {
                val now = toArg ?: System.currentTimeMillis()
                val um = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
                val stats: MutableMap<String, UsageStats> = HashMap()
                um.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, from, now).forEach { s ->
                    stats[s.packageName] = s
                }
                val events = um.queryEvents(from, now)
                val lastUsed = HashMap<String, Long>()
                val event = UsageEvents.Event()
                while (events.hasNextEvent()) {
                    events.getNextEvent(event)
                    if (event.eventType == UsageEvents.Event.ACTIVITY_RESUMED) {
                        lastUsed[event.packageName] = event.timeStamp
                    }
                }
                stats.forEach { (pkg, s) ->
                    out.add(
                        mapOf(
                            "pkg" to pkg,
                            "totalTime" to s.totalTimeInForeground,
                            "lastTime" to (lastUsed[pkg] ?: s.lastTimeUsed)
                        )
                    )
                }
            } catch (_: Exception) {}
        }
        return out
    }

    private fun installedAppsCached(
        context: Context,
        force: Boolean
    ): List<Map<String, Any?>> {
        val now = System.currentTimeMillis()
        val cached = appsCache
        if (!force && cached != null && now - appsCacheAt < 5 * 60 * 1000L) {
            return cached
        }
        val fresh = installedApps(context)
        if (fresh.isNotEmpty()) {
            appsCache = fresh
            appsCacheAt = now
        }
        return fresh
    }

    private fun installedApps(context: Context): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val pm = context.packageManager
            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.queryIntentActivities(intent, 0)
            }
            list.map { ri -> ri to ri.loadLabel(pm).toString() }
                .sortedBy { it.second }
                .forEach { (ri, label) ->
                out.add(
                    mapOf(
                        "pkg" to ri.activityInfo.packageName,
                        "label" to label,
                        "iconPng" to iconBase64(ri.loadIcon(pm))
                    )
                )
            }
        } catch (_: Exception) {}
        return out
    }

    private fun launchApp(context: Context, pkg: String) {
        try {
            val intent = context.packageManager.getLaunchIntentForPackage(pkg) ?: return
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
        } catch (_: Exception) {}
    }

    private fun checkCallLog(context: Context): Boolean =
        context.checkSelfPermission(android.Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED

    private fun hasUsageAccess(context: Context): Boolean {
        return try {
            val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as android.app.AppOpsManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                appOps.unsafeCheckOpNoThrow(
                    android.app.AppOpsManager.OPSTR_GET_USAGE_STATS,
                    android.os.Process.myUid(),
                    context.packageName
                )
            } else {
                @Suppress("DEPRECATION")
                appOps.checkOpNoThrow(
                    android.app.AppOpsManager.OPSTR_GET_USAGE_STATS,
                    android.os.Process.myUid(),
                    context.packageName
                )
            }
            mode == android.app.AppOpsManager.MODE_ALLOWED
        } catch (_: Exception) { false }
    }

    private fun notifListenerEnabled(context: Context): Boolean {
        return try {
            val flat = Settings.Secure.getString(
                context.contentResolver, "enabled_notification_listeners") ?: ""
            flat.split(":").any { it.contains(context.packageName) }
        } catch (_: Exception) { false }
    }

    private fun accessibilityEnabled(context: Context): Boolean {
        // ঠিক এই service-টাই চালু কিনা — আগে যেকোনো accessibility service
        // চালু থাকলেই true হতো, তাই বারবার permission চাইত/ভুল দেখাত।
        return try {
            val flat = Settings.Secure.getString(
                context.contentResolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
            ) ?: return false
            val expected = "${context.packageName}/.AppLockService"
            val expectedFull = "${context.packageName}/${context.packageName}.AppLockService"
            flat.split(':').any { it == expected || it == expectedFull }
        } catch (_: Exception) { false }
    }


    private fun iconBase64(drawable: Drawable?): String? {
        return try {
            if (drawable == null) return null
            val size = 96
            val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(canvas)
            val out = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
            bmp.recycle()
            Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) { null }
    }

    private fun permissionRisks(context: Context): List<Map<String, Any?>> {
        val sensitive = mapOf(
            android.Manifest.permission.CAMERA to "ক্যামেরা",
            android.Manifest.permission.RECORD_AUDIO to "মাইক্রোফোন",
            android.Manifest.permission.ACCESS_FINE_LOCATION to "সঠিক অবস্থান",
            android.Manifest.permission.READ_CONTACTS to "যোগাযোগ",
            android.Manifest.permission.READ_CALL_LOG to "কল ইতিহাস",
            android.Manifest.permission.READ_SMS to "SMS"
        )
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val pm = context.packageManager
            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION") pm.queryIntentActivities(intent, 0)
            }
            val seen = mutableSetOf<String>()
            for (ri in list) {
                val pkg = ri.activityInfo.packageName
                if (!seen.add(pkg) || pkg == context.packageName) continue
                val info = try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pm.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()))
                    } else {
                        @Suppress("DEPRECATION") pm.getPackageInfo(pkg, PackageManager.GET_PERMISSIONS)
                    }
                } catch (_: Exception) { continue }
                val requested = info.requestedPermissions ?: continue
                val flags = info.requestedPermissionsFlags
                val granted = mutableListOf<String>()
                requested.forEachIndexed { idx, perm ->
                    val label = sensitive[perm] ?: return@forEachIndexed
                    val isGranted = flags != null && idx < flags.size &&
                        (flags[idx] and android.content.pm.PackageInfo.REQUESTED_PERMISSION_GRANTED) != 0
                    if (isGranted) granted.add(label)
                }
                if (granted.isNotEmpty()) {
                    out.add(mapOf(
                        "pkg" to pkg,
                        "label" to ri.loadLabel(pm).toString(),
                        "iconPng" to iconBase64(ri.loadIcon(pm)),
                        "permissions" to granted
                    ))
                }
            }
        } catch (_: Exception) {}
        return out.sortedByDescending { (it["permissions"] as List<*>).size }
    }

    private fun storageInfo(context: Context): Map<String, Any?> {
        return try {
            val stat = StatFs(Environment.getDataDirectory().path)
            val total = stat.totalBytes
            val free = stat.availableBytes
            mapOf("totalBytes" to total, "freeBytes" to free, "usedBytes" to (total - free))
        } catch (_: Exception) {
            mapOf("totalBytes" to -1L, "freeBytes" to -1L, "usedBytes" to -1L)
        }
    }

    private fun largeDownloads(context: Context): List<Map<String, Any?>> {
        // MediaStore দিয়ে বড় ফাইল — অনুমতি/সংস্করণ অনুযায়ী কিছু ফাইল
        // দেখা নাও যেতে পারে; যা পাওয়া যায় তাই, ভুয়া তালিকা নয়।
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                MediaStore.Downloads.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Files.getContentUri("external")
            }
            val projection = arrayOf(
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.DATE_MODIFIED
            )
            context.contentResolver.query(
                uri, projection,
                "${MediaStore.MediaColumns.SIZE} > ?",
                arrayOf((50L * 1024 * 1024).toString()),
                "${MediaStore.MediaColumns.SIZE} DESC"
            )?.use { c ->
                while (c.moveToNext() && out.size < 30) {
                    out.add(mapOf(
                        "name" to (c.getString(0) ?: "ফাইল"),
                        "sizeBytes" to c.getLong(1),
                        "modifiedMs" to c.getLong(2) * 1000L
                    ))
                }
            }
        } catch (_: Exception) {}
        // নিজের Downloads ফোল্ডারের পুরনো বড় ফাইলও দেখি (অনুমতি ছাড়া যতটা হয়)।
        try {
            val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
            dir?.listFiles()
                ?.filter { it.isFile && it.length() > 50L * 1024 * 1024 }
                ?.sortedByDescending { it.length() }
                ?.take(30)
                ?.forEach { f: File ->
                    if (out.none { it["name"] == f.name }) {
                        out.add(mapOf("name" to f.name, "sizeBytes" to f.length(), "modifiedMs" to f.lastModified()))
                    }
                }
        } catch (_: Exception) {}
        return out.sortedByDescending { (it["sizeBytes"] as Number).toLong() }.take(30)
    }

    private fun dataUsage(context: Context, from: Long, to: Long): List<Map<String, Any?>> {
        // NetworkStatsManager.querySummary — usage access লাগে। না থাকলে
        // খালি তালিকা, UI অনুমতির কথা বলবে।
        if (!hasUsageAccess(context)) return emptyList()
        val byUid = mutableMapOf<Int, LongArray>() // uid -> [rx, tx]
        try {
            val nsm = context.getSystemService(Context.NETWORK_STATS_SERVICE) as NetworkStatsManager
            for (type in listOf(ConnectivityManager.TYPE_WIFI, ConnectivityManager.TYPE_MOBILE)) {
                try {
                    @Suppress("DEPRECATION")
                    val stats = nsm.querySummary(type, null, from, to)
                    val bucket = NetworkStats.Bucket()
                    while (stats.hasNextBucket()) {
                        stats.getNextBucket(bucket)
                        val arr = byUid.getOrPut(bucket.uid) { longArrayOf(0L, 0L) }
                        arr[0] += bucket.rxBytes
                        arr[1] += bucket.txBytes
                    }
                    stats.close()
                } catch (_: Exception) {}
            }
        } catch (_: Exception) {}
        if (byUid.isEmpty()) return emptyList()
        val out = mutableListOf<Map<String, Any?>>()
        try {
            val pm = context.packageManager
            val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val list = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.queryIntentActivities(intent, PackageManager.ResolveInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                pm.queryIntentActivities(intent, 0)
            }
            val seen = mutableSetOf<String>()
            for (ri in list) {
                val pkg = ri.activityInfo.packageName
                if (!seen.add(pkg)) continue
                val uid = try { pm.getApplicationInfo(pkg, 0).uid } catch (_: Exception) { continue }
                val arr = byUid[uid] ?: continue
                if (arr[0] + arr[1] > 0) {
                    out.add(mapOf(
                        "pkg" to pkg,
                        "label" to ri.loadLabel(pm).toString(),
                        "iconPng" to iconBase64(ri.loadIcon(pm)),
                        "rxBytes" to arr[0], "txBytes" to arr[1]
                    ))
                }
            }
        } catch (_: Exception) {}
        return out.sortedByDescending {
            ((it["rxBytes"] as Number).toLong() + (it["txBytes"] as Number).toLong())
        }
    }

    private fun sha256(s: String): String {
        val bytes = MessageDigest.getInstance("SHA-256").digest(s.toByteArray())
        return bytes.joinToString("") { "%02x".format(it) }
    }
}

object AppHolder {
    lateinit var activity: Activity
}