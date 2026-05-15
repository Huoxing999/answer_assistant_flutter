package com.example.answer_assistant

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.EventChannel
import java.io.File
import java.text.SimpleDateFormat
import java.util.*

object DebugLogger {
    private const val TAG = "AnswerAssistant"
    private val mainHandler = Handler(Looper.getMainLooper())
    private val dateFormat = SimpleDateFormat("HH:mm:ss.SSS", Locale.getDefault())

    var eventSink: EventChannel.EventSink? = null
    private var logFile: File? = null
    private var crashFile: File? = null

    fun init(context: Context) {
        try {
            logFile = File(context.cacheDir, "debug_log.txt")
            crashFile = File(context.cacheDir, "crash_log.txt")
            // 把上次的实时日志追加到崩溃日志（保留历史）
            val oldLog = try { logFile?.readText() ?: "" } catch (_: Exception) { "" }
            if (oldLog.isNotBlank()) {
                crashFile?.appendText("\n===== 上次会话日志 =====\n$oldLog\n")
            }
            // 清空实时日志
            logFile?.writeText("")
            i(TAG, "日志系统初始化完成")
        } catch (e: Exception) {
            Log.e(TAG, "初始化日志文件失败", e)
        }
    }

    fun clearCrashLog() {
        try {
            crashFile?.writeText("")
        } catch (_: Exception) {}
    }

    fun d(tag: String, msg: String) {
        Log.d(TAG, "[$tag] $msg")
        writeToFile("D", tag, msg)
        send("D", tag, msg)
    }

    fun i(tag: String, msg: String) {
        Log.i(TAG, "[$tag] $msg")
        writeToFile("I", tag, msg)
        send("I", tag, msg)
    }

    fun w(tag: String, msg: String) {
        Log.w(TAG, "[$tag] $msg")
        writeToFile("W", tag, msg)
        send("W", tag, msg)
    }

    fun e(tag: String, msg: String, throwable: Throwable? = null) {
        val fullMsg = if (throwable != null) {
            "$msg\n${throwable.javaClass.simpleName}: ${throwable.message}\n${throwable.stackTraceToString().lines().take(10).joinToString("\n")}"
        } else {
            msg
        }
        Log.e(TAG, "[$tag] $fullMsg")
        writeToFile("E", tag, fullMsg)
        send("E", tag, fullMsg)
    }

    private fun writeToFile(level: String, tag: String, msg: String) {
        try {
            val time = dateFormat.format(Date())
            val line = "[$time][$level][$tag] $msg\n"
            logFile?.appendText(line)
            // 所有日志都写入崩溃日志文件，这样崩溃后能看到完整历史
            crashFile?.appendText(line)
        } catch (_: Exception) {}
    }

    private fun send(level: String, tag: String, msg: String) {
        val sink = eventSink ?: return
        mainHandler.post {
            try {
                sink.success("$level|$tag|$msg")
            } catch (_: Exception) {}
        }
    }

    fun getCrashLog(): String {
        return try {
            crashFile?.readText() ?: ""
        } catch (_: Exception) {
            ""
        }
    }

    fun getLastLog(): String {
        return try {
            logFile?.readText() ?: ""
        } catch (_: Exception) {
            ""
        }
    }
}
