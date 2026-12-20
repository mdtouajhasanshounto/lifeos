package com.lifeos.lifeos

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import java.io.File
import java.io.FileOutputStream

/**
 * ভুল PIN দিলে সামনের ক্যামেরায় ছবি — শুধু ব্যবহারকারী option চালু করে
 * camera অনুমতি দিলে। ছবি অ্যাপের নিজের files/intruder ফোল্ডারে থাকে,
 * কোথাও পাঠানো হয় না। ব্যর্থ হলে নীরবে বাদ।
 */
object IntruderCapture {

    fun capture(context: Context, pkg: String) {
        try {
            if (context.checkSelfPermission(Manifest.permission.CAMERA) !=
                PackageManager.PERMISSION_GRANTED
            ) return
            val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val cameraId = manager.cameraIdList.firstOrNull { id ->
                manager.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.LENS_FACING) ==
                    CameraCharacteristics.LENS_FACING_FRONT
            } ?: manager.cameraIdList.firstOrNull() ?: return

            val thread = HandlerThread("intruder").apply { start() }
            val handler = Handler(thread.looper)
            val reader = ImageReader.newInstance(640, 480, ImageFormat.JPEG, 1)
            reader.setOnImageAvailableListener({ r ->
                try {
                    val image = r.acquireLatestImage() ?: return@setOnImageAvailableListener
                    val buffer = image.planes[0].buffer
                    val bytes = ByteArray(buffer.remaining())
                    buffer.get(bytes)
                    val dir = File(context.filesDir, "intruder").apply { mkdirs() }
                    val safePkg = pkg.replace(Regex("[^A-Za-z0-9._-]"), "_")
                    FileOutputStream(
                        File(dir, "${System.currentTimeMillis()}_$safePkg.jpg")
                    ).use { it.write(bytes) }
                    image.close()
                } catch (_: Exception) {
                } finally {
                    try { r.close() } catch (_: Exception) {}
                    thread.quitSafely()
                }
            }, handler)

            manager.openCamera(cameraId, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    try {
                        @Suppress("DEPRECATION")
                        camera.createCaptureSession(
                            listOf(reader.surface),
                            object : CameraCaptureSession.StateCallback() {
                                override fun onConfigured(session: CameraCaptureSession) {
                                    try {
                                        val req = camera.createCaptureRequest(
                                            CameraDevice.TEMPLATE_STILL_CAPTURE
                                        ).apply { addTarget(reader.surface) }
                                        session.capture(req.build(), null, handler)
                                        handler.postDelayed({
                                            try { session.close() } catch (_: Exception) {}
                                            try { camera.close() } catch (_: Exception) {}
                                        }, 2500)
                                    } catch (_: Exception) {
                                        try { camera.close() } catch (_: Exception) {}
                                        thread.quitSafely()
                                    }
                                }

                                override fun onConfigureFailed(session: CameraCaptureSession) {
                                    try { camera.close() } catch (_: Exception) {}
                                    thread.quitSafely()
                                }
                            },
                            handler
                        )
                    } catch (_: Exception) {
                        try { camera.close() } catch (_: Exception) {}
                        thread.quitSafely()
                    }
                }

                override fun onDisconnected(camera: CameraDevice) {
                    try { camera.close() } catch (_: Exception) {}
                    thread.quitSafely()
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    try { camera.close() } catch (_: Exception) {}
                    thread.quitSafely()
                }
            }, handler)
        } catch (_: Exception) {}
    }

    fun list(context: Context): List<Map<String, Any?>> {
        val dir = File(context.filesDir, "intruder")
        if (!dir.exists()) return emptyList()
        return (dir.listFiles() ?: emptyArray())
            .sortedByDescending { it.lastModified() }
            .take(50)
            .map {
                mapOf(
                    "path" to it.absolutePath,
                    "name" to it.name,
                    "ts" to it.lastModified(),
                    "size" to it.length()
                )
            }
    }

    fun clear(context: Context) {
        try {
            File(context.filesDir, "intruder").listFiles()?.forEach { it.delete() }
        } catch (_: Exception) {}
    }
}
