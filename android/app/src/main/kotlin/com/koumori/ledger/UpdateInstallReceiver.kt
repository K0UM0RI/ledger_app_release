package com.koumori.ledger

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

class UpdateInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE
        )
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        val sessionId = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirmIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirmIntent == null) {
                    MainActivity.abandonSessionSafely(context, sessionId)
                    MainActivity.notifyInstallResult(
                        sessionId,
                        "FAILED",
                        "Android did not provide an install confirmation prompt."
                    )
                } else {
                    MainActivity.handleInstallConfirmation(context, confirmIntent, sessionId)
                }
            }

            PackageInstaller.STATUS_SUCCESS -> {
                MainActivity.notifyInstallResult(sessionId, "SUCCESS", null)
            }

            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                MainActivity.abandonSessionSafely(context, sessionId)
                MainActivity.notifyInstallResult(sessionId, "ABORTED", null)
            }

            else -> {
                MainActivity.abandonSessionSafely(context, sessionId)
                MainActivity.notifyInstallResult(
                    sessionId,
                    "FAILED",
                    resolveFailureMessage(status, message)
                )
            }
        }
    }

    private fun resolveFailureMessage(status: Int, rawMessage: String?): String {
        val summary = when (status) {
            PackageInstaller.STATUS_FAILURE_BLOCKED ->
                "Installation was blocked by Android or device policy."
            PackageInstaller.STATUS_FAILURE_CONFLICT ->
                "Installation conflicted with an existing app signature."
            PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                "This APK is not compatible with your device."
            PackageInstaller.STATUS_FAILURE_INVALID ->
                "The downloaded APK appears invalid or corrupted."
            PackageInstaller.STATUS_FAILURE_STORAGE ->
                "Not enough storage space to install this update."
            else ->
                "Installation failed."
        }
        val detail = rawMessage?.trim().orEmpty()
        return if (detail.isNotEmpty() && !summary.contains(detail, ignoreCase = true)) {
            "$summary ($detail)"
        } else {
            summary
        }
    }
}
