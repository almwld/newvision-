package com.eyecontrol.service

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat

class FloatingButtonReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            FloatingButtonService.ACTION_TOGGLE -> {
                val preferences = context.getSharedPreferences("newvision", Context.MODE_PRIVATE)
                if (TrackingForegroundService.isRunning) {
                    preferences.edit()
                        .putBoolean("tracking_requested", false)
                        .putBoolean("calibration_mode", false)
                        .apply()
                    context.stopService(Intent(context, TrackingForegroundService::class.java))
                } else if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                    preferences.edit()
                        .putBoolean("tracking_requested", true)
                        .putBoolean("calibration_mode", false)
                        .apply()
                    runCatching {
                        ContextCompat.startForegroundService(
                            context,
                            Intent(context, TrackingForegroundService::class.java),
                        )
                    }.onFailure { error ->
                        android.util.Log.e("FloatingBtn", "Unable to restart camera tracking from overlay", error)
                    }
                }
            }
            FloatingButtonService.ACTION_EMERGENCY -> {
                context.getSharedPreferences("newvision", Context.MODE_PRIVATE)
                    .edit()
                    .putBoolean("tracking_requested", false)
                    .putBoolean("calibration_mode", false)
                    .apply()
                context.stopService(Intent(context, TrackingForegroundService::class.java))
                context.stopService(Intent(context, OverlayCursorService::class.java))
                context.stopService(Intent(context, FloatingButtonService::class.java))
            }
            FloatingButtonService.ACTION_TAP_CENTER -> {
                val service = TouchAccessibilityService.getInstance()
                val x = context.resources.displayMetrics.widthPixels * 0.5f
                val y = context.resources.displayMetrics.heightPixels * 0.5f
                service?.let { TouchAccessibilityService.performTap(x, y) }
            }
            FloatingButtonService.ACTION_SCROLL_UP -> {
                TouchAccessibilityService.getInstance()?.scrollUp()
            }
            FloatingButtonService.ACTION_SCROLL_DOWN -> {
                TouchAccessibilityService.getInstance()?.scrollDown()
            }
        }
    }
}
