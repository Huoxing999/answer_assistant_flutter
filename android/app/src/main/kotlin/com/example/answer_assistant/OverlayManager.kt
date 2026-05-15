package com.example.answer_assistant

import android.content.Context
import android.graphics.*
import android.os.Build
import android.os.SystemClock
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout

class OverlayManager(private val context: Context) {

    companion object {
        private const val TAG = "OverlayManager"
    }

    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var overlayView: OverlayView? = null
    private var controlView: View? = null
    private var isAdded = false

    var onRegionChanged: ((Rect) -> Unit)? = null
    var onLockToggled: ((Boolean) -> Unit)? = null

    private var isLocked = false
    private var overlayParams: WindowManager.LayoutParams? = null
    private var controlParams: WindowManager.LayoutParams? = null

    fun show() {
        if (isAdded) return

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val params = WindowManager.LayoutParams(
            600,
            200,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            x = 100
            y = 300
            gravity = Gravity.TOP or Gravity.START
        }
        overlayParams = params

        val view = OverlayView(context)
        overlayView = view
        try {
            windowManager.addView(view, params)
            isAdded = true
            DebugLogger.i(TAG, "悬浮框已添加")
        } catch (e: Exception) {
            DebugLogger.e(TAG, "添加悬浮框失败", e)
            return
        }

        showControlButton(overlayType)
    }

    private fun showControlButton(overlayType: Int) {
        val btnSize = 96
        val btnParams = WindowManager.LayoutParams(
            btnSize,
            btnSize,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
        }
        controlParams = btnParams
        syncControlButtonPosition()

        val btn = ControlButton(context)
        controlView = btn
        btn.setOnClickListener {
            DebugLogger.i(TAG, "控制按钮点击")
            toggleLock()
        }
        try {
            windowManager.addView(btn, btnParams)
            DebugLogger.i(TAG, "控制按钮已添加 (size=$btnSize)")
        } catch (e: Exception) {
            DebugLogger.e(TAG, "添加控制按钮失败", e)
        }
    }

    fun hide() {
        if (!isAdded) return
        try { overlayView?.let { windowManager.removeView(it) } } catch (_: Exception) {}
        try { controlView?.let { windowManager.removeView(it) } } catch (_: Exception) {}
        overlayView = null; controlView = null
        overlayParams = null; controlParams = null
        isAdded = false
        DebugLogger.i(TAG, "悬浮框已隐藏")
    }

    fun getCaptureRect(): Rect? {
        val params = overlayParams ?: return null
        return Rect(params.x, params.y, params.x + params.width, params.y + params.height)
    }

    private fun syncControlButtonPosition() {
        val o = overlayParams ?: return
        val c = controlParams ?: return
        // 按钮完全在悬浮框右上角内部
        c.x = o.x + o.width - 96
        c.y = o.y
        try {
            controlView?.let { windowManager.updateViewLayout(it, c) }
        } catch (_: Exception) {}
    }

    fun isLocked(): Boolean = isLocked

    private fun toggleLock() {
        isLocked = !isLocked
        DebugLogger.i(TAG, "切换锁定: $isLocked")
        overlayView?.setLocked(isLocked)
        onLockToggled?.invoke(isLocked)
        (controlView as? ControlButton)?.setLocked(isLocked)
    }

    // ---- Overlay View ----

    private inner class OverlayView(context: Context) : View(context) {
        private var locked = false
        private var dragStartX = 0f
        private var dragStartY = 0f
        private var paramStartX = 0
        private var paramStartY = 0
        private var isDragging = false

        private val edgeMargin = 30f
        private var resizeEdge: String? = null
        private var resizeStartW = 0
        private var resizeStartH = 0

        // 双击检测
        private var lastTapTime = 0L
        private val doubleTapTimeout = 300L

        private val bgPaint = Paint().apply {
            color = Color.argb(60, 0, 0, 0)
            style = Paint.Style.FILL
        }
        private val borderPaint = Paint().apply {
            color = Color.argb(200, 0, 255, 0)
            style = Paint.Style.STROKE
            strokeWidth = 3f
        }
        private val cornerPaint = Paint().apply {
            color = Color.YELLOW
            style = Paint.Style.STROKE
            strokeWidth = 4f
        }
        private val textPaint = Paint().apply {
            color = Color.WHITE
            textSize = 32f
            textAlign = Paint.Align.CENTER
            isAntiAlias = true
        }
        private val unlockPaint = Paint().apply {
            color = Color.argb(180, 0, 0, 0)
            style = Paint.Style.FILL
        }

        fun setLocked(locked: Boolean) {
            this.locked = locked
            borderPaint.color = if (locked) Color.argb(200, 0, 120, 215) else Color.argb(200, 0, 255, 0)
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()

            canvas.drawRect(0f, 0f, w, h, bgPaint)
            canvas.drawRect(1f, 1f, w - 1, h - 1, borderPaint)

            val cornerLen = 20f
            val corners = arrayOf(
                floatArrayOf(0f, 0f, cornerLen, 0f, 0f, cornerLen),
                floatArrayOf(w, 0f, w - cornerLen, 0f, w, cornerLen),
                floatArrayOf(0f, h, cornerLen, h, 0f, h - cornerLen),
                floatArrayOf(w, h, w - cornerLen, h, w, h - cornerLen)
            )
            for (c in corners) {
                canvas.drawLine(c[0], c[1], c[2], c[3], cornerPaint)
                canvas.drawLine(c[0], c[1], c[4], c[5], cornerPaint)
            }

            if (locked) {
                // 锁定时显示提示
                val hintText = "已锁定 · 双击解锁"
                textPaint.textSize = 28f
                canvas.drawText(hintText, w / 2, h / 2 + 10, textPaint)
            } else {
                val hintText = "拖动移动 · 边缘缩放"
                canvas.drawText(hintText, w / 2, h / 2 + 10, textPaint)
            }
        }

        override fun onTouchEvent(event: MotionEvent): Boolean {
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    if (locked) {
                        // 双击解锁
                        val now = SystemClock.elapsedRealtime()
                        if (now - lastTapTime < doubleTapTimeout) {
                            DebugLogger.i(TAG, "双击解锁")
                            toggleLock()
                            lastTapTime = 0
                        } else {
                            lastTapTime = now
                        }
                        return true
                    }

                    dragStartX = event.rawX
                    dragStartY = event.rawY
                    val params = layoutParams as WindowManager.LayoutParams
                    paramStartX = params.x
                    paramStartY = params.y
                    resizeStartW = width
                    resizeStartH = height

                    resizeEdge = detectEdge(event.x, event.y)
                    isDragging = true
                    return true
                }
                MotionEvent.ACTION_MOVE -> {
                    if (locked) return true
                    if (!isDragging) return true
                    val dx = (event.rawX - dragStartX).toInt()
                    val dy = (event.rawY - dragStartY).toInt()
                    val params = layoutParams as WindowManager.LayoutParams

                    if (resizeEdge != null) {
                        when (resizeEdge) {
                            "right", "bottom_right" -> {
                                params.width = (resizeStartW + dx).coerceAtLeast(100)
                            }
                            "bottom", "bottom_right" -> {
                                params.height = (resizeStartH + dy).coerceAtLeast(50)
                            }
                            "left", "top_left" -> {
                                val newW = (resizeStartW - dx).coerceAtLeast(100)
                                params.x = paramStartX + (resizeStartW - newW)
                                params.width = newW
                            }
                            "top", "top_left" -> {
                                val newH = (resizeStartH - dy).coerceAtLeast(50)
                                params.y = paramStartY + (resizeStartH - newH)
                                params.height = newH
                            }
                        }
                    } else {
                        params.x = paramStartX + dx
                        params.y = paramStartY + dy
                    }

                    overlayParams = params
                    try {
                        windowManager.updateViewLayout(this, params)
                        syncControlButtonPosition()
                    } catch (_: Exception) {}
                    return true
                }
                MotionEvent.ACTION_UP -> {
                    if (locked) return true
                    isDragging = false
                    resizeEdge = null
                    syncControlButtonPosition()
                    val rect = getCaptureRect()
                    if (rect != null) onRegionChanged?.invoke(rect)
                    return true
                }
            }
            return super.onTouchEvent(event)
        }

        private fun detectEdge(x: Float, y: Float): String? {
            val w = width.toFloat()
            val h = height.toFloat()
            val m = edgeMargin

            val onLeft = x < m
            val onRight = x > w - m
            val onTop = y < m
            val onBottom = y > h - m

            return when {
                onTop && onLeft -> "top_left"
                onTop && onRight -> "top_right"
                onBottom && onLeft -> "bottom_left"
                onBottom && onRight -> "bottom_right"
                onLeft -> "left"
                onRight -> "right"
                onTop -> "top"
                onBottom -> "bottom"
                else -> null
            }
        }
    }

    // ---- Control Button ----

    private class ControlButton(context: Context) : View(context) {
        private var locked = false
        private val bgPaint = Paint().apply {
            color = Color.argb(200, 0, 200, 0)
            style = Paint.Style.FILL
            isAntiAlias = true
        }
        private val iconPaint = Paint().apply {
            color = Color.WHITE
            style = Paint.Style.FILL
            textSize = 40f
            textAlign = Paint.Align.CENTER
            isAntiAlias = true
            isFakeBoldText = true
        }

        fun setLocked(locked: Boolean) {
            this.locked = locked
            bgPaint.color = if (locked) Color.argb(200, 200, 0, 0) else Color.argb(200, 0, 200, 0)
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val cx = width / 2f
            val cy = height / 2f
            canvas.drawCircle(cx, cy, width / 2f - 4, bgPaint)
            val text = if (locked) "■" else "▶"
            canvas.drawText(text, cx, cy + 12, iconPaint)
        }
    }
}
