# Contributing to Ledger App

Thank you for contributing to Ledger App!

## Prerequisites

- Flutter SDK (`stable` channel)
- Dart SDK `^3.10.7`
- Android SDK / JDK 17 (if running on an Android device or emulator)

## Local Setup

```bash
git clone https://github.com/K0UM0RI/ledger_app_release.git
cd ledger_app_release
flutter pub get
flutter analyze
flutter test
flutter run
```

Debug builds work without any signing keys or secrets.

## Architecture & Design Rules

- **Offline-first & private**: Zero tracking, telemetry, or analytics. Network access is strictly limited to user-initiated OTA update checks/downloads and opt-in Google Drive `appDataFolder` sync.
- **Theme parity**: Every screen, widget, and dialog must support both **Dark Mode** (Nothing OS black + `#D71921` accent) and **Light Mode**. Use `LedgerColors` tokens from `lib/theme/ledger_theme.dart`.
- **Currency & sign convention**: Amounts are displayed in `MAD`. Positive (`+`, green) means they owe you (lent); negative (`-`, red) means you owe them (borrowed).
- **Non-destructive accounting**: Never delete transactions in place. Route edits through `Friend.correctTransaction` / `Transaction.correct` so `editHistory` preserves the full audit trail.
- **Zero-balance epsilon**: Treat `amountOwed.abs() < 0.005` as zero (`Friend.hasZeroBalance`) and snap near-zero balances to `0.0`.
- **Backward-compatible JSON**: Provide safe defaults in `fromJson` whenever adding persisted fields so existing backups load cleanly.
- **Inline dialog validation**: Show validation errors inline via `InputDecoration.errorText` inside modals/dialogs instead of snackbars hidden behind the dialog.

## Pull Request Workflow

1. Fork the repo and create a branch from `main`.
2. Make your changes and keep formatting clean (`dart format`).
3. Add or update tests in `test/` for new behavior or fixes.
4. Run `flutter analyze` and `flutter test` locally.
5. Open a pull request against `main` using the PR template. GitHub Actions CI will automatically run analyze, tests, and a debug Android build.
6. For UI changes, attach screenshots for both Dark Mode and Light Mode.

## Release Cadence & Versioning

Ledger uses **Release Drafter** (`.github/workflows/release-drafter.yml`) to keep a living draft GitHub Release updated automatically as PRs merge into `main`.

- **Minor (`1.X.0`) — Features & UI updates**: Batch on `main` and release every **2–4 weeks** (or per milestone).
- **Patch (`1.X.Y`) — Fixes & runtime dependency updates**: At most **1× per week**, or **immediately** for hotfixes (crashes, balance/accounting bugs, sync issues, updater failures).
- **No release needed**: Commits touching only CI, docs, templates, tests, or build/tooling ride along in the next app release.
- **Why batch?**: The in-app OTA updater generates binary delta patches (`.ldgpatch`) against the immediately preceding release. Fewer, well-batched releases keep patch hits high and reduce Android install prompts.
- **Pre-release check**: Run **Actions → Release → Run workflow** with `dry_run: true` first to smoke-test major UI changes on a physical Android device before publishing.
