package com.workbuddy.expiry_keeper

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private var pending: MethodChannel.Result? = null
    private val reqScan = 2001
    private val reqCam = 1001

    // 点击过期通知进入：携带 record id，Dart 准备好后弹该物料的处理界面
    private var launchChannel: MethodChannel? = null
    private var pendingRecordId: String? = null
    private var dartReady = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 冷启动：从通知点进来的记录 id（取出后立即清除，避免重建时重复弹窗）
        pendingRecordId = consumeOpenRecord(intent)
        // 首次进入申请相机权限（避免点扫码才失败）+ Android 13+ 通知权限（过期提醒）
        val want = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= 23 &&
            checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED
        ) {
            want.add(Manifest.permission.CAMERA)
        }
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED
        ) {
            want.add("android.permission.POST_NOTIFICATIONS")
        }
        if (want.isNotEmpty()) {
            requestPermissions(want.toTypedArray(), reqCam)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val id = consumeOpenRecord(intent) ?: return
        val ch = launchChannel
        if (dartReady && ch != null) {
            // 热启动：App 正在运行（可能停在别的页面）→ Dart 直接弹处理界面
            ch.invokeMethod("openRecord", id)
        } else {
            pendingRecordId = id
        }
    }

    /** 取出 open_record_id 并从 intent 清除（同一个 intent 被重建时不会再触发一次） */
    private fun consumeOpenRecord(i: Intent?): String? {
        if (i == null) return null
        val id = i.getStringExtra("open_record_id")
        if (id.isNullOrEmpty()) return null
        i.removeExtra("open_record_id")
        return id
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expiry/scan")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scan" -> {
                        pending = result
                        try {
                            val cfg = call.argument<String>("config") ?: "{}"
                            val i = Intent(this, ScanActivity::class.java)
                            i.putExtra("CONFIG", cfg)
                            startActivityForResult(i, reqScan)
                        } catch (e: Exception) {
                            pending = null
                            result.error("LAUNCH_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // 过期前 2 分钟提醒：Flutter 每次数据变化后把「待提醒记录」发过来重排闹钟
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expiry/notify")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        try {
                            val raw = call.argument<List<*>>("items") ?: emptyList<Any>()
                            val items = ArrayList<Map<String, Any>>()
                            for (it in raw) {
                                @Suppress("UNCHECKED_CAST")
                                if (it is Map<*, *>) items.add(it as Map<String, Any>)
                            }
                            ExpiryAlarmScheduler.reschedule(this, items)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SCHEDULE_FAILED", e.message, null)
                        }
                    }
                    "scheduleClose" -> {
                        // 每日打烊时间：原生 AlarmManager 每天到点删除今日过期物料（App 不在也能删）
                        try {
                            val h = call.argument<Int>("hour") ?: 21
                            val m = call.argument<Int>("minute") ?: 0
                            val oh = call.argument<Int>("openHour") ?: 7
                            val om = call.argument<Int>("openMinute") ?: 0
                            ExpiryCloseScheduler.schedule(this, h, m, oh, om)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SCHEDULE_CLOSE_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // 通知点击 → 处理界面：Dart 侧注册后先 takePendingRecord 取冷启动 id，之后由原生 invokeMethod 推送热启动
        val launch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expiry/launch")
        launchChannel = launch
        launch.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePendingRecord" -> {
                    dartReady = true
                    val id = pendingRecordId
                    pendingRecordId = null
                    result.success(id)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == reqScan) {
            val text = if (resultCode == RESULT_OK) data?.getStringExtra("SCAN_RESULT") else null
            pending?.success(text)
            pending = null
        }
    }
}
