package com.workbuddy.expiry_keeper

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/**
 * 每日打烊清理（App 不在前台也能执行）：
 * 删除「今日过期物料」= 在库（status=active）且**效期日期 ≤ 今天（本地日期）**的记录。
 * 按日期而不是按时刻比较 —— 例如 21:00 打烊，珍珠效期是当天 23:00，
 * 效期日期仍是今天 → 属于今日过期物料，一并删除。
 * 直接修改 Flutter 的 SharedPreferences（FlutterSharedPreferences / flutter.expiry.v1）；
 * Dart 侧在下次启动或回到前台时以磁盘为准同步（Store.reloadFromDiskIfChanged）。
 */
class ExpiryCloseReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val removed = cleanTodayExpired(context)
        if (removed > 0) notifyCleaned(context, removed)
        // 排出下一天同一时间（打烊时间读 scheduler 保存的值）
        val h = ExpiryCloseScheduler.savedHour(context)
        if (h >= 0) ExpiryCloseScheduler.schedule(context, h, ExpiryCloseScheduler.savedMinute(context))
    }

    companion object {
        private const val SP_FILE = "FlutterSharedPreferences"
        private const val STORE_KEY = "flutter.expiry.v1"
        private const val CHANNEL_ID = "expiry_alert"
        private const val NOTIFY_ID = 2001

        /** 删除今日过期物料，返回删除条数（0 = 没有可删的 / 读取失败） */
        fun cleanTodayExpired(context: Context): Int {
            try {
                val sp = context.getSharedPreferences(SP_FILE, Context.MODE_PRIVATE)
                val raw = sp.getString(STORE_KEY, null) ?: return 0
                val root = JSONObject(raw)
                val records = root.optJSONArray("records") ?: return 0

                val cal = Calendar.getInstance()
                cal.set(Calendar.HOUR_OF_DAY, 23)
                cal.set(Calendar.MINUTE, 59)
                cal.set(Calendar.SECOND, 59)
                cal.set(Calendar.MILLISECOND, 999)
                val todayEnd = cal.timeInMillis

                val out = JSONArray()
                var removed = 0
                for (i in 0 until records.length()) {
                    val o = records.getJSONObject(i)
                    val status = o.optString("status", "active")
                    val exp = o.optLong("expireAt", 0L)
                    if (status == "active" && exp > 0L && exp <= todayEnd) {
                        removed++
                        continue // 删除这条在库的今日过期物料
                    }
                    out.put(o)
                }
                if (removed > 0) {
                    root.put("records", out)
                    // commit 同步写入：确保随后 Dart 读盘能立即看到
                    sp.edit().putString(STORE_KEY, root.toString()).commit()
                }
                return removed
            } catch (e: Exception) {
                return 0
            }
        }

        private fun notifyCleaned(context: Context, removed: Int) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "效期提醒",
                    NotificationManager.IMPORTANCE_DEFAULT
                )
                ch.description = "物料过期提醒与打烊自动清理"
                nm.createNotificationChannel(ch)
            }
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val pi = if (launch != null) {
                PendingIntent.getActivity(
                    context,
                    2001,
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
                .setContentTitle("打烊自动清理")
                .setContentText("已删除 $removed 条今日过期物料（当天及更早到期的在库记录）")
                .setAutoCancel(true)
                .apply { if (pi != null) setContentIntent(pi) }
                .build()
            try {
                nm.notify(NOTIFY_ID, n)
            } catch (_: SecurityException) { }
        }
    }
}
