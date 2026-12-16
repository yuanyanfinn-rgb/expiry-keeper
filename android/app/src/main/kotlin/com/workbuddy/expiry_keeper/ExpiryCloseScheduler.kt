package com.workbuddy.expiry_keeper

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar

/**
 * 每日打烊闹钟：每天在门店打烊时间（设置页「每日打烊时间」可配）触发 [ExpiryCloseReceiver]。
 * 同时保存「营业开始时间」（设置页「每日营业开始时间」），供 receiver 计算清理边界：
 * 打烊清理 = 把「到下次营业开始前已到期」的在库物料归档为 cleared。
 */
object ExpiryCloseScheduler {
    private const val PREFS = "expiry_alarms"
    private const val KEY_H = "close_h"
    private const val KEY_M = "close_m"
    private const val KEY_OPEN_H = "open_h"
    private const val KEY_OPEN_M = "open_m"
    private const val REQ = 0x434C4F53 // 'CLOS'：与过期提醒的 requestCode 区分

    fun schedule(ctx: Context, hour: Int, minute: Int, openHour: Int = 7, openMinute: Int = 0) {
        val h = if (hour in 0..23) hour else 21
        val m = if (minute in 0..59) minute else 0
        val oh = if (openHour in 0..23) openHour else 7
        val om = if (openMinute in 0..59) openMinute else 0
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putInt(KEY_H, h).putInt(KEY_M, m)
            .putInt(KEY_OPEN_H, oh).putInt(KEY_OPEN_M, om)
            .apply()

        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val trigger = nextTrigger(h, m)
        val pi = pendingIntent(ctx)
        try {
            val exactOk = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            if (exactOk) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, trigger, pi)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, trigger, pi)
            }
        } catch (e: SecurityException) {
            try {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, trigger, pi)
            } catch (_: Exception) { }
        }
    }

    /** 上次保存的打烊小时；没设置过返回 -1 */
    fun savedCloseHour(ctx: Context): Int =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY_H, -1)

    fun savedCloseMinute(ctx: Context): Int =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY_M, 0)

    /** 上次保存的营业开始小时（默认 7）；分钟默认 0 */
    fun savedOpenHour(ctx: Context): Int =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY_OPEN_H, 7)

    fun savedOpenMinute(ctx: Context): Int =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY_OPEN_M, 0)

    /** 下一次触发的毫秒时间戳：今天该时刻还没到就是今天，否则明天 */
    fun nextTrigger(hour: Int, minute: Int): Long {
        val cal = Calendar.getInstance()
        cal.set(Calendar.HOUR_OF_DAY, hour)
        cal.set(Calendar.MINUTE, minute)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        if (cal.timeInMillis <= System.currentTimeMillis()) {
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        return cal.timeInMillis
    }

    private fun pendingIntent(ctx: Context): PendingIntent {
        val i = Intent(ctx, ExpiryCloseReceiver::class.java).apply {
            action = "com.workbuddy.expiry_keeper.DAILY_CLOSE"
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(ctx, REQ, i, flags)
    }
}
