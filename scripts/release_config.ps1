# release_config.ps1
# Shared configuration loader, template renderer, and path utilities for release scripts.

function Read-DotEnvFile {
    param([string]$Path)
    $map = @{}
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path $Path)) {
        return $map
    }

    foreach ($rawLine in Get-Content -Path $Path -Encoding UTF8) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) {
            continue
        }
        $eqIndex = $line.IndexOf('=')
        if ($eqIndex -lt 1) {
            continue
        }
        $key = $line.Substring(0, $eqIndex).Trim()
        $val = $line.Substring($eqIndex + 1).Trim()
        if ($val.Length -ge 2) {
            if (($val.StartsWith('"') -and $val.EndsWith('"')) -or ($val.StartsWith("'") -and $val.EndsWith("'"))) {
                $val = $val.Substring(1, $val.Length - 2)
            }
        }
        $map[$key] = $val
    }
    return $map
}

function Get-ConfigValue {
    param(
        [hashtable]$EnvMap,
        [string]$Key,
        [string]$Default = ""
    )
    $procVal = [System.Environment]::GetEnvironmentVariable($Key)
    if (-not [string]::IsNullOrWhiteSpace($procVal)) {
        return $procVal
    }
    if ($EnvMap.ContainsKey($Key) -and -not [string]::IsNullOrWhiteSpace($EnvMap[$Key])) {
        return $EnvMap[$Key]
    }
    return $Default
}

function Split-ConfigList {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) {
        return @()
    }
    return @(
        $Value -split ',' |
            ForEach-Object { $_.Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
}

function Resolve-ConfigPath {
    param(
        [string]$BaseDir,
        [string]$PathValue
    )
    if ([string]::IsNullOrWhiteSpace($PathValue)) {
        return ""
    }
    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return $PathValue
    }
    return Join-Path -Path $BaseDir -ChildPath $PathValue
}

function Resolve-GitExe {
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd -and -not [string]::IsNullOrWhiteSpace($cmd.Source)) {
        return $cmd.Source
    }
    $fallback = "C:\Program Files\Git\cmd\git.exe"
    if (Test-Path $fallback) {
        return $fallback
    }
    throw "Git executable not found. Install Git for Windows or add git.exe to PATH."
}

function Resolve-GhExe {
    $cmd = Get-Command gh -ErrorAction SilentlyContinue
    if ($cmd -and -not [string]::IsNullOrWhiteSpace($cmd.Source)) {
        return $cmd.Source
    }
    $fallback = "C:\Program Files\GitHub CLI\gh.exe"
    if (Test-Path $fallback) {
        return $fallback
    }
    throw "GitHub CLI (gh.exe) not found. Install GitHub CLI or add gh.exe to PATH."
}

function Render-TemplateText {
    param(
        [string]$Template,
        [hashtable]$Tokens
    )
    $result = $Template
    foreach ($key in $Tokens.Keys) {
        $placeholder = "{{$key}}"
        $replacement = if ($null -eq $Tokens[$key]) { "" } else { [string]$Tokens[$key] }
        $result = $result.Replace($placeholder, $replacement)
    }
    return $result
}

function Render-TemplateFile {
    param(
        [Parameter(Mandatory = $true)][string]$TemplatePath,
        [hashtable]$Tokens
    )
    if (-not (Test-Path $TemplatePath)) {
        throw "Template file not found: $TemplatePath"
    }
    $raw = [System.IO.File]::ReadAllText($TemplatePath, [System.Text.Encoding]::UTF8)
    return Render-TemplateText -Template $raw -Tokens $Tokens
}

function Restore-PreviousReleaseApks {
    param(
        [string]$ReleaseRepo,
        [string]$PrevVersion,
        [string]$ReleaseCacheDir,
        [Parameter(Mandatory = $true)][string]$DestDir,
        [bool]$AllowGitHubDownload = $true
    )

    if (Test-Path $DestDir) {
        Remove-Item -Path $DestDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $DestDir -Force | Out-Null

    # Priority 1: Local persistent cache (.release_cache/v<PrevVersion>)
    if (-not [string]::IsNullOrWhiteSpace($ReleaseCacheDir) -and -not [string]::IsNullOrWhiteSpace($PrevVersion)) {
        $versionCacheDir = Join-Path $ReleaseCacheDir "v$PrevVersion"
        if (Test-Path $versionCacheDir) {
            $cachedApks = @(Get-ChildItem -Path $versionCacheDir -Filter "*.apk" -File -ErrorAction SilentlyContinue)
            if ($cachedApks.Count -gt 0) {
                foreach ($apk in $cachedApks) {
                    Copy-Item -Path $apk.FullName -Destination (Join-Path $DestDir $apk.Name) -Force
                }
                return "cache"
            }
        }
    }

    # Priority 2: Download previous release APKs from GitHub Releases via native Windows gh CLI
    if ($AllowGitHubDownload -and -not [string]::IsNullOrWhiteSpace($ReleaseRepo) -and -not [string]::IsNullOrWhiteSpace($PrevVersion)) {
        $ghExe = Resolve-GhExe
        $prevEAP = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            & $ghExe release download "v$PrevVersion" --repo $ReleaseRepo --pattern "*.apk" --dir $DestDir --clobber 2>&1 | Out-Null
            $dlExit = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prevEAP
        }
        if ($dlExit -eq 0) {
            $downloadedApks = @(Get-ChildItem -Path $DestDir -Filter "*.apk" -File -ErrorAction SilentlyContinue)
            if ($downloadedApks.Count -gt 0) {
                return "github"
            }
        }
    }

    return "none"
}

function Save-ReleaseApkCache {
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseCacheDir,
        [Parameter(Mandatory = $true)][string]$Version,
        [string[]]$ApkPaths
    )

    if ($null -eq $ApkPaths -or $ApkPaths.Count -eq 0) {
        return
    }
    if (-not (Test-Path $ReleaseCacheDir)) {
        New-Item -ItemType Directory -Path $ReleaseCacheDir -Force | Out-Null
    }

    $targetDir = Join-Path $ReleaseCacheDir "v$Version"
    Get-ChildItem -Path $ReleaseCacheDir -Directory -Filter "v*" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -ne $targetDir } |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

    if (Test-Path $targetDir) {
        Remove-Item -Path $targetDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null

    foreach ($apkPath in $ApkPaths) {
        if (-not [string]::IsNullOrWhiteSpace($apkPath) -and (Test-Path $apkPath)) {
            $leaf = Split-Path -Leaf $apkPath
            Copy-Item -Path $apkPath -Destination (Join-Path $targetDir $leaf) -Force
        }
    }
}

function Build-GitHubReleaseBody {
    param(
        [Parameter(Mandatory = $true)][string]$Version,
        [int]$BuildNumber = 0,
        [string]$ReleaseNotes = "",
        [System.Collections.IDictionary]$ApksMetadata = $null,
        [array]$PatchesList = @(),
        [string]$UniversalApkPath = ""
    )

    $abiNotes = @{
        "arm64-v8a"   = "Recommended for most modern Android phones (64-bit ARM)"
        "armeabi-v7a" = "Older 32-bit ARM Android devices"
        "x86_64"      = "Android emulators / x86_64 devices"
    }

    $heading = if ($BuildNumber -gt 0) { "## Ledger v$Version (Build $BuildNumber)" } else { "## Ledger v$Version" }
    $summary = if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) { "Release v$Version." } else { $ReleaseNotes.Trim() }

    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add($heading)
    [void]$lines.Add("")
    [void]$lines.Add($summary)
    [void]$lines.Add("")
    [void]$lines.Add("### Downloads & Checksums (SHA-256)")
    [void]$lines.Add("")
    [void]$lines.Add("| File | Architecture | Size | SHA-256 |")
    [void]$lines.Add("| :--- | :--- | ---: | :--- |")

    if ($null -ne $ApksMetadata -and $ApksMetadata.Count -gt 0) {
        foreach ($abi in $ApksMetadata.Keys) {
            $entry = $ApksMetadata[$abi]
            $fileName = ([string]$entry.url -split '/')[-1]
            $sizeMB = "{0:N2} MB" -f ([double]$entry.size / 1MB)
            $sha = [string]$entry.sha256
            $note = if ($abiNotes.ContainsKey($abi)) { $abiNotes[$abi] } else { "Android APK" }
            [void]$lines.Add("| ``$fileName`` | $abi - $note | $sizeMB | ``$sha`` |")
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($UniversalApkPath) -and (Test-Path $UniversalApkPath)) {
        $item = Get-Item $UniversalApkPath
        $sizeMB = "{0:N2} MB" -f ($item.Length / 1MB)
        $sha = (Get-FileHash -Path $UniversalApkPath -Algorithm SHA256).Hash.ToLower()
        [void]$lines.Add("| ``$($item.Name)`` | universal - Universal APK (all Android devices) | $sizeMB | ``$sha`` |")
    }

    if ($null -ne $PatchesList -and $PatchesList.Count -gt 0) {
        [void]$lines.Add("")
        [void]$lines.Add("### Delta OTA Patches")
        [void]$lines.Add("")
        [void]$lines.Add("``.ldgpatch`` files are used automatically by the in-app OTA updater to minimize download size when updating from the previous version:")
        [void]$lines.Add("")
        [void]$lines.Add("| Patch File | Size | Target APK SHA-256 |")
        [void]$lines.Add("| :--- | ---: | :--- |")
        foreach ($patch in $PatchesList) {
            $patchFile = ([string]$patch.url -split '/')[-1]
            $patchMB = "{0:N2} MB" -f ([double]$patch.size / 1MB)
            $patchSha = [string]$patch.targetSha256
            [void]$lines.Add("| ``$patchFile`` | $patchMB | ``$patchSha`` |")
        }
    }

    return ($lines -join "`n") + "`n"
}

function Publish-GitHubRelease {
    param(
        [Parameter(Mandatory = $true)][string]$ReleaseRepo,
        [Parameter(Mandatory = $true)][string]$Tag,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $true)][string]$NotesFilePath,
        [string[]]$AssetPaths = @(),
        [bool]$IsLatest = $true
    )

    if (-not (Test-Path $NotesFilePath)) {
        throw "Release notes file not found: $NotesFilePath"
    }

    $ghExe = Resolve-GhExe
    $latestFlag = if ($IsLatest) { "--latest" } else { "--latest=false" }

    $validAssets = @()
    foreach ($asset in $AssetPaths) {
        if (-not [string]::IsNullOrWhiteSpace($asset) -and (Test-Path $asset)) {
            $validAssets += $asset
        }
    }

    $prevEAP = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $ghExe release view $Tag --repo $ReleaseRepo 2>&1 | Out-Null
        $exists = ($LASTEXITCODE -eq 0)

        if ($exists) {
            $output = & $ghExe release edit $Tag --repo $ReleaseRepo --title $Title --notes-file $NotesFilePath $latestFlag 2>&1
            $exitCode = $LASTEXITCODE
            if ($exitCode -eq 0 -and $validAssets.Count -gt 0) {
                $output = & $ghExe release upload $Tag @validAssets --repo $ReleaseRepo --clobber 2>&1
                $exitCode = $LASTEXITCODE
            }
        } else {
            $output = & $ghExe release create $Tag @validAssets --repo $ReleaseRepo --title $Title --notes-file $NotesFilePath $latestFlag 2>&1
            $exitCode = $LASTEXITCODE
        }
    } finally {
        $ErrorActionPreference = $prevEAP
    }

    if ($exitCode -ne 0) {
        $detail = ($output | ForEach-Object { "$_" }) -join "`n"
        throw "gh release failed for $Tag on $ReleaseRepo (exit $exitCode): $detail"
    }
}

function Get-ReleaseConfig {
    param(
        [string]$ScriptsDir,
        [string]$EnvFile = ""
    )

    if ([string]::IsNullOrWhiteSpace($ScriptsDir)) {
        $ScriptsDir = $PSScriptRoot
    }

    $resolvedEnvFile = if (-not [string]::IsNullOrWhiteSpace($EnvFile)) {
        $EnvFile
    } else {
        Join-Path $ScriptsDir ".env"
    }

    $envMap = Read-DotEnvFile -Path $resolvedEnvFile
    $defaultSourceDir = Split-Path -Parent $ScriptsDir
    $repoDirOverride = Get-ConfigValue -EnvMap $envMap -Key "REPO_DIR" -Default ""
    $sourceDir = if (-not [string]::IsNullOrWhiteSpace($repoDirOverride)) {
        $repoDirOverride
    } else {
        Get-ConfigValue -EnvMap $envMap -Key "SOURCE_DIR" -Default $defaultSourceDir
    }

    $apkSourceRel = Get-ConfigValue -EnvMap $envMap -Key "APK_SOURCE_REL" -Default "build\app\outputs\flutter-apk\app-release.apk"
    $keyPropsRel = Get-ConfigValue -EnvMap $envMap -Key "KEY_PROPERTIES_REL" -Default "android\key.properties"
    $keystoreRel = Get-ConfigValue -EnvMap $envMap -Key "KEYSTORE_REL" -Default "android\upload-keystore.jks"

    $readmeTemplateVal = Get-ConfigValue -EnvMap $envMap -Key "README_TEMPLATE_PATH" -Default "scripts\templates\README.md"
    $licenseTemplateVal = Get-ConfigValue -EnvMap $envMap -Key "LICENSE_TEMPLATE_PATH" -Default "scripts\templates\LICENSE"
    $releaseNotesFileVal = Get-ConfigValue -EnvMap $envMap -Key "RELEASE_NOTES_FILE" -Default ""
    $dartDefinesFileVal = Get-ConfigValue -EnvMap $envMap -Key "DART_DEFINES_FILE" -Default "scripts\local_defines.json"
    $snapshotRestoreEmail = Get-ConfigValue -EnvMap $envMap -Key "SNAPSHOT_RESTORE_EMAIL" -Default ""
    $releaseCacheVal = Get-ConfigValue -EnvMap $envMap -Key "RELEASE_CACHE_DIR" -Default ".release_cache"
    $publishGhRaw = (Get-ConfigValue -EnvMap $envMap -Key "PUBLISH_GITHUB_RELEASE" -Default "true").ToLower()

    $releaseRepo = Get-ConfigValue -EnvMap $envMap -Key "RELEASE_REPO" -Default "K0UM0RI/ledger_app_release"
    $downloadBaseUrl = (Get-ConfigValue -EnvMap $envMap -Key "RELEASE_DOWNLOAD_BASE_URL" -Default "https://github.com/K0UM0RI/ledger_app_release/releases/download/v{{VERSION}}").TrimEnd('/')

    $pipelineReleaseMsg = Get-ConfigValue -EnvMap $envMap -Key "PIPELINE_RELEASE_COMMIT_MSG_TEMPLATE" -Default ""
    if ([string]::IsNullOrWhiteSpace($pipelineReleaseMsg)) {
        $pipelineReleaseMsg = Get-ConfigValue -EnvMap $envMap -Key "RELEASE_COMMIT_MSG_TEMPLATE" -Default "Release v{{VERSION}} (Build {{BUILD_NUMBER}}) - {{RELEASE_NOTES}}"
    }

    return [PSCustomObject]@{
        EnvFile                          = $resolvedEnvFile
        EnvLoaded                        = (Test-Path $resolvedEnvFile)
        SourceDir                        = $sourceDir
        ReleaseRepo                      = $releaseRepo
        ReleaseCacheDir                  = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $releaseCacheVal
        PublishGitHubRelease             = ($publishGhRaw -notin @("0", "false", "no"))
        FlutterBin                       = Get-ConfigValue -EnvMap $envMap -Key "FLUTTER_BIN" -Default "flutter.bat"
        DartBin                          = Get-ConfigValue -EnvMap $envMap -Key "DART_BIN" -Default "dart.exe"
        AndroidSdkDir                    = Get-ConfigValue -EnvMap $envMap -Key "ANDROID_SDK_DIR" -Default ""
        ApkSourceRel                     = $apkSourceRel
        ApkSourcePath                    = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $apkSourceRel
        KeyPropertiesPath                = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $keyPropsRel
        KeystorePath                     = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $keystoreRel
        ReadmeTemplatePath               = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $readmeTemplateVal
        LicenseTemplatePath              = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $licenseTemplateVal
        ReleaseNotesFilePath             = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $releaseNotesFileVal
        DartDefinesFilePath              = Resolve-ConfigPath -BaseDir $sourceDir -PathValue $dartDefinesFileVal
        SnapshotRestoreEmail             = $snapshotRestoreEmail
        ApkNameTemplate                  = Get-ConfigValue -EnvMap $envMap -Key "APK_NAME_TEMPLATE" -Default "ledger-v{{VERSION}}.apk"
        DownloadBaseUrl                  = $downloadBaseUrl
        DefaultReleaseNotesTemplate      = Get-ConfigValue -EnvMap $envMap -Key "DEFAULT_RELEASE_NOTES" -Default "Ledger v{{VERSION}} - Fast & offline debt tracker with Nothing theme, JSON backup/restore, and in-app updates."
        CopyrightHolder                  = Get-ConfigValue -EnvMap $envMap -Key "COPYRIGHT_HOLDER" -Default "K0UM0RI"
        CopyrightYear                    = Get-ConfigValue -EnvMap $envMap -Key "COPYRIGHT_YEAR" -Default ([DateTime]::Now.Year.ToString())
        SecurityForbiddenFiles           = Split-ConfigList (Get-ConfigValue -EnvMap $envMap -Key "SECURITY_FORBIDDEN_FILES" -Default "*.jks,*.keystore,key.properties,local.properties,.env,local_defines.json")
        ReleaseBranch                    = Get-ConfigValue -EnvMap $envMap -Key "RELEASE_BRANCH" -Default "main"
        PipelineReleaseCommitMsgTemplate = $pipelineReleaseMsg
    }
}
