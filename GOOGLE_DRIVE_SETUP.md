# Google Drive Sync Setup (Android)

Ledger uses Google Drive's hidden **App Data Folder** (`drive.appdata` non-sensitive scope) via `google_sign_in` v6 (`play-services-auth`).  
No `google-services.json`, API keys, or client secrets are stored inside the repository or release APKs — Android authenticates using your package name (`com.koumori.ledger`) and signing certificate **SHA-1**.

---

## Step 1: Print Your Debug & Release SHA-1 Fingerprints

Run the local helper script from the project root:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\get_oauth_sha1.ps1
```

It reads your local debug keystore and `android/key.properties` release keystore and prints **only** the `SHA1` and `SHA256` fingerprints (never printing passwords or secrets).

---

## Step 2: Enable the Google Drive API

1. Open [Google Cloud Console](https://console.cloud.google.com/).
2. Create a project (e.g., `Ledger App Sync`) or select an existing one.
3. Go to **APIs & Services → Library**.
4. Search for **Google Drive API** and click **Enable**.

---

## Step 3: Configure the OAuth Consent Screen

1. Go to **Google Auth Platform → Branding / Consent Screen** (or **APIs & Services → OAuth consent screen**).
2. Choose **External** user type.
3. Fill in the required fields:
   - App name: `Ledger`
   - User support email & developer contact email: your email
4. Under **Scopes** (Data Access), add the single **non-sensitive** scope:
   - `https://www.googleapis.com/auth/drive.appdata`
5. Under **Test users**, add every Google account you plan to use while the app is in **Testing** mode (or publish the app later when ready — `drive.appdata` does not require Google's restricted-scope security audit).

---

## Step 4: Create Two Android OAuth 2.0 Client IDs

Go to **APIs & Services → Credentials → Create Credentials → OAuth client ID → Android**, and create:

1. **Ledger Android (Debug)**
   - Package name: `com.koumori.ledger`
   - SHA-1 certificate fingerprint: paste the **DEBUG** `SHA1` from Step 1.
2. **Ledger Android (Release)**
   - Package name: `com.koumori.ledger`
   - SHA-1 certificate fingerprint: paste the **RELEASE** `SHA1` from Step 1.

> **Tip:** Both clients can live in the same Google Cloud project. No changes to your app code or APK are required after registering them — wait ~2 minutes for Google's servers to propagate.

---

## Step 5: Connect Inside Ledger

1. Open Ledger on your Android device.
2. Tap the small cloud icon in the top-left of the Home screen (or go to **Settings → Cloud Sync**).
3. Tap **CONNECT** and select your Google account.
4. On a fresh device with existing Drive data, Ledger restores automatically.  
   If both the device and Drive already contain entries, Ledger prompts you to **Merge Both**, **Use Cloud**, or **Use This Device** (saving a recovery snapshot before any overwrite).

### Troubleshooting
- **Sign-in error code `10` (`DEVELOPER_ERROR`):** SHA-1 or package name (`com.koumori.ledger`) doesn't match the Android OAuth client for the build you installed (debug vs. release).
- **Access blocked / not verified:** Make sure your Google account is listed under **Test users** in the OAuth consent screen.
- **Keep signing files private:** Never commit `android/key.properties`, `android/upload-keystore.jks`, or `scripts/.env`.
