package com.nengyongbot.dev.new_bot_mobile

import android.Manifest
import android.app.Dialog
import android.content.pm.PackageManager
import android.util.Size
import android.widget.Button
import android.widget.TextView
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.lifecycle.awaitInstance
import androidx.camera.view.PreviewView
import androidx.lifecycle.LiveData
import androidx.lifecycle.Observer
import androidx.lifecycle.lifecycleScope
import io.flutter.embedding.android.FlutterActivity
import java.util.concurrent.Executors
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

internal class InvitationScanner(
    private val activity: FlutterActivity,
    private val prompt: String,
    private val cancel: String,
    private val complete: (String?, String?) -> Unit,
) {
    companion object {
        const val PERMISSION = 8272
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val dialog = Dialog(activity, android.R.style.Theme_Material_NoActionBar)
    private val preview = Preview.Builder().build()
    private val resolution = ResolutionStrategy(
        Size(1280, 960), ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER
    )
    private val analysis = ImageAnalysis.Builder()
        .setResolutionSelector(ResolutionSelector.Builder().setResolutionStrategy(resolution).build())
        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
        .build()
    private var provider: ProcessCameraProvider? = null
    private var states: LiveData<CameraState>? = null
    private var finished = false
    private val onState = Observer<CameraState> { state ->
        val issue = state.error ?: return@Observer
        when (issue.code) {
            CameraState.ERROR_CAMERA_IN_USE, CameraState.ERROR_MAX_CAMERAS_IN_USE ->
                finish(error = "cameraBusy")
            else -> finish(error = "camera")
        }
    }

    fun start() {
        if (hasPermission()) return open()
        activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), PERMISSION)
    }

    private fun hasPermission() =
        activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    fun open() {
        if (finished) return
        if (!hasPermission()) return finish(error = "permission")
        activity.lifecycleScope.launch {
            try {
                showPreview()
                val cameras = ProcessCameraProvider.awaitInstance(activity)
                if (!finished) bind(cameras)
            } catch (error: CancellationException) {
                throw error
            } catch (_: SecurityException) {
                finish(error = "permission")
            } catch (_: Exception) {
                finish(error = "camera")
            }
        }
    }

    private fun showPreview() {
        dialog.setContentView(R.layout.invitation_scanner)
        dialog.findViewById<TextView>(R.id.scan_prompt).text = prompt
        dialog.findViewById<Button>(R.id.scan_cancel).apply {
            text = cancel
            setOnClickListener { finish() }
        }
        dialog.setOnCancelListener { finish() }
        dialog.show()
    }

    private fun bind(cameras: ProcessCameraProvider) {
        provider = cameras
        val selector = if (cameras.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) {
            CameraSelector.DEFAULT_BACK_CAMERA
        } else {
            CameraSelector.DEFAULT_FRONT_CAMERA
        }
        preview.surfaceProvider = dialog.findViewById<PreviewView>(R.id.scan_preview).surfaceProvider
        val decoder = QrDecoder()
        analysis.setAnalyzer(worker) { frame ->
            val text = frame.use {
                val luminance = it.planes.first()
                decoder.read(luminance.buffer, luminance.rowStride, it.width, it.height)
            }
            if (text != null) activity.runOnUiThread { finish(value = text) }
        }
        val camera = cameras.bindToLifecycle(activity, selector, preview, analysis)
        states = camera.cameraInfo.cameraState
        states?.observe(activity, onState)
    }

    fun finish(value: String? = null, error: String? = null) {
        if (finished) return
        finished = true
        states?.removeObserver(onState)
        analysis.clearAnalyzer()
        provider?.unbind(preview, analysis)
        worker.shutdown()
        dialog.dismiss()
        complete(value, error)
    }
}
