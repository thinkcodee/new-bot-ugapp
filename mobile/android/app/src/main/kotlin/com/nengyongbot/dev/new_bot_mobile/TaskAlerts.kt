package com.nengyongbot.dev.new_bot_mobile

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val CHANNEL = "task-updates"
private const val OPEN = "com.nengyongbot.dev.new_bot_mobile.OPEN_TASK"
private const val PERMISSION = 8271
private const val REMINDER = 873
private const val FLAGS = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

private fun Context.allowed(): Boolean {
    if (Build.VERSION.SDK_INT >= 33 &&
        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
    ) return false
    val manager = getSystemService(NotificationManager::class.java)
    return manager.areNotificationsEnabled() &&
        manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
}

class TaskReminder : BroadcastReceiver() {
    override fun onReceive(context: Context, source: Intent) {
        if (!context.allowed()) return
        val token = source.getStringExtra("token") ?: return
        val channel = source.getStringExtra("channel") ?: return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, channel, NotificationManager.IMPORTANCE_DEFAULT))
        val open = Intent(context, MainActivity::class.java).setAction(OPEN)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("token", token)
        val notification = Notification.Builder(context, CHANNEL)
            .setContentTitle(source.getStringExtra("title"))
            .setContentText(source.getStringExtra("body"))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setSmallIcon(R.drawable.ic_status)
            .setContentIntent(PendingIntent.getActivity(context, token.hashCode(), open, FLAGS))
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(if (source.action == "schedule") REMINDER else token.hashCode(), notification)
        } catch (_: SecurityException) {
            // Permission was revoked between checking and posting.
        }
    }
}

class TaskAlerts(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "newbot/alerts")
    private var pending: MethodChannel.Result? = null
    private val alarms = activity.getSystemService(AlarmManager::class.java)

    private fun alarm(intent: Intent) =
        PendingIntent.getBroadcast(activity, REMINDER, intent.setAction("schedule"), FLAGS)

    fun opened(intent: Intent) {
        if (intent.action == OPEN) channel.invokeMethod("available", null)
    }

    fun permissionResult(id: Int): Boolean {
        if (id != PERMISSION) return false
        pending?.success(activity.allowed())
        pending = null
        return true
    }

    fun close() {
        pending?.success(false)
        pending = null
        channel.setMethodCallHandler(null)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val source = Intent(activity, TaskReminder::class.java)
            when (call.method) {
                "take" -> {
                    val intent = activity.intent
                    val token = if (intent.action == OPEN) intent.getStringExtra("token") else null
                    if (token != null) intent.removeExtra("token")
                    result.success(token)
                }
                "allowed" -> result.success(activity.allowed())
                "request" -> {
                    if (Build.VERSION.SDK_INT >= 33 && !activity.allowed() && pending == null) {
                        pending = result
                        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PERMISSION)
                    } else {
                        result.success(activity.allowed())
                    }
                }
                "clear", "cancel" -> {
                    alarms.cancel(alarm(source))
                    val manager = activity.getSystemService(NotificationManager::class.java)
                    if (call.method == "clear") manager.cancelAll() else manager.cancel(REMINDER)
                    result.success(null)
                }
                "show", "schedule" -> {
                    for (key in listOf("title", "body", "token", "channel")) {
                        source.putExtra(key, call.argument<String>(key))
                    }
                    if (activity.allowed()) {
                        if (call.method == "show") {
                            TaskReminder().onReceive(activity, source)
                        } else {
                            alarms.set(AlarmManager.ELAPSED_REALTIME, SystemClock.elapsedRealtime() + 300_000, alarm(source))
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
