package `in`.queueeasy.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createTableReadyChannel()
    }

    /** Lets the app clear old "T2 is free" alerts once the Queue screen shows the tables as they are now. */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TABLE_ALERTS_METHODS).setMethodCallHandler { call, result ->
            if (call.method == "clearTableAlerts") {
                clearTableAlerts()
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun clearTableAlerts() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        for (alert in manager.activeNotifications) {
            if (alert.notification.channelId == TABLE_READY_CHANNEL) manager.cancel(alert.tag, alert.id)
        }
    }

    /** "T2 is free" pushes use this channel: they pop up, sound and vibrate even when the phone is locked. */
    private fun createTableReadyChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(TABLE_READY_CHANNEL, "Table ready", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "A table is free and a guest in line is waiting for it."
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 400, 200, 400)
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private companion object {
        const val TABLE_READY_CHANNEL = "table_ready"
        const val TABLE_ALERTS_METHODS = "queueeasy/table_alerts"
    }
}
