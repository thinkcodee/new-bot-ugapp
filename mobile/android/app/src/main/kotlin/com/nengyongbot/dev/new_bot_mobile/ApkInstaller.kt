package com.nengyongbot.dev.new_bot_mobile

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val INSTALL_PERMISSION = 8272

internal class ApkInstaller(
    private val activity: MainActivity,
    private val scope: CoroutineScope,
    private val phone: MethodChannel,
) {
    private var pending: MethodChannel.Result? = null
    private var awaitingPermission: File? = null
    private var transfer: Job? = null

    fun install(arguments: Any?, result: MethodChannel.Result) {
        if (pending != null) return result.error("updateBusy", null, null)
        pending = result
        scope.launch {
            transfer = coroutineContext.job
            try {
                val file = withContext(Dispatchers.IO) { download(ApkUpdate(arguments), result) }
                transfer = null
                if (activity.lifecycle.currentState != Lifecycle.State.RESUMED) {
                    finish("updateInstaller")
                } else if (activity.packageManager.canRequestPackageInstalls()) {
                    open(file)
                } else {
                    awaitingPermission = file
                    val page = Uri.fromParts("package", activity.packageName, null)
                    activity.startActivityForResult(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, page), INSTALL_PERMISSION)
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                ensureActive()
                finish(when (error) {
                    is IllegalArgumentException -> "updateInvalid"
                    is IOException -> "updateDownload"
                    else -> "updateInstaller"
                })
            }
        }
    }

    fun cancel() {
        val active = transfer ?: return
        active.cancel()
        finish("updateCancelled")
    }

    fun permissionResult(id: Int): Boolean {
        if (id != INSTALL_PERMISSION) return false
        val file = awaitingPermission ?: return true
        try {
            if (activity.packageManager.canRequestPackageInstalls()) open(file) else finish("updatePermission")
        } catch (_: RuntimeException) {
            finish("updateInstaller")
        }
        return true
    }

    fun close() {
        cancel()
        phone.setMethodCallHandler(null)
        finish("updateInstaller")
    }

    @Suppress("DEPRECATION")
    private fun CoroutineScope.download(update: ApkUpdate, result: MethodChannel.Result): File {
        var previous = -1
        val file = update.fetch(File(activity.cacheDir, "updates")) { percent ->
            ensureActive()
            if (previous != percent) {
                previous = percent
                scope.launch {
                    if (pending === result) phone.invokeMethod("androidUpdateProgress", percent)
                }
            }
        }
        val flags = if (Build.VERSION.SDK_INT >= 28) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val manager = activity.packageManager
        val installed = manager.getPackageInfo(activity.packageName, flags)
        val candidate = requireNotNull(manager.getPackageArchiveInfo(file.absolutePath, flags))
        update.verify(installed.identity(), candidate.identity())
        return file
    }

    private fun open(file: File) {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        activity.startActivity(intent)
        finish(null)
    }

    private fun finish(error: String?) {
        val result = pending ?: return
        awaitingPermission = null
        transfer = null
        pending = null
        if (error == null) result.success(null) else result.error(error, null, null)
    }
}

@Suppress("DEPRECATION")
private fun PackageInfo.identity(): ApkIdentity {
    val code = if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()
    val signers = if (Build.VERSION.SDK_INT >= 28) signingInfo?.apkContentsSigners else signatures
    return ApkIdentity(packageName, versionName, code, requireNotNull(signers).map { it.toCharsString() }.toSet())
}

class ApkProvider : FileProvider()
