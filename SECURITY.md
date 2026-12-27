# Security Policy

## Reporting a Vulnerability

Please do **not** report security vulnerabilities through public GitHub issues.

Instead, report them privately using **GitHub Security Advisories** on this repository (Security tab → Report a vulnerability), or contact the repository maintainer directly.

Please include:
- A clear description of the issue and potential impact
- Steps to reproduce or a minimal proof of concept
- The affected app version (from Settings → Version)

## Security & Privacy Scope

Ledger App is offline-first and private:
- All ledger data is stored locally on the device (`friends_data.json`, `settings.json`, `sync_meta.json`).
- Zero analytics, telemetry, or third-party tracking SDKs are included.
- Network access is restricted to:
  1. User-initiated OTA update checks/downloads against GitHub Releases (verified with SHA-256 checksums before install).
  2. Opt-in Google Drive `appDataFolder` sync using the minimal non-sensitive `drive.appdata` OAuth scope.

## Supported Versions

Only the latest published release on `main` receives security fixes and updates.
