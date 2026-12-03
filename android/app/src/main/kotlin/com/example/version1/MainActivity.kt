package com.example.version1

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannels()
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java) ?: return

            // High-importance channel for floating heads-up & lock-screen notifications
            val socialChannel = NotificationChannel(
                "social_v2",
                "Activity & Call Requests",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Call requests, followers, likes, and important account updates"
                enableVibration(true)
                enableLights(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(socialChannel)
        }
    }
}
