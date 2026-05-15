package com.example.answer_assistant

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import android.util.DisplayMetrics
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.EventChannel
import java.io.File

class CaptureService : Service() {

    companion object {
        private const val TAG = "CaptureService"
        const val CHANNEL_ID = "capture_service_channel"
        const val NOTIFICATION_ID = 1001
        const val POLL_INTERVAL_MS = 1000L
        const val CHANGE_THRESHOLD = 2

        var pendingResultCode: Int = 0
        var pendingResultData: Intent? = null

        @Volatile
        var eventSink: EventChannel.EventSink? = null
        var instance: CaptureService? = null
    }

    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var overlayManager: OverlayManager? = null
    private var resultOverlayManager: ResultOverlayManager? = null
    private var handler: Handler? = null
    private var workerThread: HandlerThread? = null
    private var workerHandler: Handler? = null

    @Volatile
    private var isCapturing = false
    private var prevHash: Long? = null
    private var nullImageCount = 0
    private var totalPollCount = 0
    private var successCount = 0

    private var screenWidth = 1080
    private var screenHeight = 1920
    private var screenDensity = 1

    @Volatile
    private var initFailed = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        DebugLogger.i(TAG, "========== onCreate ==========")

        // 全局未捕获异常处理
        val defaultHandler = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            DebugLogger.e(TAG, "未捕获异常 [${thread.name}]", throwable)
            try {
                val f = File(cacheDir, "crash_log.txt")
                f.appendText("[FATAL][${thread.name}] ${throwable.message}\n${throwable.stackTraceToString()}\n")
            } catch (_: Exception) {}
            defaultHandler?.uncaughtException(thread, throwable)
        }

        try {
            createNotificationChannel()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                DebugLogger.i(TAG, "startForeground (mediaProjection)")
                startForeground(NOTIFICATION_ID, buildNotification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            } else {
                startForeground(NOTIFICATION_ID, buildNotification())
            }
            DebugLogger.i(TAG, "startForeground 成功")

            val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
            val metrics = DisplayMetrics()
            @Suppress("DEPRECATION")
            wm.defaultDisplay.getRealMetrics(metrics)
            screenWidth = metrics.widthPixels
            screenHeight = metrics.heightPixels
            screenDensity = metrics.densityDpi
            DebugLogger.i(TAG, "屏幕: ${screenWidth}x${screenHeight}")

            handler = Handler(Looper.getMainLooper())
            workerThread = HandlerThread("capture-worker").apply { start() }
            workerHandler = Handler(workerThread!!.looper)

            overlayManager = OverlayManager(this)
            overlayManager?.show()

            resultOverlayManager = ResultOverlayManager(this)

            overlayManager?.onLockToggled = { locked ->
                DebugLogger.i(TAG, "锁定: $locked")
                try {
                    if (locked) {
                        resultOverlayManager?.show()
                        resultOverlayManager?.update(null, emptyList(), "等待识别中...")
                        startCaptureLoop()
                    } else {
                        resultOverlayManager?.hide()
                        stopCaptureLoop()
                    }
                } catch (e: Exception) {
                    DebugLogger.e(TAG, "锁定回调异常", e)
                }
            }

            setupMediaProjection()
            DebugLogger.i(TAG, "onCreate 完成")

        } catch (e: Exception) {
            DebugLogger.e(TAG, "onCreate 失败", e)
            initFailed = true
            try { stopSelf() } catch (_: Exception) {}
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (initFailed) {
            stopSelf()
            return START_NOT_STICKY
        }
        setupMediaProjection()
        return START_NOT_STICKY
    }

    private fun setupMediaProjection() {
        val data = pendingResultData ?: return
        pendingResultData = null

        try {
            val pm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager ?: return
            mediaProjection = pm.getMediaProjection(pendingResultCode, data)
            if (mediaProjection == null) {
                DebugLogger.e(TAG, "getMediaProjection 返回 null")
                return
            }
            DebugLogger.i(TAG, "MediaProjection 已获取")

            mediaProjection?.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() {
                    DebugLogger.i(TAG, "MediaProjection onStop")
                    stopCaptureLoop()
                    releaseResources()
                }
            }, workerHandler)

            setupImageReader()
        } catch (e: Exception) {
            DebugLogger.e(TAG, "setupMediaProjection 失败", e)
        }
    }

    private fun setupImageReader() {
        try {
            // 使用较小的分辨率避免 native crash
            val scaledWidth = screenWidth / 2
            val scaledHeight = screenHeight / 2
            DebugLogger.i(TAG, "创建 ImageReader: ${scaledWidth}x${scaledHeight} (原始 ${screenWidth}x${screenHeight})")

            imageReader = ImageReader.newInstance(scaledWidth, scaledHeight, PixelFormat.RGBA_8888, 2)
            val surface = imageReader?.surface
            if (surface == null) {
                DebugLogger.e(TAG, "surface 为 null")
                return
            }

            virtualDisplay = mediaProjection?.createVirtualDisplay(
                "ScreenCapture",
                scaledWidth, scaledHeight, screenDensity,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                surface,
                null, workerHandler
            )

            if (virtualDisplay == null) {
                DebugLogger.e(TAG, "createVirtualDisplay 返回 null")
            } else {
                DebugLogger.i(TAG, "VirtualDisplay 创建成功 (scaled)")
            }
            nullImageCount = 0
            totalPollCount = 0
            successCount = 0
        } catch (e: Exception) {
            DebugLogger.e(TAG, "setupImageReader 失败", e)
        }
    }

    private fun startCaptureLoop() {
        if (isCapturing) return
        isCapturing = true
        prevHash = null
        nullImageCount = 0
        totalPollCount = 0
        successCount = 0
        DebugLogger.i(TAG, "开始捕获 loop")
        // 延迟 1 秒等首帧
        workerHandler?.postDelayed(pollRunnable, 1000)
    }

    private fun stopCaptureLoop() {
        isCapturing = false
        workerHandler?.removeCallbacks(pollRunnable)
        DebugLogger.i(TAG, "停止捕获 loop")
    }

    private val pollRunnable = object : Runnable {
        override fun run() {
            if (!isCapturing) return
            try {
                captureAndProcess()
            } catch (e: Throwable) {
                DebugLogger.e(TAG, "pollRunnable 顶层异常", e as? Exception)
            }
            workerHandler?.postDelayed(this, POLL_INTERVAL_MS)
        }
    }

    private fun captureAndProcess() {
        val screenRect = overlayManager?.getCaptureRect() ?: return
        if (screenRect.width() < 10 || screenRect.height() < 10) return

        val reader = imageReader
        if (reader == null) {
            nullImageCount++
            if (nullImageCount <= 3) DebugLogger.w(TAG, "reader=null 第${nullImageCount}次")
            return
        }

        // ImageReader 可能用缩放分辨率，需要把屏幕坐标缩放到 ImageReader 坐标
        val scaleX = if (screenWidth > 0) reader.width.toDouble() / screenWidth else 1.0
        val scaleY = if (screenHeight > 0) reader.height.toDouble() / screenHeight else 1.0
        val rect = android.graphics.Rect(
            (screenRect.left * scaleX).toInt(),
            (screenRect.top * scaleY).toInt(),
            (screenRect.right * scaleX).toInt(),
            (screenRect.bottom * scaleY).toInt()
        )

        // 检查 surface 状态
        val surfaceValid = try { reader.surface?.isValid } catch (_: Exception) { null }

        val image = try {
            reader.acquireLatestImage()
        } catch (e: Throwable) {
            DebugLogger.e(TAG, "acquireLatestImage 异常: ${e.javaClass.simpleName}: ${e.message}")
            null
        }

        if (image == null) {
            nullImageCount++
            totalPollCount++
            if (nullImageCount <= 5 || nullImageCount % 10 == 0) {
                DebugLogger.w(TAG, "image=null 连续${nullImageCount} 总${totalPollCount} surface=$surfaceValid")
            }
            return
        }

        // 成功获取到 image
        nullImageCount = 0
        successCount++
        if (successCount <= 3) {
            DebugLogger.i(TAG, "获取到 image #${successCount}: ${image.width}x${image.height} planes=${image.planes.size}")
        }

        try {
            if (image.planes.isEmpty()) {
                DebugLogger.w(TAG, "planes 为空")
                return
            }

            val bitmap = imageToBitmap(image)
            val cropped = ImageCropUtils.cropBitmap(bitmap, rect.left, rect.top, rect.width(), rect.height())

            // 变化检测：画面没变就跳过
            val hash = computePhash(cropped)
            val prev = prevHash
            if (prev != null && hammingDistance(prev, hash) <= CHANGE_THRESHOLD) {
                cropped.recycle()
                bitmap.recycle()
                return
            }
            prevHash = hash
            val tempFile = File(cacheDir, "ocr_capture.jpg")
            tempFile.outputStream().use { out ->
                cropped.compress(Bitmap.CompressFormat.JPEG, 85, out)
            }
            cropped.recycle()
            bitmap.recycle()

            val path = tempFile.absolutePath
            if (successCount <= 3) DebugLogger.i(TAG, "已保存截图: $path")

            handler?.post {
                try {
                    eventSink?.success(path)
                } catch (e: Exception) {
                    DebugLogger.e(TAG, "eventSink 失败", e)
                }
            }
        } catch (e: Throwable) {
            DebugLogger.e(TAG, "处理 image 异常: ${e.javaClass.simpleName}", e as? Exception)
        } finally {
            try { image.close() } catch (_: Exception) {}
        }
    }

    private fun imageToBitmap(image: android.media.Image): Bitmap {
        val plane = image.planes[0]
        val buffer = plane.buffer
        val pixelStride = plane.pixelStride
        val rowStride = plane.rowStride
        val rowPadding = rowStride - pixelStride * image.width

        val bitmap = Bitmap.createBitmap(
            image.width + rowPadding / pixelStride,
            image.height,
            Bitmap.Config.ARGB_8888
        )
        bitmap.copyPixelsFromBuffer(buffer)
        return if (rowPadding > 0) {
            Bitmap.createBitmap(bitmap, 0, 0, image.width, image.height)
        } else {
            bitmap
        }
    }

    private fun computePhash(bitmap: Bitmap, hashSize: Int = 8): Long {
        val scaled = Bitmap.createScaledBitmap(bitmap, hashSize, hashSize, true)
        val pixels = IntArray(hashSize * hashSize)
        scaled.getPixels(pixels, 0, hashSize, 0, 0, hashSize, hashSize)
        val gray = IntArray(pixels.size)
        for (i in pixels.indices) {
            val p = pixels[i]
            gray[i] = (0.299 * ((p shr 16) and 0xFF) + 0.587 * ((p shr 8) and 0xFF) + 0.114 * (p and 0xFF)).toInt()
        }
        val avg = gray.average()
        var hash = 0L
        for (g in gray) hash = (hash shl 1) or (if (g > avg) 1 else 0)
        if (scaled !== bitmap) scaled.recycle()
        return hash
    }

    private fun hammingDistance(h1: Long, h2: Long): Int {
        var x = h1 xor h2
        var count = 0
        while (x != 0L) { count++; x = x and (x - 1) }
        return count
    }

    private fun releaseResources() {
        try {
            virtualDisplay?.release(); virtualDisplay = null
            imageReader?.close(); imageReader = null
            mediaProjection?.stop(); mediaProjection = null
        } catch (_: Exception) {}
    }

    fun updateResultOverlay(recognizedText: String?, answers: List<String>, status: String?) {
        handler?.post {
            try { resultOverlayManager?.update(recognizedText, answers, status) } catch (_: Exception) {}
        }
    }

    override fun onDestroy() {
        DebugLogger.i(TAG, "onDestroy")
        stopCaptureLoop()
        try { overlayManager?.hide(); resultOverlayManager?.hide() } catch (_: Exception) {}
        overlayManager = null; resultOverlayManager = null
        releaseResources()
        handler?.removeCallbacksAndMessages(null)
        workerHandler?.removeCallbacksAndMessages(null)
        workerThread?.quitSafely()
        workerThread = null; workerHandler = null
        instance = null
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(CHANNEL_ID, "屏幕捕获服务", NotificationManager.IMPORTANCE_LOW)
                .apply { description = "答题参考助手正在捕获屏幕" }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(): Notification {
        val intent = Intent(this, MainActivity::class.java)
        val pi = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("答题参考助手").setContentText("正在捕获屏幕...")
            .setSmallIcon(android.R.drawable.ic_menu_camera).setContentIntent(pi).setOngoing(true).build()
    }
}
