package com.workbuddy.expiry_keeper

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/** 到点（过期前 2 分钟）发系统通知（高优先级 → 横幅/弹窗样式） */
class ExpiryAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("id") ?: ""
        val title = intent.getStringExtra("title") ?: "物料"
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(
                CHANNEL_ID,
                "效期提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "物料过期前 2 分钟提醒"
                enableVibration(true)
            }
            nm.createNotificationChannel(ch)
        }

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val contentPi: PendingIntent? = if (launch != null) {
            PendingIntent.getActivity(
                context,
                0,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or
                        (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            )
        } else null

        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val n = builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("效期提醒")
            .setContentText("「$title」将在 2 分钟后过期，请及时处理")
            .setPriority(Notification.PRIORITY_HIGH)
            .setDefaults(Notification.DEFAULT_ALL)
            .setAutoCancel(true)
            .apply { if (contentPi != null) setContentIntent(contentPi) }
            .build()

        val notifyId = if (id.isEmpty()) 1001 else id.hashCode()
        try {
            nm.notify(notifyId, n)
        } catch (_: SecurityException) {
            // 用户拒绝了通知权限：静默失败
        }
    }

    companion object {
        const val CHANNEL_ID = "expiry_alert"
    }
}
