package com.nengyongbot.dev.new_bot_mobile

import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MainActivity : FlutterActivity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val active = mutableListOf<MobileConnection>()
    private var alerts: TaskAlerts? = null
    private var scanner: InvitationScanner? = null
    private var installer: ApkInstaller? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (installer?.permissionResult(requestCode) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode == InvitationScanner.PERMISSION) {
            scanner?.open()
            return
        }
        if (alerts?.permissionResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private var inbox: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        alerts?.opened(intent)
        if (intent.action == Intent.ACTION_SEND) inbox?.invokeMethod("available", null)
    }

    @Suppress("DEPRECATION")
    private fun readIncoming(source: Intent): Map<String, Any> {
        val uri = source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        if (uri == null) return mapOf("text" to (source.getStringExtra(Intent.EXTRA_TEXT) ?: ""))
        require(uri.scheme == "content" && uri.authority?.startsWith(packageName) == false)
        val bytes = ByteArrayOutputStream()
        requireNotNull(contentResolver.openInputStream(uri)).use { stream ->
            val buffer = ByteArray(8192)
            while (true) {
                val size = stream.read(buffer)
                if (size < 0) break
                require(bytes.size() + size <= 8000000)
                bytes.write(buffer, 0, size)
            }
        }
        return mapOf("bytes" to bytes.toByteArray())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        alerts = TaskAlerts(this, messenger)
        inbox = MethodChannel(messenger, "newbot/inbox").apply {
            setMethodCallHandler { call, result ->
                val source = intent
                if (call.method != "take" || source.action != Intent.ACTION_SEND) {
                    result.success(null)
                } else {
                    setIntent(Intent())
                    scope.launch {
                        try {
                            result.success(withContext(Dispatchers.IO) { readIncoming(source) })
                        } catch (_: Exception) {
                            result.error("invalid", null, null)
                        }
                    }
                }
            }
        }
        val phone = MethodChannel(messenger, "newbot/phone")
        val updates = ApkInstaller(this, scope, phone)
        installer = updates
        phone.setMethodCallHandler { call, result ->
            when (call.method) {
                "version", "androidBuild" -> {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    @Suppress("DEPRECATION")
                    val build = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                    if (call.method == "version") {
                        result.success("${info.versionName} ($build)")
                    } else {
                        result.success(mapOf(
                            "versionCode" to build,
                            "sdk" to Build.VERSION.SDK_INT,
                            "arm64" to Build.SUPPORTED_ABIS.contains("arm64-v8a"),
                        ))
                    }
                }
                "installAndroidUpdate" -> updates.install(call.arguments, result)
                "cancelAndroidUpdate" -> {
                    updates.cancel()
                    result.success(null)
                }
                "openAndroidDownload" -> {
                    val page = Uri.parse("https://www.newbot.app/m/android/")
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, page).addCategory(Intent.CATEGORY_BROWSABLE))
                        result.success(null)
                    } catch (_: RuntimeException) {
                        result.error("browser", null, null)
                    }
                }
                "database" -> result.success(File(noBackupFilesDir, "phone.db").absolutePath)
                else -> result.notImplemented()
            }
        }
        for (slot in listOf("", "1", "2", "3")) {
            val store = PairingStore(applicationContext, slot)
            for (name in listOf("action", "connection", "tailscale")) {
                val connection = MobileConnection(scope, actionsOnly = name == "action")
                active.add(connection)
                EventChannel(messenger, "newbot/$name$slot").setStreamHandler(connection)
            }
            MethodChannel(messenger, "newbot/pairing$slot").setMethodCallHandler { call, result ->
                when (call.method) {
                    "scan" -> scan(call, result)
                    "save", "remove", "read" -> scope.launch {
                        try {
                            val data = withContext(Dispatchers.IO) {
                                when (call.method) {
                                    "read" -> store.read()
                                    "remove" -> {
                                        store.remove()
                                        null
                                    }
                                    else -> {
                                        store.save(requireNotNull(call.arguments as? String))
                                        null
                                    }
                                }
                            }
                            result.success(data)
                        } catch (error: CancellationException) {
                            throw error
                        } catch (_: Exception) {
                            result.error("storage", null, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun scan(call: MethodCall, result: MethodChannel.Result) {
        if (scanner != null) return result.error("cameraBusy", null, null)
        val prompt = requireNotNull(call.argument<String>("prompt"))
        val cancel = requireNotNull(call.argument<String>("cancel"))
        scanner = InvitationScanner(this, prompt, cancel) { text, error ->
            scanner = null
            if (error == null) result.success(text) else result.error(error, null, null)
        }
        scanner?.start()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        scanner?.finish()
        active.forEach { it.onCancel(null) }
        active.clear()
        alerts?.close()
        alerts = null
        inbox?.setMethodCallHandler(null)
        inbox = null
        installer?.close()
        installer = null
        scope.cancel()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
