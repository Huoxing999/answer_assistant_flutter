package com.example.answer_assistant

import android.app.Activity
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val TAG = "MainActivity"
        private const val METHOD_CHANNEL = "com.example.answer_assistant/capture"
        private const val EVENT_CHANNEL = "com.example.answer_assistant/capture_stream"
        private const val SPREADSHEET_CHANNEL = "com.example.answer_assistant/spreadsheet"
        private const val LOG_CHANNEL = "com.example.answer_assistant/log"
        private const val REQUEST_MEDIA_PROJECTION = 1001
        private const val REQUEST_OVERLAY_PERMISSION = 1002
    }

    private var methodResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        DebugLogger.init(this)
        DebugLogger.i(TAG, "=== App 启动 ===")

        // Log EventChannel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, LOG_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    DebugLogger.eventSink = events
                    DebugLogger.i(TAG, "调试日志通道已连接")
                }
                override fun onCancel(arguments: Any?) {
                    DebugLogger.eventSink = null
                }
            })

        // MethodChannel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "getCrashLog" -> {
                        result.success(DebugLogger.getCrashLog())
                    }
                    "getLastLog" -> {
                        result.success(DebugLogger.getLastLog())
                    }
                    "clearCrashLog" -> {
                        DebugLogger.clearCrashLog()
                        result.success(true)
                    }
                    "checkOverlayPermission" -> {
                            val has = Settings.canDrawOverlays(this)
                            DebugLogger.i(TAG, "检查悬浮窗权限: $has")
                            result.success(has)
                        }
                        "requestOverlayPermission" -> {
                            DebugLogger.i(TAG, "请求悬浮窗权限")
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            )
                            startActivityForResult(intent, REQUEST_OVERLAY_PERMISSION)
                            result.success(null)
                        }
                        "startCapture" -> {
                            DebugLogger.i(TAG, "收到 startCapture 请求")
                            methodResult = result
                            requestMediaProjection()
                        }
                        "stopCapture" -> {
                            DebugLogger.i(TAG, "收到 stopCapture 请求")
                            stopCaptureService()
                            result.success(true)
                        }
                        "updateResultOverlay" -> {
                            val recognizedText = call.argument<String>("recognizedText")
                            val answers = call.argument<List<String>>("answers") ?: emptyList()
                            val status = call.argument<String>("status")
                            CaptureService.instance?.updateResultOverlay(recognizedText, answers, status)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    DebugLogger.e(TAG, "MethodChannel 异常: ${call.method}", e)
                    result.error("NATIVE_ERROR", e.message, e.stackTraceToString())
                }
            }

        // EventChannel
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    CaptureService.eventSink = events
                    DebugLogger.i(TAG, "捕获流通道已连接")
                }
                override fun onCancel(arguments: Any?) {
                    CaptureService.eventSink = null
                    DebugLogger.i(TAG, "捕获流通道已断开")
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SPREADSHEET_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readXls" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "path is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(SpreadsheetReader.readXls(path))
                        } catch (e: Exception) {
                            DebugLogger.e(TAG, "readXls 失败: $path", e)
                            result.error("READ_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestMediaProjection() {
        try {
            DebugLogger.i(TAG, "请求 MediaProjection 权限")
            val projectionManager = getSystemService(MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
            if (projectionManager == null) {
                DebugLogger.e(TAG, "MediaProjectionManager 为 null")
                methodResult?.error("NO_PROJECTION_MANAGER", "无法获取 MediaProjectionManager", null)
                methodResult = null
                return
            }
            @Suppress("DEPRECATION")
            startActivityForResult(projectionManager.createScreenCaptureIntent(), REQUEST_MEDIA_PROJECTION)
        } catch (e: Exception) {
            DebugLogger.e(TAG, "requestMediaProjection 失败", e)
            methodResult?.error("PROJECTION_REQUEST_FAILED", e.message, e.stackTraceToString())
            methodResult = null
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        DebugLogger.i(TAG, "onActivityResult: requestCode=$requestCode, resultCode=$resultCode, data=${data != null}")

        when (requestCode) {
            REQUEST_MEDIA_PROJECTION -> {
                if (resultCode == Activity.RESULT_OK && data != null) {
                    DebugLogger.i(TAG, "MediaProjection 权限已授予，启动服务")
                    CaptureService.pendingResultCode = resultCode
                    CaptureService.pendingResultData = data

                    try {
                        val serviceIntent = Intent(this, CaptureService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            startForegroundService(serviceIntent)
                        } else {
                            startService(serviceIntent)
                        }
                        methodResult?.success(true)
                    } catch (e: Exception) {
                        DebugLogger.e(TAG, "启动 CaptureService 失败", e)
                        methodResult?.error("SERVICE_START_FAILED", e.message, e.stackTraceToString())
                    }
                } else {
                    DebugLogger.w(TAG, "MediaProjection 权限被拒绝: resultCode=$resultCode")
                    methodResult?.success(false)
                }
                methodResult = null
            }
            REQUEST_OVERLAY_PERMISSION -> {
                val has = Settings.canDrawOverlays(this)
                DebugLogger.i(TAG, "悬浮窗权限设置返回: $has")
            }
        }
    }

    private fun stopCaptureService() {
        try {
            DebugLogger.i(TAG, "停止 CaptureService")
            val serviceIntent = Intent(this, CaptureService::class.java)
            stopService(serviceIntent)
        } catch (e: Exception) {
            DebugLogger.e(TAG, "停止服务失败", e)
        }
    }
}
