<#
.SYNOPSIS
    Prints Android Debug and Release SHA-1 / SHA-256 fingerprints for Google Cloud OAuth setup.
.DESCRIPTION
    Local helper script for configuring Google Drive App Data sync on Android (com.koumori.ledger).
    Auto-creates the local debug keystore if missing, computes SHA-1 / SHA-256 fingerprints directly
    from the X.509 certificate (compatible with JDK 17+), and reads the release fingerprint from
    cached release APKs via apksigner.jar (falling back to android/key.properties when -DebugOnly is
    not specified). Never echoes passwords or secret values.
#>

param(
    [switch]$DebugOnly
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$keyPropsPath = Join-Path $repoRoot "android\key.properties"
$debugKeystoreDir = Join-Path $env:USERPROFILE ".android"
$debugKeystore = Join-Path $debugKeystoreDir "debug.keystore"
$releaseCacheDir = Join-Path $repoRoot ".release_cache"

function Find-Keytool {
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = New-Object System.Collections.ArrayList
    if (-not [string]::IsNullOrWhiteSpace($env:JAVA_HOME)) {
        [void]$candidates.Add((Join-Path $env:JAVA_HOME "bin\keytool.exe"))
    }

    $searchRoots = @(
        "C:\Program Files\Java",
        "C:\Program Files\Eclipse Adoptium",
        "C:\Program Files\Microsoft",
        "C:\Program Files\Android\Android Studio"
    )
    foreach ($root in $searchRoots) {
        if (Test-Path $root) {
            $found = Get-ChildItem -Path $root -Recurse -Filter "keytool.exe" -File -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending |
                Select-Object -First 1
            if ($found) {
                [void]$candidates.Add($found.FullName)
            }
        }
    }

    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    return $null
}

function Find-ApksignerJar {
    $sdkRoot = if (-not [string]::IsNullOrWhiteSpace($env:ANDROID_HOME)) {
        $env:ANDROID_HOME
    } else {
        "C:\Android\sdk"
    }
    $buildToolsDir = Join-Path $sdkRoot "build-tools"
    if (-not (Test-Path $buildToolsDir)) {
        return $null
    }
    $jar = Get-ChildItem -Path $buildToolsDir -Recurse -Filter "apksigner.jar" -File -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending |
        Select-Object -First 1
    if ($jar) { return $jar.FullName }
    return $null
}

function Format-ColonHex {
    param([Parameter(Mandatory = $true)][string]$Hex)
    $clean = ($Hex -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    $pairs = New-Object System.Collections.ArrayList
    for ($i = 0; $i + 1 -lt $clean.Length; $i += 2) {
        [void]$pairs.Add($clean.Substring($i, 2))
    }
    return ($pairs -join ":")
}

function Format-BytesColonHex {
    param([Parameter(Mandatory = $true)][byte[]]$Bytes)
    $hex = -join ($Bytes | ForEach-Object { $_.ToString("X2") })
    return (Format-ColonHex -Hex $hex)
}

function Read-PropertiesFile {
    param([string]$Path)
    $map = @{}
    foreach ($rawLine in Get-Content -Path $Path -Encoding UTF8) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) {
            continue
        }
        $eqIdx = $line.IndexOf('=')
        if ($eqIdx -lt 1) { continue }
        $key = $line.Substring(0, $eqIdx).Trim()
        $val = $line.Substring($eqIdx + 1).Trim()
        $map[$key] = $val
    }
    return $map
}

function Show-KeystoreFingerprints {
    param(
        [string]$Label,
        [string]$KeytoolExe,
        [string]$KeystorePath,
        [string]$Alias,
        [string]$StorePass
    )

    Write-Host "`n[$Label]" -ForegroundColor Cyan
    if (-not (Test-Path $KeystorePath)) {
        Write-Host "  Keystore not found (skipping)." -ForegroundColor Yellow
        return $false
    }

    $prevEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $certLines = & $KeytoolExe -exportcert -rfc -keystore $KeystorePath -alias $Alias -storepass $StorePass 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEAP
    }

    if ($exitCode -ne 0) {
        Write-Host "  Failed to export certificate (exit $exitCode)." -ForegroundColor Red
        return $false
    }

    $inCert = $false
    $b64Builder = New-Object System.Text.StringBuilder
    foreach ($line in $certLines) {
        $trimmed = "$line".Trim()
        if ($trimmed -eq "-----BEGIN CERTIFICATE-----") {
            $inCert = $true
            continue
        }
        if ($trimmed -eq "-----END CERTIFICATE-----") {
            $inCert = $false
            break
        }
        if ($inCert -and -not [string]::IsNullOrWhiteSpace($trimmed)) {
            [void]$b64Builder.Append($trimmed)
        }
    }

    $base64 = $b64Builder.ToString()
    if ([string]::IsNullOrWhiteSpace($base64)) {
        Write-Host "  Could not parse PEM certificate from keytool output." -ForegroundColor Yellow
        return $false
    }

    $certBytes = [Convert]::FromBase64String($base64)
    $sha1Hasher = [System.Security.Cryptography.SHA1]::Create()
    $sha256Hasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        $sha1 = Format-BytesColonHex -Bytes ($sha1Hasher.ComputeHash($certBytes))
        $sha256 = Format-BytesColonHex -Bytes ($sha256Hasher.ComputeHash($certBytes))
    } finally {
        $sha1Hasher.Dispose()
        $sha256Hasher.Dispose()
    }

    Write-Host "  SHA1: $sha1" -ForegroundColor Green
    Write-Host "  SHA256: $sha256" -ForegroundColor Green
    return $true
}

function Show-CachedApkFingerprints {
    param(
        [string]$Label,
        [string]$JavaExe,
        [string]$ApksignerJar,
        [string]$CacheDir
    )

    if (-not (Test-Path $CacheDir) -or -not (Test-Path $ApksignerJar) -or -not (Test-Path $JavaExe)) {
        return $false
    }

    $cachedApk = Get-ChildItem -Path $CacheDir -Recurse -Filter "*.apk" -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $cachedApk) {
        return $false
    }

    $prevEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & $JavaExe -jar $ApksignerJar verify --print-certs $cachedApk.FullName 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEAP
    }

    if ($exitCode -ne 0) {
        return $false
    }

    $sha1 = ""
    $sha256 = ""
    foreach ($line in $output) {
        $text = "$line"
        if ($text -match 'SHA-1 digest:\s*([0-9a-fA-F]+)') {
            $sha1 = Format-ColonHex -Hex $Matches[1]
        } elseif ($text -match 'SHA-256 digest:\s*([0-9a-fA-F]+)') {
            $sha256 = Format-ColonHex -Hex $Matches[1]
        }
    }

    if ([string]::IsNullOrWhiteSpace($sha1)) {
        return $false
    }

    Write-Host "`n[$Label] (from cached release APK: $($cachedApk.Name))" -ForegroundColor Cyan
    Write-Host "  SHA1: $sha1" -ForegroundColor Green
    if (-not [string]::IsNullOrWhiteSpace($sha256)) {
        Write-Host "  SHA256: $sha256" -ForegroundColor Green
    }
    return $true
}

$keytool = Find-Keytool
if (-not $keytool) {
    Write-Error "Could not locate keytool.exe. Install JDK / Android Studio or set JAVA_HOME."
    exit 1
}
$javaExe = Join-Path (Split-Path -Parent $keytool) "java.exe"
$apksignerJar = Find-ApksignerJar

Write-Host "=====================================================" -ForegroundColor DarkGray
Write-Host " Ledger App - Google Drive OAuth Fingerprint Helper" -ForegroundColor White
Write-Host "=====================================================" -ForegroundColor DarkGray
Write-Host "Package Name : com.koumori.ledger"
Write-Host "OAuth Scope  : https://www.googleapis.com/auth/drive.appdata"
Write-Host "Keytool      : $keytool"

# 1. Debug Keystore (auto-create standard Android debug keystore if missing)
if (-not (Test-Path $debugKeystore)) {
    if (-not (Test-Path $debugKeystoreDir)) {
        New-Item -ItemType Directory -Path $debugKeystoreDir -Force | Out-Null
    }
    Write-Host "`nCreating standard Android debug keystore..." -ForegroundColor DarkGray
    $prevEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $keytool -genkeypair -noprompt -keystore $debugKeystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" | Out-Null
        $genExit = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEAP
    }
    if ($genExit -ne 0) {
        Write-Error "Failed to create debug keystore (exit $genExit)."
        exit $genExit
    }
}

$debugOk = Show-KeystoreFingerprints `
    -Label "DEBUG" `
    -KeytoolExe $keytool `
    -KeystorePath $debugKeystore `
    -Alias "androiddebugkey" `
    -StorePass "android"

if (-not $debugOk) {
    exit 1
}

# 2. Release Certificate (prefer public cached APK via apksigner; fallback to android/key.properties)
$releaseShown = $false
if ($null -ne $apksignerJar) {
    $releaseShown = Show-CachedApkFingerprints `
        -Label "RELEASE" `
        -JavaExe $javaExe `
        -ApksignerJar $apksignerJar `
        -CacheDir $releaseCacheDir
}

if (-not $releaseShown -and -not $DebugOnly) {
    if (Test-Path $keyPropsPath) {
        $props = Read-PropertiesFile -Path $keyPropsPath
        $storeFileVal = $props["storeFile"]
        $storePassVal = $props["storePassword"]
        $aliasVal = $props["keyAlias"]

        if (-not [string]::IsNullOrWhiteSpace($storeFileVal) -and
            -not [string]::IsNullOrWhiteSpace($storePassVal) -and
            -not [string]::IsNullOrWhiteSpace($aliasVal)) {
            $storeFileVal = $storeFileVal -replace '\\\\', '\'
            $androidDir = Join-Path $repoRoot "android"
            $resolvedStore = if ([System.IO.Path]::IsPathRooted($storeFileVal)) {
                $storeFileVal
            } else {
                $appRelative = Join-Path (Join-Path $androidDir "app") $storeFileVal
                if (Test-Path $appRelative) {
                    $appRelative
                } else {
                    Join-Path $androidDir $storeFileVal
                }
            }

            $null = Show-KeystoreFingerprints `
                -Label "RELEASE" `
                -KeytoolExe $keytool `
                -KeystorePath $resolvedStore `
                -Alias $aliasVal `
                -StorePass $storePassVal
        } else {
            Write-Host "`n[RELEASE]`n  android/key.properties is missing storeFile, storePassword, or keyAlias." -ForegroundColor Yellow
        }
    } else {
        Write-Host "`n[RELEASE]`n  android/key.properties not found (skipping release fingerprint)." -ForegroundColor Yellow
    }
} elseif (-not $releaseShown -and $DebugOnly) {
    Write-Host "`n[RELEASE]`n  No cached release APK found (skipped due to -DebugOnly)." -ForegroundColor Yellow
}

Write-Host "`nNext: follow GOOGLE_DRIVE_SETUP.md to register these SHA-1 values in Google Cloud Console.`n" -ForegroundColor DarkGray
