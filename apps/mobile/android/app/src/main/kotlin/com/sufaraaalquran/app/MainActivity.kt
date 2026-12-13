package com.sufaraaalquran.app

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val prefs get() = getSharedPreferences("academy_push", MODE_PRIVATE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "academy/push")
        AcademyMessagingService.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "connect" -> {
                    val device = call.arguments as String
                    if (prefs.getString("device", null) != device) clearDevice()
                    prefs.edit().putString("device", device).apply()
                    if (FirebaseApp.getApps(this).isEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                        !prefs.getBoolean("permissionAsked", false)) {
                        prefs.edit().putBoolean("permissionAsked", true).apply()
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 812)
                    }
                    FirebaseMessaging.getInstance().token.addOnCompleteListener {
                        result.success(if (it.isSuccessful) it.result else null)
                    }
                }
                "opened" -> {
                    val id = if (intent.action == OPEN && intent.getStringExtra("device") == call.arguments)
                        intent.getStringExtra("notification") else null
                    intent.removeExtra("notification")
                    result.success(id)
                }
                "clear" -> {
                    clearDevice()
                    result.success(null)
                }
                "dismiss" -> {
                    val manager = (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
                    val id = call.arguments as? String
                    if (id == null) manager.cancelAll() else manager.cancel(id, 1)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun clearDevice() {
        prefs.edit().remove("device").apply()
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancelAll()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == OPEN) AcademyMessagingService.channel?.invokeMethod("opened", null)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        AcademyMessagingService.channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        const val OPEN = "com.sufaraaalquran.app.OPEN_NOTIFICATION"
    }
}
