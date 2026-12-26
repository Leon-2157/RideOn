package com.rideon.page_toko

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val updaterChannel = "com.rideon/app_updater"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getUpdateApkPath" -> {
                        val dir = File(cacheDir, "updates").apply { mkdirs() }
                        result.success(File(dir, "rideon-update.apk").absolutePath)
                    }
                    "getUpdatePatchPath" -> {
                        val dir = File(cacheDir, "updates").apply { mkdirs() }
                        result.success(File(dir, "rideon-update.patch").absolutePath)
                    }
                    "getDeviceAbi" -> {
                        result.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "")
                    }
                    "applyDeltaPatch" -> {
                        val patchPath = call.argument<String>("patchPath")
                        val outputPath = call.argument<String>("outputPath")
                        val expectedSha256 = call.argument<String>("expectedSha256")
                        if (patchPath.isNullOrBlank() || outputPath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "patchPath/outputPath is empty", null)
                            return@setMethodCallHandler
                        }
                        val oldApkPath = applicationInfo.sourceDir
                        Thread {
                            try {
                                val ok = ApkDeltaPatcher.apply(
                                    oldApkPath = oldApkPath,
                                    patchPath = patchPath,
                                    outputApkPath = outputPath,
                                    expectedSha256Hex = expectedSha256,
                                )
                                runOnUiThread { result.success(ok) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("PATCH_FAILED", e.message, null)
                                }
                            }
                        }.start()
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(launchApkInstaller(path))
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchApkInstaller(apkPath: String): Boolean {
        val apkFile = File(apkPath)
        if (!apkFile.exists()) {
            throw IllegalArgumentException("File APK tidak ditemukan: $apkPath")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(settingsIntent)
            return false
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.update_provider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return true
    }
}
