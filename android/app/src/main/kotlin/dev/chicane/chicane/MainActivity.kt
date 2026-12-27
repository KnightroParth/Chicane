package dev.chicane.chicane

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Bundle
import android.view.Display
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    private var imuHandler: ImuStreamHandler? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        preferHighestRefreshRate()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val handler = ImuStreamHandler(this)
        imuHandler = handler
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.chicane.chicane/imu",
        ).setStreamHandler(handler)
    }

    override fun onDestroy() {
        imuHandler?.stop()
        super.onDestroy()
    }

    private fun preferHighestRefreshRate() {
        val currentDisplay: Display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display ?: return
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay ?: return
        }
        val active = currentDisplay.mode ?: return
        val bestMode = currentDisplay.supportedModes
            .filter {
                it.physicalWidth == active.physicalWidth &&
                    it.physicalHeight == active.physicalHeight
            }
            .maxByOrNull { it.refreshRate }
            ?: return
        val params = window.attributes
        params.preferredDisplayModeId = bestMode.modeId
        window.attributes = params
    }
}

/// Streams combined gyroscope + accelerometer samples as a flat DoubleArray(7):
/// [dt_s, gx, gy, gz, ax, ay, az] with zero per-sample map or string allocations.
private class ImuStreamHandler(context: Context) : EventChannel.StreamHandler, SensorEventListener {
    private val sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val gyroSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    private val accelSensor: Sensor? = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    private var eventSink: EventChannel.EventSink? = null
    private var lastGyroNs: Long = 0L
    private val lastAccel = DoubleArray(3) { if (it == 2) 9.80665 else 0.0 }
    private val payload = DoubleArray(7)

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        lastGyroNs = 0L
        gyroSensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
        accelSensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
    }

    override fun onCancel(arguments: Any?) {
        stop()
    }

    fun stop() {
        sensorManager.unregisterListener(this)
        eventSink = null
        lastGyroNs = 0L
    }

    override fun onSensorChanged(event: SensorEvent?) {
        val e = event ?: return
        when (e.sensor.type) {
            Sensor.TYPE_ACCELEROMETER -> {
                lastAccel[0] = e.values[0].toDouble()
                lastAccel[1] = e.values[1].toDouble()
                lastAccel[2] = e.values[2].toDouble()
            }
            Sensor.TYPE_GYROSCOPE -> {
                val sink = eventSink ?: return
                val dtS = if (lastGyroNs == 0L) {
                    0.02
                } else {
                    ((e.timestamp - lastGyroNs) / 1_000_000_000.0).coerceIn(0.001, 0.2)
                }
                lastGyroNs = e.timestamp
                payload[0] = dtS
                payload[1] = e.values[0].toDouble()
                payload[2] = e.values[1].toDouble()
                payload[3] = e.values[2].toDouble()
                payload[4] = lastAccel[0]
                payload[5] = lastAccel[1]
                payload[6] = lastAccel[2]
                sink.success(payload.copyOf())
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        // No-op.
    }
}
