package com.nengyongbot.dev.new_bot_mobile

import com.google.zxing.BinaryBitmap
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.ReaderException
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import java.nio.ByteBuffer

internal class QrDecoder {
    private val reader = QRCodeReader()
    private var pixels = ByteArray(0)

    fun read(plane: ByteBuffer, stride: Int, width: Int, height: Int): String? {
        val size = stride * (height - 1) + width
        if (pixels.size < size) pixels = ByteArray(size)
        plane.duplicate().get(pixels, 0, size)
        val source = PlanarYUVLuminanceSource(pixels, stride, height, 0, 0, width, height, false)
        return try {
            reader.decode(BinaryBitmap(HybridBinarizer(source))).text
        } catch (_: ReaderException) {
            null
        }
    }
}
