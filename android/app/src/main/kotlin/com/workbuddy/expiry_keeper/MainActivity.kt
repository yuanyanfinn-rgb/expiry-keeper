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
        // 首次进入就申请相机权限，避免点扫码时才失败
        if (Build.VERSION.SDK_INT >= 23 &&
            checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), reqCam)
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
