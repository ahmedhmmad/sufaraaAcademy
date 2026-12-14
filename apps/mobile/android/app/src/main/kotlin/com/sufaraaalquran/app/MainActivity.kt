package com.sufaraaalquran.app

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.FirebaseApp
import com.google.firebase.crashlytics.FirebaseCrashlytics
import com.google.firebase.perf.FirebasePerformance
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var callback: android.net.ConnectivityManager.NetworkCallback? = null
    private val prefs get() = getSharedPreferences("academy_push", MODE_PRIVATE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "academy/push")
        AcademyMessagingService.channel = channel
        if (Build.VERSION.SDK_INT >= 24) {
            val cm = getSystemService(android.net.ConnectivityManager::class.java)
            val listener = object : android.net.ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: android.net.Network) {
                    runOnUiThread {
                        if (AcademyMessagingService.channel === channel) channel.invokeMethod("online", null)
                    }
                }
            }
            runCatching { cm.registerDefaultNetworkCallback(listener); callback = listener }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "diagnostics" -> {
                    if (FirebaseApp.getApps(this).isEmpty()) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    val settings = getSharedPreferences("device_diagnostics", MODE_PRIVATE)
                    runCatching {
                        (call.arguments as? Boolean)?.let { enabled ->
                            val crashes = FirebaseCrashlytics.getInstance()
                            crashes.setCrashlyticsCollectionEnabled(enabled)
                            FirebasePerformance.getInstance().setPerformanceCollectionEnabled(enabled)
                            if (!enabled) crashes.deleteUnsentReports()
                            settings.edit().putBoolean("enabled", enabled).apply()
                        }
                        settings.getBoolean("enabled", false)
                    }.onSuccess { result.success(it) }
                        .onFailure { result.error("unavailable", null, null) }
                }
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
                "dismissConversation" -> {
                    val ids = (call.arguments as? List<*>)?.filterIsInstance<String>().orEmpty()
                    val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                    // Suppress alerts already in transit for the FCM TTL, without hiding later messages.
                    val now = System.currentTimeMillis()
                    val edit = prefs.edit()
                    prefs.all.forEach { (key, value) ->
                        if (key.startsWith("read:") && value is Long && value <= now) edit.remove(key)
                    }
                    ids.forEach { id ->
                        manager.cancel(id, 1)
                        edit.putLong("read:$id", now + 3600000L)
                    }
                    edit.apply()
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
        val edit = prefs.edit().remove("device")
        prefs.all.keys.filter { it.startsWith("read:") }.forEach { edit.remove(it) }
        edit.apply()
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancelAll()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == OPEN) AcademyMessagingService.channel?.invokeMethod("opened", null)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        callback?.let { listener -> runCatching {
            getSystemService(android.net.ConnectivityManager::class.java).unregisterNetworkCallback(listener)
        } }
        callback = null
        AcademyMessagingService.channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        const val OPEN = "com.sufaraaalquran.app.OPEN_NOTIFICATION"
    }
}
