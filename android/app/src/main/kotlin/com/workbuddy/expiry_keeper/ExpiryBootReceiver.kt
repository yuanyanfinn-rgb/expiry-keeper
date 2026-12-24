package com.workbuddy.expiry_keeper

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 开机 / 应用更新后重排闹钟：
 * 系统重启会清空 AlarmManager 里所有闹钟，不重排的话「每日打烊清理」和「效期提醒」
 * 会一直失效到下次手动打开 App。收到 BOOT_COMPLETED / MY_PACKAGE_REPLACED 时补排。
 */
class ExpiryBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action != Intent.ACTION_BOOT_COMPLETED &&
            action != Intent.ACTION_MY_PACKAGE_REPLACED &&
            action != "android.intent.action.QUICKBOOT_POWERON"
        ) return

        // 每日打烊闹钟（保存过打烊时间才重排）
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
        // 各条记录的过期前提醒
        ExpiryAlarmScheduler.rescheduleSaved(context)
    }
}
