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
 * 边界 = 下一次营业开始（明天 openH:openM；若当前在凌晨营业前则今天 openH:openM）。
 * 把「在库（active）且 expireAt ≤ 边界」的记录**归档**：status 改为 'cleared'（打烊清理），
 * 不物理删除 —— 首页/台帐不再显示，但保留在 Flutter 数据里供「历史物料」按日期查询。
 *
 * 例：07:00 营业、21:00 打烊（21:00 触发时边界 = 明天 07:00）：
 *   今天 23:00 到期的珍珠 / 明晨 06:00 到期的物料 / 今天已过期的 → cleared；
 *   解冻生椰乳效期 3 天（≥ 明天 07:00）→ 保留 active。
 *
 * 直接改 Flutter 的 SharedPreferences（FlutterSharedPreferences / flutter.expiry.v1）；
 * Dart 侧在下次启动或回到前台时以磁盘为准同步（Store.reloadFromDiskIfChanged）。
 */
class ExpiryCloseReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val cleared = cleanAtClose(context)
        if (cleared > 0) notifyCleaned(context, cleared)
        // 排出下一天同一时间（打烊时间读 scheduler 保存的值）
        val h = ExpiryCloseScheduler.savedCloseHour(context)
        if (h >= 0) {
            ExpiryCloseScheduler.schedule(
                context,
                h,
                ExpiryCloseScheduler.savedCloseMinute(context),
                ExpiryCloseScheduler.savedOpenHour(context),
                ExpiryCloseScheduler.savedOpenMinute(context)
            )
        }
    }

    companion object {
        private const val SP_FILE = "FlutterSharedPreferences"
        private const val STORE_KEY = "flutter.expiry.v1"
        private const val CHANNEL_ID = "expiry_alert"
        private const val NOTIFY_ID = 2001

        /** 归档打烊时应清理的物料（status → 'cleared'），返回条数（0 = 没有可清的 / 读取失败） */
        fun cleanAtClose(context: Context): Int {
            try {
                val sp = context.getSharedPreferences(SP_FILE, Context.MODE_PRIVATE)
                val raw = sp.getString(STORE_KEY, null) ?: return 0
                val root = JSONObject(raw)
                val records = root.optJSONArray("records") ?: return 0

                val now = System.currentTimeMillis()
                val openH = ExpiryCloseScheduler.savedOpenHour(context)
                val openM = ExpiryCloseScheduler.savedOpenMinute(context)
                val closeH = ExpiryCloseScheduler.savedCloseHour(context).let { if (it < 0) 21 else it }
                val closeM = ExpiryCloseScheduler.savedCloseMinute(context)

                val cal = Calendar.getInstance()
                cal.timeInMillis = now
                val today = cal.clone() as Calendar

                fun at(h: Int, m: Int): Long {
                    val c = today.clone() as Calendar
                    c.set(Calendar.HOUR_OF_DAY, h)
                    c.set(Calendar.MINUTE, m)
                    c.set(Calendar.SECOND, 0)
                    c.set(Calendar.MILLISECOND, 0)
                    return c.timeInMillis
                }

                val openToday = at(openH, openM)
                val closeToday = at(closeH, closeM)
                val boundary: Long = when {
                    now < openToday -> openToday // 营业前（凌晨）→ 今天开门
                    now >= closeToday -> {
                        // 打烊后 → 明天营业开始
                        val c = today.clone() as Calendar
                        c.timeInMillis = openToday
                        c.add(Calendar.DAY_OF_YEAR, 1)
                        c.timeInMillis
                    }
                    else -> now // 营业时间内（延迟触发）：只清已过期
                }

                var cleared = 0
                // 录入时间上限：只清「这次打烊前已经录入」的记录，避免打烊后补录的被误清
                val cutoff = when {
                    now < openToday -> closeToday - 24L * 3600L * 1000L // 凌晨补跑昨天的打烊
                    now >= closeToday -> closeToday
                    else -> now
                }
                for (i in 0 until records.length()) {
                    val o = records.getJSONObject(i)
                    val status = o.optString("status", "active")
                    val exp = o.optLong("expireAt", 0L)
                    val scanned = o.optLong("scannedAt", 0L)
                    if (status == "active" && exp > 0L && exp <= boundary &&
                        (scanned <= 0L || scanned <= cutoff)
                    ) {
                        o.put("status", "cleared") // 归档标记（历史物料仍可查）
                        cleared++
                    }
                }
                if (cleared > 0) {
                    root.put("records", JSONArray(records.toString()))
                    // commit 同步写入：确保随后 Dart 读盘能立即看到
                    sp.edit().putString(STORE_KEY, root.toString()).commit()
                }
                return cleared
            } catch (e: Exception) {
                return 0
            }
        }

        private fun notifyCleaned(context: Context, cleared: Int) {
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
                .setContentText("已清理 $cleared 条过期物料（到下次营业前到期，可在「历史物料」查看）")
                .setAutoCancel(true)
                .apply { if (pi != null) setContentIntent(pi) }
                .build()
            try {
                nm.notify(NOTIFY_ID, n)
            } catch (_: SecurityException) { }
        }
    }
}
