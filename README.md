# Ledger

> Simple, fast, and completely offline debt & IOU tracker for Android.

Ledger helps you easily track who owes you and who you owe with friends and family. No accounts, no ads, no trackers, and no internet connection required.

---

## Download Latest Version

Directly download the stable release APK:

### [Download ledger-v1.5.0-arm64-v8a.apk (Recommended)](https://github.com/K0UM0RI/ledger_app_release/releases/download/v1.5.0/ledger-v1.5.0-arm64-v8a.apk)

Need another architecture (`armeabi-v7a`, `x86_64`) or an older version? Browse **[GitHub Releases (v1.5.0)](https://github.com/K0UM0RI/ledger_app_release/releases/tag/v1.5.0)**.

---

## Installation Guide (Android)

1. Download **[ledger-v1.5.0-arm64-v8a.apk](https://github.com/K0UM0RI/ledger_app_release/releases/download/v1.5.0/ledger-v1.5.0-arm64-v8a.apk)** above (or choose your device architecture from [GitHub Releases](https://github.com/K0UM0RI/ledger_app_release/releases/tag/v1.5.0)).
2. Open the downloaded file on your Android phone.
3. If prompted:
   - Tap **Settings** when Android warns about installing from unknown sources.
   - Enable **Allow from this source**.
4. Tap **Install**.
5. Open Ledger and start tracking.

---

## Features

- **Fast & Lightweight**: Clean, responsive interface with instant search.
- **100% Offline-First & Private**: Works completely offline with zero tracking or telemetry. Network access is used only for optional Google Drive sync and user-initiated update checks.
- **Google Drive Cross-Device Sync (Optional)**: Automatic conflict-free two-way sync and cloud recovery snapshots stored privately in your own Google Drive hidden App Data folder.
- **Zero Ads**: Completely distraction-free and free forever.
- **Dark & Light Mode**: Automatically adapts or toggle your preference in Settings.
- **PDF Statements**: Generate and share clean, paginated PDF account statements (transactions, totals, and borrowed objects) directly via standard Android share sheet.
- **Non-Destructive Accounting**: Accidental entries can be corrected repeatedly while preserving an immutable audit trail (`editHistory`) for full authenticity.
- **Built-in Quick Calculator**: Calculate split bills or multiple items inside a friend's window and pre-fill the transaction amount with one tap.
- **Physical Object Tracker**: Track books, tools, and personal belongings borrowed or lent alongside monetary debt.
- **Full Data Portability**: Export and import your data anytime as transparent JSON backups with one-tap copy & paste.
- **Detailed History**: View sorted transaction histories and settle up balances with a single tap.
- **In-App Updates**: Check for new releases directly from Settings and update with one tap.

---

## User Guide

### Adding Friends & Transactions
1. Tap the **+** button on the home screen to add a friend.
2. Tap on any friend's card to view their transaction history.
3. Tap **Add Transaction** to record an amount (specify whether you lent money or borrowed money).
4. When a debt is paid off, tap **Settle Up** to balance the account.

### Backup & Restore
- **Export Backup**: Go to **Settings** -> **Export Data**. You can copy the JSON directly to your clipboard or save it.
- **Restore Backup**: Go to **Settings** -> **Import Data**. Paste your JSON backup to restore your friends and transactions. You can choose to **Merge** with existing records or **Replace** everything.

---

## Privacy Policy

Ledger works offline-first and does **not** collect, track, sell, or share any personal information. By default, all data stays strictly on your device. If you opt in to Google Drive sync (**Settings -> Cloud Sync**), data is synced directly to your own hidden Google Drive App Data folder (`drive.appdata`) with zero developer access.

Read the full policy: [Privacy Policy](https://k0um0ri.github.io/ledger_app_release/privacy.html).

---

## License

This project is open source and available under the [MIT License](LICENSE).
