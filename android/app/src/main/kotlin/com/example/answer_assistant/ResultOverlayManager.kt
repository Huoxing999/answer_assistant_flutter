package com.example.answer_assistant

import android.content.Context
import android.graphics.*
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

class ResultOverlayManager(private val context: Context) {
    companion object {
        private const val TAG = "ResultOverlay"
        private const val PREFS_NAME = "result_overlay_prefs"
        private const val KEY_X = "x"
        private const val KEY_Y = "y"
        private const val KEY_W = "w"
    }

    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private var rootView: OverlayScrollView? = null
    private var container: LinearLayout? = null
    private var titleView: TextView? = null
    private var contentView: TextView? = null
    private var params: WindowManager.LayoutParams? = null
    private var isAdded = false

    fun show() {
        if (isAdded) return

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        titleView = TextView(context).apply {
            text = "参考答案"
            setTextColor(Color.parseColor("#FFD700"))
            textSize = 16f
            setPadding(0, 0, 0, 8)
        }

        contentView = TextView(context).apply {
            text = "等待识别中..."
            setTextColor(Color.WHITE)
            textSize = 14f
            setLineSpacing(6f, 1.15f)
        }

        container = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(20, 20, 20, 20)
            addView(titleView)
            addView(contentView)
        }

        val scroll = OverlayScrollView(context).apply {
            addView(container)
        }
        rootView = scroll

        val savedW = prefs.getInt(KEY_W, 520).coerceIn(200, 1200)
        val savedX = prefs.getInt(KEY_X, 24)
        val savedY = prefs.getInt(KEY_Y, 120)

        params = WindowManager.LayoutParams(
            savedW,
            WindowManager.LayoutParams.WRAP_CONTENT,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = savedX
            y = savedY
        }

        try {
            windowManager.addView(scroll, params)
            isAdded = true
        } catch (e: Exception) {
            DebugLogger.e(TAG, "显示结果悬浮框失败", e)
        }
    }

    fun hide() {
        if (!isAdded) return
        try { rootView?.let { windowManager.removeView(it) } } catch (_: Exception) {}
        rootView = null; container = null; titleView = null; contentView = null; params = null
        isAdded = false
    }

    fun update(recognizedText: String?, answers: List<String>, status: String?) {
        if (!isAdded) {
            try { show() } catch (e: Exception) { return }
        }
        val text = buildString {
            if (!recognizedText.isNullOrBlank()) {
                append("题目：\n")
                append(recognizedText.trim())
                append("\n\n")
            }
            if (answers.isNotEmpty()) {
                append("答案：\n")
                answers.forEachIndexed { index, answer ->
                    append(index + 1)
                    append(". ")
                    append(answer.trim())
                    if (index != answers.lastIndex) append("\n\n")
                }
            } else if (!status.isNullOrBlank()) {
                append(status)
            } else {
                append("等待识别中...")
            }
        }
        try { contentView?.text = text } catch (_: Exception) {}
    }

    // 可拖动 + 可缩放的 ScrollView（和识别框同原理）
    private inner class OverlayScrollView(context: Context) : ScrollView(context) {
        private var dragStartX = 0f
        private var dragStartY = 0f
        private var paramStartX = 0
        private var paramStartY = 0
        private var isDragging = false
        private val edgeMargin = 30f
        private var resizeEdge: String? = null
        private var resizeStartW = 0
        private var resizeStartH = 0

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

        init {
            setWillNotDraw(false)
        }

        override fun onDraw(canvas: Canvas) {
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
            super.onDraw(canvas)
        }

        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    dragStartX = event.rawX
                    dragStartY = event.rawY
                    val p = params ?: return super.dispatchTouchEvent(event)
                    paramStartX = p.x
                    paramStartY = p.y
                    resizeStartW = width
                    resizeStartH = height
                    resizeEdge = detectEdge(event.x, event.y)
                    // 如果在边缘区域，不传给子 View，直接处理缩放/拖动
                    if (resizeEdge != null) {
                        isDragging = true
                        return true
                    }
                    // 中间区域：拖动
                    isDragging = true
                    return true
                }
                MotionEvent.ACTION_MOVE -> {
                    if (!isDragging) return true
                    val dx = (event.rawX - dragStartX).toInt()
                    val dy = (event.rawY - dragStartY).toInt()
                    val p = params ?: return true

                    if (resizeEdge != null) {
                        when (resizeEdge) {
                            "right", "bottom_right" -> {
                                p.width = (resizeStartW + dx).coerceAtLeast(200)
                            }
                            "bottom", "bottom_right" -> {
                                p.height = (resizeStartH + dy).coerceAtLeast(100)
                            }
                            "left", "top_left" -> {
                                val newW = (resizeStartW - dx).coerceAtLeast(200)
                                p.x = paramStartX + (resizeStartW - newW)
                                p.width = newW
                            }
                            "top", "top_left" -> {
                                val newH = (resizeStartH - dy).coerceAtLeast(100)
                                p.y = paramStartY + (resizeStartH - newH)
                                p.height = newH
                            }
                        }
                    } else {
                        p.x = paramStartX + dx
                        p.y = paramStartY + dy
                    }
                    try { windowManager.updateViewLayout(this, p) } catch (_: Exception) {}
                    return true
                }
                MotionEvent.ACTION_UP -> {
                    isDragging = false
                    resizeEdge = null
                    // 保存位置和大小
                    val p = params
                    if (p != null) {
                        prefs.edit()
                            .putInt(KEY_X, p.x)
                            .putInt(KEY_Y, p.y)
                            .putInt(KEY_W, p.width)
                            .apply()
                    }
                    return true
                }
            }
            return super.dispatchTouchEvent(event)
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
}
