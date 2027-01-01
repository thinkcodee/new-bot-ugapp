package com.nengyongbot.dev.new_bot_mobile

import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class QrDecoderTest {
    @Test
    fun readsRotatedInvitationWithPaddedRowsAfterBlankFrames() {
        val decoder = QrDecoder()
        val width = 640
        val height = 480
        val stride = 672
        val plane = ByteBuffer.allocateDirect(stride * (height - 1) + width)
        assertNull(decoder.read(plane, stride, width, height))

        val text = "NB1 127.0.0.1 ${"A".repeat(43)} ${"B".repeat(21)}A"
        val code = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, height, width)
        for (row in 0 until height) {
            for (column in 0 until width) {
                plane.put(row * stride + column, if (code[row, width - 1 - column]) 0 else -1)
            }
        }
        assertEquals(text, decoder.read(plane, stride, width, height))
    }
}
