<#
.SYNOPSIS
    Ledger App - Automated Release & Deployment Pipeline (Nothing OS WPF GUI).
.DESCRIPTION
    Launches a native dark-mode WPF dashboard window (Nothing OS aesthetic) that
    executes the 7-stage single-repo release pipeline in a background runspace while displaying:
      - Large live percentage counter & smooth progress bar
      - 7-stage step tracker with live status badges (WAIT / RUN / DONE / FAIL) & timings
      - Real-time sub-task telemetry (pub get, dart analyze, each unit test, Gradle tasks, AOT snapshot, git push)
      - Clean auto-scrolling activity stream
    Also mirrors output to build/pipeline_live.log for CLI / automated callers.
.PARAMETER BumpPatch
    Increments patch version in pubspec.yaml (e.g. 1.4.3 -> 1.4.4) and increments build number.
.PARAMETER BumpMinor
    Increments minor version in pubspec.yaml (e.g. 1.4.3 -> 1.5.0) and increments build number.
.PARAMETER SkipChecks
    Skips Stage 2 (flutter pub get, flutter analyze, and flutter test) if already run beforehand. Alias: -SkipTests.
.PARAMETER CheckOnly
    Runs ONLY flutter analyze and flutter test in a single call and exits without building the APK.
.PARAMETER AutoClose
    Automatically closes the GUI window 4 seconds after a successful release.
.PARAMETER NoGui
    Runs purely in the console without opening the WPF GUI window.
.PARAMETER ReleaseNotes
    Custom release notes to store in version.json and GitHub.
#>

param(
    [switch]$BumpPatch,
    [switch]$BumpMinor,
    [Alias("SkipTests")]
    [switch]$SkipChecks,
    [switch]$CheckOnly,
    [switch]$ChangedOnly,
    [string[]]$TestPaths = @(),
    [string]$TestName = "",
    [switch]$AutoClose,
    [switch]$NoGui,
    [switch]$GuiWorker,
    [string]$ReleaseNotes = "",
    [string]$EnvFile = ""
)

$ErrorActionPreference = "Stop"

$configHelperPath = Join-Path $PSScriptRoot "release_config.ps1"
. $configHelperPath
$config = Get-ReleaseConfig -ScriptsDir $PSScriptRoot -EnvFile $EnvFile

$repoDir = $config.SourceDir

if (-not (Test-Path "$repoDir\build")) {
    New-Item -ItemType Directory -Path "$repoDir\build" -Force | Out-Null
}
$liveLog = "$repoDir\build\pipeline_live.log"
$exitCodeFile = "$repoDir\build\pipeline_exit.code"

# ==============================================================================
# FAST CHECK-ONLY MODE (-CheckOnly): ANALYZE + TEST (supports targeted modes)
# ==============================================================================
if ($CheckOnly) {
    $flutterBin = $config.FlutterBin
    $analyzeTargets = @()
    $effectiveTestPaths = @()
    foreach ($tp in $TestPaths) {
        if (-not [string]::IsNullOrWhiteSpace($tp)) {
            $effectiveTestPaths += $tp.Trim()
        }
    }

    if ($ChangedOnly) {
        $prevEAP = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $gitExe = Resolve-GitExe
            $gitLines = @(& $gitExe -C $repoDir status --porcelain 2>$null)
            $gitExit = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prevEAP
        }

        if ($gitExit -ne 0) {
            Write-Host "Could not query git status; falling back to full analyze + test." -ForegroundColor Yellow
        } else {
            $changedDartFiles = New-Object System.Collections.Generic.List[string]
            foreach ($line in $gitLines) {
                $text = "$line"
                if ($text.Length -lt 4) { continue }
                $relPath = $text.Substring(3).Trim()
                if ($relPath -match ' -> ') {
                    $relPath = ($relPath -split ' -> ')[-1].Trim()
                }
                if ($relPath -like '*.dart') {
                    $fullPath = Join-Path $repoDir ($relPath -replace '/', '\')
                    if (Test-Path $fullPath) {
                        $normalized = ($relPath -replace '\\', '/')
                        if (-not $changedDartFiles.Contains($normalized)) {
                            [void]$changedDartFiles.Add($normalized)
                        }
                    }
                }
            }

            if ($changedDartFiles.Count -eq 0 -and $effectiveTestPaths.Count -eq 0 -and [string]::IsNullOrWhiteSpace($TestName)) {
                Write-Host "No modified .dart files found; nothing to analyze or test." -ForegroundColor Green
                exit 0
            }

            $analyzeTargets = @($changedDartFiles)

            if ($effectiveTestPaths.Count -eq 0) {
                $selectedTests = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
                foreach ($dartFile in $changedDartFiles) {
                    if ($dartFile -like 'test/*_test.dart') {
                        [void]$selectedTests.Add($dartFile)
                        continue
                    }
                    if ($dartFile -match 'drive_sync|storage_service\.dart|settings_screen\.dart|home_screen\.dart|^lib/models/') {
                        [void]$selectedTests.Add('test/drive_sync_test.dart')
                    }
                    if ($dartFile -match '^lib/models/|pdf_service\.dart|update_service\.dart|apk_delta\.dart|friend_details_screen\.dart|add_friend_dialog\.dart|home_screen\.dart|settings_screen\.dart|^lib/main\.dart') {
                        [void]$selectedTests.Add('test/widget_test.dart')
                    }
                }
                $effectiveTestPaths = @($selectedTests | Sort-Object)
            }
        }
    }

    if ($analyzeTargets.Count -gt 0) {
        Write-Host "=== [1/2] Running flutter analyze (targeted: $($analyzeTargets.Count) file(s)) ===" -ForegroundColor Cyan
        & $flutterBin analyze @analyzeTargets
    } else {
        Write-Host "=== [1/2] Running flutter analyze ===" -ForegroundColor Cyan
        & $flutterBin analyze
    }
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    if ($ChangedOnly -and $effectiveTestPaths.Count -eq 0 -and [string]::IsNullOrWhiteSpace($TestName)) {
        Write-Host "`n=== [2/2] No matching tests for changed files; skipping flutter test ===" -ForegroundColor Yellow
        exit 0
    }

    $testArgs = @("test")
    if (-not [string]::IsNullOrWhiteSpace($TestName)) {
        $testArgs += @("--plain-name", $TestName)
    }
    if ($effectiveTestPaths.Count -gt 0) {
        $testArgs += $effectiveTestPaths
    }

    $label = if ($effectiveTestPaths.Count -gt 0 -or -not [string]::IsNullOrWhiteSpace($TestName)) {
        "targeted: $($testArgs -join ' ')"
    } else {
        "full suite"
    }
    Write-Host "`n=== [2/2] Running flutter test ($label) ===" -ForegroundColor Cyan
    & $flutterBin @testArgs
    exit $LASTEXITCODE
}

# ==============================================================================
# PARENT LAUNCHER: SPAWNS STA WPF GUI PROCESS & STREAMS LOG TO CALLER
# ==============================================================================
if (-not $GuiWorker -and -not $NoGui) {
    if (Test-Path $liveLog) { Remove-Item $liveLog -Force -ErrorAction SilentlyContinue }
    if (Test-Path $exitCodeFile) { Remove-Item $exitCodeFile -Force -ErrorAction SilentlyContinue }

    $argList = @(
        "powershell.exe",
        "-STA",
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$PSCommandPath`"",
        "-GuiWorker"
    )
    if ($AutoClose) { $argList += "-AutoClose" }
    if ($BumpPatch) { $argList += "-BumpPatch" }
    if ($BumpMinor) { $argList += "-BumpMinor" }
    if ($SkipChecks) { $argList += "-SkipChecks" }
    if (-not [string]::IsNullOrWhiteSpace($ReleaseNotes)) {
        $escapedNotes = $ReleaseNotes -replace '"', '\"'
        $argList += "-ReleaseNotes"
        $argList += "`"$escapedNotes`""
    }
    if (-not [string]::IsNullOrWhiteSpace($EnvFile)) {
        $escapedEnv = $EnvFile -replace '"', '\"'
        $argList += "-EnvFile"
        $argList += "`"$escapedEnv`""
    }

    Write-Host "Opening Ledger Release Pipeline GUI..." -ForegroundColor Cyan
    $proc = Start-Process -FilePath "conhost.exe" -ArgumentList ($argList -join " ") -PassThru

    $lastCount = 0
    while (-not $proc.HasExited) {
        if (Test-Path $liveLog) {
            $lines = @(Get-Content $liveLog -ErrorAction SilentlyContinue)
            if ($lines.Count -gt $lastCount) {
                $lines[$lastCount..($lines.Count - 1)] | ForEach-Object { Write-Host $_ }
                $lastCount = $lines.Count
            }
        }
        Start-Sleep -Milliseconds 300
    }
    if (Test-Path $liveLog) {
        $lines = @(Get-Content $liveLog -ErrorAction SilentlyContinue)
        if ($lines.Count -gt $lastCount) {
            $lines[$lastCount..($lines.Count - 1)] | ForEach-Object { Write-Host $_ }
        }
    }

    $finalExit = 0
    if (Test-Path $exitCodeFile) {
        $finalExit = [int](Get-Content $exitCodeFile -Raw).Trim()
    } elseif ($proc.ExitCode -ne 0) {
        $finalExit = $proc.ExitCode
    }
    exit $finalExit
}

# ==============================================================================
# CORE PIPELINE WORKER SCRIPTBLOCK (RUNS IN BACKGROUND RUNSPACE OR CONSOLE)
# ==============================================================================
$PipelineWorkerScript = {
    param(
        [PSCustomObject]$Config,
        [string]$ConfigHelperPath,
        [bool]$BumpPatch,
        [bool]$BumpMinor,
        [bool]$SkipTests,
        [string]$ReleaseNotes,
        [string]$LiveLog,
        [string]$ExitCodeFile,
        $EventQueue
    )

    $ErrorActionPreference = "Stop"
    . $ConfigHelperPath

    $RepoDir = $Config.SourceDir
    $flutterBin = $Config.FlutterBin
    $dartBin = $Config.DartBin
    if (-not $env:ANDROID_HOME -and -not [string]::IsNullOrWhiteSpace($Config.AndroidSdkDir) -and (Test-Path $Config.AndroidSdkDir)) {
        $env:ANDROID_HOME = $Config.AndroidSdkDir
        $env:ANDROID_SDK_ROOT = $Config.AndroidSdkDir
    }

    $script:Pct = 0

    function Emit-Event {
        param(
            [string]$Type,
            [int]$Percent = -1,
            [int]$StepIndex = 0,
            [string]$StepState = "",
            [string]$Status = "",
            [string]$Detail = "",
            [string]$Version = "",
            [string]$LogLine = "",
            [string]$LogLevel = "INFO"
        )
        if ($Percent -gt $script:Pct) {
            $script:Pct = [math]::Min(100, $Percent)
        }
        if ($LogLine) {
            $pctStr = $script:Pct.ToString().PadLeft(3)
            $formatted = "[$pctStr%] $LogLine"
            Add-Content -Path $LiveLog -Value $formatted -Encoding UTF8 -ErrorAction SilentlyContinue
        }
        if ($null -ne $EventQueue) {
            $EventQueue.Enqueue([PSCustomObject]@{
                Type      = $Type
                Percent   = $script:Pct
                StepIndex = $StepIndex
                StepState = $StepState
                Status    = $Status
                Detail    = $Detail
                Version   = $Version
                LogLine   = $LogLine
                LogLevel  = $LogLevel
            })
        }
    }

    function Start-Stage {
        param([int]$Index, [int]$Percent, [string]$Title, [string]$Detail)
        Emit-Event -Type "STEP" -StepIndex $Index -StepState "RUN" -Percent $Percent -Status $Title -Detail $Detail -LogLine "=== $Title ===" -LogLevel "STEP"
    }

    function Complete-Stage {
        param([int]$Index, [int]$Percent, [string]$Summary)
        Emit-Event -Type "STEP" -StepIndex $Index -StepState "DONE" -Percent $Percent -Detail $Summary -LogLine "[OK] $Summary" -LogLevel "SUCCESS"
    }

    function Fail-Pipeline {
        param([int]$Index, [string]$Message)
        Emit-Event -Type "FAIL" -StepIndex $Index -StepState "FAIL" -Status "PIPELINE FAILED" -Detail $Message -LogLine "[FAILED] $Message" -LogLevel "ERROR"
        [System.IO.File]::WriteAllText($ExitCodeFile, "1")
        throw $Message
    }

    $currentStage = 1
    try {
        # ----------------------------------------------------
        # STAGE 1: PRE-FLIGHT & VERSION
        # ----------------------------------------------------
        Start-Stage -Index 1 -Percent 2 -Title "1/7  Pre-flight & Version Verification" -Detail "Checking Flutter SDK, Dart SDK, signing keys & CLI tools..."

        if (-not (Test-Path $flutterBin)) { Fail-Pipeline -Index 1 -Message "Flutter SDK not found at $flutterBin" }
        if (-not (Test-Path $dartBin)) { Fail-Pipeline -Index 1 -Message "Dart SDK not found at $dartBin" }
        if (-not (Test-Path $Config.KeyPropertiesPath)) { Fail-Pipeline -Index 1 -Message "Signing properties missing at $($Config.KeyPropertiesPath)" }
        if (-not (Test-Path $Config.KeystorePath)) { Fail-Pipeline -Index 1 -Message "Signing keystore missing at $($Config.KeystorePath)" }
        try {
            $null = Resolve-GitExe
        } catch {
            Fail-Pipeline -Index 1 -Message $_.Exception.Message
        }
        if ($Config.PublishGitHubRelease) {
            try {
                $null = Resolve-GhExe
            } catch {
                Fail-Pipeline -Index 1 -Message "GitHub CLI (gh.exe) not found. Install gh or set PUBLISH_GITHUB_RELEASE=false."
            }
        }

        $pubspecPath = "$RepoDir\pubspec.yaml"
        $pubspecRaw = Get-Content $pubspecPath -Raw
        $versionMatch = [regex]::Match($pubspecRaw, 'version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)')
        if (-not $versionMatch.Success) { Fail-Pipeline -Index 1 -Message "Could not parse version in pubspec.yaml" }

        $major = [int]$versionMatch.Groups[1].Value
        $minor = [int]$versionMatch.Groups[2].Value
        $patch = [int]$versionMatch.Groups[3].Value
        $build = [int]$versionMatch.Groups[4].Value

        if ($BumpMinor) {
            $minor++; $patch = 0; $build++
            $newVersionStr = "$major.$minor.$patch+$build"
            $pubspecRaw = [regex]::Replace($pubspecRaw, 'version:\s*[^\r\n]+', "version: $newVersionStr")
            [System.IO.File]::WriteAllText($pubspecPath, $pubspecRaw, [System.Text.Encoding]::UTF8)
        } elseif ($BumpPatch) {
            $patch++; $build++
            $newVersionStr = "$major.$minor.$patch+$build"
            $pubspecRaw = [regex]::Replace($pubspecRaw, 'version:\s*[^\r\n]+', "version: $newVersionStr")
            [System.IO.File]::WriteAllText($pubspecPath, $pubspecRaw, [System.Text.Encoding]::UTF8)
        }

        $currentVersion = "$major.$minor.$patch"
        $currentBuild = $build
        Emit-Event -Type "VERSION" -Percent 8 -Version "v$currentVersion+$currentBuild" -Detail "Target release: v$currentVersion (Build $currentBuild)"
        Complete-Stage -Index 1 -Percent 9 -Summary "Target v$currentVersion+$currentBuild verified"

        # ----------------------------------------------------
        # STAGE 2: QUALITY & TESTS (flutter analyze + flutter test)
        # ----------------------------------------------------
        $currentStage = 2
        $oldEAP = $ErrorActionPreference
        if (-not $SkipTests) {
            Start-Stage -Index 2 -Percent 10 -Title "2/7  Flutter Analyze & Automated Tests" -Detail "Resolving dependencies (flutter pub get)..."

            $ErrorActionPreference = "Continue"
            & $flutterBin pub get 2>&1 | ForEach-Object {
                $line = "$_"
                if ($line -match 'Resolving dependencies') {
                    Emit-Event -Type "PROGRESS" -Percent 12 -Detail "pub get: Resolving package graph..."
                } elseif ($line -match 'Got dependencies!') {
                    Emit-Event -Type "PROGRESS" -Percent 15 -Detail "pub get: Dependencies locked" -LogLine "Dependencies resolved (flutter pub get)"
                }
            }
            $pubExit = $LASTEXITCODE
            $ErrorActionPreference = $oldEAP
            if ($pubExit -ne 0) { Fail-Pipeline -Index 2 -Message "flutter pub get failed ($pubExit)" }

            Emit-Event -Type "PROGRESS" -Percent 17 -Detail "Running static analysis (flutter analyze)..."
            $ErrorActionPreference = "Continue"
            & $flutterBin analyze 2>&1 | ForEach-Object {
                $line = "$_"
                if ($line -match 'No issues found!') {
                    Emit-Event -Type "PROGRESS" -Percent 21 -Detail "flutter analyze: 0 issues found" -LogLine "Static analysis clean (0 issues)"
                } elseif ($line -match 'error -|warning -|info -') {
                    Emit-Event -Type "PROGRESS" -LogLine $line -LogLevel "WARN"
                }
            }
            $analyzeExit = $LASTEXITCODE
            $ErrorActionPreference = $oldEAP
            if ($analyzeExit -ne 0) { Fail-Pipeline -Index 2 -Message "flutter analyze reported issues!" }

            Emit-Event -Type "PROGRESS" -Percent 22 -Detail "Running unit & widget tests (flutter test)..."
            Remove-Item -Path "$RepoDir\build\unit_test_assets" -Recurse -Force -ErrorAction SilentlyContinue
            $ErrorActionPreference = "Continue"
            $testTotal = 0
            & $flutterBin test 2>&1 | ForEach-Object {
                $line = "$_"
                if ($line -match '^\d+:\d+\s+\+(\d+):\s*(.*)') {
                    $testNum = [int]$Matches[1]
                    $testDesc = $Matches[2].Trim()
                    $testTotal = $testNum
                    $testPct = 22 + [math]::Min(11, $testNum)
                    Emit-Event -Type "PROGRESS" -Percent $testPct -Detail "Test #$testNum : $testDesc" -LogLine "PASS #$testNum : $testDesc"
                } elseif ($line -match '(EXCEPTION CAUGHT|Expected:|Actual:|Test failed|\-\d+:)') {
                    Emit-Event -Type "PROGRESS" -LogLine $line.Trim() -LogLevel "ERROR"
                }
            }
            $testExit = $LASTEXITCODE
            $ErrorActionPreference = $oldEAP
            if ($testExit -ne 0) { Fail-Pipeline -Index 2 -Message "Automated test suite failed!" }
            Complete-Stage -Index 2 -Percent 34 -Summary "0 lint issues, $testTotal tests passed"
        } else {
            Start-Stage -Index 2 -Percent 10 -Title "2/7  Flutter Analyze & Automated Tests" -Detail "Skipping analyze & tests (-SkipChecks enabled)..."
            Complete-Stage -Index 2 -Percent 34 -Summary "Skipped (-SkipChecks enabled)"
        }

        # ----------------------------------------------------
        # STAGE 3: BUILD SIGNED RELEASE APK
        # ----------------------------------------------------
        $currentStage = 3
        Start-Stage -Index 3 -Percent 35 -Title "3/7  Compiling Signed Release APKs" -Detail "Stopping Gradle daemons & cleaning stale build caches..."

        try {
            $ErrorActionPreference = "Continue"
            & "$RepoDir\android\gradlew.bat" --stop 2>&1 | Out-Null
            Start-Sleep -Milliseconds 800
            Get-ChildItem -Path "$RepoDir\build" -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notin @("pipeline_live.log", "pipeline_exit.code") } |
                ForEach-Object {
                    Remove-Item -Path $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                }
        } catch {} finally {
            $ErrorActionPreference = $oldEAP
        }

        Emit-Event -Type "PROGRESS" -Percent 38 -Detail "Starting Gradle split-per-ABI assembleRelease..." -LogLine "Cleared stale build caches; starting split-per-ABI assembleRelease"
        $buildEvents = 0
        $gradleTasks = 0
        $lastTask = ""

        $buildArgs = @("build", "apk", "--release", "--split-per-abi", "-v")
        if (-not [string]::IsNullOrWhiteSpace($Config.DartDefinesFilePath) -and (Test-Path $Config.DartDefinesFilePath)) {
            $buildArgs += "--dart-define-from-file=$($Config.DartDefinesFilePath)"
        } elseif (-not [string]::IsNullOrWhiteSpace($Config.SnapshotRestoreEmail)) {
            $buildArgs += "--dart-define=SNAPSHOT_RESTORE_EMAIL=$($Config.SnapshotRestoreEmail)"
        }

        $ErrorActionPreference = "Continue"
        & $flutterBin @buildArgs 2>&1 | ForEach-Object {
            $line = "$_"
            $clean = $line -replace '^\[\s*(\+\d+\s*ms|\s*)\]\s*', ''

            if ($clean -match '^>\s*Task\s+(:[^\s]+)') {
                $taskName = $Matches[1]
                if ($taskName -ne $lastTask) {
                    $lastTask = $taskName
                    $gradleTasks++
                    $buildEvents += 2
                    $calcPct = 38 + [math]::Min(36, [math]::Floor(36.0 * (1.0 - [math]::Exp(-$buildEvents / 180.0))))
                    Emit-Event -Type "PROGRESS" -Percent $calcPct -Detail "Gradle ($gradleTasks): $taskName" -LogLine "Task $taskName"
                }
            }
            elseif ($clean -match 'Evaluating project|All projects evaluated') {
                $buildEvents += 2
                $calcPct = 38 + [math]::Min(36, [math]::Floor(36.0 * (1.0 - [math]::Exp(-$buildEvents / 180.0))))
                Emit-Event -Type "PROGRESS" -Percent $calcPct -Detail $clean.Trim()
            }
            elseif ($clean -match 'Downloading (https?://[^\s]+)') {
                $artifact = ($Matches[1] -split '/')[-1]
                $buildEvents++
                $calcPct = 38 + [math]::Min(36, [math]::Floor(36.0 * (1.0 - [math]::Exp(-$buildEvents / 180.0))))
                Emit-Event -Type "PROGRESS" -Percent $calcPct -Detail "Downloading: $artifact"
            }
            elseif ($clean -match 'gen_snapshot|kernel_snapshot') {
                $buildEvents += 4
                $calcPct = 38 + [math]::Min(36, [math]::Floor(36.0 * (1.0 - [math]::Exp(-$buildEvents / 180.0))))
                Emit-Event -Type "PROGRESS" -Percent $calcPct -Detail "Compiling Dart AOT native machine code..."
            }
            elseif ($clean -match 'Font asset .* was tree-shaken') {
                $buildEvents += 3
                $calcPct = 38 + [math]::Min(36, [math]::Floor(36.0 * (1.0 - [math]::Exp(-$buildEvents / 180.0))))
                Emit-Event -Type "PROGRESS" -Percent $calcPct -Detail "Tree-shaking Material icons..." -LogLine $clean.Trim()
            }
            elseif ($clean -match '(FAILURE:|What went wrong:|Caused by:|Execution failed for task)') {
                Emit-Event -Type "PROGRESS" -LogLine $clean.Trim() -LogLevel "ERROR"
            }
        }
        $buildExitCode = $LASTEXITCODE
        $ErrorActionPreference = $oldEAP

        if ($buildExitCode -ne 0) { Fail-Pipeline -Index 3 -Message "Gradle assembleRelease failed (exit $buildExitCode)" }

        $apkOutputDir = Split-Path -Parent $Config.ApkSourcePath
        $targetAbis = @("arm64-v8a", "armeabi-v7a", "x86_64")
        $builtAbis = [ordered]@{}
        foreach ($abi in $targetAbis) {
            $abiApkPath = Join-Path $apkOutputDir "app-$abi-release.apk"
            if (Test-Path $abiApkPath) {
                $item = Get-Item $abiApkPath
                if ($item.Length -lt 5MB) {
                    Fail-Pipeline -Index 3 -Message "Split APK ($abi) size abnormally small ($([math]::Round($item.Length / 1MB, 2)) MB)"
                }
                $builtAbis[$abi] = $abiApkPath
            }
        }
        if ($builtAbis.Count -eq 0) {
            Fail-Pipeline -Index 3 -Message "No split release APKs found in $apkOutputDir"
        }

        $primaryAbi = if ($builtAbis.Contains("arm64-v8a")) { "arm64-v8a" } else { @($builtAbis.Keys)[0] }
        $primaryApkItem = Get-Item $builtAbis[$primaryAbi]
        $apkSizeMB = [math]::Round($primaryApkItem.Length / 1MB, 2)
        Complete-Stage -Index 3 -Percent 75 -Summary "Split APKs built ($($builtAbis.Count) ABIs, $primaryAbi $apkSizeMB MB, $gradleTasks tasks)"

        # ----------------------------------------------------
        # STAGE 4: STAGE RELEASE APKS & DELTA PATCHES
        # ----------------------------------------------------
        $currentStage = 4
        Start-Stage -Index 4 -Percent 76 -Title "4/7  Staging APKs & Delta Patches" -Detail "Restoring previous APKs for delta patches & staging split APKs..."

        $baseTokens = @{
            VERSION          = $currentVersion
            BUILD_NUMBER     = $currentBuild.ToString()
            COPYRIGHT_YEAR   = $Config.CopyrightYear
            COPYRIGHT_HOLDER = $Config.CopyrightHolder
        }
        $downloadBaseUrl = (Render-TemplateText -Template $Config.DownloadBaseUrl -Tokens $baseTokens).TrimEnd('/')
        $releasesUrl = "https://github.com/$($Config.ReleaseRepo)/releases/tag/v$currentVersion"

        # Preserve previous release APKs & version for binary delta patch generation
        $prevReleaseCache = Join-Path $RepoDir "build\prev_release_apks"
        $prevVersion = ""
        $prevVersionJsonPath = Join-Path $RepoDir "version.json"
        if (Test-Path $prevVersionJsonPath) {
            try {
                $prevMeta = Get-Content $prevVersionJsonPath -Raw | ConvertFrom-Json
                $prevVersion = [string]$prevMeta.version
            } catch {}
        }
        $prevApkSource = Restore-PreviousReleaseApks `
            -ReleaseRepo $Config.ReleaseRepo `
            -PrevVersion $prevVersion `
            -ReleaseCacheDir $Config.ReleaseCacheDir `
            -DestDir $prevReleaseCache `
            -AllowGitHubDownload $Config.PublishGitHubRelease
        Emit-Event -Type "PROGRESS" -Percent 77 -Detail "Previous APK cache source: $prevApkSource" -LogLine "Previous APKs for delta patching: $prevApkSource"

        # Stage APKs and delta patches inside gitignored build/release_assets (published to GitHub Releases in Stage 7)
        $releaseAssetsDir = Join-Path $RepoDir "build\release_assets"
        if (Test-Path $releaseAssetsDir) { Remove-Item $releaseAssetsDir -Recurse -Force -ErrorAction SilentlyContinue }
        New-Item -ItemType Directory -Path $releaseAssetsDir -Force | Out-Null

        $publicApkName = "ledger-v$currentVersion-$primaryAbi.apk"
        $apksMetadata = [ordered]@{}
        $patchesList = New-Object System.Collections.ArrayList
        $stagedApkPaths = New-Object System.Collections.ArrayList
        $stagedAssetPaths = New-Object System.Collections.ArrayList
        $deltaScriptPath = Join-Path $RepoDir "scripts\apk_delta.dart"

        foreach ($abi in $builtAbis.Keys) {
            $srcApk = $builtAbis[$abi]
            $abiApkName = "ledger-v$currentVersion-$abi.apk"
            $dstApk = Join-Path $releaseAssetsDir $abiApkName
            Copy-Item -Path $srcApk -Destination $dstApk -Force
            [void]$stagedApkPaths.Add($dstApk)
            [void]$stagedAssetPaths.Add($dstApk)

            $dstItem = Get-Item $dstApk
            $newSha = (Get-FileHash -Path $dstApk -Algorithm SHA256).Hash.ToLower()
            $abiUrl = "$downloadBaseUrl/$abiApkName"

            $apksMetadata[$abi] = [PSCustomObject]@{
                url    = $abiUrl
                sha256 = $newSha
                size   = $dstItem.Length
            }

            # Generate binary delta patch against previous release APK if available
            if ((Test-Path $deltaScriptPath) -and -not [string]::IsNullOrWhiteSpace($prevVersion) -and ($prevVersion -ne $currentVersion)) {
                $prevAbiApk = Get-ChildItem -Path $prevReleaseCache -Filter "*-$abi.apk" -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -eq $prevAbiApk) {
                    $prevAbiApk = Get-ChildItem -Path $prevReleaseCache -Filter "ledger-v$prevVersion.apk" -File -ErrorAction SilentlyContinue | Select-Object -First 1
                }
                if ($null -ne $prevAbiApk) {
                    $patchName = "ledger-patch-v$prevVersion-to-v$currentVersion-$abi.ldgpatch"
                    $patchPath = Join-Path $releaseAssetsDir $patchName
                    Emit-Event -Type "PROGRESS" -Percent 78 -Detail "Generating delta patch (${abi}: v$prevVersion -> v$currentVersion)..."
                    try {
                        $ErrorActionPreference = "Continue"
                        $deltaOut = & $dartBin $deltaScriptPath create $prevAbiApk.FullName $dstApk $patchPath 2>&1
                        $deltaExit = $LASTEXITCODE
                        $ErrorActionPreference = $oldEAP
                        if ($deltaExit -eq 0 -and (Test-Path $patchPath)) {
                            $patchItem = Get-Item $patchPath
                            if ($patchItem.Length -lt ($dstItem.Length * 0.85)) {
                                $baseSha = (Get-FileHash -Path $prevAbiApk.FullName -Algorithm SHA256).Hash.ToLower()
                                $patchMB = [math]::Round($patchItem.Length / 1MB, 2)
                                $savedPct = [math]::Round((1.0 - ($patchItem.Length / $dstItem.Length)) * 100.0, 1)
                                [void]$stagedAssetPaths.Add($patchPath)
                                [void]$patchesList.Add([PSCustomObject]@{
                                    abi          = $abi
                                    fromVersion  = $prevVersion
                                    baseSha256   = $baseSha
                                    targetSha256 = $newSha
                                    url          = "$downloadBaseUrl/$patchName"
                                    size         = $patchItem.Length
                                })
                                Emit-Event -Type "PROGRESS" -Percent 80 -Detail "Delta patch ($abi): $patchMB MB (-$savedPct%)" -LogLine "Generated delta patch $patchName ($patchMB MB, -$savedPct%)"
                            } else {
                                Remove-Item $patchPath -Force -ErrorAction SilentlyContinue
                            }
                        } else {
                            Remove-Item $patchPath -Force -ErrorAction SilentlyContinue
                        }
                    } catch {
                        $ErrorActionPreference = $oldEAP
                        Remove-Item $patchPath -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
        Remove-Item $prevReleaseCache -Recurse -Force -ErrorAction SilentlyContinue
        Save-ReleaseApkCache -ReleaseCacheDir $Config.ReleaseCacheDir -Version $currentVersion -ApkPaths @($stagedApkPaths)
        Complete-Stage -Index 4 -Percent 82 -Summary "Staged $($builtAbis.Count) split APKs ($primaryAbi $apkSizeMB MB) & $($patchesList.Count) delta patches"

        # ----------------------------------------------------
        # STAGE 5: GIT-AWARE SECURITY & SECRET LEAK AUDIT
        # ----------------------------------------------------
        $currentStage = 5
        Start-Stage -Index 5 -Percent 83 -Title "5/7  Security & Secret Leak Audit" -Detail "Verifying zero secrets or local-only files can be committed..."

        $gitExe = Resolve-GitExe
        $forbiddenRegexes = @(
            '\.jks$',
            '\.keystore$',
            '(^|/)key\.properties$',
            '(^|/)local\.properties$',
            '(^|/)\.env$',
            '(^|/)scripts/\.env$',
            '(^|/)local_defines\.json$',
            '^(AGENTS|CODE_ANALYSIS|VS_CODE_GUIDE)\.md$'
        )
        $contentScanExcludes = @(
            'scripts/pipeline.ps1',
            'scripts/release_config.ps1',
            'scripts/get_oauth_sha1.ps1'
        )
        $binaryExtensions = @('.png', '.jpg', '.jpeg', '.gif', '.webp', '.ico', '.jar', '.apk', '.ldgpatch', '.ttf', '.otf', '.pdf', '.zip')

        function Test-IsForbiddenGitPath {
            param([string]$RelPath, [string[]]$ExtraWildcards)
            $norm = ($RelPath -replace '\\', '/').Trim()
            if ($norm -like '*.example') { return $false }
            foreach ($rx in $forbiddenRegexes) {
                if ($norm -match $rx) { return $true }
            }
            $leaf = Split-Path -Leaf $norm
            foreach ($pat in $ExtraWildcards) {
                if ([string]::IsNullOrWhiteSpace($pat)) { continue }
                if ($leaf -like $pat -or $norm -like $pat) { return $true }
            }
            return $false
        }

        $ErrorActionPreference = "Continue"
        $candidateFiles = @(& $gitExe -C $RepoDir ls-files --cached --others --exclude-standard 2>$null)
        $lsExit = $LASTEXITCODE
        $ErrorActionPreference = $oldEAP
        if ($lsExit -ne 0) { Fail-Pipeline -Index 5 -Message "Could not enumerate git candidate files (exit $lsExit)" }

        $leakedPaths = New-Object System.Collections.ArrayList
        foreach ($rel in $candidateFiles) {
            if ([string]::IsNullOrWhiteSpace($rel)) { continue }
            if (Test-IsForbiddenGitPath -RelPath $rel -ExtraWildcards $Config.SecurityForbiddenFiles) {
                [void]$leakedPaths.Add($rel)
            }
        }
        if ($leakedPaths.Count -gt 0) {
            Fail-Pipeline -Index 5 -Message "SECURITY VIOLATION: Forbidden file(s) tracked or unignored: $($leakedPaths -join ', ')"
        }

        foreach ($rel in $candidateFiles) {
            if ([string]::IsNullOrWhiteSpace($rel)) { continue }
            $norm = ($rel -replace '\\', '/').Trim()
            if ($norm -like '*.example' -or $contentScanExcludes -contains $norm) { continue }
            $ext = [System.IO.Path]::GetExtension($norm).ToLowerInvariant()
            if ($binaryExtensions -contains $ext) { continue }
            $fullPath = Join-Path $RepoDir ($norm -replace '/', '\')
            if (-not (Test-Path $fullPath -PathType Leaf)) { continue }
            $hits = @(Select-String -Path $fullPath -Pattern '^\s*(storePassword|keyPassword)\s*=\s*\S+' -ErrorAction SilentlyContinue |
                Where-Object { $_.Line -notmatch '=\s*(keystoreProperties\[|System\.getenv\(|project\.findProperty\(|providers\.)' })
            if ($hits.Count -gt 0) {
                Fail-Pipeline -Index 5 -Message "SECURITY VIOLATION: Plaintext signing password assignment found in $norm"
            }
        }

        Complete-Stage -Index 5 -Percent 86 -Summary "0 secrets, 0 forbidden files eligible for git"

        # ----------------------------------------------------
        # STAGE 6: METADATA, README & DOCS
        # ----------------------------------------------------
        $currentStage = 6
        Start-Stage -Index 6 -Percent 87 -Title "6/7  Generating OTA Metadata & Docs" -Detail "Writing version.json, README.md, LICENSE & docs/..."

        $utf8Encoding = New-Object System.Text.UTF8Encoding $false
        $downloadUrl = "$downloadBaseUrl/$publicApkName"
        if ([string]::IsNullOrWhiteSpace($ReleaseNotes)) {
            if (-not [string]::IsNullOrWhiteSpace($Config.ReleaseNotesFilePath) -and (Test-Path $Config.ReleaseNotesFilePath)) {
                $rawNotes = [System.IO.File]::ReadAllText($Config.ReleaseNotesFilePath, [System.Text.Encoding]::UTF8).Trim()
                $ReleaseNotes = Render-TemplateText -Template $rawNotes -Tokens $baseTokens
            } else {
                $ReleaseNotes = Render-TemplateText -Template $Config.DefaultReleaseNotesTemplate -Tokens $baseTokens
            }
        }

        $tokens = @{
            VERSION          = $currentVersion
            BUILD_NUMBER     = $currentBuild.ToString()
            APK_NAME         = $publicApkName
            DOWNLOAD_URL     = $downloadUrl
            RELEASES_URL     = $releasesUrl
            RELEASE_NOTES    = $ReleaseNotes
            COPYRIGHT_YEAR   = $Config.CopyrightYear
            COPYRIGHT_HOLDER = $Config.CopyrightHolder
        }

        $versionMeta = [PSCustomObject]@{
            version      = $currentVersion
            buildNumber  = $currentBuild
            downloadUrl  = $downloadUrl
            releaseNotes = $ReleaseNotes
            apks         = $apksMetadata
            patches      = @($patchesList)
        }
        $versionJsonString = $versionMeta | ConvertTo-Json -Depth 5
        [System.IO.File]::WriteAllText((Join-Path $RepoDir "version.json"), $versionJsonString, $utf8Encoding)

        $userReadmeContent = Render-TemplateFile -TemplatePath $Config.ReadmeTemplatePath -Tokens $tokens
        [System.IO.File]::WriteAllText((Join-Path $RepoDir "README.md"), $userReadmeContent, $utf8Encoding)

        $mitLicense = Render-TemplateFile -TemplatePath $Config.LicenseTemplatePath -Tokens $tokens
        [System.IO.File]::WriteAllText((Join-Path $RepoDir "LICENSE"), $mitLicense, $utf8Encoding)

        # GitHub Pages site (docs/): homepage, privacy policy & terms of service
        $docsDir = Join-Path $RepoDir "docs"
        New-Item -ItemType Directory -Path $docsDir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $docsDir ".nojekyll"), "", $utf8Encoding)
        foreach ($sitePage in @(@("site_index.html", "index.html"), @("site_privacy.html", "privacy.html"), @("site_terms.html", "terms.html"))) {
            $siteTemplate = Join-Path $RepoDir ("scripts\templates\" + $sitePage[0])
            if (Test-Path $siteTemplate) {
                $siteHtml = Render-TemplateFile -TemplatePath $siteTemplate -Tokens $tokens
                [System.IO.File]::WriteAllText((Join-Path $docsDir $sitePage[1]), $siteHtml, $utf8Encoding)
            }
        }

        $releaseNotesMdPath = Join-Path $releaseAssetsDir "release_notes.md"
        $ghReleaseBody = Build-GitHubReleaseBody `
            -Version $currentVersion `
            -BuildNumber $currentBuild `
            -ReleaseNotes $ReleaseNotes `
            -ApksMetadata $apksMetadata `
            -PatchesList @($patchesList)
        [System.IO.File]::WriteAllText($releaseNotesMdPath, $ghReleaseBody, $utf8Encoding)
        Complete-Stage -Index 6 -Percent 91 -Summary "version.json, README.md, LICENSE & docs updated"

        # ----------------------------------------------------
        # STAGE 7: COMMIT, TAG, GITHUB RELEASE & PUSH
        # ----------------------------------------------------
        $currentStage = 7
        Start-Stage -Index 7 -Percent 92 -Title "7/7  Commit, Tag, Release & Push" -Detail "Staging changes, verifying index & publishing v$currentVersion..."

        $commitMsg = Render-TemplateText -Template $Config.PipelineReleaseCommitMsgTemplate -Tokens $tokens
        $releaseBranch = $Config.ReleaseBranch

        # 7a. Stage, re-audit staged index, commit, tag, and push tag first
        $ErrorActionPreference = "Continue"
        & $gitExe -C $RepoDir add -A 2>&1 | Out-Null
        $pushTagExit = $LASTEXITCODE
        if ($pushTagExit -eq 0) {
            $stagedFiles = @(& $gitExe -C $RepoDir diff --cached --name-only 2>$null)
            $stagedLeaks = @($stagedFiles | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and (Test-IsForbiddenGitPath -RelPath $_ -ExtraWildcards $Config.SecurityForbiddenFiles) })
            if ($stagedLeaks.Count -gt 0) {
                & $gitExe -C $RepoDir reset HEAD -- $stagedLeaks 2>&1 | Out-Null
                $ErrorActionPreference = $oldEAP
                Fail-Pipeline -Index 7 -Message "SECURITY VIOLATION: Forbidden file(s) were staged: $($stagedLeaks -join ', ')"
            }
        }
        if ($pushTagExit -eq 0) {
            & $gitExe -C $RepoDir diff --cached --quiet 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                & $gitExe -C $RepoDir commit -m $commitMsg 2>&1 | Out-Null
                $pushTagExit = $LASTEXITCODE
            }
        }
        if ($pushTagExit -eq 0) {
            & $gitExe -C $RepoDir tag -f "v$currentVersion" 2>&1 | Out-Null
            $pushTagExit = $LASTEXITCODE
        }
        if ($pushTagExit -eq 0) {
            & $gitExe -C $RepoDir push -f origin "v$currentVersion" --progress 2>&1 | Out-Null
            $pushTagExit = $LASTEXITCODE
        }
        $ErrorActionPreference = $oldEAP
        if ($pushTagExit -ne 0) { Fail-Pipeline -Index 7 -Message "Git tag push failed ($pushTagExit)" }

        # 7b. Publish GitHub Release with APKs & delta patches
        if ($Config.PublishGitHubRelease) {
            Emit-Event -Type "PROGRESS" -Percent 95 -Detail "Uploading $($stagedAssetPaths.Count) asset(s) to GitHub Release v$currentVersion..." -LogLine "Publishing GitHub Release v$currentVersion ($($stagedAssetPaths.Count) assets)"
            try {
                Publish-GitHubRelease `
                    -ReleaseRepo $Config.ReleaseRepo `
                    -Tag "v$currentVersion" `
                    -Title "Ledger v$currentVersion (Build $currentBuild)" `
                    -NotesFilePath $releaseNotesMdPath `
                    -AssetPaths @($stagedAssetPaths) `
                    -IsLatest $true
            } catch {
                Fail-Pipeline -Index 7 -Message $_.Exception.Message
            }
        }

        # 7c. Push main branch last so OTA version.json only flips once assets are live
        Emit-Event -Type "PROGRESS" -Percent 97 -Detail "Pushing $releaseBranch to origin..."
        $ErrorActionPreference = "Continue"
        & $gitExe -C $RepoDir push -u origin $releaseBranch --progress 2>&1 | ForEach-Object {
            $line = "$_"
            if ($line -match 'Writing objects:\s*(\d+)%') {
                $gitPct = [int]$Matches[1]
                $mapped = 97 + [math]::Round(($gitPct / 100.0) * 2)
                Emit-Event -Type "PROGRESS" -Percent $mapped -Detail "Pushing commit: $gitPct%"
            }
        }
        $pushReleaseExit = $LASTEXITCODE
        $ErrorActionPreference = $oldEAP

        if ($pushReleaseExit -ne 0) { Fail-Pipeline -Index 7 -Message "Git push to origin/$releaseBranch failed ($pushReleaseExit)" }
        Remove-Item $releaseAssetsDir -Recurse -Force -ErrorAction SilentlyContinue
        Complete-Stage -Index 7 -Percent 100 -Summary "Published GitHub Release v$currentVersion & pushed $releaseBranch"

        Emit-Event -Type "DONE" -Percent 100 -Status "RELEASE COMPLETE - v$currentVersion+$currentBuild LIVE" -Detail "APK ($apkSizeMB MB) published to GitHub & OTA version.json updated." -LogLine "PIPELINE COMPLETE - v$currentVersion+$currentBuild ($apkSizeMB MB) released!" -LogLevel "SUCCESS"
        [System.IO.File]::WriteAllText($ExitCodeFile, "0")
    } catch {
        if (-not (Test-Path $ExitCodeFile)) {
            [System.IO.File]::WriteAllText($ExitCodeFile, "1")
        }
    }
}

# ==============================================================================
# CONSOLE FALLBACK MODE (-NoGui)
# ==============================================================================
if ($NoGui) {
    & $PipelineWorkerScript -Config $config -ConfigHelperPath $configHelperPath -BumpPatch ([bool]$BumpPatch) -BumpMinor ([bool]$BumpMinor) -SkipTests ([bool]$SkipChecks) -ReleaseNotes $ReleaseNotes -LiveLog $liveLog -ExitCodeFile $exitCodeFile -EventQueue $null
    $code = if (Test-Path $exitCodeFile) { [int](Get-Content $exitCodeFile -Raw).Trim() } else { 0 }
    exit $code
}

# ==============================================================================
# NATIVE WPF GUI MODE (NOTHING OS DARK THEME)
# ==============================================================================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
try {
    Add-Type -Name ConsoleWin32 -Namespace Win32 -MemberDefinition '
        [DllImport("Kernel32.dll")] public static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    ' -ErrorAction SilentlyContinue
} catch {}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="LEDGER // RELEASE PIPELINE"
        Width="780" Height="640"
        WindowStartupLocation="CenterScreen"
        Topmost="True"
        Background="#0A0A0A"
        Foreground="#F5F5F5"
        FontFamily="Segoe UI"
        ResizeMode="CanMinimize">
    <Window.Resources>
        <Style x:Key="CardBorder" TargetType="Border">
            <Setter Property="Background" Value="#121212"/>
            <Setter Property="BorderBrush" Value="#242424"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="8"/>
        </Style>
    </Window.Resources>

    <Grid Margin="22">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- HEADER -->
        <Grid Grid.Row="0" Margin="0,0,0,16">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Border Grid.Column="0" Width="4" Height="26" Background="#D71921" CornerRadius="2" Margin="0,0,12,0"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                <TextBlock Text="LEDGER" FontFamily="Consolas" FontSize="20" FontWeight="Bold" Foreground="#FFFFFF"/>
                <TextBlock Text="  //  RELEASE PIPELINE" FontFamily="Consolas" FontSize="14" Foreground="#757575" VerticalAlignment="Center"/>
            </StackPanel>
            <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                <Border Background="#1A1A1A" BorderBrush="#2E2E2E" BorderThickness="1" CornerRadius="4" Padding="10,4" Margin="0,0,8,0">
                    <TextBlock x:Name="VersionBadge" Text="v..." FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#D71921"/>
                </Border>
                <Border Background="#1A1A1A" BorderBrush="#2E2E2E" BorderThickness="1" CornerRadius="4" Padding="10,4">
                    <TextBlock x:Name="TimerText" Text="00:00" FontFamily="Consolas" FontSize="12" Foreground="#A0A0A0"/>
                </Border>
            </StackPanel>
        </Grid>

        <!-- HERO PROGRESS CARD -->
        <Border Grid.Row="1" Style="{StaticResource CardBorder}" Padding="18,16" Margin="0,0,0,14">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <Grid Grid.Row="0" Margin="0,0,0,12">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Grid.Column="0" VerticalAlignment="Center">
                        <TextBlock x:Name="StageTitleText" Text="Initializing Pipeline..." FontSize="15" FontWeight="SemiBold" Foreground="#FFFFFF"/>
                        <TextBlock x:Name="SubStatusText" Text="Preparing environment..." FontFamily="Consolas" FontSize="12" Foreground="#9E9E9E" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                    <TextBlock x:Name="PercentText" Grid.Column="1" Text="0%" FontFamily="Consolas" FontSize="36" FontWeight="Bold" Foreground="#D71921" VerticalAlignment="Center" Margin="16,0,0,0"/>
                </Grid>

                <!-- CUSTOM SMOOTH PROGRESS BAR -->
                <Border x:Name="ProgressTrack" Grid.Row="1" Height="8" Background="#1F1F1F" CornerRadius="4" ClipToBounds="True">
                    <Border x:Name="ProgressFill" HorizontalAlignment="Left" Width="0" Background="#D71921" CornerRadius="4"/>
                </Border>
            </Grid>
        </Border>

        <!-- 7-STAGE STEPPER GRID (2 COLUMNS x 4 ROWS, FINAL STAGE FULL WIDTH) -->
        <Border Grid.Row="2" Style="{StaticResource CardBorder}" Padding="14,12" Margin="0,0,0,14">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Border x:Name="StepBox1" Grid.Row="0" Grid.Column="0" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge1" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="01  Pre-flight &amp; Version" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
                <Border x:Name="StepBox2" Grid.Row="0" Grid.Column="1" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge2" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="02  Analyze &amp; Unit Tests" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
                <Border x:Name="StepBox3" Grid.Row="1" Grid.Column="0" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge3" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="03  Build Signed Release APKs" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
                <Border x:Name="StepBox4" Grid.Row="1" Grid.Column="1" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge4" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="04  Stage APKs &amp; Delta Patches" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
                <Border x:Name="StepBox5" Grid.Row="2" Grid.Column="0" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge5" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="05  Security &amp; Secret Audit" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
                <Border x:Name="StepBox6" Grid.Row="2" Grid.Column="1" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge6" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="06  OTA Metadata &amp; Docs" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
                <Border x:Name="StepBox7" Grid.Row="3" Grid.Column="0" Grid.ColumnSpan="2" Background="#161616" CornerRadius="5" Padding="10,7" Margin="3">
                    <DockPanel>
                        <TextBlock x:Name="StepBadge7" DockPanel.Dock="Right" Text="WAIT" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#555555" VerticalAlignment="Center"/>
                        <TextBlock Text="07  Commit, Tag, GitHub Release &amp; Push" FontSize="12.5" Foreground="#D0D0D0" VerticalAlignment="Center"/>
                    </DockPanel>
                </Border>
            </Grid>
        </Border>

        <!-- CLEAN ACTIVITY LOG FEED -->
        <Border Grid.Row="3" Style="{StaticResource CardBorder}" Padding="10">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <TextBlock Grid.Row="0" Text="LIVE TELEMETRY STREAM" FontFamily="Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#666666" Margin="4,0,0,6"/>
                <ListBox x:Name="LogListBox" Grid.Row="1" Background="Transparent" BorderThickness="0" Foreground="#BDBDBD" FontFamily="Consolas" FontSize="11.5" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
            </Grid>
        </Border>

        <!-- FOOTER ACTIONS -->
        <Grid Grid.Row="4" Margin="0,12,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="FooterHintText" Grid.Column="0" Text="Running automated pipeline..." FontFamily="Consolas" FontSize="11.5" Foreground="#757575" VerticalAlignment="Center"/>
            <Button x:Name="CloseButton" Grid.Column="1" Content="CLOSE WINDOW" Width="130" Height="32" Background="#1F1F1F" Foreground="#E0E0E0" BorderBrush="#333333" FontFamily="Consolas" FontWeight="Bold" Cursor="Hand" IsEnabled="False"/>
        </Grid>
    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)

$VersionBadge   = $window.FindName("VersionBadge")
$TimerText      = $window.FindName("TimerText")
$StageTitleText = $window.FindName("StageTitleText")
$SubStatusText  = $window.FindName("SubStatusText")
$PercentText    = $window.FindName("PercentText")
$ProgressTrack  = $window.FindName("ProgressTrack")
$ProgressFill   = $window.FindName("ProgressFill")
$LogListBox     = $window.FindName("LogListBox")
$FooterHintText = $window.FindName("FooterHintText")
$CloseButton    = $window.FindName("CloseButton")

$brushConverter = New-Object System.Windows.Media.BrushConverter
$brushRed       = $brushConverter.ConvertFromString("#D71921")
$brushGreen     = $brushConverter.ConvertFromString("#22C55E")
$brushAmber     = $brushConverter.ConvertFromString("#F59E0B")
$brushDarkCard  = $brushConverter.ConvertFromString("#161616")
$brushActiveBox = $brushConverter.ConvertFromString("#1F1415")
$brushDoneBox   = $brushConverter.ConvertFromString("#121F17")

$CloseButton.Add_Click({ $window.Close() })

# Start background runspace for pipeline execution
$eventQueue = [System.Collections.Concurrent.ConcurrentQueue[PSObject]]::new()
$runspace = [runspacefactory]::CreateRunspace()
$runspace.ApartmentState = "STA"
$runspace.Open()

$psInstance = [powershell]::Create()
$psInstance.Runspace = $runspace
[void]$psInstance.AddScript($PipelineWorkerScript).
    AddArgument($config).
    AddArgument($configHelperPath).
    AddArgument([bool]$BumpPatch).
    AddArgument([bool]$BumpMinor).
    AddArgument([bool]$SkipChecks).
    AddArgument($ReleaseNotes).
    AddArgument($liveLog).
    AddArgument($exitCodeFile).
    AddArgument($eventQueue)

$asyncHandle = $psInstance.BeginInvoke()
$startTime = [DateTime]::Now
$script:finishCountdown = -1

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(80)
$timer.Add_Tick({
    $elapsed = [DateTime]::Now - $startTime
    $TimerText.Text = "{0:mm\:ss}" -f $elapsed

    $evt = $null
    while ($eventQueue.TryDequeue([ref]$evt)) {
        if ($evt.Version) {
            $VersionBadge.Text = $evt.Version
        }
        if ($evt.Status) {
            $StageTitleText.Text = $evt.Status
        }
        if ($evt.Detail) {
            $SubStatusText.Text = $evt.Detail
        }
        if ($evt.Percent -ge 0) {
            $PercentText.Text = "$($evt.Percent)%"
            $trackWidth = $ProgressTrack.ActualWidth
            if ($trackWidth -le 0) { $trackWidth = 700 }
            $ProgressFill.Width = [math]::Max(0, ($evt.Percent / 100.0) * $trackWidth)
        }
        if ($evt.StepIndex -ge 1 -and $evt.StepIndex -le 7) {
            $badge = $window.FindName("StepBadge$($evt.StepIndex)")
            $box   = $window.FindName("StepBox$($evt.StepIndex)")
            if ($evt.StepState -eq "RUN") {
                $badge.Text = "RUN"
                $badge.Foreground = $brushAmber
                $box.Background = $brushActiveBox
            } elseif ($evt.StepState -eq "DONE") {
                $badge.Text = "DONE"
                $badge.Foreground = $brushGreen
                $box.Background = $brushDoneBox
            } elseif ($evt.StepState -eq "FAIL") {
                $badge.Text = "FAIL"
                $badge.Foreground = $brushRed
                $box.Background = $brushActiveBox
            }
        }
        if ($evt.LogLine) {
            $item = New-Object System.Windows.Controls.ListBoxItem
            $item.Content = "[$($evt.Percent.ToString().PadLeft(3))%]  $($evt.LogLine)"
            if ($evt.LogLevel -eq "SUCCESS") {
                $item.Foreground = $brushGreen
            } elseif ($evt.LogLevel -eq "ERROR") {
                $item.Foreground = $brushRed
            } elseif ($evt.LogLevel -eq "STEP") {
                $item.Foreground = $brushAmber
            }
            [void]$LogListBox.Items.Add($item)
            $LogListBox.ScrollIntoView($item)
        }
        if ($evt.Type -eq "DONE") {
            $PercentText.Foreground = $brushGreen
            $ProgressFill.Background = $brushGreen
            $CloseButton.IsEnabled = $true
            if ($AutoClose) {
                $script:finishCountdown = 50 # ~4 seconds
            } else {
                $FooterHintText.Text = "Release completed! You may close this window."
            }
        } elseif ($evt.Type -eq "FAIL") {
            $PercentText.Foreground = $brushRed
            $CloseButton.IsEnabled = $true
            $FooterHintText.Text = "Pipeline failed. Review telemetry stream above."
        }
    }

    if ($script:finishCountdown -gt 0) {
        $script:finishCountdown--
        $secs = [math]::Ceiling($script:finishCountdown * 0.08)
        $FooterHintText.Text = "Release successful! Closing window in ${secs}s..."
        if ($script:finishCountdown -eq 0) {
            $timer.Stop()
            $window.Close()
        }
    } elseif ($asyncHandle.IsCompleted -and $eventQueue.IsEmpty -and -not $CloseButton.IsEnabled) {
        $CloseButton.IsEnabled = $true
    }
})

$window.Add_Loaded({
    try {
        $cHwnd = [Win32.ConsoleWin32]::GetConsoleWindow()
        if ($cHwnd -ne [IntPtr]::Zero) {
            [void][Win32.ConsoleWin32]::ShowWindow($cHwnd, 0)
        }
        $wpfHwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
        if ($wpfHwnd -ne [IntPtr]::Zero) {
            [void][Win32.ConsoleWin32]::ShowWindow($wpfHwnd, 5)
            [void][Win32.ConsoleWin32]::SetForegroundWindow($wpfHwnd)
        }
    } catch {}
    $window.Activate() | Out-Null
    $timer.Start()
})
$window.Add_Closed({
    $timer.Stop()
    try { $psInstance.Dispose(); $runspace.Close() } catch {}
})

[void]$window.ShowDialog()
$code = if (Test-Path $exitCodeFile) { [int](Get-Content $exitCodeFile -Raw).Trim() } else { 0 }
exit $code
