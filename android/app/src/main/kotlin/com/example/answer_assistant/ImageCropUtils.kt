package com.example.answer_assistant

import android.graphics.Bitmap

object ImageCropUtils {
    fun cropBitmap(source: Bitmap, x: Int, y: Int, width: Int, height: Int): Bitmap {
        val safeX = x.coerceIn(0, source.width - 1)
        val safeY = y.coerceIn(0, source.height - 1)
        val safeW = width.coerceIn(1, source.width - safeX)
        val safeH = height.coerceIn(1, source.height - safeY)
        return Bitmap.createBitmap(source, safeX, safeY, safeW, safeH)
    }
}
