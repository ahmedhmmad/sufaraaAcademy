package com.sufaraaalquran.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.MethodChannel

class AcademyMessagingService : FirebaseMessagingService() {
    companion object {
        var channel: MethodChannel? = null
        private const val CHANNEL_ID = "academy_notifications"
    }

    override fun onNewToken(token: String) {
        Handler(Looper.getMainLooper()).post { channel?.invokeMethod("tokenChanged", null) }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val id = message.data["notification_id"] ?: return
        val device = message.data["device_id"] ?: return
        Handler(Looper.getMainLooper()).post {
            val prefs = getSharedPreferences("academy_push", MODE_PRIVATE)
            if (prefs.getString("device", null) != device) return@post
            if (prefs.getLong("read:$id", 0L) > System.currentTimeMillis()) return@post
            channel?.invokeMethod("received", null)
            val manager = (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
            if (!manager.areNotificationsEnabled()) return@post
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL_ID, "إشعارات الأكاديمية", NotificationManager.IMPORTANCE_HIGH
            ))
            val open = Intent(this, MainActivity::class.java).apply {
                action = MainActivity.OPEN
                addCategory("notification.$id")
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("device", device)
                putExtra("notification", id)
            }
            val pending = PendingIntent.getActivity(this, id.hashCode(), open,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val notification = Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_notification)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setContentTitle(message.data["title"]?.takeIf { it.isNotBlank() } ?: "أكاديمية سفراء القرآن")
                .setContentText(if (message.data["conversation"] == "1") "رسالة جديدة، اضغط لفتح المحادثة" else "لديك إشعار جديد، اضغط لعرضه")
                .setContentIntent(pending)
                .setOnlyAlertOnce(true)
                .setAutoCancel(true)
                .build()
            manager.notify(id, 1, notification)
        }
    }
}
