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

        // 点击通知 → 打开 App 并直接弹出该记录的处理界面：
        // 把记录 id 带进 MainActivity（singleTop + CLEAR_TOP：已有实例走 onNewIntent）
        val open = Intent(context, MainActivity::class.java).apply {
            action = "com.workbuddy.expiry_keeper.OPEN_RECORD"
            putExtra("open_record_id", id)
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentPi: PendingIntent = PendingIntent.getActivity(
            context,
            2000 + id.hashCode(), // 与闹钟 PendingIntent 的 requestCode 区分
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        )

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
            .setContentIntent(contentPi)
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
