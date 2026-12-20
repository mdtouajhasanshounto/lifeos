package com.lifeos.lifeos

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.LocationManager
import java.util.Locale
import android.net.Uri
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.ToneGenerator
import android.view.KeyEvent
import java.net.URL
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val channelName = "lifeos/shared_inbox"

    // Tasbih: volume keys count while enabled from Dart settings.
    @Volatile var tasbihVolumeKeys = false
    private var tasbihKeyChannel: MethodChannel? = null
    private var toneGenerator: ToneGenerator? = null
    private var audioChannel: MethodChannel? = null
    private var mediaPlayer: MediaPlayer? = null
    @Volatile private var audioToken = 0
    @Volatile private var downloadCancelled = false
    private var pendingFileResult: MethodChannel.Result? = null

    private fun tilawatCacheFile(url: String): File = File(
        File(filesDir, "tilawat_cache").apply { mkdirs() },
        url.substringAfterLast('/').ifEmpty { "ayah.mp3" }
    )

    /** একটা audio cache-এ আনা; আগে থাকলে download নয়। */
    private fun ensureAudioCached(url: String): File {
        val cacheFile = tilawatCacheFile(url)
        if (cacheFile.exists() && cacheFile.length() > 0) return cacheFile
        val bytes = URL(url).openStream().use { it.readBytes() }
        if (bytes.isEmpty()) throw IllegalStateException("empty audio")
        val part = File(cacheFile.parentFile, cacheFile.name + ".part")
        part.writeBytes(bytes)
        if (!part.renameTo(cacheFile)) {
            cacheFile.writeBytes(bytes)
            part.delete()
        }
        return cacheFile
    }

    /** তিলাওয়াত: cache থাকলে ফাইল থেকে, না থাকলে download করে cache-এ রেখে। */
    private fun playAudio(url: String, cache: Boolean, result: MethodChannel.Result) {
        val token = ++audioToken
        thread {
            try {
                val source: String = if (cache) {
                    ensureAudioCached(url).absolutePath
                } else {
                    url
                }
                runOnUiThread {
                    if (token != audioToken) {
                        result.success(false)
                        return@runOnUiThread
                    }
                    try {
                        mediaPlayer?.release()
                        mediaPlayer = MediaPlayer().apply {
                            setDataSource(source)
                            setOnCompletionListener {
                                if (token == audioToken) {
                                    audioChannel?.invokeMethod("completed", null)
                                }
                            }
                            setOnErrorListener { _, _, _ ->
                                if (token == audioToken) {
                                    audioChannel?.invokeMethod("error", null)
                                }
                                true
                            }
                            prepare()
                            start()
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
            } catch (e: Exception) {
                runOnUiThread { result.success(false) }
            }
        }
    }

    private fun stopAudio() {
        audioToken++
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {
        }
        mediaPlayer?.release()
        mediaPlayer = null
    }

    /** পুরো সূরা offline: সব আয়াত একে একে cache, progress জানায়। */
    private fun downloadAudioAll(urls: List<String>, result: MethodChannel.Result) {
        downloadCancelled = false
        thread {
            var done = 0
            for (url in urls) {
                if (downloadCancelled) break
                try {
                    ensureAudioCached(url)
                    done++
                } catch (_: Exception) {
                    // একটা ব্যর্থ হলেও বাকিগুলো চেষ্টা চলবে।
                }
                val progress = done
                runOnUiThread {
                    audioChannel?.invokeMethod(
                        "downloadProgress",
                        mapOf("done" to progress, "total" to urls.size)
                    )
                }
            }
            val total = done
            runOnUiThread { result.success(total) }
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (tasbihVolumeKeys && event.action == KeyEvent.ACTION_DOWN &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
                event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            tasbihKeyChannel?.invokeMethod(
                "volumeKey",
                if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) "up" else "down"
            )
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun playTone(kind: String) {
        try {
            if (toneGenerator == null) {
                toneGenerator = ToneGenerator(AudioManager.STREAM_MUSIC, 60)
            }
            if (kind == "lap") {
                toneGenerator?.startTone(ToneGenerator.TONE_PROP_ACK, 220)
            } else {
                toneGenerator?.startTone(ToneGenerator.TONE_PROP_BEEP, 45)
            }
        } catch (e: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppHolder.activity = this
        DeviceApi.install(flutterEngine)
        CompassSensor.install(this, flutterEngine)
        LifeToolsNative.install(this, flutterEngine)
        NoteMedia.install(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pollSharedItem" -> {
                        result.success(pollSharedItem())
                    }
                    else -> result.notImplemented()
                }
            }
        // App Lock PIN পর্দার ধাঁচ: Flutter theme বদলালে এখানে এসে
        // SharedPreferences-এ থাকে, LockActivity খোলার সময় পড়ে।
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/lock_theme")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setLockTheme" -> {
                        getSharedPreferences("lifeos_lock_theme", MODE_PRIVATE)
                            .edit()
                            .putString("style", call.argument<String>("style") ?: "dark")
                            .putInt("paper", (call.argument<Number>("paper")?.toLong() ?: 0L).toInt())
                            .putInt("ink", (call.argument<Number>("ink")?.toLong() ?: 0L).toInt())
                            .putInt("margin", (call.argument<Number>("margin")?.toLong() ?: 0L).toInt())
                            .apply()
                        PhonexWidgetProvider.refreshAll(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/location")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "lastKnownLocation" -> result.success(lastKnownLocation())
                    "placeName" -> {
                        val lat = call.argument<Double>("lat")
                        val lng = call.argument<Double>("lng")
                        result.success(
                            if (lat != null && lng != null) placeName(lat, lng) else null
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/alarm")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        PrayerAlarm.schedule(
                            this,
                            call.argument<Int>("id") ?: 0,
                            call.argument<Number>("epochMillis")?.toLong() ?: 0L,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                            call.argument<Boolean>("fullScreen") ?: true,
                            call.argument<String>("kind") ?: "waqt",
                            call.argument<String>("mission") ?: "none",
                            call.argument<Int>("snoozeMin") ?: 5,
                            call.argument<Boolean>("escalate") ?: false
                        )
                        result.success(true)
                    }
                    "cancel" -> {
                        PrayerAlarm.cancel(this, call.argument<Int>("id") ?: 0)
                        result.success(true)
                    }
                    "dndGranted" -> result.success(PrayerAlarm.dndAccessGranted(this))
                    "openDndSettings" -> {
                        PrayerAlarm.openDndSettings(this)
                        result.success(true)
                    }
                    "fullScreenAllowed" ->
                        result.success(PrayerAlarm.fullScreenAllowed(this))
                    "openFullScreenSettings" -> {
                        PrayerAlarm.openFullScreenSettings(this)
                        result.success(true)
                    }
                    "exactAlarmAllowed" ->
                        result.success(PrayerAlarm.exactAlarmAllowed(this))
                    "openExactAlarmSettings" -> {
                        PrayerAlarm.openExactAlarmSettings(this)
                        result.success(true)
                    }
                    "batteryOptimized" ->
                        result.success(PrayerAlarm.batteryOptimized(this))
                    "openBatterySettings" -> {
                        PrayerAlarm.openBatterySettings(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        tasbihKeyChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "lifeos/tasbih"
        )
        tasbihKeyChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "tone" -> {
                    playTone(call.argument<String>("kind") ?: "tick")
                    result.success(true)
                }
                "volumeKeys" -> {
                    tasbihVolumeKeys = call.argument<Boolean>("enabled") ?: false
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/clipboard")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pollCaptured" -> result.success(ClipboardCapture.poll(this))
                    "accessibilityEnabled" -> result.success(isAccessibilityEnabled())
                    "openAccessibilitySettings" -> {
                        try {
                            startActivity(
                                Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)
                            )
                        } catch (_: Exception) {
                        }
                        result.success(true)
                    }
                    "openUrl" -> result.success(openUrl(call.argument<String>("url")))
                    "dial" -> result.success(dial(call.argument<String>("number")))
                    "shareText" -> result.success(
                        shareText(call.argument<String>("text"), "")
                    )
                    else -> result.notImplemented()
                }
            }
        audioChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "lifeos/audio"
        )
        audioChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "play" -> {
                    val url = call.argument<String>("url") ?: ""
                    val cache = call.argument<Boolean>("cache") ?: true
                    if (url.isEmpty()) result.success(false)
                    else playAudio(url, cache, result)
                }
                "stop" -> {
                    stopAudio()
                    result.success(true)
                }
                "pause" -> {
                    try {
                        if (mediaPlayer?.isPlaying == true) mediaPlayer?.pause()
                    } catch (_: Exception) {
                    }
                    result.success(true)
                }
                "resume" -> {
                    var ok = false
                    try {
                        mediaPlayer?.start()
                        ok = mediaPlayer != null
                    } catch (_: Exception) {
                    }
                    result.success(ok)
                }
                "cachedCount" -> {
                    val urls = call.argument<List<String>>("urls") ?: emptyList()
                    result.success(
                        urls.count {
                            val f = tilawatCacheFile(it)
                            f.exists() && f.length() > 0
                        }
                    )
                }
                "downloadAll" -> {
                    val urls = call.argument<List<String>>("urls") ?: emptyList()
                    downloadAudioAll(urls, result)
                }
                "cancelDownload" -> {
                    downloadCancelled = true
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/gallery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveImage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name") ?: "lifeos-image"
                        result.success(
                            if (bytes == null) null
                            else GallerySaver.savePng(this, bytes, name)
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/voice")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startRecord" -> result.success(VoiceRecorder.start(this))
                    "stopRecord" -> result.success(VoiceRecorder.stopRecording())
                    "playRecord" -> result.success(VoiceRecorder.play())
                    "stopPlay" -> {
                        VoiceRecorder.stopPlayback()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/collection")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareImage" -> {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mimeType") ?: "image/png"
                        result.success(shareImage(path, mime))
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text")
                        val subject = call.argument<String>("subject") ?: ""
                        result.success(shareText(text, subject))
                    }
                    else -> result.notImplemented()
                }
            }
        // শিবির রিপোর্ট ফাইল import: system file picker থেকে text পড়া।
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lifeos/file_picker")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickTextFile" -> {
                        if (pendingFileResult != null) {
                            result.success(null)
                        } else {
                            pendingFileResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            try {
                                startActivityForResult(intent, 7711)
                            } catch (e: Exception) {
                                pendingFileResult = null
                                result.success(null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Last known GPS/network location for prayer times, or null. */
    private fun lastKnownLocation(): Map<String, Any?>? {
        val granted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(
                this, Manifest.permission.ACCESS_COARSE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
        if (!granted) return null
        return try {
            val manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val location = listOf(
                LocationManager.GPS_PROVIDER,
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER
            ).mapNotNull { provider ->
                try { manager.getLastKnownLocation(provider) } catch (e: Exception) { null }
            }.maxByOrNull { it.time }
            location?.let { mapOf("lat" to it.latitude, "lng" to it.longitude) }
        } catch (e: Exception) {
            null
        }
    }

    /** Human-readable place name for coordinates, or null when unresolved. */
    private fun placeName(lat: Double, lng: Double): String? {
        return try {
            @Suppress("DEPRECATION")
            val address = Geocoder(this, Locale("bn", "BD"))
                .getFromLocation(lat, lng, 1)?.firstOrNull() ?: return null
            listOfNotNull(
                address.locality,
                address.subAdminArea,
                address.adminArea
            ).distinct().take(2).joinToString(", ").ifEmpty { null }
        } catch (e: Exception) {
            null
        }
    }

    /** Shares a file that lives in the app's private storage via FileProvider. */
    private fun shareImage(path: String?, mimeType: String): Boolean {
        if (path.isNullOrBlank()) return false
        return try {
            val file = File(path)
            if (!file.exists()) return false
            val uri = androidx.core.content.FileProvider.getUriForFile(
                this, "$packageName.fileprovider", file
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, "কার্ড শেয়ার"))
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun shareText(text: String?, subject: String): Boolean {
        if (text.isNullOrBlank()) return false
        return try {
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
                if (subject.isNotBlank()) putExtra(Intent.EXTRA_SUBJECT, subject)
            }
            startActivity(Intent.createChooser(intent, "শেয়ার"))
            true
        } catch (e: Exception) {
            false
        }
    }

    /** AppLock accessibility service চালু আছে কিনা। */
    private fun isAccessibilityEnabled(): Boolean {
        return try {
            val enabled = android.provider.Settings.Secure.getString(
                contentResolver,
                android.provider.Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
            ) ?: return false
            enabled.split(':').any {
                it.contains("$packageName/", ignoreCase = true) &&
                    it.contains("AppLockService", ignoreCase = true)
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun openUrl(url: String?): Boolean {
        if (url.isNullOrBlank()) return false
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun dial(number: String?): Boolean {
        if (number.isNullOrBlank()) return false
        return try {
            startActivity(
                Intent(Intent.ACTION_DIAL, Uri.parse("tel:${number.trim()}"))
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 7711) return
        val result = pendingFileResult
        pendingFileResult = null
        val uri = if (resultCode == RESULT_OK) data?.data else null
        if (uri == null) {
            result?.success(null)
            return
        }
        thread {
            val text = try {
                contentResolver.openInputStream(uri)?.use { input ->
                    val bytes = input.readBytes()
                    if (bytes.size > 2 * 1024 * 1024) null
                    else String(bytes, Charsets.UTF_8)
                }
            } catch (e: Exception) {
                null
            }
            runOnUiThread { result?.success(text) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    private fun pollSharedItem(): Map<String, Any?>? {
        if (intent?.getBooleanExtra("open_phonex", false) == true) {
            intent.removeExtra("open_phonex")
            return mapOf("type" to "open_phonex")
        }
        if (pendingText.isNotEmpty()) {
            val text = pendingText.removeAt(0)
            return mapOf("type" to "text", "text" to text)
        }
        if (pendingImagePaths.isNotEmpty()) {
            val path = pendingImagePaths.removeAt(0)
            return mapOf("type" to "image", "path" to path)
        }
        return null
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        DeviceMonitorService.start(this)
        handleShareIntent(intent)
        PhonexWidgetProvider.refreshAll(this)
    }

    private val pendingText = mutableListOf<String>()
    private val pendingImagePaths = mutableListOf<String>()

    private fun handleShareIntent(intent: Intent?) {
        if (intent == null) return
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val type = intent.type
                if (type == "text/plain") {
                    intent.getStringExtra(Intent.EXTRA_TEXT)?.let { text ->
                        if (text.isNotBlank()) pendingText.add(text)
                    }
                } else {
                    getStreamUri(intent)?.let { uri ->
                        copyStreamToCache(uri)?.let { pendingImagePaths.add(it) }
                    }
                }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val extras = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                extras?.forEach { uri ->
                    copyStreamToCache(uri)?.let { pendingImagePaths.add(it) }
                }
            }
            Intent.ACTION_VIEW -> {
                intent.data?.let { uri -> copyStreamToCache(uri)?.let { pendingImagePaths.add(it) } }
            }
        }
    }

    private fun getStreamUri(intent: Intent): Uri? {
        return intent.getParcelableExtra(Intent.EXTRA_STREAM)
    }

    private fun copyStreamToCache(uri: Uri): String? {
        return try {
            val name = "shared_${System.currentTimeMillis()}.jpg"
            val outFile = File(cacheDir, name)
            contentResolver.openInputStream(uri)?.use { input ->
                outFile.outputStream().use { output -> input.copyTo(output) }
            }
            outFile.absolutePath
        } catch (e: Exception) {
            null
        }
    }
}