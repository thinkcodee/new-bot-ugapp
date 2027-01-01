package com.nengyongbot.dev.new_bot_mobile

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.URI
import java.net.URL
import java.security.MessageDigest
import javax.net.ssl.HttpsURLConnection

private const val MAX_APK_BYTES = 128 * 1024 * 1024
private const val DOWNLOAD_ROOT = "https://github.com/zhukunpenglinyutong/newbot/releases/download"
private const val DOWNLOAD_TIMEOUT_MS = 300_000L

internal class ApkUpdate(arguments: Any?) {
    private val version: String
    private val code: Int
    private val bytes: Int
    private val sha256: String

    init {
        require(arguments is Map<*, *> && arguments.size == 4)
        val name = arguments["versionName"]
        val build = arguments["versionCode"]
        val size = arguments["bytes"]
        val hash = arguments["sha256"]
        require(name is String && name.matches(Regex("""[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}""")))
        require(build is Int && build in 1..2_100_000_000)
        require(size is Int && size in 1..MAX_APK_BYTES)
        require(hash is String && hash.matches(Regex("[0-9a-f]{64}")))
        version = name
        code = build
        bytes = size
        sha256 = hash
    }

    val url: URL = URI.create("$DOWNLOAD_ROOT/android-v$version-b$code/NewBot-$version-$code-arm64.apk").toURL()

    fun fetch(directory: File, progress: (Int) -> Unit): File {
        directory.mkdirs()
        val target = File(directory, "$sha256.apk")
        directory.listFiles()?.forEach { if (it != target) it.delete() }
        if (target.isFile) {
            try {
                target.inputStream().use { copy(it, null, progress) }
                return target
            } catch (_: IllegalArgumentException) {
                target.delete()
            }
        }
        val pending = File.createTempFile("update", ".part", directory)
        try {
            val next = request(url, pending, progress)
            if (next != null) request(next, pending, progress)
            if (!pending.renameTo(target)) throw IOException()
            return target
        } finally {
            pending.delete()
        }
    }

    fun verify(installed: ApkIdentity, candidate: ApkIdentity) {
        require(candidate.name == installed.name && candidate.version == version)
        require(candidate.code == code.toLong() && candidate.code > installed.code)
        require(candidate.signers.isNotEmpty() && candidate.signers == installed.signers)
    }

    private fun request(source: URL, file: File, progress: (Int) -> Unit): URL? {
        progress(0)
        val connection = source.openConnection()
        require(connection is HttpsURLConnection)
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 15_000
            connection.readTimeout = 30_000
            connection.useCaches = false
            connection.setRequestProperty("Accept-Encoding", "identity")
            val status = connection.responseCode
            if (source === url && status in setOf(301, 302, 303, 307, 308)) {
                return redirect(requireNotNull(connection.getHeaderField("Location")))
            }
            if (status != 200) throw IOException()
            val length = connection.contentLengthLong
            require(length == -1L || length == bytes.toLong())
            connection.inputStream.use { input ->
                file.outputStream().use { copy(input, it, progress) }
            }
            return null
        } finally {
            connection.disconnect()
        }
    }

    fun redirect(location: String): URL {
        val uri = URI.create(location)
        require(uri.scheme == "https" && uri.rawAuthority == "release-assets.githubusercontent.com")
        return uri.toURL()
    }

    fun copy(input: InputStream, target: OutputStream?, progress: (Int) -> Unit) {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        val start = System.nanoTime()
        var count = 0
        while (true) {
            progress((count * 100L / bytes).toInt().coerceAtMost(99))
            if ((System.nanoTime() - start) / 1_000_000L > DOWNLOAD_TIMEOUT_MS) throw IOException()
            val size = input.read(buffer)
            if (size < 0) break
            count += size
            require(count <= bytes)
            digest.update(buffer, 0, size)
            target?.write(buffer, 0, size)
        }
        require(count == bytes && digest.digest().joinToString("") { "%02x".format(it) } == sha256)
        progress(100)
    }
}

internal data class ApkIdentity(val name: String, val version: String?, val code: Long, val signers: Set<String>)
