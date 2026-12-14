package com.eyecontrol.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.eyecontrol.MainActivity
import com.eyecontrol.R
import com.eyecontrol.data.camera.CameraController
import com.eyecontrol.data.camera.TrackingRuntime
import com.eyecontrol.core.constants.NativeConstants
import com.eyecontrol.data.settings.GazeZoneDetector
import com.eyecontrol.data.settings.GazeZoneSettings
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import com.eyecontrol.data.settings.GazeZone
import com.eyecontrol.data.settings.SettingsStorage
import com.eyecontrol.data.settings.ZoneActivationResult
import com.eyecontrol.data.settings.ZoneActivationTracker
import com.eyecontrol.domain.usecase.DwellController

/**
 * Owns the CameraX pipeline so tracking is independent from MainActivity.
 */
class TrackingForegroundService : LifecycleService() {
    companion object {
        private const val CHANNEL_ID = "newvision_tracking"
        private const val NOTIFICATION_ID = 1002

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var cameraController: CameraController? = null
    private lateinit var settingsStorage: SettingsStorage
    private lateinit var zoneDetector: GazeZoneDetector
    private lateinit var zoneTracker: ZoneActivationTracker
    private lateinit var dwellController: DwellController
    private lateinit var hapticFeedback: HapticFeedback
    private lateinit var preferencesListener: android.content.SharedPreferences.OnSharedPreferenceChangeListener
    private lateinit var currentSettings: GazeZoneSettings
    private var calibrationMode: Boolean = false

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        TrackingRuntime.initialize(this)
        createChannel()
        startAsForeground()
        settingsStorage = SettingsStorage(getSharedPreferences("newvision", MODE_PRIVATE))
        currentSettings = settingsStorage.load()
        zoneDetector = GazeZoneDetector(
            resources.displayMetrics.widthPixels,
            resources.displayMetrics.heightPixels,
        ) { currentSettings }
        zoneTracker = ZoneActivationTracker(currentSettings.activationMs, currentSettings.cooldownMs)
        hapticFeedback = HapticFeedback(this)
        dwellController = DwellController(
            durationMs = if (currentSettings.fastClickEnabled) currentSettings.fastClickMs else NativeConstants.DWELL_DURATION_MS,
            radiusPx = NativeConstants.DWELL_RADIUS_PX,
            onDwell = ::performDwellTap,
        )
        preferencesListener = android.content.SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
            currentSettings = settingsStorage.load()
            zoneTracker.configure(currentSettings.activationMs, currentSettings.cooldownMs)
            dwellController.configure(
                if (currentSettings.fastClickEnabled) currentSettings.fastClickMs else NativeConstants.DWELL_DURATION_MS,
                NativeConstants.DWELL_RADIUS_PX,
            )
        }
        settingsStorage.registerOnSharedPreferenceChangeListener(preferencesListener)
        cameraController = CameraController(this, this, TrackingRuntime.repository)
        cameraController?.start()
        calibrationMode = getSharedPreferences("newvision", MODE_PRIVATE)
            .getBoolean("calibration_mode", false)
        if (!calibrationMode) {
            startGazeControlLoop()
        }
        if (!calibrationMode && android.provider.Settings.canDrawOverlays(this)) {
            // Keep the launcher control available even when the user leaves the app.
            // The cursor and the control button are separate overlays.
            runCatching {
                androidx.core.content.ContextCompat.startForegroundService(
                    this,
                    Intent(this, FloatingButtonService::class.java),
                )
            }.onFailure {
                com.eyecontrol.core.logging.AppLogger.e("Unable to start floating control", it)
            }
            runCatching {
                startService(Intent(this, OverlayCursorService::class.java))
            }.onFailure {
                com.eyecontrol.core.logging.AppLogger.e("Unable to start gaze cursor overlay", it)
            }
        }
    }

    private fun startAsForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "NewVision Tracking",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "تشغيل تتبع العين في الخلفية"
                },
            )
        }
    }

    private fun buildNotification(): Notification {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pending = android.app.PendingIntent.getActivity(
            this,
            2,
            intent,
            android.app.PendingIntent.FLAG_IMMUTABLE or
                android.app.PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_eye)
            .setContentTitle("NewVision نشط")
            .setContentText("تتبع العين يعمل في الخلفية")
            .setContentIntent(pending)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun startGazeControlLoop() {
        lifecycleScope.launch {
            TrackingRuntime.repository.latestScreenPoint().collectLatest { point ->
                if (point == null || point.isBlinking) return@collectLatest
                OverlayCursorService.update(point)
                val zone = zoneDetector.detect(point)
                if (zone == null) {
                    zoneTracker.reset()
                    dwellController.update(point)
                } else {
                    dwellController.reset()
                    if (zoneTracker.update(zone) is ZoneActivationResult.Activated) {
                        performZoneAction(zone)
                    }
                }
            }
        }
    }

    private fun performZoneAction(zone: GazeZone) {
        val service = TouchAccessibilityService.getInstance()
        val success = when (zone) {
            GazeZone.TOP -> service?.scrollUp() ?: false
            GazeZone.BOTTOM -> service?.scrollDown() ?: false
            GazeZone.LEFT -> service?.scrollLeft() ?: false
            GazeZone.RIGHT -> service?.scrollRight() ?: false
        }
        if (success) hapticFeedback.click()
        com.eyecontrol.core.logging.AppLogger.i(
            "Background gaze zone " + zone.name + ": " +
                if (success) "activated" else "accessibility unavailable",
        )
    }

    private fun performDwellTap(x: Float, y: Float) {
        if (TouchAccessibilityService.performTap(x, y)) hapticFeedback.click()
    }

    override fun onDestroy() {
        settingsStorage.unregisterOnSharedPreferenceChangeListener(preferencesListener)
        cameraController?.close()
        cameraController = null
        TrackingRuntime.reset()
        stopService(Intent(this, OverlayCursorService::class.java))
        isRunning = false
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // A calibration session is user-scoped and must not silently restart after
        // the calibration screen/process has gone away.
        return if (calibrationMode) Service.START_NOT_STICKY else Service.START_STICKY
    }

    override fun onBind(intent: Intent): IBinder? = super.onBind(intent)
}
