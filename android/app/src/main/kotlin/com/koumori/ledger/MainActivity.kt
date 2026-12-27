package com.koumori.ledger

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.lang.ref.WeakReference
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val updaterChannel = "com.koumori.ledger/updater"
    private val ioExecutor = Executors.newSingleThreadExecutor()

    companion object {
        @Volatile
        private var activeActivityRef: WeakReference<MainActivity>? = null

        @Volatile
        private var activeChannel: MethodChannel? = null

        @Volatile
        private var activeSessionId: Int = -1

        @Volatile
        private var ignoredSessionIds: Set<Int> = emptySet()

        private fun isStaleSession(sessionId: Int): Boolean {
            if (sessionId < 0) return false
            if (sessionId in ignoredSessionIds) return true
            return activeSessionId >= 0 && sessionId != activeSessionId
        }

        internal fun abandonSessionSafely(context: Context, sessionId: Int) {
            if (sessionId < 0) return
            ignoredSessionIds = ignoredSessionIds + sessionId
            runCatching {
                context.packageManager.packageInstaller.abandonSession(sessionId)
            }
        }

        internal fun handleInstallConfirmation(
            context: Context,
            confirmIntent: Intent,
            sessionId: Int
        ) {
            if (isStaleSession(sessionId)) return
            val activity = activeActivityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
            val launched = if (activity != null) {
                runCatching { activity.startActivity(confirmIntent) }.isSuccess
            } else {
                runCatching {
                    context.startActivity(
                        Intent(confirmIntent).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                }.isSuccess
            }
            if (!launched) {
                abandonSessionSafely(context, sessionId)
                notifyInstallResult(
                    sessionId,
                    "FAILED",
                    "Could not open Android package installer prompt."
                )
            }
        }

        internal fun notifyInstallResult(
            sessionId: Int,
            status: String,
            message: String?
        ) {
            if (isStaleSession(sessionId)) return
            activeSessionId = -1
            val activity = activeActivityRef?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }
            val channel = activeChannel
            if (activity != null && channel != null) {
                activity.runOnUiThread {
                    channel.invokeMethod(
                        "onInstallResult",
                        mapOf(
                            "status" to status,
                            "message" to (message ?: "")
                        )
                    )
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        activeActivityRef = WeakReference(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        activeActivityRef = WeakReference(this)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
        activeChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getDeviceAbi" -> {
                    val supportedAbis = Build.SUPPORTED_ABIS?.toList() ?: emptyList()
                    result.success(supportedAbis.firstOrNull() ?: "")
                }

                "canRequestPackageInstalls" -> {
                    val allowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                        packageManager.canRequestPackageInstalls()
                    result.success(allowed)
                }

                "openUnknownSourcesSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    } else {
                        result.success(true)
                    }
                }

                "getDeviceUpdateInfo" -> {
                    ioExecutor.execute {
                        try {
                            val supportedAbis = Build.SUPPORTED_ABIS?.toList() ?: emptyList()
                            val primaryAbi = supportedAbis.firstOrNull() ?: ""
                            val sourceApkPath = applicationInfo.sourceDir ?: ""
                            val installedSha256 =
                                if (sourceApkPath.isNotEmpty() && File(sourceApkPath).exists()) {
                                    sha256File(File(sourceApkPath))
                                } else {
                                    ""
                                }
                            val payload = mapOf(
                                "primaryAbi" to primaryAbi,
                                "supportedAbis" to supportedAbis,
                                "sourceApkPath" to sourceApkPath,
                                "installedApkSha256" to installedSha256
                            )
                            runOnUiThread { result.success(payload) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("DEVICE_INFO_ERROR", e.message, null)
                            }
                        }
                    }
                }

                "computeFileSha256" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARG", "Missing file path", null)
                        return@setMethodCallHandler
                    }
                    ioExecutor.execute {
                        try {
                            val file = File(path)
                            if (!file.exists()) {
                                runOnUiThread {
                                    result.error(
                                        "FILE_NOT_FOUND",
                                        "File does not exist: $path",
                                        null
                                    )
                                }
                                return@execute
                            }
                            val hash = sha256File(file)
                            runOnUiThread { result.success(hash) }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("HASH_ERROR", e.message, null)
                            }
                        }
                    }
                }

                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARG", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        try {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                        } catch (_: Exception) {
                        }
                        result.success("PERMISSION_REQUIRED")
                        return@setMethodCallHandler
                    }

                    val apkFile = File(path)
                    if (!apkFile.isFile) {
                        result.error("FILE_NOT_FOUND", "APK file not found: $path", null)
                        return@setMethodCallHandler
                    }

                    ioExecutor.execute {
                        val installer = packageManager.packageInstaller
                        var sessionId = -1
                        try {
                            val staleIds = installer.mySessions.mapTo(mutableSetOf()) { it.sessionId }
                            ignoredSessionIds = staleIds
                            activeSessionId = -1
                            staleIds.forEach { staleId ->
                                runCatching { installer.abandonSession(staleId) }
                            }

                            val params = PackageInstaller.SessionParams(
                                PackageInstaller.SessionParams.MODE_FULL_INSTALL
                            ).apply {
                                setAppPackageName(packageName)
                                setSize(apkFile.length())
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                    setRequireUserAction(
                                        PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED
                                    )
                                }
                            }

                            sessionId = installer.createSession(params)
                            activeSessionId = sessionId

                            installer.openSession(sessionId).use { session ->
                                FileInputStream(apkFile).use { input ->
                                    session.openWrite("base.apk", 0, apkFile.length()).use { output ->
                                        input.copyTo(output)
                                        session.fsync(output)
                                    }
                                }
                                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                                } else {
                                    PendingIntent.FLAG_UPDATE_CURRENT
                                }
                                val callbackIntent = PendingIntent.getBroadcast(
                                    this,
                                    sessionId,
                                    Intent(this, UpdateInstallReceiver::class.java),
                                    flags
                                )
                                session.commit(callbackIntent.intentSender)
                            }

                            runOnUiThread { result.success("SESSION_COMMITTED") }
                        } catch (e: Exception) {
                            activeSessionId = -1
                            if (sessionId >= 0) {
                                runCatching { installer.abandonSession(sessionId) }
                            }
                            runOnUiThread {
                                result.error("INSTALL_ERROR", e.message, null)
                            }
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (activeActivityRef?.get() === this) {
            activeActivityRef = null
            activeChannel = null
        }
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun sha256File(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        FileInputStream(file).use { input ->
            var read = input.read(buffer)
            while (read > 0) {
                digest.update(buffer, 0, read)
                read = input.read(buffer)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }
}
