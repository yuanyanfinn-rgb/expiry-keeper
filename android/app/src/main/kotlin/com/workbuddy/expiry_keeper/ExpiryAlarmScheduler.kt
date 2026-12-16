package com.workbuddy.expiry_keeper

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * 效期提醒调度：为每条「在库且未过期」的记录安排一个「过期前 2 分钟」的闹钟。
 * Flutter 侧每次数据变化后调 schedule(items)（items: [{id,title,at(ms)}]），
 * 这里先取消旧的全部再重排（同一 id 的 PendingIntent 会被 UPDATE_CURRENT 覆盖）。
 */
object ExpiryAlarmScheduler {
    private const val PREFS = "expiry_alarms"
    private const val KEY_IDS = "ids"

    fun reschedule(ctx: Context, items: List<Map<String, Any>>) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val old = sp.getStringSet(KEY_IDS, emptySet()) ?: emptySet()
        for (id in old) cancelOne(ctx, am, id)

        val newIds = mutableSetOf<String>()
        for (m in items) {
            val id = m["id"]?.toString().orEmpty()
            if (id.isEmpty()) continue
            val at = (m["at"] as? Number)?.toLong() ?: continue
            val title = m["title"]?.toString() ?: ""
            scheduleOne(ctx, am, id, title, at)
            newIds.add(id)
        }
        sp.edit().putStringSet(KEY_IDS, newIds).apply()
    }

    /** 全部取消（测试/清空用） */
    fun cancelAll(ctx: Context) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val old = sp.getStringSet(KEY_IDS, emptySet()) ?: emptySet()
        for (id in old) cancelOne(ctx, am, id)
        sp.edit().remove(KEY_IDS).apply()
    }

    private fun pendingIntent(ctx: Context, id: String, title: String): PendingIntent {
        val i = Intent(ctx, ExpiryAlarmReceiver::class.java).apply {
            putExtra("id", id)
            putExtra("title", title)
            action = "com.workbuddy.expiry_keeper.EXPIRY_ALARM.$id"
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getBroadcast(ctx, id.hashCode(), i, flags)
    }

    private fun scheduleOne(ctx: Context, am: AlarmManager, id: String, title: String, at: Long) {
        val pi = pendingIntent(ctx, id, title)
        try {
            val exactOk = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            if (exactOk) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            }
        } catch (e: SecurityException) {
            try {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } catch (_: Exception) { }
        }
    }

    private fun cancelOne(ctx: Context, am: AlarmManager, id: String) {
        try {
            am.cancel(pendingIntent(ctx, id, ""))
        } catch (_: Exception) { }
    }
}
