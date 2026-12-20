package com.lifeos.lifeos

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import kotlin.math.roundToInt

/**
 * কিবলা কম্পাসের heading — rotation vector sensor থাকলে সেটা,
 * না থাকলে accelerometer + magnetometer মিলিয়ে।
 *
 * Event: {heading: Double? (সত্যিকারের উত্তর থেকে ডিগ্রি),
 *         accuracy: Int (0..3, কম হলে calibration দরকার),
 *         sensor: Boolean}
 * Sensor একেবারেই না থাকলে একটা event-এ sensor=false পাঠিয়ে থামে।
 */
object CompassSensor {
    fun install(context: Context, engine: FlutterEngine) {
        EventChannel(engine.dartExecutor.binaryMessenger, "lifeos/compass")
            .setStreamHandler(Handler(context.applicationContext))
    }

    private class Handler(private val context: Context) :
        EventChannel.StreamHandler, SensorEventListener {

        private val sensorManager =
            context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        private var sink: EventChannel.EventSink? = null

        private val rotationSensor: Sensor? =
            sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        private val accelSensor: Sensor? =
            sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        private val magSensor: Sensor? =
            sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)

        private var gravity: FloatArray? = null
        private var geomagnetic: FloatArray? = null
        private var accuracy: Int = SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM
        private var lastSentAt: Long = 0

        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            sink = events
            val hasSensor = rotationSensor != null ||
                (accelSensor != null && magSensor != null)
            if (!hasSensor) {
                events?.success(
                    mapOf<String, Any?>(
                        "heading" to null,
                        "accuracy" to 0,
                        "sensor" to false
                    )
                )
                return
            }
            val delay = SensorManager.SENSOR_DELAY_GAME
            rotationSensor?.let { sensorManager.registerListener(this, it, delay) }
            if (rotationSensor == null) {
                accelSensor?.let { sensorManager.registerListener(this, it, delay) }
                magSensor?.let { sensorManager.registerListener(this, it, delay) }
            }
        }

        override fun onCancel(arguments: Any?) {
            sensorManager.unregisterListener(this)
            sink = null
            gravity = null
            geomagnetic = null
        }

        override fun onAccuracyChanged(sensor: Sensor?, acc: Int) {
            if (sensor?.type == Sensor.TYPE_MAGNETIC_FIELD ||
                sensor?.type == Sensor.TYPE_ROTATION_VECTOR
            ) {
                accuracy = acc
            }
        }

        override fun onSensorChanged(event: SensorEvent?) {
            event ?: return
            val rotation = FloatArray(9)
            val ok = when (event.sensor.type) {
                Sensor.TYPE_ROTATION_VECTOR -> {
                    SensorManager.getRotationMatrixFromVector(rotation, event.values)
                    true
                }
                Sensor.TYPE_ACCELEROMETER -> {
                    gravity = event.values.clone()
                    computeFromAccelMag(rotation)
                }
                Sensor.TYPE_MAGNETIC_FIELD -> {
                    geomagnetic = event.values.clone()
                    computeFromAccelMag(rotation)
                }
                else -> false
            }
            if (!ok) return

            // ফোনের পর্দা কোন দিকে ঘোরানো, সেই অনুযায়ী অক্ষ বদলে নেওয়া —
            // নইলে landscape-এ heading ভুল আসে।
            val remapped = FloatArray(9)
            val displayRotation = displayRotation()
            val (axisX, axisY) = when (displayRotation) {
                Surface.ROTATION_90 ->
                    SensorManager.AXIS_Y to SensorManager.AXIS_MINUS_X
                Surface.ROTATION_180 ->
                    SensorManager.AXIS_MINUS_X to SensorManager.AXIS_MINUS_Y
                Surface.ROTATION_270 ->
                    SensorManager.AXIS_MINUS_Y to SensorManager.AXIS_X
                else -> SensorManager.AXIS_X to SensorManager.AXIS_Y
            }
            if (!SensorManager.remapCoordinateSystem(rotation, axisX, axisY, remapped)) {
                return
            }
            val orientation = FloatArray(3)
            SensorManager.getOrientation(remapped, orientation)
            var heading = Math.toDegrees(orientation[0].toDouble())
            if (heading < 0) heading += 360.0

            // প্রতি সেকেন্ডে ~৩০ বার পাঠালেই মসৃণ, তার বেশি দরকার নেই।
            val now = System.currentTimeMillis()
            if (now - lastSentAt < 33) return
            lastSentAt = now
            sink?.success(
                mapOf<String, Any?>(
                    "heading" to (heading * 10).roundToInt() / 10.0,
                    "accuracy" to accuracy,
                    "sensor" to true
                )
            )
        }

        private fun computeFromAccelMag(rotation: FloatArray): Boolean {
            val g = gravity ?: return false
            val m = geomagnetic ?: return false
            return SensorManager.getRotationMatrix(rotation, null, g, m)
        }

        @Suppress("DEPRECATION")
        private fun displayRotation(): Int {
            val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            return wm.defaultDisplay?.rotation ?: Surface.ROTATION_0
        }
    }
}
