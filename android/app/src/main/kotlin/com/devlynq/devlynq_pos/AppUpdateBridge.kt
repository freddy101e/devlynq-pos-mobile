package com.devlynq.devlynq_pos

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Settings → App updates: the app downloads the store's APK into cache/updates/
 * and hands it to Android's installer, which asks the user to confirm.
 */
class AppUpdateBridge(private val activity: Activity) {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installedVersion" -> result.success(
                activity.packageManager.getPackageInfo(activity.packageName, 0).versionName
            )
            "updatesDir" -> {
                val dir = File(activity.cacheDir, "updates")
                dir.mkdirs()
                result.success(dir.absolutePath)
            }
            "canInstall" -> result.success(canInstall())
            "openInstallSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    activity.startActivity(
                        Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
                    )
                }
                result.success(null)
            }
            "install" -> install(call, result)
            else -> result.notImplemented()
        }
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || activity.packageManager.canRequestPackageInstalls()

    private fun install(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")
        val file = path?.let { File(it) }
        val updates = File(activity.cacheDir, "updates").canonicalFile
        if (file == null || !file.isFile || file.canonicalFile.parentFile != updates) {
            result.error("NO_FILE", "The downloaded update is missing. Download it again.", null)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(intent)
            result.success(null)
        } catch (error: Exception) {
            result.error("INSTALL_FAILED", error.message ?: "Android could not open the installer.", null)
        }
    }
}
