package app.kumaanime

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import android.os.Process
import java.io.File
import java.io.OutputStream
import java.security.MessageDigest
import java.util.zip.ZipFile

internal class UpdateError(val code: String) : Exception(code)

internal fun verifyUpdate(valid: Boolean, code: String = "verification") {
    if (!valid) throw UpdateError(code)
}

private val digestFormat = Regex("[0-9a-f]{64}")
private val splitFormat = Regex("[A-Za-z0-9_-][A-Za-z0-9_.-]{0,239}")
private val apkMagic = byteArrayOf(0x50, 0x4b, 0x03, 0x04)
internal val patchMagic = "HDIFFSF20&\u0000".toByteArray()

internal data class Artifact(val size: Long, val sha256: String) {
    init {
        require(size > 0 && digestFormat.matches(sha256))
    }
}

internal fun Map<*, *>.artifact(prefix: String = ""): Artifact {
    val size = get(if (prefix.isEmpty()) "size" else "${prefix}Size")
    require(size is Int || size is Long)
    val hash = get(if (prefix.isEmpty()) "sha256" else "${prefix}Sha256") as String
    return Artifact((size as Number).toLong(), hash)
}

private fun ByteArray.hex(): String = buildString(size * 2) {
    val digits = "0123456789abcdef"
    for (byte in this@hex) {
        append(digits[(byte.toInt() and 255) ushr 4])
        append(digits[byte.toInt() and 15])
    }
}

/** Hash the actual bytes sent to the installer, not a separate read before staging. */
internal fun File.streamArtifact(
    buffer: ByteArray,
    expected: Artifact? = null,
    magic: ByteArray = apkMagic,
    output: OutputStream? = null,
    checkActive: () -> Unit = {},
): Artifact {
    val size = length()
    verifyUpdate(isFile && canonicalFile == this && size >= magic.size && (expected == null || size == expected.size))
    val hash = MessageDigest.getInstance("SHA-256")
    var total = 0L
    inputStream().use { input ->
        while (true) {
            checkActive()
            val count = input.read(buffer)
            if (count < 0) break
            if (total < magic.size) {
                val start = total.toInt()
                for (i in 0 until minOf(count, magic.size - start)) verifyUpdate(buffer[i] == magic[start + i])
            }
            total += count
            verifyUpdate(total <= size)
            hash.update(buffer, 0, count)
            output?.write(buffer, 0, count)
        }
    }
    val actual = Artifact(total, hash.digest().hex())
    verifyUpdate(total == size && (expected == null || actual == expected))
    return actual
}

@Suppress("DEPRECATION")
internal fun PackageInfo.code(): Long =
    if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()

@Suppress("DEPRECATION")
internal fun PackageInfo.signers(): Set<Signature> =
    if (Build.VERSION.SDK_INT >= 28) signingInfo?.apkContentsSigners?.toSet().orEmpty()
    else signatures?.toSet().orEmpty()

internal fun PackageInfo.signerDigest(): String? = signers().singleOrNull()?.let {
    MessageDigest.getInstance("SHA-256").digest(it.toByteArray()).hex()
}

internal class UpdateStaging(filesDir: File) {
    // Android can expose /data/data through /data/user/0. Resolve only the OS-owned
    // prefix; links introduced anywhere inside nova-updates must still be rejected.
    val root = File(filesDir.canonicalFile, "nova-updates")
    val apkDir = File(root, "apk")
    private val base = File(apkDir, "nova.apk")
    private val platformPath = File(filesDir, "nova-updates/apk/nova.apk").path

    fun checkedBase(path: Any?): File {
        verifyUpdate(path == platformPath || path == base.path)
        verifyUpdate(base.isFile && base.canonicalFile == base)
        return base
    }

    fun apk(artifact: Artifact) = File(apkDir, "${artifact.sha256}.apk")
}

@Suppress("DEPRECATION")
internal class NovaUpdateFiles(context: Context) {
    val packages = context.packageManager
    val packageName = context.packageName
    val staging by lazy { UpdateStaging(context.filesDir) }
    val signingFlags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
                       else PackageManager.GET_SIGNATURES

    fun installed() = packages.getPackageInfo(packageName, signingFlags)

    fun playDistribution(): Boolean {
        if (BuildConfig.NOVA_PLAY) return true
        return if (Build.VERSION.SDK_INT >= 30) {
            val source = packages.getInstallSourceInfo(packageName)
            source.installingPackageName == PLAY || source.initiatingPackageName == PLAY ||
                (Build.VERSION.SDK_INT >= 34 && source.updateOwnerPackageName == PLAY)
        } else {
            packages.getInstallerPackageName(packageName) == PLAY
        }
    }

    fun installedParts(info: PackageInfo = packages.getPackageInfo(packageName, 0)): Map<String, File> {
        val app = requireNotNull(info.applicationInfo)
        val names = info.splitNames.orEmpty()
        val paths = app.splitSourceDirs.orEmpty()
        verifyUpdate(names.size == paths.size, "incompatible")
        val parts = linkedMapOf("base" to File(app.sourceDir).canonicalFile)
        for (index in names.indices.sortedBy { names[it] }) {
            val name = names[index]
            verifyUpdate(splitFormat.matches(name) && name !in parts, "incompatible")
            parts[name] = File(paths[index]).canonicalFile
        }
        return parts
    }

    private val architecture: String
        get() {
            val abis = if (Process.is64Bit()) Build.SUPPORTED_64_BIT_ABIS else Build.SUPPORTED_32_BIT_ABIS
            return abis.firstOrNull() ?: "universal"
        }

    // The process ABI alone cannot distinguish a universal APK from a per-ABI
    // one. In a split installation the engine may be in a configuration APK.
    private val apkArchitecture by lazy {
        var abi: String? = null
        for (file in installedParts().values) {
            ZipFile(file).use { zip ->
                for (entry in zip.entries()) {
                    val name = entry.name
                    if (!name.startsWith("lib/") || !name.endsWith("/libflutter.so")) continue
                    val next = name.substringAfter('/').substringBefore('/')
                    if (abi != null && abi != next) return@lazy "universal"
                    abi = next
                }
            }
        }
        abi ?: architecture
    }

    private fun updaterVersion(): Int = try {
        NativePatchEngine.version()
    } catch (_: LinkageError) {
        // A missing ABI, loader or incompatible JNI build still supports full APK updates.
        0
    }

    fun platformInfo(): Map<String, String> {
        val info = installed()
        val play = playDistribution()
        val archive = try {
            if (play) architecture else apkArchitecture
        } catch (_: java.io.IOException) {
            null
        } catch (_: SecurityException) {
            null
        }
        return mapOf(
            "architecture" to architecture,
            "apkArchitecture" to (archive ?: architecture),
            "hasSplits" to (!info.splitNames.isNullOrEmpty()).toString(),
            "splitNames" to info.splitNames.orEmpty().sorted().joinToString(":"),
            "signerSha256" to info.signerDigest().orEmpty(),
            "updaterVersion" to (if (play || archive == null) 0 else updaterVersion()).toString(),
            "distribution" to if (play) "play" else "apk",
            "buildNumber" to info.code().toString(),
            "version" to info.versionName.orEmpty(),
            "packageName" to packageName,
        )
    }

    fun readInstalled(checkActive: () -> Unit): Map<String, Any> {
        verifyUpdate(!playDistribution(), "incompatible")
        val info = installed()
        val signer = info.signerDigest() ?: throw UpdateError("incompatible")
        val buffer = ByteArray(128 * 1024)
        return mapOf(
            "applicationId" to info.packageName,
            "version" to info.versionName.orEmpty(),
            "versionCode" to info.code(),
            "architecture" to apkArchitecture,
            "signerSha256" to signer,
            "parts" to installedParts(info).map { (name, file) ->
                val part = file.streamArtifact(buffer, checkActive = checkActive)
                mapOf("name" to name, "size" to part.size, "sha256" to part.sha256)
            },
        )
    }

    private companion object {
        const val PLAY = "com.android.vending"
    }
}
