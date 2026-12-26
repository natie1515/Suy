package app.nekora.nekora_mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelId = "nekora_messages"
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.nekora.mobile/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "permission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 901)
                        }
                        result.success(true)
                    }
                    "show" -> {
                        val allowed = Build.VERSION.SDK_INT < 33 ||
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                        if (!allowed) { result.success(false); return@setMethodCallHandler }
                        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
                        if (Build.VERSION.SDK_INT >= 26) {
                            manager.createNotificationChannel(NotificationChannel(channelId, "Mensajes de Nekora", NotificationManager.IMPORTANCE_DEFAULT))
                        }
                        val intent = Intent(this, MainActivity::class.java).apply {
                            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                        }
                        val pending = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId) else Notification.Builder(this)
                        val count = call.argument<Int>("count") ?: 1
                        builder.setSmallIcon(android.R.drawable.ic_dialog_email)
                            .setContentTitle("Nekora Social")
                            .setContentText(if (count == 1) "Tienes un mensaje nuevo." else "Tienes mensajes nuevos.")
                            .setNumber(count).setAutoCancel(true).setContentIntent(pending)
                        manager.notify(901, builder.build())
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
