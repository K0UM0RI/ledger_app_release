class AppConfig {
  /// Compile-time allow-listed email for showing Restore Cloud Snapshot in
  /// Settings. Configured locally via `scripts/local_defines.json` (gitignored)
  /// or `--dart-define=SNAPSHOT_RESTORE_EMAIL=...`.
  static const String snapshotRestoreEmail = String.fromEnvironment(
    'SNAPSHOT_RESTORE_EMAIL',
    defaultValue: '',
  );

  static bool canRestoreCloudSnapshots(
    String? email, {
    String? overrideAllowedEmail,
  }) {
    final allowed = (overrideAllowedEmail ?? snapshotRestoreEmail)
        .trim()
        .toLowerCase();
    if (allowed.isEmpty || email == null) return false;
    return email.trim().toLowerCase() == allowed;
  }
}
