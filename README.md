# Ledger

> Simple, fast, and completely offline debt & IOU tracker for Android.

Ledger helps you easily track who owes you and who you owe with friends and family. No accounts, no ads, no trackers, and no internet connection required.

---

## Download Latest Version

Directly download the stable release APK:

### [Download ledger-v1.5.3-arm64-v8a.apk (Recommended)](https://github.com/K0UM0RI/ledger_app_release/releases/download/v1.5.3/ledger-v1.5.3-arm64-v8a.apk)

Need another architecture (`armeabi-v7a`, `x86_64`) or an older version? Browse **[GitHub Releases (v1.5.3)](https://github.com/K0UM0RI/ledger_app_release/releases/tag/v1.5.3)**.

---

## Installation Guide (Android)

1. Download **[ledger-v1.5.3-arm64-v8a.apk](https://github.com/K0UM0RI/ledger_app_release/releases/download/v1.5.3/ledger-v1.5.3-arm64-v8a.apk)** above (or choose your device architecture from [GitHub Releases](https://github.com/K0UM0RI/ledger_app_release/releases/tag/v1.5.3)).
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
- **PDF Statements**: Generate and share clean, paginated A4 PDF account statements (totals, running balances, and edit markers) directly via the standard Android share sheet.
- **Non-Destructive Accounting**: Accidental entries can be corrected repeatedly while preserving an immutable audit trail (`editHistory`) for full transparency.
- **Folded Settled Cycles**: Historical transactions automatically group and fold whenever a friend's running balance returns to `0.00 MAD`, keeping active debts front and center.
- **Built-in Quick Calculator**: Calculate split bills or multiple items inside a friend's window and pre-fill the transaction amount with one tap.
- **Data Export (View Data)**: Inspect and copy your full JSON ledger anytime directly from Settings.
- **Smart Delta In-App Updates**: Check for new releases directly from Settings using split-per-ABI APKs and compact binary delta patches.

---

## User Guide

### Adding Friends & Transactions
1. Tap the **+** button on the home screen to add a friend.
2. Tap on any friend's card to view their transaction history or switch to the **Calculator** tab.
3. Tap the add-transaction button to record an amount (specify whether you lent or borrowed money).
4. When a debt is paid off, tap **Settle Up** (handshake icon) to balance the account to `0.00 MAD`.

### Cloud Sync & Data Export
- **Google Drive Sync**: Go to **Settings** -> **Cloud Sync** to sign in and sync automatically across your devices using your hidden Google Drive App Data folder (`drive.appdata`).
- **View Data**: Go to **Settings** -> **View Data** to view and copy your full JSON backup.

---

## Privacy Policy

Ledger works offline-first and does **not** collect, track, sell, or share any personal information. By default, all data stays strictly on your device. If you opt in to Google Drive sync (**Settings -> Cloud Sync**), data is synced directly to your own hidden Google Drive App Data folder (`drive.appdata`) with zero developer access.

Read the full policy: [Privacy Policy](https://k0um0ri.github.io/ledger_app_release/privacy.html).

---

## License

This project is open source and available under the [MIT License](LICENSE).
