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

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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
