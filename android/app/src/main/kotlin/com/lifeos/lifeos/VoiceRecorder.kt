package com.lifeos.lifeos

import android.content.Context
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import java.io.File

/** নিজের উচ্চারণ record করে শোনা — আরবি lesson-এর listen-repeat। */
object VoiceRecorder {
    private var recorder: MediaRecorder? = null
    private var player: MediaPlayer? = null
    private var lastFile: File? = null

    fun start(context: Context): Boolean {
        return try {
            stopRecording()
            val file = File(context.cacheDir, "arabic_voice.m4a")
            lastFile = file
            val rec = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                MediaRecorder(context)
            } else {
                @Suppress("DEPRECATION") MediaRecorder()
            }
            rec.setAudioSource(MediaRecorder.AudioSource.MIC)
            rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setOutputFile(file.absolutePath)
            rec.prepare()
            rec.start()
            recorder = rec
            true
        } catch (_: Exception) {
            recorder = null
            false
        }
    }

    fun stopRecording(): Boolean {
        val rec = recorder ?: return lastFile?.exists() == true
        recorder = null
        return try {
            rec.stop()
            rec.release()
            lastFile?.exists() == true && (lastFile?.length() ?: 0) > 0
        } catch (_: Exception) {
            try { rec.release() } catch (_: Exception) {}
            false
        }
    }

    fun play(): Boolean {
        val file = lastFile ?: return false
        if (!file.exists()) return false
        return try {
            stopPlayback()
            val mp = MediaPlayer()
            mp.setDataSource(file.absolutePath)
            mp.setOnCompletionListener { stopPlayback() }
            mp.prepare()
            mp.start()
            player = mp
            true
        } catch (_: Exception) {
            player = null
            false
        }
    }

    fun stopPlayback() {
        try { player?.stop() } catch (_: Exception) {}
        try { player?.release() } catch (_: Exception) {}
        player = null
    }
}
