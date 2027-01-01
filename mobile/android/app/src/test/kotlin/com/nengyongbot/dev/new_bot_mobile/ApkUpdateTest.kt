package com.nengyongbot.dev.new_bot_mobile

import java.io.ByteArrayOutputStream
import java.util.concurrent.CancellationException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ApkUpdateTest {
    @get:Rule val temporary = TemporaryFolder()
    private val fields = mapOf(
        "versionName" to "0.1.0",
        "versionCode" to 30,
        "bytes" to 3,
        "sha256" to "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    )
    private val update = ApkUpdate(fields)
    private val installed = ApkIdentity("app.newbot.mobile", "0.1.0", 29, setOf("release"))
    private val candidate = installed.copy(code = 30)

    @Test fun buildsTheUrlOnlyFromVersionNumbers() {
        assertEquals(
            "https://github.com/zhukunpenglinyutong/newbot/releases/download/android-v0.1.0-b30/NewBot-0.1.0-30-arm64.apk",
            update.url.toString(),
        )
    }

    @Test fun rejectsInvalidFieldsAndAdditionalAddresses() {
        for (field in listOf(
            "versionName" to "0.1.0/..",
            "versionCode" to 30.0,
            "versionCode" to 0,
            "bytes" to -1,
            "bytes" to Int.MAX_VALUE,
            "sha256" to "g".repeat(64),
            "url" to "https://example.org",
        )) {
            assertThrows(IllegalArgumentException::class.java) { ApkUpdate(fields + field) }
        }
    }

    @Test fun acceptsSignedGitHubAssetRedirects() {
        val location = "https://release-assets.githubusercontent.com/asset?id=123"
        assertEquals(location, update.redirect(location).toString())
    }

    @Test fun rejectsUntrustedRedirectsBeforeFollowingThem() {
        for (location in listOf(
            "http://release-assets.githubusercontent.com/asset",
            "https://release-assets.githubusercontent.com.example.org/asset",
            "https://user@release-assets.githubusercontent.com/asset",
            "https://release-assets.githubusercontent.com:8080/asset",
            "https://release-assets.githubusercontent.com@elsewhere.example/asset",
        )) {
            assertThrows(IllegalArgumentException::class.java) { update.redirect(location) }
        }
    }

    @Test fun streamsTheExpectedBytesAndReportsCompletion() {
        val target = ByteArrayOutputStream()
        val progress = mutableListOf<Int>()
        update.copy("abc".byteInputStream(), target) { progress.add(it) }
        assertEquals("abc", target.toString())
        assertEquals(100, progress.last())
    }

    @Test fun rejectsTruncatedExcessOrCorruptContents() {
        for (content in listOf("ab", "abcd", "abd")) {
            val progress = mutableListOf<Int>()
            assertThrows(IllegalArgumentException::class.java) {
                update.copy(content.byteInputStream(), ByteArrayOutputStream()) { progress.add(it) }
            }
            assertEquals(false, progress.contains(100))
        }
    }

    @Test fun cancellingAnUpdateStopsTheTransferBeforeTheNextChunk() {
        val target = ByteArrayOutputStream()
        val bytes = "abc".byteInputStream()
        assertThrows(CancellationException::class.java) {
            update.copy(bytes, target) { throw CancellationException() }
        }
        assertEquals(0, target.size())
        assertEquals(3, bytes.available())
    }

    @Test fun cancelledRequestsLeaveNoPartialApk() {
        val directory = temporary.newFolder()
        assertThrows(CancellationException::class.java) {
            update.fetch(directory) { throw CancellationException() }
        }
        assertEquals(0, directory.listFiles()?.size)
    }

    @Test fun retriesReuseTheVerifiedFileAndLimitTheCacheToOneRelease() {
        val directory = temporary.newFolder()
        directory.resolve("previous.apk").writeText("old")
        val cached = directory.resolve("${fields["sha256"]}.apk")
        cached.writeText("abc")
        assertEquals(cached, update.fetch(directory) {})
        assertEquals(listOf(cached), directory.listFiles()?.toList())
    }

    @Test fun checksBothIdentityAndReleaseBeforeHandingOffToAndroid() {
        update.verify(installed, candidate)
        for (invalid in listOf(
            candidate.copy(name = "app.another"),
            candidate.copy(version = "0.2.0"),
            candidate.copy(code = 31),
            candidate.copy(signers = emptySet()),
            candidate.copy(signers = setOf("other")),
            candidate.copy(signers = setOf("release", "other")),
        )) {
            assertThrows(IllegalArgumentException::class.java) { update.verify(installed, invalid) }
        }
    }

    @Test fun rejectsReinstallAndDowngrade() {
        for (code in listOf(30L, 31L)) {
            assertThrows(IllegalArgumentException::class.java) { update.verify(installed.copy(code = code), candidate) }
        }
    }
}
