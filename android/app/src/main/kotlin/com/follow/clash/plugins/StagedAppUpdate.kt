package com.follow.clash.plugins

import android.Manifest
import android.app.DownloadManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Process
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.follow.clash.MainActivity
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.zip.ZipFile

internal object StagedAppUpdate {
    const val OPEN = "com.lie2srvv.network.OPEN_READY_UPDATE"
    private const val CHANNEL = "app_updates"
    private const val NOTICE = 1044
    private const val LIMIT = 512L * 1024 * 1024
    private val versionPattern = Regex("""[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}""")
    private val digestPattern = Regex("[a-f0-9]{64}")
    private fun prefs(c: Context) = c.getSharedPreferences("staged_update", Context.MODE_PRIVATE)
    private fun downloads(c: Context) = c.getSystemService(DownloadManager::class.java)
    private fun finalFile(c: Context): File {
        val digest = prefs(c).getString("digest", null)?.takeIf { digestPattern.matches(it) }.orEmpty()
        return File(c.noBackupFilesDir, "staged-update-$digest.apk")
    }
    private fun partial(c: Context) = File(c.noBackupFilesDir, "staged-update-verifying.apk")
    private fun notice(c: Context) = c.getSystemService(NotificationManager::class.java)
    fun activeId(c: Context) = prefs(c).getLong("id", -1)
    fun abis(): List<String> =
        (if (Process.is64Bit()) Build.SUPPORTED_64_BIT_ABIS else Build.SUPPORTED_32_BIT_ABIS).toList()

    @Suppress("DEPRECATION")
    private fun info(c: Context): PackageInfo = c.packageManager.getPackageInfo(c.packageName, signerFlags())
    private fun signerFlags() = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    @Suppress("DEPRECATION")
    private fun signers(i: PackageInfo) =
        (if (Build.VERSION.SDK_INT >= 28) i.signingInfo?.apkContentsSigners else i.signatures)
            ?.map { it.toCharsString() }?.toSet().orEmpty()
    @Suppress("DEPRECATION")
    private fun code(i: PackageInfo) = if (Build.VERSION.SDK_INT >= 28) i.longVersionCode else i.versionCode.toLong()

    private fun forget(c: Context) {
        val id = activeId(c)
        if (id >= 0) runCatching { downloads(c).remove(id) }
        finalFile(c).delete()
        prefs(c).edit().clear().commit()
        partial(c).delete()
        notice(c).cancel(NOTICE)
    }

    @Synchronized
    fun start(c: Context, version: String, name: String, digest: String, title: String, action: String, retry: Boolean): Map<String, Any?> {
        require(versionPattern.matches(version) && digestPattern.matches(digest))
        require(name == "LieNetwork.apk" || abis().any { name == "LieNetwork-$version-android-$it.apk" })
        val p = prefs(c)
        val current = state(c)
        val staged = current["version"] as? String
        if (staged != null && newer(staged, version)) return current
        if (current["version"] == version && p.getString("digest", "") == digest &&
            (current["state"] != "error" || !retry)) return current
        val installed = info(c)
        require(newer(version, installed.versionName.orEmpty()))
        forget(c)
        val url = Uri.Builder().scheme("https").authority("github.com")
            .appendPath("lie2srvv").appendPath("LieNetwork").appendPath("releases").appendPath("download")
            .appendPath("v$version").appendPath(name).build()
        val req = DownloadManager.Request(url).setTitle("LieNetwork $version")
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
        val id = downloads(c).enqueue(req)
        if (!p.edit().putLong("id",id).putString("version",version).putString("digest", digest)
                .putString("state","downloading").putString("title",title).putString("action", action)
                .putLong("base",code(installed)).commit()) {
            downloads(c).remove(id)
            error("Could not save update")
        }
        return state(c)
    }

    internal fun newer(a: String, b: String): Boolean {
        if (!versionPattern.matches(a) || !versionPattern.matches(b)) return false
        return a.split('.').map { it.toInt() }.zip(b.split('.').map { it.toInt() })
            .firstOrNull { (x,y) -> x != y }?.let { (x,y) -> x > y } == true
    }

    @Synchronized
    fun state(c: Context): Map<String, Any?> {
        val p = prefs(c)
        val version = p.getString("version", null) ?: return mapOf("state" to "idle")
        val installed = c.packageManager.getPackageInfo(c.packageName, 0)
        if (p.getLong("base", -1) != code(installed)) {
            forget(c)
            return mapOf("state" to "idle")
        }
        val state = p.getString("state","error")
        if (state == "ready" && !finalFile(c).isFile) fail(c,"missing")
        if (state == "downloading") {
            val id = activeId(c)
            val row = AppDownloadManager(c).query(id)
            when (row?.get("status")) {
                DownloadManager.STATUS_SUCCESSFUL -> verify(c, id)
                DownloadManager.STATUS_FAILED, null -> fail(c, when(row?.get("reason")) {
                    DownloadManager.ERROR_INSUFFICIENT_SPACE -> "storage"
                    else -> "download"
                })
                else -> return mapOf("state" to "downloading","version" to version,
                    "received" to row["received"],"total" to row["total"])
            }
        }
        if (p.getString("state", "") == "ready" && !p.getBoolean("posted", false)) {
            runCatching { notifyReady(c) }
        }
        return mapOf("state" to p.getString("state","error"),"version" to version,"error" to p.getString("error",null))
    }

    private fun fail(c: Context, reason: String) {
        prefs(c).edit().putString("state","error").putString("error",reason).commit()
        val id = activeId(c)
        if (id >= 0) runCatching { downloads(c).remove(id) }
        partial(c).delete()
        finalFile(c).delete()
        notice(c).cancel(NOTICE)
    }

    private class Rejected(val reason: String): Exception(reason)
    private fun check(ok: Boolean, reason: String) { if (!ok) throw Rejected(reason) }

    private fun verify(c: Context, id: Long) {
        val p = prefs(c)
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            val tmp = partial(c)
            val dm = downloads(c)
            val bytes = dm.openDownloadedFile(id).let { android.os.ParcelFileDescriptor.AutoCloseInputStream(it) }.use { input ->
                FileOutputStream(tmp).use { output ->
                    val buf = ByteArray(128 * 1024)
                    var size = 0L
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        size += n
                        check(size <= LIMIT, "invalid")
                        digest.update(buf,0,n)
                        output.write(buf,0,n)
                    }
                    output.fd.sync()
                    size
                }
            }
            check(bytes > 0 && digest.digest().joinToString("") { "%02x".format(it) } == p.getString("digest",null), "checksum")
            val installed = info(c)
            @Suppress("DEPRECATION")
            val apk = c.packageManager.getPackageArchiveInfo(tmp.absolutePath, signerFlags()) ?: throw Rejected("invalid")
            val compatible = ZipFile(tmp).use { zip ->
                abis().any { zip.getEntry("lib/$it/libflutter.so") != null }
            }
            rejectArchive(installed.packageName, signers(installed), code(installed), p.getString("version",null),
                apk.packageName, signers(apk), code(apk), apk.versionName, compatible)?.let { throw Rejected(it) }
            check(tmp.renameTo(finalFile(c)), "storage")
            check(p.edit().putString("state","ready").remove("error").commit(), "storage")
            runCatching { dm.remove(id) }
        } catch (e: Exception) {
            fail(c, (e as? Rejected)?.reason ?: if (e.message.orEmpty().contains("ENOSPC")) "storage" else "invalid")
            return
        }
    }

    internal fun rejectArchive(installedPackage: String, trusted: Set<String>, currentCode: Long,
                               requestedVersion: String?, apkPackage: String, actual: Set<String>, newCode: Long,
                               apkVersion: String?, compatible: Boolean): String? = when {
        apkPackage != installedPackage -> "package"
        actual.isEmpty() || trusted != actual -> "signer"
        newCode <= currentCode || apkVersion == null || apkVersion != requestedVersion -> "version"
        !compatible -> "abi"
        else -> null
    }

    @Synchronized
    fun readyFile(c: Context, expectedVersion: String): File? {
        val current = state(c)
        return finalFile(c).takeIf { current["state"] == "ready" && current["version"] == expectedVersion }
    }

    private fun notifyReady(c: Context) {
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(c,
                Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val p = prefs(c)
        val title = p.getString("title", null) ?: return
        val action = p.getString("action",null) ?: return
        if (Build.VERSION.SDK_INT >= 26) notice(c).createNotificationChannel(
            NotificationChannel(CHANNEL, "LieNetwork updates", NotificationManager.IMPORTANCE_DEFAULT))
        val intent = Intent(c, MainActivity::class.java).setAction(OPEN)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(c, NOTICE, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = NotificationCompat.Builder(c, CHANNEL)
            .setSmallIcon(com.follow.clash.service.R.drawable.ic_service)
            .setContentTitle(title).setContentText("LieNetwork " + p.getString("version",""))
            .setContentIntent(tap).addAction(0, action, tap).setAutoCancel(true).build()
        notice(c).notify(NOTICE, notification)
        p.edit().putBoolean("posted", true).commit()
    }
}
