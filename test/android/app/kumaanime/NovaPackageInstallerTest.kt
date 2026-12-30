package app.kumaanime

import android.content.pm.PackageInstaller
import java.io.File
import java.nio.file.Files
import java.security.MessageDigest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NovaPackageInstallerTest {
    @get:Rule val folder = TemporaryFolder()

    private fun linkedFilesDir(): File {
        val data = folder.newFolder("data", "data")
        val user = folder.newFolder("data", "user")
        Files.createSymbolicLink(user.resolve("0").toPath(), data.toPath())
        return user.resolve("0/app.kumaanime/files").apply { mkdirs() }
    }

    @Test fun verifiedApkCanBeStagedThroughAndroidUserZeroAlias() {
        val filesDir = linkedFilesDir()
        val directory = filesDir.resolve("nova-updates/apk").apply { mkdirs() }
        val apk = directory.resolve("nova.apk")
        val bytes = byteArrayOf(0x50, 0x4b, 0x03, 0x04, 1, 2, 3)
        apk.writeBytes(bytes)
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        val staging = UpdateStaging(filesDir)
        val output = java.io.ByteArrayOutputStream()
        val base = staging.checkedBase(apk.path)
        assertEquals(base, staging.checkedBase(apk.canonicalPath))
        base.streamArtifact(ByteArray(2), Artifact(bytes.size.toLong(), hash), output = output)
        assertArrayEquals(bytes, output.toByteArray())
        apk.appendBytes(byteArrayOf(4))
        assertThrows(UpdateError::class.java) { base.streamArtifact(ByteArray(8), Artifact(bytes.size.toLong(), hash)) }
    }

    @Test fun aliasesBelowThePrivateDirectoryAndSubstitutePathsAreRejected() {
        val filesDir = linkedFilesDir()
        val staging = UpdateStaging(filesDir)
        val other = folder.newFile("other.apk")
        val directory = filesDir.resolve("nova-updates/apk").apply { mkdirs() }
        val base = directory.resolve("nova.apk")
        base.writeText("staged")
        assertThrows(UpdateError::class.java) { staging.checkedBase(other.path) }
        assertThrows(UpdateError::class.java) { staging.checkedBase(directory.resolve("../apk/nova.apk").path) }
        Files.delete(base.toPath())
        Files.createSymbolicLink(base.toPath(), other.toPath())
        assertThrows(UpdateError::class.java) { staging.checkedBase(base.path) }
        Files.delete(base.toPath())
        Files.delete(directory.toPath())
        val linked = folder.newFolder("linked")
        linked.resolve("nova.apk").writeText("not staged by Nova")
        Files.createSymbolicLink(directory.toPath(), linked.toPath())
        assertThrows(UpdateError::class.java) { staging.checkedBase(base.path) }
    }

    @Test fun aSuccessfulSessionMustInstallTheExactExpectedBuildVersionAndSigner() {
        val expected = InstalledRelease(261230102, "5.0.261230.10", "a".repeat(64))
        assertEquals(true, expected.copy().matches(expected))
        val legacy = expected.copy(version = null, signer = null)
        assertEquals(true, expected.matches(legacy))
        assertEquals(false, expected.copy(build = expected.build + 10).matches(legacy))
        assertEquals(false, expected.matches(legacy.copy(version = expected.version)))
        for (actual in listOf(
            expected.copy(build = expected.build - 10), expected.copy(build = expected.build + 10),
            expected.copy(version = "5.0.261230.09"), expected.copy(signer = "b".repeat(64)),
            expected.copy(signer = null),
        )) assertEquals(false, actual.matches(expected))
    }

    @Test fun patchStreamRefusesApkBytesAndCompressedHeadersEvenWithTheirOwnChecksums() {
        for (bytes in listOf("PK\u0003\u0004signed package", "HDIFFSF20&zlib\u0000contents")) {
            val patch = folder.newFile()
            patch.writeText(bytes)
            val hash = MessageDigest.getInstance("SHA-256").digest(bytes.toByteArray()).joinToString("") { "%02x".format(it) }
            assertThrows(UpdateError::class.java) {
                patch.canonicalFile.streamArtifact(ByteArray(3), Artifact(patch.length(), hash), patchMagic)
            }
        }
    }

    @Test fun systemFailuresDoNotMasqueradeAsMissingPermissionOrSuccess() {
        assertNull(installError(PackageInstaller.STATUS_SUCCESS))
        assertEquals("cancelled", installError(PackageInstaller.STATUS_FAILURE_ABORTED))
        assertEquals("storage", installError(PackageInstaller.STATUS_FAILURE_STORAGE))
        assertEquals("installBlocked", installError(PackageInstaller.STATUS_FAILURE_BLOCKED))
        assertEquals("installConflict", installError(PackageInstaller.STATUS_FAILURE_CONFLICT))
        assertEquals("installIncompatible", installError(PackageInstaller.STATUS_FAILURE_INCOMPATIBLE))
        assertEquals("installInvalid", installError(PackageInstaller.STATUS_FAILURE_INVALID))
        assertEquals("install", installError(PackageInstaller.STATUS_FAILURE))
    }
}
