# Hybrid batch: per clip choose flat (template AVS passthrough/SBS stack) or fisheye (prepare + chase)
# Per-clip flat vs fisheye vs as-is using resolution/bitrate/codec rules from Resolve-HybridWorkflowRoute.ps1.
# Flat -> StreamTo3D.gui.template.avs (StreamTo3D GUI output; source paths + fps swapped per clip), else passthrough_sbs.template.avs
# Fisheye -> prepare/chase
# Both multiplex DLNA segments to ...\hybrid\ (Skybox Full_SBS / LR_180_FISHEYE); only latest two 3d_op_*.mkv kept.
# Same timeout / Space pause / Enter cancel / live-queue / resume rules as fisheye batch.

param(
    [int] $InterClipWaitSec = 0,
    [int] $MezzanineReadyTimeoutSec = 180,
    [int] $MezzanineReadyMinBytes = 1048576,
    [int] $ChasePollDelaySec = 3,
    [int] $ChaseMaxStaleWaits = 120,
    [int] $BatchTimeoutSec = 5400,
    [string] $ResumeAfter = '',
    [switch] $SkipPotPlayer,
    [string] $PotPlayerExe = '',
    # Default '' = <scripts root>\AutoHotkey (resolved after scripts-root lookup; any drive).
    [string] $CompanionBinaryFolder = '',
    [switch] $SkipCompanionBinaries,
    [switch] $SkipPotPlayerSeek,
    # Area around each fisheye circle in fisheye segments: black (default) | green | red | blue.
    # A key color lets the Quest XR page (chroma key, Enter AR) show passthrough there.
    # '' = $env:FISHEYE_BACKGROUND_COLOR (setx for a persistent default), else black.
    [ValidateSet('', 'black', 'green', 'red', 'blue')]
    [string] $FisheyeBackgroundColor = '',
    [ValidateSet('Poll', 'Sync')]
    [string] $PrepareWaitMode = 'Poll',
    [int] $PrepareHeartbeatSec = 0,
    [int] $PrepareHeartbeatDivisor = 5,
    # Minute-segment encode CBR for flat and fisheye pass-2. 0 = LAN sidecar / env / Run-TranscodeFfmpeg default (30).
    [int] $SegmentVideoBitrateMbps = 0,
    [switch] $SkipLanBitrateCap,
    [switch] $NoBatchLog,
    [switch] $DryRun,
    [switch] $SkipMediaFolderWatcher,
    [int] $MediaFolderWatcherPollSec = 60,
    # After cursor reset with an empty live list: one idle wait for new media_files.txt items, then finish.
    [int] $LiveQueueIdlePollSec = 20
)

$ErrorActionPreference = 'Stop'
try { $PSNativeCommandUseErrorActionPreference = $false } catch { }
# Children (prepare, v360 mezzanine, pass-2, Quest XR page) read the env var (Resolve-FisheyeBackgroundColor.ps1).
if (-not [string]::IsNullOrWhiteSpace($FisheyeBackgroundColor)) { $env:FISHEYE_BACKGROUND_COLOR = $FisheyeBackgroundColor.ToLowerInvariant() }
$fisheyeBgNote = if ([string]::IsNullOrWhiteSpace($env:FISHEYE_BACKGROUND_COLOR)) { 'black (default)' } else { $env:FISHEYE_BACKGROUND_COLOR }
Write-Host "Fisheye background: $fisheyeBgNote (-FisheyeBackgroundColor black|green|red|blue)"

$scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    [System.IO.Path]::GetFullPath($PSScriptRoot)
} else {
    [System.IO.Path]::GetFullPath((Split-Path -Parent $MyInvocation.MyCommand.Path))
}
if ((Split-Path -Leaf $scriptDir) -ieq '3d_playlist_local') {
    $playlistLocal = $scriptDir
    $mediaRoot = Split-Path -Parent $scriptDir
    Write-Host "Batch script is inside 3d_playlist_local; media root resolved to: $mediaRoot"
} else {
    $mediaRoot = $scriptDir
    $playlistLocal = Join-Path $mediaRoot '3d_playlist_local'
}
# Scripts root = folder holding 3d_playlist_local\, py_venv1\, setup_venv.bat, AutoHotkey\ (any drive/path).
# Inline copy of individual_transcode\Resolve-AllScriptsRoot.ps1: this launcher runs from media folders
# before 3d_playlist_local is synced. Order: ALL_SCRIPTS_ROOT env -> walk up from this script -> <same drive>:\all_scripts ->
# %LOCALAPPDATA%\3d_playlist_local\all_scripts_root.txt -> <any drive>:\all_scripts -> legacy P:\all_scripts.
function Resolve-BatchAllScriptsRoot {
    param([string] $StartPath)
    $test = {
        param($p)
        if ([string]::IsNullOrWhiteSpace($p)) { return $false }
        try { $p = [System.IO.Path]::GetFullPath($p.Trim().Trim('"')) } catch { return $false }
        return ((Test-Path -LiteralPath ([System.IO.Path]::Combine($p, '3d_playlist_local', 'individual_transcode', 'Invoke-LeafFfmpegControl.ps1')) -PathType Leaf) -and
            ((Test-Path -LiteralPath ([System.IO.Path]::Combine($p, 'setup_venv.bat')) -PathType Leaf) -or
             (Test-Path -LiteralPath ([System.IO.Path]::Combine($p, 'py_venv1')) -PathType Container)))
    }
    $pointer = [System.IO.Path]::Combine([Environment]::GetFolderPath('LocalApplicationData'), '3d_playlist_local', 'all_scripts_root.txt')
    $found = $null
    $persist = $false
    foreach ($v in @([Environment]::GetEnvironmentVariable('ALL_SCRIPTS_ROOT', 'Process'),
                     [Environment]::GetEnvironmentVariable('ALL_SCRIPTS_ROOT', 'User'))) {
        if (& $test $v) { $found = $v.Trim().Trim('"'); break }
    }
    if (-not $found) {
        $walk = $StartPath
        for ($i = 0; $i -lt 6 -and -not [string]::IsNullOrWhiteSpace($walk); $i++) {
            if (& $test $walk) { $found = $walk; $persist = $true; break }
            $walk = Split-Path -Parent $walk
        }
    }
    if (-not $found -and -not [string]::IsNullOrWhiteSpace($StartPath)) {
        # Same drive as this launcher (I: media -> I:\all_scripts) before the pointer; not persisted.
        try {
            $cand = [System.IO.Path]::Combine([System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($StartPath)), 'all_scripts')
            if (& $test $cand) { $found = $cand }
        } catch { }
    }
    if (-not $found -and (Test-Path -LiteralPath $pointer -PathType Leaf)) {
        try {
            $p = ([System.IO.File]::ReadAllText($pointer)).Trim()
            if (& $test $p) { $found = $p }
        } catch { }
    }
    if (-not $found) {
        foreach ($d in @([System.IO.DriveInfo]::GetDrives())) {
            try {
                if ($d.DriveType -notin @('Fixed', 'Removable', 'Network') -or -not $d.IsReady) { continue }
                $cand = [System.IO.Path]::Combine($d.RootDirectory.FullName, 'all_scripts')
                if (& $test $cand) { $found = $cand; $persist = $true; break }
            } catch { }
        }
    }
    if (-not $found -and (& $test 'P:\all_scripts')) { $found = 'P:\all_scripts' }
    if (-not $found) { return $null }
    $found = [System.IO.Path]::GetFullPath($found).TrimEnd('\')
    if ($persist) {
        try {
            $cur = if (Test-Path -LiteralPath $pointer -PathType Leaf) { ([System.IO.File]::ReadAllText($pointer)).Trim() } else { '' }
            if ($cur -ine $found) {
                [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($pointer))
                [System.IO.File]::WriteAllText($pointer, $found)
            }
        } catch { }
    }
    return $found
}
$allScriptsRoot = Resolve-BatchAllScriptsRoot -StartPath $scriptDir
if ($allScriptsRoot) {
    Write-Host "Scripts root: $allScriptsRoot"
    $syncSource = [System.IO.Path]::Combine($allScriptsRoot, '3d_playlist_local')
    $pythonExe = [System.IO.Path]::Combine($allScriptsRoot, 'py_venv1', 'Scripts', 'python.exe')
    $setupVenvBat = [System.IO.Path]::Combine($allScriptsRoot, 'setup_venv.bat')
    $companionSyncSource = [System.IO.Path]::Combine($allScriptsRoot, 'AutoHotkey')
} else {
    Write-Warning ("Scripts root not found (folder with 3d_playlist_local + setup_venv.bat / py_venv1). " +
        "Run setup_script_files.py from the copied scripts folder or set ALL_SCRIPTS_ROOT. Using local copy: $playlistLocal")
    $syncSource = $playlistLocal
    $pyCmd = Get-Command python.exe -ErrorAction SilentlyContinue
    $pythonExe = if ($null -ne $pyCmd) { $pyCmd.Source } else { [System.IO.Path]::Combine($playlistLocal, 'py_venv1', 'Scripts', 'python.exe') }
    $setupVenvBat = [System.IO.Path]::Combine($playlistLocal, 'setup_venv.bat.missing')
    $companionSyncSource = [System.IO.Path]::Combine($playlistLocal, 'AutoHotkey')
}
if ($allScriptsRoot) { $env:ALL_SCRIPTS_ROOT = $allScriptsRoot }
# Ensure DLNA root (dummy subst M: + AppData store) before any Join-Path on M:\... (pwsh validates drive letters).
$leafEarly = Join-Path $syncSource 'individual_transcode\Invoke-LeafFfmpegControl.ps1'
if (-not (Test-Path -LiteralPath $leafEarly -PathType Leaf)) {
    $leafEarly = Join-Path $playlistLocal 'individual_transcode\Invoke-LeafFfmpegControl.ps1'
}
if (Test-Path -LiteralPath $leafEarly -PathType Leaf) {
    . $leafEarly
}
if (Get-Command Ensure-DlnaSegmentRoot -ErrorAction SilentlyContinue) {
    [void](Ensure-DlnaSegmentRoot -Force)
    $fisheyeTempRoot = Get-FisheyeTempRoot
} else {
    throw 'Ensure-DlnaSegmentRoot not found (Invoke-LeafFfmpegControl.ps1). Dummy K: DLNA root is required for the hybrid workflow.'
}
$fisheyeAvsDir = [System.IO.Path]::Combine($fisheyeTempRoot, 'avs')
$prepareScript = Join-Path $playlistLocal 'individual_transcode\Run-V360PrepareFisheye.ps1'
$flatTranscodeScript = Join-Path $playlistLocal 'individual_transcode\Run-TranscodeFfmpeg.ps1'
$asisCopyScript = Join-Path $playlistLocal 'individual_transcode\Run-SegmentCopyAsIs.ps1'
$hybridRouteScript = Join-Path $playlistLocal 'individual_transcode\Resolve-HybridWorkflowRoute.ps1'
$potPlayerGateScript = Join-Path $playlistLocal 'individual_transcode\Invoke-BatchPotPlayerGate.ps1'
$mediaListFile = Join-Path $mediaRoot 'media_files.txt'

Set-Location -LiteralPath $mediaRoot

try {
    Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -ErrorAction Stop
} catch {
    Write-Host "Note: Set-ExecutionPolicy skipped (effective policy unchanged): $($_.Exception.Message)"
}

function Invoke-SafeNativeCommand {
    param(
        [scriptblock] $Command,
        [int[]] $SuccessExitCodes = @(0)
    )
    $prevEap = $ErrorActionPreference
    $prevNative = $null
    try { $prevNative = $PSNativeCommandUseErrorActionPreference } catch { }
    try {
        $ErrorActionPreference = 'Continue'
        try { $PSNativeCommandUseErrorActionPreference = $false } catch { }
        & $Command
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
        if ($null -ne $prevNative) {
            try { $PSNativeCommandUseErrorActionPreference = $prevNative } catch { }
        }
    }
    return @{
        ExitCode = $exitCode
        Ok = ($SuccessExitCodes -contains $exitCode)
    }
}

function Invoke-SafeRobocopySync {
    param(
        [string] $Source,
        [string] $Destination
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        Write-Warning "Robocopy skipped (source missing): $Source"
        return $false
    }
    if ([System.IO.Path]::GetFullPath($Source).TrimEnd('\') -ieq [System.IO.Path]::GetFullPath($Destination).TrimEnd('\')) {
        Write-Host "Robocopy skipped (source is destination): $Source"
        return $true
    }
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        [void][System.IO.Directory]::CreateDirectory($Destination)
    }
    $result = Invoke-SafeNativeCommand -SuccessExitCodes @(0, 1, 2, 3, 4, 5, 6, 7) -Command {
        robocopy.exe $Source $Destination /E /XF *.log /XD ai ign .git standardized avs op_logs transcode_logs /NFL /NDL /NJH /NJS /NP | Out-Null
    }
    if ($result.Ok) {
        Write-Host "Robocopy synced (exit $($result.ExitCode)): $Source -> $Destination"
        return $true
    }
    Write-Warning "Robocopy failed (exit $($result.ExitCode)): $Source -> $Destination"
    return $false
}

function Format-BatchProcessArgumentLine {
    param([string[]] $Arguments)
    return ($Arguments | ForEach-Object {
        if ($null -eq $_) { '""' }
        elseif ($_ -match '[\s":+]') { '"' + ($_ -replace '"', '\"') + '"' }
        else { $_ }
    }) -join ' '
}

function Start-BatchHiddenPowerShellFile {
    param(
        [string[]] $Arguments,
        [string] $WorkingDirectory,
        [string] $ShellExe = ''
    )
    if ([string]::IsNullOrWhiteSpace($ShellExe)) {
        $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
        if ($null -ne $pwshCmd) {
            $ShellExe = $pwshCmd.Source
        } else {
            $ShellExe = (Get-Command powershell -ErrorAction Stop).Source
        }
    }
    $hiddenArgs = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden') + $Arguments
    return Start-Process -FilePath $ShellExe `
        -ArgumentList (Format-BatchProcessArgumentLine $hiddenArgs) `
        -WorkingDirectory $WorkingDirectory `
        -WindowStyle Hidden `
        -PassThru
}

function Get-BatchOrchestratorStartTimeUtc {
    try {
        return (Get-Process -Id $PID -ErrorAction Stop).StartTime.ToUniversalTime().ToString('o')
    } catch {
        Write-Warning "Could not read batch start time for pid=$PID; parent watch will use PID only."
        return ''
    }
}

function Convert-BatchUtcIsoToDateTime {
    param([string] $UtcIso)
    if ([string]::IsNullOrWhiteSpace($UtcIso)) { return $null }
    try {
        return [datetime]::Parse(
            $UtcIso,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        ).ToUniversalTime()
    } catch {
        return $null
    }
}

function Get-BatchDeadlineUtcIso {
    param(
        [string] $StartUtcIso,
        [int] $TimeoutSec
    )
    if ($TimeoutSec -lt 1) { return '' }
    $start = Convert-BatchUtcIsoToDateTime -UtcIso $StartUtcIso
    if ($null -eq $start) {
        $start = [DateTime]::UtcNow
    }
    return $start.AddSeconds($TimeoutSec).ToString('o')
}

function Get-BatchRemainingSeconds {
    param([datetime] $DeadlineUtc)
    if ($null -eq $DeadlineUtc) { return $null }
    $rem = [Math]::Floor(($DeadlineUtc - [DateTime]::UtcNow).TotalSeconds)
    if ($rem -lt 0) { return 0 }
    return [int]$rem
}

function Test-BatchDeadlineExpired {
    param([datetime] $DeadlineUtc)
    if ($null -eq $DeadlineUtc) { return $false }
    return [DateTime]::UtcNow -ge $DeadlineUtc
}

function Stop-FisheyeBatchProcessTree {
    param([System.Diagnostics.Process] $Proc)
    if ($null -eq $Proc -or $Proc.HasExited) { return }
    try {
        & taskkill.exe /PID $Proc.Id /T /F 2>$null | Out-Null
    } catch {
        try { Stop-Process -Id $Proc.Id -Force -ErrorAction SilentlyContinue } catch { }
    }
}

function Stop-HybridBatchFfmpeg {
    Write-Warning 'Stopping hybrid batch ffmpeg processes...'
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='ffmpeg.exe'" -ErrorAction SilentlyContinue)
    foreach ($proc in $procs) {
        $cmd = [string]$proc.CommandLine
        if (-not $cmd) { continue }
        if ($cmd -like "*$fisheyeTempRoot*" -or $cmd -like '*3d_op_*') {
            Write-Host "Stopping ffmpeg pid=$($proc.ProcessId)"
            Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Milliseconds 300
}

function Test-PrepareBatchLogShowsClipFinished {
    param([string] $StdOutPath)
    $joined = Get-PrepareLogTailText -StdOutPath $StdOutPath
    if ([string]::IsNullOrWhiteSpace($joined)) { return $false }
    if ($joined -match '\[batch-finished\]') { return $true }
    return ($joined -match 'Pass-2 chase loop finished successfully' `
        -and $joined -match 'Done\.\s+Pass-1 mezzanine \+ pass-2 DLNA chase finished')
}

function Get-BatchFinishedExitCodeFromLog {
    param([string] $StdOutPath)
    $joined = Get-PrepareLogTailText -StdOutPath $StdOutPath
    if ([string]::IsNullOrWhiteSpace($joined)) { return $null }
    $m = [regex]::Match($joined, '\[batch-finished\]\s+exit=(-?\d+)')
    if ($m.Success) {
        return [int]$m.Groups[1].Value
    }
    return $null
}

function Get-BatchPrepareLogTailText {
    param(
        [string] $StdOutPath,
        [int] $MaxChars = 24576
    )
    return Get-PrepareLogTailText -StdOutPath $StdOutPath -MaxChars $MaxChars
}

function Get-PrepareLogAvsTemplateLine {
    <#
    .SYNOPSIS
      The 'AVS template: ...' line (Write-AvsTemplateChoice) from the start of a prepare log, or ''.
      Reads the head (the line is written before pass-2 starts), shared so the child keeps writing.
    #>
    param(
        [string] $StdOutPath,
        [int] $MaxBytes = 262144
    )
    if ([string]::IsNullOrWhiteSpace($StdOutPath) -or -not (Test-Path -LiteralPath $StdOutPath -PathType Leaf)) {
        return ''
    }
    try {
        $fs = [System.IO.File]::Open($StdOutPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read,
            ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
        try {
            $buf = New-Object byte[] ([int][Math]::Min([int64]$MaxBytes, $fs.Length))
            $n = $fs.Read($buf, 0, $buf.Length)
        } finally {
            $fs.Dispose()
        }
        $text = [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
        $m = [regex]::Match($text, '(?m)^AVS template: [^\r\n]+')
        if ($m.Success) { return $m.Value.Trim() }
    } catch { }
    return ''
}

function Get-BatchPrepareFinishedMarkerPath {
    param([string] $StdOutPath)
    return "$StdOutPath.finished"
}

function Test-PrepareBatchClipFinished {
    param([string] $StdOutPath)
    if ([string]::IsNullOrWhiteSpace($StdOutPath)) { return $false }
    $marker = Get-BatchPrepareFinishedMarkerPath -StdOutPath $StdOutPath
    if (Test-Path -LiteralPath $marker -PathType Leaf) { return $true }
    return (Test-PrepareBatchLogShowsClipFinished -StdOutPath $StdOutPath)
}

function Clear-BatchPrepareFinishedMarker {
    param([string] $StdOutPath)
    if ([string]::IsNullOrWhiteSpace($StdOutPath)) { return }
    $marker = Get-BatchPrepareFinishedMarkerPath -StdOutPath $StdOutPath
    if (Test-Path -LiteralPath $marker) {
        Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
    }
}

function Test-BatchProcessIdStillRunning {
    param([int] $ProcessId)
    if ($ProcessId -le 0) { return $false }
    return $null -ne (Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction SilentlyContinue)
}

function Test-BatchPrepareProcessGone {
    param([System.Diagnostics.Process] $Proc)
    if ($null -eq $Proc) { return $true }
    try {
        $Proc.Refresh()
        if ($Proc.HasExited) { return $true }
    } catch {
        return $true
    }
    return -not (Test-BatchProcessIdStillRunning -ProcessId $Proc.Id)
}

function Get-NormalizedPrepareExitCode {
    param(
        [System.Diagnostics.Process] $Proc,
        [string] $StdOutPath = '',
        [int] $MaxWaitSec = 20
    )
    $deadline = (Get-Date).AddSeconds($MaxWaitSec)
    while ((Get-Date) -lt $deadline) {
        if (Test-PrepareBatchClipFinished -StdOutPath $StdOutPath) {
            $fromLog = Get-BatchFinishedExitCodeFromLog -StdOutPath $StdOutPath
            if ($null -ne $fromLog) {
                Write-Host ("Prepare clip finished (marker/log) - exit {0} from [batch-finished]." -f $fromLog)
                return [int]$fromLog
            }
            Write-Host 'Prepare clip finished (marker/log) - treating as exit 0.'
            return 0
        }
        if ($null -ne $Proc) {
            try {
                $Proc.Refresh()
                if ($Proc.HasExited) {
                    $ec = [int]$Proc.ExitCode
                    if ($ec -eq 0 -or $ec -eq 130) { return $ec }
                }
            } catch { }
        }
        Start-Sleep -Milliseconds 400
    }
    if (Test-PrepareBatchClipFinished -StdOutPath $StdOutPath) {
        $fromLog = Get-BatchFinishedExitCodeFromLog -StdOutPath $StdOutPath
        if ($null -ne $fromLog) {
            Write-Host ("Prepare clip finished (marker/log) - exit {0} from [batch-finished]." -f $fromLog)
            return [int]$fromLog
        }
        Write-Host 'Prepare clip finished (marker/log) - treating as exit 0.'
        return 0
    }
    if ($null -ne $Proc -and -not (Test-BatchProcessIdStillRunning -ProcessId $Proc.Id)) {
        try {
            $Proc.Refresh()
            if ($Proc.HasExited) { return [int]$Proc.ExitCode }
        } catch { }
        Write-Warning "Prepare shell exited without marker/log success: $StdOutPath"
        return 1
    }
    Write-Warning "Timed out waiting for prepare completion marker/log: $StdOutPath"
    return 1
}

function New-HybridBatchChildLogPaths {
    param(
        [string] $LogsRoot,
        [string] $MediaFullPath,
        [string] $Kind = 'clip'
    )
    if (-not (Test-Path -LiteralPath $LogsRoot)) {
        [void][System.IO.Directory]::CreateDirectory($LogsRoot)
    }
    $safe = [System.IO.Path]::GetFileNameWithoutExtension($MediaFullPath) -replace '[^\w\-.]+', '_'
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $kindSafe = ($Kind -replace '[^\w\-.]+', '_').ToLowerInvariant()
    $base = Join-Path $LogsRoot "hybrid_batch_${kindSafe}_${stamp}_${safe}"
    return @{
        StdOut = "${base}.stdout.log"
        StdErr = "${base}.stderr.log"
    }
}

if (Test-Path -LiteralPath $setupVenvBat) {
    $venvResult = Invoke-SafeNativeCommand -SuccessExitCodes @(0) -Command { & $setupVenvBat }
    if (-not $venvResult.Ok) {
        Write-Warning "setup_venv.bat exited $($venvResult.ExitCode); continuing batch."
    }
} else {
    Write-Warning "setup_venv.bat not found: $setupVenvBat"
}

Invoke-SafeRobocopySync -Source $syncSource -Destination $playlistLocal | Out-Null

# Archive/media roots often keep a stale copy beside 3d_playlist_local; robocopy updates the folder copy only.
# Re-invoke with @PSBoundParameters (not @args) so handoff switches (-SkipPotPlayer, -ResumeAfter, etc.) survive.
if ($env:HYBRID_BATCH_USING_SYNCED -ne '1') {
    $syncedBatch = Join-Path $playlistLocal 'run_batch_vr_hybrid.ps1'
    $thisBatch = if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
        [System.IO.Path]::GetFullPath($PSCommandPath)
    } else {
        [System.IO.Path]::GetFullPath($MyInvocation.MyCommand.Path)
    }
    if (Test-Path -LiteralPath $syncedBatch) {
        $syncedFull = [System.IO.Path]::GetFullPath($syncedBatch)
        if ($syncedFull -ne $thisBatch) {
            Write-Host "Continuing in this window from synced batch script: $syncedFull"
            $env:HYBRID_BATCH_USING_SYNCED = '1'
            try {
                & $syncedFull @PSBoundParameters
                $script:HybridSyncedExitCode = [int]$LASTEXITCODE
                exit $script:HybridSyncedExitCode
            } finally {
                Remove-Item Env:HYBRID_BATCH_USING_SYNCED -ErrorAction SilentlyContinue
                # Outer process already Ensure'd via hub leaf; stale synced deploys may skip quit cleanup.
                if (-not $DryRun -and (Get-Command Invoke-DlnaWorkflowQuitCleanup -ErrorAction SilentlyContinue)) {
                    $code = 0
                    try { $code = [int]$script:HybridSyncedExitCode } catch { }
                    $keepLogs = ($code -ne 0) -and ($code -ne 124) -and ($code -ne 130)
                    try {
                        [void](Invoke-DlnaWorkflowQuitCleanup -KeepLogs:$keepLogs)
                    } catch {
                        Write-Warning ("DLNA quit cleanup after synced re-invoke failed: {0}" -f $_.Exception.Message)
                    }
                }
            }
        }
    }
}

if ([string]::IsNullOrWhiteSpace($CompanionBinaryFolder)) { $CompanionBinaryFolder = $companionSyncSource }
$companionLocal = Join-Path $playlistLocal 'AutoHotkey'
if (Test-Path -LiteralPath $companionSyncSource -PathType Container) {
    Invoke-SafeRobocopySync -Source $companionSyncSource -Destination $companionLocal | Out-Null
} else {
    Write-Warning "AutoHotkey sync source missing ($companionSyncSource); using local copy if present: $companionLocal"
}
Set-Location -LiteralPath $playlistLocal

# Retain newest 50 .avs under .\avs (includes hybrid StreamTo3D.flat_temp.*.avs)
$purgeAvsScript = Join-Path $playlistLocal 'Purge-OldAvs.ps1'
if (Test-Path -LiteralPath $purgeAvsScript -PathType Leaf) {
    & $purgeAvsScript -AvsFolder (Join-Path $playlistLocal 'avs') -KeepCount 50
} else {
    Write-Warning "Purge-OldAvs.ps1 not found: $purgeAvsScript"
}

$batchTranscriptActive = $false
$batchTranscriptPath = ''
if (-not $NoBatchLog.IsPresent) {
    $batchLogDir = Join-Path $playlistLocal 'individual_transcode\transcode_logs\hybrid_batch'
    if (-not (Test-Path -LiteralPath $batchLogDir)) {
        [void][System.IO.Directory]::CreateDirectory($batchLogDir)
    }
    $batchTranscriptPath = Join-Path $batchLogDir ("hybrid_batch_console_{0}_{1}.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss'), $PID)
    try {
        Start-Transcript -Path $batchTranscriptPath -Force -ErrorAction Stop | Out-Null
        $batchTranscriptActive = $true
        Write-Host "Batch transcript (console + file): $batchTranscriptPath"
    } catch {
        Write-Warning "Batch transcript failed ($_); continuing with console output only."
    }
}

$potPlayerGateScript = Join-Path $playlistLocal 'individual_transcode\Invoke-BatchPotPlayerGate.ps1'
if (-not (Test-Path -LiteralPath $potPlayerGateScript)) {
    $potPlayerGateScript = Join-Path $syncSource 'individual_transcode\Invoke-BatchPotPlayerGate.ps1'
}
if (-not (Test-Path -LiteralPath $potPlayerGateScript)) {
    throw "Invoke-BatchPotPlayerGate.ps1 not found after sync. Expected under $playlistLocal or $syncSource"
}
. $potPlayerGateScript
$prepareHeartbeatScript = Join-Path $playlistLocal 'individual_transcode\Get-FisheyePrepareHeartbeat.ps1'
if (-not (Test-Path -LiteralPath $prepareHeartbeatScript -PathType Leaf)) {
    $prepareHeartbeatScript = Join-Path $syncSource 'individual_transcode\Get-FisheyePrepareHeartbeat.ps1'
}
if (-not (Test-Path -LiteralPath $prepareHeartbeatScript -PathType Leaf)) {
    throw "Get-FisheyePrepareHeartbeat.ps1 not found after sync. Expected under $playlistLocal or $syncSource"
}
. $prepareHeartbeatScript

$leafFfmpegControlScript = Join-Path $playlistLocal 'individual_transcode\Invoke-LeafFfmpegControl.ps1'
if (-not (Test-Path -LiteralPath $leafFfmpegControlScript -PathType Leaf)) {
    $leafFfmpegControlScript = Join-Path $syncSource 'individual_transcode\Invoke-LeafFfmpegControl.ps1'
}
if (Test-Path -LiteralPath $leafFfmpegControlScript -PathType Leaf) {
    . $leafFfmpegControlScript
}
if (Get-Command Ensure-DlnaSegmentRoot -ErrorAction SilentlyContinue) {
    [void](Ensure-DlnaSegmentRoot -Force)
}
if (Get-Command Get-FisheyeTempRoot -ErrorAction SilentlyContinue) {
    $fisheyeTempRoot = Get-FisheyeTempRoot
    $fisheyeAvsDir = Join-Path $fisheyeTempRoot 'avs'
}

function Wait-FisheyeBatchProcessOrEnterCancel {
    param(
        [System.Diagnostics.Process] $Proc,
        [ref] $CancelledByEnter,
        [string] $StdOutPath = '',
        [int] $HeartbeatSeconds = 60,
        [string] $PrepareWaitMode = 'Poll',
        [datetime] $BatchDeadlineUtc = [datetime]::MinValue,
        [ref] $TimedOutByBatch = $null,
        [string] $HandoffDirectory = '',
        [string] $HandoffActiveSuffix = ''
    )
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $handoffSw = [System.Diagnostics.Stopwatch]::StartNew()
    $warnedNoConsole = $false
    $processGoneAt = $null
    # Echo the child's 'AVS template: ...' line once (prepare runs hidden; its output is only in the log).
    $avsTemplateEchoed = [string]::IsNullOrWhiteSpace($StdOutPath)
    $avsTemplateSw = [System.Diagnostics.Stopwatch]::StartNew()
    $avsTemplateTotalSw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        # Stop looking after 15 min (flat / as-is child logs never have the line; flat prints it in this console).
        if (-not $avsTemplateEchoed -and $avsTemplateTotalSw.Elapsed.TotalSeconds -lt 900 -and $avsTemplateSw.Elapsed.TotalSeconds -ge 2) {
            $avsTemplateLine = Get-PrepareLogAvsTemplateLine -StdOutPath $StdOutPath
            if ($avsTemplateLine) {
                Write-Host $avsTemplateLine
                $avsTemplateEchoed = $true
            }
            $avsTemplateSw.Restart()
        }
        if ($PrepareWaitMode -ne 'Sync') {
            $pollEnterCancel = $false
            if (Get-Command Invoke-BatchConsoleControlPoll -ErrorAction SilentlyContinue) {
                [void](Invoke-BatchConsoleControlPoll -CancelledByEnter ([ref]$pollEnterCancel))
            } elseif (Get-Command Invoke-TranscodeConsoleKeyPoll -ErrorAction SilentlyContinue) {
                [void](Invoke-TranscodeConsoleKeyPoll -AllowEnterCancel -EnterCancel ([ref]$pollEnterCancel))
            } elseif (Test-BatchConsoleCancelKeyPressed) {
                $pollEnterCancel = $true
            }
            if ($pollEnterCancel) {
                $CancelledByEnter.Value = $true
                Write-Host ''
                Write-Host 'Enter pressed - cancelling clip (prepare shell + v360 + ffmpeg)...'
                Stop-FisheyeBatchProcessTree -Proc $Proc
                Stop-HybridBatchFfmpeg
                return
            }
        }

        if ($BatchDeadlineUtc -gt [datetime]::MinValue -and (Test-BatchDeadlineExpired -DeadlineUtc $BatchDeadlineUtc)) {
            Write-Host ''
            Write-Warning 'Batch deadline reached; stopping prepare/chase shell and ffmpeg...'
            if ($null -ne $TimedOutByBatch) { $TimedOutByBatch.Value = $true }
            Stop-FisheyeBatchProcessTree -Proc $Proc
            Stop-HybridBatchFfmpeg
            return
        }

        # Marker/log before Enter-cancel poll: [Console]::In.Peek() can block until a keypress in Poll mode.
        if (Test-PrepareBatchClipFinished -StdOutPath $StdOutPath) {
            Write-Host ''
            Write-Host 'Prepare clip finished (marker/log).'
            if (Test-BatchProcessIdStillRunning -ProcessId $Proc.Id) {
                Start-Sleep -Seconds 1
                if (Test-BatchProcessIdStillRunning -ProcessId $Proc.Id) {
                    Stop-FisheyeBatchProcessTree -Proc $Proc
                }
            }
            return
        }

        $stillRunning = Test-BatchProcessIdStillRunning -ProcessId $Proc.Id
        if (-not $stillRunning) {
            if ([string]::IsNullOrWhiteSpace($StdOutPath)) {
                Write-Host ''
                Write-Host 'Child process exited.'
                return
            }
            if ($null -eq $processGoneAt) {
                $processGoneAt = Get-Date
            }
            $goneSec = ((Get-Date) - $processGoneAt).TotalSeconds
            if ($goneSec -ge 20) {
                Write-Host ''
                Write-Warning "Prepare shell gone ${goneSec}s without marker/log; continuing batch evaluation."
                return
            }
        } else {
            $processGoneAt = $null
        }

        if (-not [string]::IsNullOrWhiteSpace($HandoffDirectory) -and `
            -not [string]::IsNullOrWhiteSpace($HandoffActiveSuffix) -and `
            $handoffSw.Elapsed.TotalSeconds -ge 2 -and `
            (Get-Command Sync-DlnaHybridSegmentHandoff -ErrorAction SilentlyContinue)) {
            Sync-DlnaHybridSegmentHandoff -Directory $HandoffDirectory -ActiveSuffix $HandoffActiveSuffix | Out-Null
            $handoffSw.Restart()
        }

        if (-not $warnedNoConsole -and $PrepareWaitMode -ne 'Sync') {
            try {
                $null = [Console]::KeyAvailable
            } catch {
                Write-Warning 'Console Enter-cancel may be unavailable in this host; close the batch window to stop.'
                $warnedNoConsole = $true
            }
        }
        if ($HeartbeatSeconds -gt 0 -and $sw.Elapsed.TotalSeconds -ge $HeartbeatSeconds) {
            $elapsedSec = [int][Math]::Floor($sw.Elapsed.TotalSeconds)
            $statusHint = if (-not [string]::IsNullOrWhiteSpace($StdOutPath)) {
                Get-PrepareLogStatusHint -StdOutPath $StdOutPath
            } else { '' }
            $statusNote = if ($statusHint) { " last: $statusHint" } else { '' }
            $goneNote = if ($null -ne $processGoneAt) {
                " prepareShellGone=$([int][Math]::Floor(((Get-Date) - $processGoneAt).TotalSeconds))s"
            } else { '' }
            Write-Host "[wait] Prepare/chase still running (${elapsedSec}s).$statusNote$goneNote Space=pause/resume DLNA export; Enter=cancel."
            $sw.Restart()
        }
        Start-Sleep -Milliseconds 250
    }
}

function Wait-FisheyeBatchSleepOrEnterCancel {
    param(
        [int] $Seconds,
        [ref] $CancelledByEnter,
        [datetime] $BatchDeadlineUtc = [datetime]::MinValue,
        [ref] $TimedOutByBatch = $null
    )
    if ($Seconds -le 0) { return }
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        if ($BatchDeadlineUtc -gt [datetime]::MinValue -and (Test-BatchDeadlineExpired -DeadlineUtc $BatchDeadlineUtc)) {
            Write-Host ''
            Write-Warning 'Batch deadline reached during inter-clip wait.'
            if ($null -ne $TimedOutByBatch) { $TimedOutByBatch.Value = $true }
            Stop-HybridBatchFfmpeg
            return
        }
        $pollEnterCancel = $false
        if (Get-Command Invoke-BatchConsoleControlPoll -ErrorAction SilentlyContinue) {
            [void](Invoke-BatchConsoleControlPoll -CancelledByEnter ([ref]$pollEnterCancel))
        } elseif (Get-Command Invoke-TranscodeConsoleKeyPoll -ErrorAction SilentlyContinue) {
            [void](Invoke-TranscodeConsoleKeyPoll -AllowEnterCancel -EnterCancel ([ref]$pollEnterCancel))
        } elseif (Test-BatchConsoleCancelKeyPressed) {
            $pollEnterCancel = $true
        }
        if ($pollEnterCancel) {
            $CancelledByEnter.Value = $true
            Write-Host ''
            Write-Host 'Enter pressed - cancelling batch.'
            Stop-HybridBatchFfmpeg
            return
        }
        Start-Sleep -Milliseconds 200
    }
}

$prepareScript = Resolve-BatchScriptPath -LocalPath $prepareScript -SyncSourceRoot $syncSource `
    -RelativePath 'individual_transcode\Run-V360PrepareFisheye.ps1'
$flatTranscodeScript = Resolve-BatchScriptPath -LocalPath $flatTranscodeScript -SyncSourceRoot $syncSource `
    -RelativePath 'individual_transcode\Run-TranscodeFfmpeg.ps1'
$asisCopyScript = Resolve-BatchScriptPath -LocalPath $asisCopyScript -SyncSourceRoot $syncSource `
    -RelativePath 'individual_transcode\Run-SegmentCopyAsIs.ps1'
$hybridRouteScript = Resolve-BatchScriptPath -LocalPath $hybridRouteScript -SyncSourceRoot $syncSource `
    -RelativePath 'individual_transcode\Resolve-HybridWorkflowRoute.ps1'

# standardize vertical videos without blocking current script! (same as run_batch_convert_streamTo3D.ps1)
$stdizeScript = Join-Path $playlistLocal 'selective_stdize.ps1'
Start-Process pwsh.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$stdizeScript`" -NoPause" -WorkingDirectory $playlistLocal
if (Test-Path -LiteralPath $pythonExe) {
    & $pythonExe (Join-Path $playlistLocal 'generate_media_listings_lcl.py')
} else {
    Write-Warning "Python not found: $pythonExe (media_files.txt will not refresh this run)."
}

# Background poll: new media / .avs -> refresh media_files.txt + fisheye + flat playlists
if (-not $SkipMediaFolderWatcher -and -not $DryRun) {
    $watcherScript = Join-Path $playlistLocal 'Watch-MediaFolderPlaylists.ps1'
    if (Test-Path -LiteralPath $watcherScript -PathType Leaf) {
        & $watcherScript -StartBackground -MediaRoot $mediaRoot -PlaylistLocal $playlistLocal `
            -PollSeconds $MediaFolderWatcherPollSec -PythonExe $pythonExe
    } else {
        Write-Warning "Media folder watcher not found: $watcherScript"
    }
}

function Test-SkipStreamTo3DMediaName {
    param(
        [string] $FileName = '',
        [string] $FullPath = ''
    )
    if (Get-Command Test-Skip3dFormattedMediaName -ErrorAction SilentlyContinue) {
        return (Test-Skip3dFormattedMediaName -FileName $FileName -FullPath $FullPath)
    }
    if (-not [string]::IsNullOrWhiteSpace($FileName) -and $FileName -match '(?i)((_3D)|(\.SBS\.)|(\.TB\.)|(\.HSBS\.)|(\.HTB\.)|(\.3DA\.)|(Full_?SBS)|(Half_?SBS)|(LR_?180_?FISHEYE)|(3d_op_)|(^|[^A-Za-z0-9])(FISHEYE|VR180|VR190|F180|SBS|HSBS|HTB|3DA)([^A-Za-z0-9]|$))') {
        return $true
    }
    if (-not [string]::IsNullOrWhiteSpace($FullPath) -and $FullPath -match '(?i)([\\/]_?fullsbs_?[\\/]|[\\/]_?halfsbs_?[\\/]|[\\/](?:sbs|fisheye|vr180)[\\/])') {
        return $true
    }
    return $false
}

function Get-FisheyeTempAvsFileName {
    param([string] $MediaFullPath)
    $name = [System.IO.Path]::GetFileName($MediaFullPath)
    return "StreamTo3D.fisheye_temp.$name.avs"
}

function Get-FisheyeMezzanineFileName {
    param([string] $MediaBase)
    return ($MediaBase + '.fisheye.frag.mp4')
}

function Get-FisheyeMezzaninePath {
    param([string] $MediaFullPath)
    $base = [System.IO.Path]::GetFileNameWithoutExtension($MediaFullPath)
    return Join-Path $fisheyeTempRoot (Get-FisheyeMezzanineFileName -MediaBase $base)
}

if (-not (Test-Path -LiteralPath $prepareScript)) {
    throw "Prepare script not found: $prepareScript (sync from $syncSource or run robocopy manually)"
}
if (-not (Test-Path -LiteralPath $flatTranscodeScript)) {
    throw "Flat transcode script not found: $flatTranscodeScript (sync from $syncSource or run robocopy manually)"
}
if (-not (Test-Path -LiteralPath $asisCopyScript)) {
    throw "As-is segment copy script not found: $asisCopyScript (sync from $syncSource or run robocopy manually)"
}
if (-not (Test-Path -LiteralPath $hybridRouteScript)) {
    throw "Hybrid route script not found: $hybridRouteScript (sync from $syncSource or run robocopy manually)"
}
. $hybridRouteScript
if (-not (Test-Path -LiteralPath $mediaListFile)) { throw "media_files.txt not found: $mediaListFile" }

$resolveMediaScript = Join-Path $playlistLocal 'individual_transcode\Resolve-FisheyePlaylistMedia.ps1'
$resolveStdMediaScript = Join-Path $playlistLocal 'individual_transcode\Resolve-StandardizedMediaPath.ps1'
if (Test-Path -LiteralPath $resolveMediaScript -PathType Leaf) {
    . $resolveMediaScript
} elseif (Test-Path -LiteralPath $resolveStdMediaScript -PathType Leaf) {
    . $resolveStdMediaScript
}

function Get-FisheyeBatchEligibleMediaPaths {
    param(
        [string[]] $MediaLines,
        [switch] $Quiet
    )
    $eligible = [System.Collections.Generic.List[string]]::new()
    foreach ($line in $MediaLines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $mediaFull = [System.IO.Path]::GetFullPath($line.Trim())
        if (Get-Command Resolve-StandardizedMediaPath -ErrorAction SilentlyContinue) {
            $resolved = Resolve-StandardizedMediaPath -MediaFullPath $mediaFull
            if ($resolved -ne $mediaFull) {
                if (-not $Quiet) {
                    Write-Host "Standardized variant found; batch using: $resolved (listed: $mediaFull)"
                }
            }
            $mediaFull = $resolved
        }
        $baseName = [System.IO.Path]::GetFileName($mediaFull)
        # Already-3D stays eligible; routed to Run-SegmentCopyAsIs at clip time.
        if (-not (Test-Path -LiteralPath $mediaFull -PathType Leaf)) { continue }
        [void]$eligible.Add($mediaFull)
    }
    return [string[]]$eligible.ToArray()
}

function Read-FisheyeBatchMediaListRaw {
    param([string] $MediaListFile)
    if (-not (Test-Path -LiteralPath $MediaListFile -PathType Leaf)) { return @() }
    return @(Get-Content -LiteralPath $MediaListFile -Encoding UTF8 |
        ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
}

function Get-FisheyeBatchPathsFromCursor {
    <#
    .SYNOPSIS
      Continue forward from the cursor through the list tail only (no wrap to head).
      StartAt: include that item through end. After: items strictly after that item through end.
      If the cursor is missing from the live list (replaced), return the full list.
    #>
    param(
        [string[]] $OrderedPaths,
        [string] $AfterFullPath = '',
        [string] $StartAtFullPath = ''
    )
    if ($null -eq $OrderedPaths -or $OrderedPaths.Count -eq 0) { return [string[]]@() }
    $n = $OrderedPaths.Count
    if (-not [string]::IsNullOrWhiteSpace($StartAtFullPath) -and (Get-Command Test-PlaylistEntryMatchesResumeAnchor -ErrorAction SilentlyContinue)) {
        for ($i = 0; $i -lt $n; $i++) {
            if (Test-PlaylistEntryMatchesResumeAnchor -PlaylistEntryFullPath $OrderedPaths[$i] -AnchorFullPath $StartAtFullPath) {
                return [string[]]$OrderedPaths[$i..($n - 1)]
            }
        }
        return [string[]]$OrderedPaths
    }
    if (-not [string]::IsNullOrWhiteSpace($AfterFullPath) -and (Get-Command Test-PlaylistEntryMatchesResumeAnchor -ErrorAction SilentlyContinue)) {
        for ($i = 0; $i -lt $n; $i++) {
            if (Test-PlaylistEntryMatchesResumeAnchor -PlaylistEntryFullPath $OrderedPaths[$i] -AnchorFullPath $AfterFullPath) {
                if ($i + 1 -ge $n) { return [string[]]@() }
                return [string[]]$OrderedPaths[($i + 1)..($n - 1)]
            }
        }
        # Cursor gone (round-robin replace): walk full live list order.
        return [string[]]$OrderedPaths
    }
    return [string[]]$OrderedPaths
}

function Get-FisheyeBatchLiveQueue {
    <#
    .SYNOPSIS
      Re-read media_files.txt (watcher/round-robin may append/replace clips). Continue after the
      current/last clip through the tail only (new items at the end are picked up). No wrap to head.
    #>
    param(
        [string] $MediaListFile,
        [System.Collections.Generic.HashSet[string]] $CompletedFullPaths,
        [string] $AfterFullPath = '',
        [string] $StartAtFullPath = ''
    )
    $raw = @(Read-FisheyeBatchMediaListRaw -MediaListFile $MediaListFile)
    $eligible = @(Get-FisheyeBatchEligibleMediaPaths -MediaLines $raw -Quiet)
    $ordered = @(Get-FisheyeBatchPathsFromCursor -OrderedPaths $eligible `
        -AfterFullPath $AfterFullPath -StartAtFullPath $StartAtFullPath)
    $remaining = [System.Collections.Generic.List[string]]::new()
    foreach ($p in $ordered) {
        $full = [System.IO.Path]::GetFullPath($p)
        if ($null -ne $CompletedFullPaths -and $CompletedFullPaths.Contains($full)) { continue }
        [void]$remaining.Add($full)
    }
    return @{
        Queue     = [string[]]$remaining.ToArray()
        RawCount  = $raw.Count
        LiveCount = $eligible.Count
    }
}

function Resolve-HybridLanSegmentBitrateMbps {
    param(
        [string] $MediaRoot,
        [int] $ExplicitMbps = 0,
        [switch] $SkipLanBitrateCap,
        # Leave out the PC -> Quest result (for the fallback below it).
        [switch] $SkipQuest
    )
    if ($SkipLanBitrateCap) {
        return [pscustomobject]@{ Mbps = 0; Source = 'skipped (-SkipLanBitrateCap)' }
    }
    if ($ExplicitMbps -gt 0) {
        return [pscustomobject]@{ Mbps = $ExplicitMbps; Source = '-SegmentVideoBitrateMbps' }
    }

    # The user's env value from batch start: this batch sets the variable itself for its children.
    $envRaw = [string]$script:HybridUserSegmentBitrateEnv
    if ($envRaw -match '^\s*(\d+)\s*$' -and [int]$Matches[1] -gt 0) {
        return [pscustomobject]@{
            Mbps   = [int]$Matches[1]
            Source = 'LOOP_SEGMENTS_SEGMENT_VIDEO_BITRATE_MBPS'
        }
    }

    # PC -> Quest LAN test from the Quest control page (the link DLNA segments travel).
    $questHelper = Join-Path $playlistLocal 'individual_transcode\Get-QuestLanSegmentBitrate.ps1'
    if (-not $SkipQuest -and (Test-Path -LiteralPath $questHelper -PathType Leaf)) {
        . $questHelper
        $q = Get-QuestLanSegmentBitrateMbps
        if ($q) { return $q }
    }

    $candidates = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($MediaRoot)) {
        [void]$candidates.Add((Join-Path $MediaRoot 'lan_recommended_segment_bitrate.json'))
        [void]$candidates.Add((Join-Path $MediaRoot 'scripts\lan_throughput.json'))
        $parent = Split-Path -Parent $MediaRoot
        if (-not [string]::IsNullOrWhiteSpace($parent)) {
            [void]$candidates.Add((Join-Path $parent 'scripts\lan_throughput.json'))
            [void]$candidates.Add((Join-Path $parent 'archive\lan_recommended_segment_bitrate.json'))
            [void]$candidates.Add((Join-Path $parent 'lan_recommended_segment_bitrate.json'))
        }
    }
    [void]$candidates.Add('L:\pcld_ios_media\scripts\lan_throughput.json')
    [void]$candidates.Add('L:\pcld_ios_media\archive\lan_recommended_segment_bitrate.json')
    [void]$candidates.Add('L:\pcld_ios_media\lan_recommended_segment_bitrate.json')

    foreach ($sidecar in $candidates) {
        if ([string]::IsNullOrWhiteSpace($sidecar)) { continue }
        if (-not (Test-Path -LiteralPath $sidecar -PathType Leaf)) { continue }
        try {
            $doc = Get-Content -LiteralPath $sidecar -Raw -ErrorAction Stop | ConvertFrom-Json
            $rec = 0
            if ($null -ne $doc.recommendedMaxMediaBitrateMbps) {
                $rec = [int]$doc.recommendedMaxMediaBitrateMbps
            }
            if ($rec -gt 0) {
                $measured = $doc.measuredMbps
                $note = if ($null -ne $measured) { "measured $measured Mbps" } else { 'LAN sidecar' }
                return [pscustomobject]@{
                    Mbps   = $rec
                    Source = "$sidecar ($note)"
                }
            }
        } catch {
            Write-Warning ("Could not read LAN bitrate sidecar {0}: {1}" -f $sidecar, $_.Exception.Message)
        }
    }

    return [pscustomobject]@{ Mbps = 0; Source = 'none (Run-TranscodeFfmpeg default 30M)' }
}

$mediaLinesRaw = @(Read-FisheyeBatchMediaListRaw -MediaListFile $mediaListFile)
$mediaLines = @(Get-FisheyeBatchEligibleMediaPaths -MediaLines $mediaLinesRaw)
if ($mediaLines.Count -eq 0) {
    throw "No eligible media in media_files.txt (all skipped, missing, or empty): $mediaListFile"
}

$playlistBundle = Write-BatchPotPlayerPlaylists -MediaFullPaths $mediaLines -PlaylistDir $playlistLocal
$batchSidecarPath = $playlistBundle.SidecarPath
$completedThisRun = [System.Collections.Generic.HashSet[string]]::new(
    [StringComparer]::OrdinalIgnoreCase
)

Write-Host "media_files.txt: $($mediaLinesRaw.Count) entries ($($mediaLines.Count) eligible for batch)"
Write-Host "Queue:           continues after current through live tail; empty tail resets cursor to oldest"
Write-Host "Hybrid route:    $hybridRouteScript"
Write-Host "Fisheye prepare: $prepareScript"
Write-Host "Flat transcode:  $flatTranscodeScript"
Write-Host "PotPlayer DPL:   $($playlistBundle.DplPath)"
Write-Host "Flow:            PotPlayer start clip + DPL playtime -> per-clip asis / flat / fisheye (hybrid_workflow.json)"
$hybridCfg = Get-HybridWorkflowConfig -MediaRoot $mediaRoot -ForceReload
Write-Host ("Route config:    {0}" -f $hybridCfg.Source)
Write-Host ("  asis when:     ref px > {0}; already-3D name; suffix {1}" -f $hybridCfg.AsisAboveReferencePx, $hybridCfg.AsisSegmentSuffix)
Write-Host ("  flat when:     <{0} kbps non-hevc/av1 or <{1} kbps hevc/av1; else fisheye" -f `
    $hybridCfg.FlatNonHevcAv1MaxKbps, $hybridCfg.FlatHevcAv1MaxKbps)
Write-Host ("  bitrate miss:  default {0}" -f $hybridCfg.DefaultKindWhenBitrateUnknown)

$script:HybridUserSegmentBitrateEnv = [string]$env:LOOP_SEGMENTS_SEGMENT_VIDEO_BITRATE_MBPS
# Pinned only when you chose a value (-SegmentVideoBitrateMbps / LOOP_SEGMENTS_SEGMENT_VIDEO_BITRATE_MBPS)
# or -SkipLanBitrateCap (30 Mbps). Otherwise the children get this batch's sidecar result as a
# fallback and every encode (each ~1 min fisheye chase round, each flat clip) reads the latest PC ->
# Quest test first: the Quest page usually measures after the batch started (headset Wi-Fi off).
$script:HybridBitratePinned = ($SegmentVideoBitrateMbps -gt 0) -or $SkipLanBitrateCap -or
    ($script:HybridUserSegmentBitrateEnv -match '^\s*(\d+)\s*$' -and [int]$Matches[1] -gt 0)

function Update-HybridSegmentBitrate {
    param([switch] $Quiet)
    $was = "$($script:HybridSegmentVideoBitrateMbps)/$($script:HybridSegmentFallbackMbps)"
    if ($script:HybridBitratePinned) {
        $r = Resolve-HybridLanSegmentBitrateMbps -MediaRoot $mediaRoot -ExplicitMbps $SegmentVideoBitrateMbps -SkipLanBitrateCap:$SkipLanBitrateCap
        $script:HybridSegmentVideoBitrateMbps = $(if ([int]$r.Mbps -gt 0) { [int]$r.Mbps } else { 30 })
        $script:HybridSegmentFallbackMbps = 0
        $text = "{0} Mbps, fixed ({1})" -f $script:HybridSegmentVideoBitrateMbps, $(if ([int]$r.Mbps -gt 0) { $r.Source } else { '-SkipLanBitrateCap: default' })
    } else {
        $fb = Resolve-HybridLanSegmentBitrateMbps -MediaRoot $mediaRoot -SkipQuest
        $script:HybridSegmentVideoBitrateMbps = 0
        $script:HybridSegmentFallbackMbps = [int]$fb.Mbps
        $q = $null
        $questHelper = Join-Path $playlistLocal 'individual_transcode\Get-QuestLanSegmentBitrate.ps1'
        if (Test-Path -LiteralPath $questHelper -PathType Leaf) { . $questHelper; $q = Get-QuestLanSegmentBitrateMbps }
        $text = "latest PC -> Quest test per encode (now {0}); without one {1}" -f `
            $(if ($q) { "$($q.Mbps) Mbps" } else { 'none yet' }),
            $(if ($script:HybridSegmentFallbackMbps -gt 0) { "$($script:HybridSegmentFallbackMbps) Mbps ($($fb.Source))" } else { '~30 Mbps default' })
        # Not set for the children: it would outrank the Quest result in Run-TranscodeFfmpeg.ps1.
        Remove-Item Env:LOOP_SEGMENTS_SEGMENT_VIDEO_BITRATE_MBPS -ErrorAction SilentlyContinue
    }
    $now = "$($script:HybridSegmentVideoBitrateMbps)/$($script:HybridSegmentFallbackMbps)"
    if (-not $Quiet -or $now -ne $was) { Write-Host "Minute segment bitrate: $text" }
}
$script:HybridSegmentVideoBitrateMbps = -1
$script:HybridSegmentFallbackMbps = -1
Update-HybridSegmentBitrate
$hybridSegmentOutDir = if (Get-Command Get-DlnaSegmentOutputDirectory -ErrorAction SilentlyContinue) {
    Get-DlnaSegmentOutputDirectory -Kind hybrid
} elseif (Get-Command Get-DlnaSegmentRoot -ErrorAction SilentlyContinue) {
    Join-Path (Get-DlnaSegmentRoot) 'hybrid'
} else {
    throw 'Get-DlnaSegmentOutputDirectory not found; cannot resolve hybrid DLNA output under dummy M:.'
}
if (-not (Test-Path -LiteralPath $hybridSegmentOutDir -PathType Container)) {
    New-Item -ItemType Directory -Path $hybridSegmentOutDir -Force | Out-Null
}
Write-Host "Segment output:  multiplex -> $hybridSegmentOutDir\3d_op_%02d_<Full_SBS|LR_180_FISHEYE|LR_180>.mkv (gradual handoff -> keep 2)"
Write-Host "Segment suffix:  Full_SBS (flat) / LR_180_FISHEYE (fisheye) / LR_180 (as-is) - Skybox filename tokens"
if ($SkipPotPlayerSeek) {
    Write-Host 'DPL playtime:    ignored (-SkipPotPlayerSeek); first-clip seek starts at 0s'
} else {
    Write-Host 'DPL playtime:    first clip only (30s backoff); flat -SsMsOverride / fisheye pass-1 mezzanine -ss'
}
if ($InterClipWaitSec -gt 0) {
    Write-Host "Inter-clip wait: ${InterClipWaitSec}s (DLNA buffer between clips; pass -InterClipWaitSec 0 to disable)"
} else {
    Write-Host 'Inter-clip wait: 0s (next clip starts immediately after export finishes)'
}
Write-Host "Batch timeout: ${BatchTimeoutSec}s for entire queue (stops ffmpeg and closes shells)"
if ($PrepareHeartbeatSec -gt 0) {
    Write-Host "Child wait heartbeat: fixed ${PrepareHeartbeatSec}s per clip (-PrepareHeartbeatSec)"
} elseif ($PrepareHeartbeatDivisor -gt 0) {
    Write-Host "Child wait heartbeat: source_duration/${PrepareHeartbeatDivisor}s per clip (ffprobe; fallback 60s if unknown)"
} else {
    Write-Host 'Child wait heartbeat: disabled'
}
Write-Host "Flat path:       StreamTo3D GUI template AVS (passthrough if missing / already SBS) -> Run-TranscodeFfmpeg"
Write-Host "Fisheye path:    prepare -AutoChaseTranscode -ChaseSync (pass-1 50M + pass-2 75M readrate 1)"
Write-Host 'Console:         Space=pause/resume leaf DLNA export ffmpeg (3d_op_*.mkv); Enter=cancel clip/batch'

$mutexName = 'Global\HybridWorkflowBatch'
$timeoutSeconds = 30 * 60
$mutex = $null
$hasHandle = $false
$mutexAcquired = $false
$failures = [System.Collections.Generic.List[string]]::new()
$processed = 0
$skipped = 0
$processedFlat = 0
$processedFisheye = 0
$processedAsIs = 0
$companionsStarted = $false
$batchCancelled = $false
$batchTimedOut = $false
$batchExitCode = 0
$batchFatalError = $false
$lastSuccessfulMedia = ''
$batchOrchestratorStartUtc = Get-BatchOrchestratorStartTimeUtc
$batchDeadlineUtcIso = Get-BatchDeadlineUtcIso -StartUtcIso $batchOrchestratorStartUtc -TimeoutSec $BatchTimeoutSec
$batchDeadlineUtc = Convert-BatchUtcIsoToDateTime -UtcIso $batchDeadlineUtcIso
if ($BatchTimeoutSec -gt 0 -and -not [string]::IsNullOrWhiteSpace($batchDeadlineUtcIso)) {
    Write-Host "Batch deadline (UTC): $batchDeadlineUtcIso (~$(Get-BatchRemainingSeconds -DeadlineUtc $batchDeadlineUtc)s remaining)"
}
$pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
if ($null -ne $pwshCmd) {
    $batchShellExe = $pwshCmd.Source
} else {
    $batchShellExe = (Get-Command powershell -ErrorAction Stop).Source
}
Write-Host "Batch child shell: $batchShellExe"
$batchPrepareLogsRoot = Join-Path $playlistLocal 'individual_transcode\transcode_logs\hybrid_batch_prepare'

try {
    $mutex = New-Object System.Threading.Mutex($false, $mutexName, [ref]$hasHandle)
    $mutexDeadline = (Get-Date).AddSeconds($timeoutSeconds)
    while ((Get-Date) -lt $mutexDeadline) {
        try {
            if ($mutex.WaitOne([TimeSpan]::FromSeconds(2))) {
                $mutexAcquired = $true
                break
            }
        } catch [System.Threading.AbandonedMutexException] {
            # Previous owner closed the window / crashed without ReleaseMutex - we now own it.
            Write-Warning 'Previous hybrid batch left an abandoned mutex (window closed); taking ownership and continuing.'
            $mutexAcquired = $true
            break
        }
        $others = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'run_batch_vr_hybrid|Run-V360PrepareFisheye|Run-TranscodeFfmpeg' })
        $otherNote = if ($others.Count -gt 0) {
            " (other hybrid/prepare/transcode pid(s): $(($others | ForEach-Object { $_.ProcessId }) -join ', '))"
        } else { '' }
        Write-Host "Waiting for hybrid batch mutex...${otherNote} Press Ctrl+C to abort wait."
    }
    if (-not $mutexAcquired) {
        Write-Warning "Another hybrid batch already running or ${timeoutSeconds}s wait timed out. Exiting"
        return
    }

    Write-Host 'Mutex acquired. Starting hybrid flat/fisheye batch...'
    # Quest session: PC Wi-Fi, proximity sensor off, Quest control page, iPhone hotspot (its End session
    # button stops this window and cleans up the Quest). As early as possible: right after the
    # duplicate-run check and before the PotPlayer gate, so it all comes up while a start clip is picked.
    # PLAYLIST_QUEST_SESSION=0 skips.
    if (-not $DryRun) {
        $questSessionScript = Join-Path $playlistLocal 'individual_transcode\Start-PlaylistQuestSession.ps1'
        if (Test-Path -LiteralPath $questSessionScript -PathType Leaf) {
            # -DeadlineUtc (XR page countdown) only if that copy has it: a synced older 3d_playlist_local would reject it.
            $qsArgs = @{ WorkflowPid = $PID; WorkflowName = 'hybrid' }
            try { if ((Get-Command -Name $questSessionScript -ErrorAction Stop).Parameters.ContainsKey('DeadlineUtc')) { $qsArgs.DeadlineUtc = [string]$batchDeadlineUtcIso } } catch {}
            try { & $questSessionScript @qsArgs } catch { Write-Warning "Quest session: $($_.Exception.Message)" }
        }
    }

    if (-not $DryRun -and -not $SkipPotPlayer -and -not $SkipCompanionBinaries) {
        $companionFolder = Resolve-CompanionBinaryFolder -Preferred $CompanionBinaryFolder -PlaylistLocal $playlistLocal
        if ([string]::IsNullOrWhiteSpace($companionFolder)) {
            Write-Warning 'AutoHotkey companion folder not found; exit PotPlayer with File > Exit during the gate.'
        } else {
            Write-Host "AutoHotkey companions folder: $companionFolder"
            $companionsStarted = Start-BatchCompanionBinaries -FolderPath $companionFolder
            if (-not $companionsStarted) {
                Write-Warning 'AutoHotkey companions did not start; exit PotPlayer with File > Exit during the gate.'
            } elseif ($companionsStarted) {
                Start-Sleep -Seconds 2
            }
        }
    }

    try {
        Invoke-BatchPotPlayerDplGate -DplFullPath $playlistBundle.DplPath `
            -DryRun:($DryRun.IsPresent) -Skip:($SkipPotPlayer.IsPresent) -PotPlayerExePath $PotPlayerExe `
            -CompanionBinaryFolder $CompanionBinaryFolder -SkipCompanionBinaries:($SkipCompanionBinaries.IsPresent -or $companionsStarted) | Out-Null
    } catch {
        throw "PotPlayer start-clip gate failed: $(Get-PotPlayerGateErrorText $_)"
    }

    if ($companionsStarted) {
        Write-Host 'PotPlayer gate done; stopping AutoHotkey companions before transcode queue...'
        Stop-BatchCompanionBinaries
        $companionsStarted = $false
        Start-Sleep -Seconds 1
    }

    Write-Host 'Resolving batch queue anchor from PotPlayer DPL...'
    $queueStartAt = ''
    try {
        $anchor = Resolve-BatchPlaylistAnchor -DplPath $playlistBundle.DplPath `
            -SidecarPath $batchSidecarPath -PlaylistDir $playlistBundle.PlaylistDir -ResumeAfter $ResumeAfter
        $mediaLines = @(Get-BatchOrderRotatedForAnchor -OrderedPaths $mediaLines `
            -AnchorPath $anchor.AnchorPath -AnchorMode $anchor.AnchorMode)
        if (-not [string]::IsNullOrWhiteSpace($anchor.AnchorPath) -and $anchor.AnchorMode -eq 'after') {
            # ResumeAfter / sidecar: treat anchor as already done so live refresh starts after it.
            $anchorFull = [System.IO.Path]::GetFullPath($anchor.AnchorPath)
            [void]$completedThisRun.Add($anchorFull)
            $lastSuccessfulMedia = $anchorFull
        } elseif (-not [string]::IsNullOrWhiteSpace($anchor.AnchorPath) -and $anchor.AnchorMode -eq 'at') {
            $queueStartAt = [System.IO.Path]::GetFullPath($anchor.AnchorPath)
        }
    } catch {
        Write-Warning "PotPlayer anchor ignored; using full queue order: $($_.Exception.Message)"
    }

    Write-Host "Batch queue: $($mediaLines.Count) clip(s) at start (live refresh before each clip)."
    Write-Host "Batch control window pid=$PID - Space=pause/resume leaf export; Enter=cancel clip/batch."
    Write-Host ''
    # Start paused: pass-1 runs; the leaf export pauses as soon as it starts (Space resumes). PLAYLIST_START_PAUSED=0 skips.
    if (-not $DryRun -and (Get-Command Enable-WorkflowStartPause -ErrorAction SilentlyContinue)) {
        [void](Enable-WorkflowStartPause -Label 'Batch')
    }

    # DPL gate: start clip + playtime (30s backoff). First batch clip only: pass-1 mezzanine -ss from DPL;
    # pass-2 chase starts at mezzanine t=0 (mezzanine already begins at the PotPlayer position).
    $applyPotPlayerSeek = -not $SkipPotPlayerSeek.IsPresent
    $dplSeekApplied = $false
    $clipOrdinal = 0
    $emptyTailStreak = 0

    if ($DryRun) {
        $dryRunIdx = 0
        foreach ($line in $mediaLines) {
            $mediaFull = [System.IO.Path]::GetFullPath($line)
            $baseName = [System.IO.Path]::GetFileName($mediaFull)
            if (-not (Test-Path -LiteralPath $mediaFull -PathType Leaf)) {
                Write-Host "[DryRun][Missing] $mediaFull"
                continue
            }
            if (Test-SkipStreamTo3DMediaName -FileName $baseName -FullPath $mediaFull) {
                $cfgAsis = Get-HybridWorkflowConfig -MediaRoot $mediaRoot
                $asisSuffix = [string]$cfgAsis.AsisSegmentSuffix
                if ([string]::IsNullOrWhiteSpace($asisSuffix)) { $asisSuffix = 'LR_180' }
                Write-Host ("[DryRun][AsIs] suffix={0} :: already-3D stream copy -> hybrid" -f $asisSuffix)
                Write-Host "  media: $mediaFull"
                Write-Host ("  DLNA:  {0}\3d_op_%02d_{1}.mkv (-c copy -re)" -f $hybridSegmentOutDir, $asisSuffix)
            } else {
                $route = Resolve-HybridWorkflowRoute -MediaFullPath $mediaFull -MediaRoot $mediaRoot
                Write-Host ("[DryRun][Clip] route={0} suffix={1} :: {2}" -f $route.Kind, $route.Suffix, $route.Reason)
                Write-Host "  media: $mediaFull"
                Write-Host ("  DLNA:  {0}\3d_op_%02d_{1}.mkv" -f $hybridSegmentOutDir, $route.Suffix)
                if ($route.Kind -eq 'asis') {
                    Write-Host ("  asis (ref > {0}): Run-SegmentCopyAsIs (-c copy -re) -> ...\hybrid\" -f $route.AsisAboveReferencePx)
                } elseif ($route.Kind -eq 'fisheye') {
                    $avs = Join-Path $fisheyeAvsDir (Get-FisheyeTempAvsFileName -MediaFullPath $mediaFull)
                    $frag = Get-FisheyeMezzaninePath -MediaFullPath $mediaFull
                    Write-Host '  fisheye prepare -AutoChaseTranscode -ChaseSync -SegmentNameSuffix LR_180_FISHEYE -> ...\hybrid\'
                    Write-Host "  mezz:  $frag"
                    Write-Host "  avs:   $avs"
                } else {
                    $flatAvsDir = Join-Path $playlistLocal 'avs'
                    $flatAvsName = Get-FlatTempAvsFileName -MediaFullPath $mediaFull
                    $flatAvs = Join-Path $flatAvsDir $flatAvsName
                    Write-Host '  flat StreamTo3D GUI template AVS -> Run-TranscodeFfmpeg -> ...\hybrid\'
                    Write-Host "  template: individual_transcode\StreamTo3D.gui.template.avs (passthrough StackHorizontal if missing / already SBS)"
                    Write-Host "  avs out: $flatAvs"
                }
            }
            if ($dryRunIdx -eq 0) {
                if ($applyPotPlayerSeek) {
                    $drySeek = Resolve-BatchPotPlayerInitialSeekMs -DplPath $playlistBundle.DplPath `
                        -MediaFullPath $mediaFull -PlaylistDir $playlistBundle.PlaylistDir
                    Write-Host "  first-clip seek (from DPL playtime): $drySeek ms"
                } else {
                    Write-Host '  first-clip seek: 0 ms (-SkipPotPlayerSeek or no DPL playtime)'
                }
            }
            $dryRunIdx++
        }
        return
    }

    while (-not $batchCancelled -and -not $batchTimedOut) {
        if (Test-BatchDeadlineExpired -DeadlineUtc $batchDeadlineUtc) {
            Write-Warning "Batch deadline reached before selecting next clip."
            $batchTimedOut = $true
            break
        }

        $startAt = ''
        $after = $lastSuccessfulMedia
        if ([string]::IsNullOrWhiteSpace($after) -and -not [string]::IsNullOrWhiteSpace($queueStartAt)) {
            $startAt = $queueStartAt
        }
        $live = Get-FisheyeBatchLiveQueue -MediaListFile $mediaListFile `
            -CompletedFullPaths $completedThisRun -AfterFullPath $after -StartAtFullPath $startAt
        $mediaLines = @($live.Queue)
        if ($mediaLines.Count -eq 0) {
            $hadCursor = -not [string]::IsNullOrWhiteSpace($after) -or -not [string]::IsNullOrWhiteSpace($startAt)
            if ($hadCursor) {
                Write-Host ("Live tail empty (raw={0} eligible={1} completed={2}); resetting cursor to oldest live item." -f `
                    $live.RawCount, $live.LiveCount, $completedThisRun.Count)
                $lastSuccessfulMedia = ''
                $queueStartAt = ''
                $emptyTailStreak = 0
                continue
            }
            $emptyTailStreak++
            if ($emptyTailStreak -gt 1) {
                Write-Host ("No new items after cursor reset + idle wait (raw={0} eligible={1} completed={2}). Finishing." -f `
                    $live.RawCount, $live.LiveCount, $completedThisRun.Count)
                break
            }
            $idlePoll = [Math]::Max(5, [int]$LiveQueueIdlePollSec)
            Write-Host ("Live list empty after cursor reset (raw={0} eligible={1} completed={2}); waiting up to {3}s for new items..." -f `
                $live.RawCount, $live.LiveCount, $completedThisRun.Count, $idlePoll)
            $enterCancel = $false
            $idleTimedOut = $false
            Wait-FisheyeBatchSleepOrEnterCancel -Seconds $idlePoll -CancelledByEnter ([ref]$enterCancel) `
                -BatchDeadlineUtc $batchDeadlineUtc -TimedOutByBatch ([ref]$idleTimedOut)
            if ($idleTimedOut) {
                $batchTimedOut = $true
                break
            }
            if ($enterCancel) {
                if (-not [string]::IsNullOrWhiteSpace($lastSuccessfulMedia)) {
                    Write-TranscodeProgressSidecar -SidecarPath $batchSidecarPath -CompletedFullPath $lastSuccessfulMedia
                    Write-Host "Saved last completed clip on cancel: $lastSuccessfulMedia"
                }
                Write-Warning 'Batch cancelled while waiting for new live-queue items.'
                $batchCancelled = $true
                break
            }
            continue
        }
        $emptyTailStreak = 0

        $mediaFull = [System.IO.Path]::GetFullPath($mediaLines[0])
        $baseName = [System.IO.Path]::GetFileName($mediaFull)
        $clipOrdinal++

        # Sidecar fallback refreshed per clip (the Quest result itself is read by every encode).
        Update-HybridSegmentBitrate -Quiet

        # Defensive: eligible filter already requires existence; skip if raced with round-robin delete.
        if (-not (Test-Path -LiteralPath $mediaFull -PathType Leaf)) {
            Write-Warning "[Missing] $mediaFull (refreshing live queue; not counted as failure)"
            [void]$completedThisRun.Add($mediaFull)  # avoid tight retry loop on same path
            continue
        }

        Write-Host ''
        Write-Host ("=== Clip {0} (live remaining {1}): {2} ===" -f $clipOrdinal, $mediaLines.Count, $mediaFull)

        try {
            $initialSeekMs = -1
            if ($applyPotPlayerSeek -and -not $dplSeekApplied) {
                $initialSeekMs = Resolve-BatchPotPlayerInitialSeekMs -DplPath $playlistBundle.DplPath `
                    -MediaFullPath $mediaFull -PlaylistDir $playlistBundle.PlaylistDir
                $dplSeekApplied = $true
            }

            $segmentOutDir = $hybridSegmentOutDir
            if (-not (Test-Path -LiteralPath $segmentOutDir -PathType Container)) {
                New-Item -ItemType Directory -Path $segmentOutDir -Force | Out-Null
            }

            $isAsIs3d = Test-SkipStreamTo3DMediaName -FileName $baseName -FullPath $mediaFull
            $routeKind = 'flat'
            $routeSuffix = 'Full_SBS'
            $routeReason = ''
            if ($isAsIs3d) {
                $routeKind = 'asis'
                $cfgAsis = Get-HybridWorkflowConfig -MediaRoot $mediaRoot
                $routeSuffix = [string]$cfgAsis.AsisSegmentSuffix
                if ([string]::IsNullOrWhiteSpace($routeSuffix) -and (Get-Command Get-AsIsDlnaSegmentSuffix -ErrorAction SilentlyContinue)) {
                    $routeSuffix = Get-AsIsDlnaSegmentSuffix -FileName $baseName -FullPath $mediaFull
                }
                if ([string]::IsNullOrWhiteSpace($routeSuffix)) { $routeSuffix = 'LR_180' }
                $routeReason = 'already-3D source -> stream-copy minute segments'
            } else {
                $route = Resolve-HybridWorkflowRoute -MediaFullPath $mediaFull -MediaRoot $mediaRoot
                $routeKind = $route.Kind
                $routeSuffix = $route.Suffix
                $routeReason = $route.Reason
            }
            # Keep prior-suffix segments until new wrap pair starts writing (Sync-DlnaHybridSegmentHandoff during wait).
            Write-Host ("Route: {0} -> {1}\3d_op_%02d_{2}.mkv ({3})" -f $routeKind, $segmentOutDir, $routeSuffix, $routeReason)

            $childProc = $null
            $childLogs = $null
            $childStdOutForWait = ''
            $usePrepareExitNormalization = $false

            if ($routeKind -eq 'asis') {
                $asisArgs = @(
                    '-File', $asisCopyScript,
                    '-LiteralPath', $mediaFull, '-NoPause',
                    '-SegmentNameSuffix', $routeSuffix,
                    '-OutputDirectory', $segmentOutDir,
                    '-TranscodeTimeoutSec', '-1',
                    '-WorkflowDeadlineUtc', $batchDeadlineUtcIso,
                    '-OrchestratorPid', "$PID",
                    '-OrchestratorStartTimeUtc', $batchOrchestratorStartUtc
                )
                if ($initialSeekMs -ge 0) {
                    $asisArgs += @('-SsMsOverride', "$initialSeekMs")
                } else {
                    # Batch: do not fall back to PotPlayer RememberFiles (would remux only a mid-file tail).
                    $asisArgs += @('-SsMsOverride', '0')
                }
                $childLogs = New-HybridBatchChildLogPaths -LogsRoot $batchPrepareLogsRoot -MediaFullPath $mediaFull -Kind 'asis'
                Clear-BatchPrepareFinishedMarker -StdOutPath $childLogs.StdOut
                $asisArgs += @('-BatchStdOutLog', $childLogs.StdOut)
                Clear-BatchPendingConsoleKeys
                $childProc = Start-BatchHiddenPowerShellFile -Arguments $asisArgs `
                    -WorkingDirectory $playlistLocal -ShellExe $batchShellExe
                if ($null -eq $childProc) {
                    throw 'Could not start as-is segment copy shell.'
                }
                $childStdOutForWait = $childLogs.StdOut
                $usePrepareExitNormalization = $true
                Write-Host ("As-is copy shell pid={0} (suffix {1}; -c copy -re)" -f $childProc.Id, $routeSuffix)
            } elseif ($routeKind -eq 'fisheye') {
                $prepareArgs = @(
                    '-File', $prepareScript,
                    '-LiteralPath', $mediaFull, '-NoPause', '-AutoChaseTranscode', '-ChaseSync',
                    '-MezzanineReadyTimeoutSec', "$MezzanineReadyTimeoutSec",
                    '-MezzanineReadyMinBytes', "$MezzanineReadyMinBytes",
                    '-ChasePollDelaySec', "$ChasePollDelaySec",
                    '-ChaseMaxStaleWaits', "$ChaseMaxStaleWaits",
                    '-WorkflowDeadlineUtc', $batchDeadlineUtcIso,
                    '-OrchestratorPid', "$PID",
                    '-OrchestratorStartTimeUtc', $batchOrchestratorStartUtc,
                    '-SegmentNameSuffix', 'LR_180_FISHEYE',
                    '-SegmentOutputDirectory', $segmentOutDir
                )
                if ($script:HybridSegmentVideoBitrateMbps -gt 0) {
                    $prepareArgs += @('-SegmentVideoBitrateMbps', "$($script:HybridSegmentVideoBitrateMbps)")
                } elseif ($script:HybridSegmentFallbackMbps -gt 0) {
                    $prepareArgs += @('-SegmentVideoBitrateFallbackMbps', "$($script:HybridSegmentFallbackMbps)")
                }
                if ($initialSeekMs -ge 0) {
                    $prepareArgs += @('-ChaseInitialSeekMs', "$initialSeekMs")
                }

                $childLogs = New-HybridBatchChildLogPaths -LogsRoot $batchPrepareLogsRoot -MediaFullPath $mediaFull -Kind 'fisheye'
                Clear-BatchPrepareFinishedMarker -StdOutPath $childLogs.StdOut
                $prepareArgs += @('-BatchStdOutLog', $childLogs.StdOut)
                Clear-BatchPendingConsoleKeys
                $childProc = Start-BatchHiddenPowerShellFile -Arguments $prepareArgs `
                    -WorkingDirectory $playlistLocal -ShellExe $batchShellExe `
                    -RedirectStandardError $childLogs.StdErr
                if ($null -eq $childProc) {
                    throw 'Could not start fisheye prepare/chase shell.'
                }
                $childStdOutForWait = $childLogs.StdOut
                $usePrepareExitNormalization = $true
                Write-Host "Fisheye prepare/chase shell pid=$($childProc.Id) (output -> $($childLogs.StdOut))"
                Write-Host 'Pass-2 chase: -readrate 1 (~1x DLNA viewing pace; preset slow).'
            } else {
                # Flat Full-SBS: StreamTo3D GUI template (2D->3D), or passthrough template if missing / already SBS.
                $flatAvsDir = Join-Path $playlistLocal 'avs'
                $flatAvsPath = Join-Path $flatAvsDir (Get-FlatTempAvsFileName -MediaFullPath $mediaFull)
                $flatAvs = Export-FlatPassthroughAvsFromTemplate -MediaFullPath $mediaFull -AvsOutFullPath $flatAvsPath
                Write-Host "Flat template AVS: $flatAvs"

                $flatArgs = @(
                    '-File', $flatTranscodeScript,
                    '-LiteralPath', $flatAvs,
                    '-NoPause', '-SkipOrchestrator', '-NoLogFile',
                    '-TranscodeTimeoutSec', '-1',
                    '-WorkflowDeadlineUtc', $batchDeadlineUtcIso,
                    '-OrchestratorPid', "$PID",
                    '-OrchestratorStartTimeUtc', $batchOrchestratorStartUtc,
                    '-SegmentNameSuffix', 'Full_SBS',
                    '-OutputDirectory', $segmentOutDir
                )
                if ($script:HybridSegmentVideoBitrateMbps -gt 0) {
                    $flatArgs += @('-SegmentVideoBitrateMbps', "$($script:HybridSegmentVideoBitrateMbps)")
                } elseif ($script:HybridSegmentFallbackMbps -gt 0) {
                    $flatArgs += @('-SegmentVideoBitrateFallbackMbps', "$($script:HybridSegmentFallbackMbps)")
                }
                if ($initialSeekMs -ge 0) {
                    $flatArgs += @('-SsMsOverride', "$initialSeekMs")
                }
                $childLogs = New-HybridBatchChildLogPaths -LogsRoot $batchPrepareLogsRoot -MediaFullPath $mediaFull -Kind 'flat'
                Clear-BatchPendingConsoleKeys
                $childProc = Start-BatchHiddenPowerShellFile -Arguments $flatArgs `
                    -WorkingDirectory $playlistLocal -ShellExe $batchShellExe `
                    -RedirectStandardError $childLogs.StdErr
                if ($null -eq $childProc) {
                    throw 'Could not start flat template-AVS transcode shell.'
                }
                Write-Host ("Flat template encode shell pid={0} (suffix Full_SBS)" -f $childProc.Id)
            }

            Write-Host "Child wait mode: $PrepareWaitMode"
            $clipHeartbeatSec = Resolve-PrepareWaitHeartbeatSeconds -MediaFullPath $mediaFull `
                -FixedHeartbeatSec $PrepareHeartbeatSec -Divisor $PrepareHeartbeatDivisor
            if ($PrepareHeartbeatSec -gt 0) {
                Write-Host "Child wait heartbeat: ${clipHeartbeatSec}s (fixed)"
            } else {
                $durHint = Get-BatchMediaDurationSeconds -MediaFullPath $mediaFull
                $durNote = if ($null -ne $durHint -and $durHint -gt 0) {
                    "~$([math]::Round($durHint))s source / $PrepareHeartbeatDivisor"
                } else { 'duration unknown; fallback 60s' }
                Write-Host "Child wait heartbeat: ${clipHeartbeatSec}s ($durNote)"
            }

            $enterCancel = $false
            $clipTimedOut = $false
            Wait-FisheyeBatchProcessOrEnterCancel -Proc $childProc -CancelledByEnter ([ref]$enterCancel) `
                -StdOutPath $childStdOutForWait -PrepareWaitMode $PrepareWaitMode `
                -HeartbeatSeconds $clipHeartbeatSec -BatchDeadlineUtc $batchDeadlineUtc `
                -TimedOutByBatch ([ref]$clipTimedOut) `
                -HandoffDirectory $segmentOutDir -HandoffActiveSuffix $routeSuffix

            if ($usePrepareExitNormalization) {
                $clipExitCode = Get-NormalizedPrepareExitCode -Proc $childProc -StdOutPath $childStdOutForWait
            } else {
                $clipExitCode = 1
                if ($null -ne $childProc) {
                    try {
                        $childProc.Refresh()
                        if ($childProc.HasExited) { $clipExitCode = [int]$childProc.ExitCode }
                    } catch { }
                }
            }
            if ($clipTimedOut) {
                $batchTimedOut = $true
                $clipExitCode = 124
            }
            Write-Host ("{0} finished (exit {1}) for: {2}" -f $routeKind, $clipExitCode, $mediaFull)

            if (Get-Command Sync-DlnaHybridSegmentHandoff -ErrorAction SilentlyContinue) {
                Sync-DlnaHybridSegmentHandoff -Directory $segmentOutDir -ActiveSuffix $routeSuffix -Finalize | Out-Null
            } elseif (Get-Command Clear-DlnaExportSegments -ErrorAction SilentlyContinue) {
                Clear-DlnaExportSegments -Directory $segmentOutDir -ActiveSuffix $routeSuffix -KeepCount 2 | Out-Null
            }

            if ($enterCancel -or $clipExitCode -eq 130) {
                if (-not [string]::IsNullOrWhiteSpace($lastSuccessfulMedia)) {
                    Write-TranscodeProgressSidecar -SidecarPath $batchSidecarPath -CompletedFullPath $lastSuccessfulMedia
                    Write-Host "Saved last completed clip on cancel: $lastSuccessfulMedia"
                }
                Write-Warning "Batch cancelled during clip (exit $clipExitCode): $mediaFull"
                $batchCancelled = $true
                break
            }
            if ($clipExitCode -eq 124) {
                Write-Warning "Batch deadline reached during clip (exit 124)."
                $batchTimedOut = $true
                break
            }
            if ($clipExitCode -ne 0) {
                $errHint = if ($null -ne $childLogs -and -not [string]::IsNullOrWhiteSpace($childLogs.StdErr)) {
                    $childLogs.StdErr
                } elseif ($null -ne $childLogs) {
                    $childLogs.StdOut
                } else { '(no log path)' }
                throw "$routeKind exited with code $clipExitCode (see $errHint)"
            }

            $processed++
            if ($routeKind -eq 'asis') { $processedAsIs++ }
            elseif ($routeKind -eq 'flat') { $processedFlat++ }
            else { $processedFisheye++ }
            $lastSuccessfulMedia = $mediaFull
            [void]$completedThisRun.Add($mediaFull)
            Write-TranscodeProgressSidecar -SidecarPath $batchSidecarPath -CompletedFullPath $mediaFull
            Write-Host "Clip completed (exit 0, ${routeKind}): $mediaFull"

            $peek = Get-FisheyeBatchLiveQueue -MediaListFile $mediaListFile `
                -CompletedFullPaths $completedThisRun -AfterFullPath $lastSuccessfulMedia
            if ($peek.Queue.Count -gt 0) {
                Write-Host "Next in live queue: $($peek.Queue[0]) ($($peek.Queue.Count) remaining)"
            } else {
                Write-Host 'Next in live queue: (none)'
            }

            if ($peek.Queue.Count -gt 0 -and $InterClipWaitSec -gt 0) {
                Write-Host "Waiting ${InterClipWaitSec}s for DLNA to finish viewing last exported minute..."
                $enterCancel = $false
                $interClipTimedOut = $false
                Wait-FisheyeBatchSleepOrEnterCancel -Seconds $InterClipWaitSec -CancelledByEnter ([ref]$enterCancel) `
                    -BatchDeadlineUtc $batchDeadlineUtc -TimedOutByBatch ([ref]$interClipTimedOut)
                if ($interClipTimedOut) {
                    $batchTimedOut = $true
                    break
                }
                if ($enterCancel) {
                    if (-not [string]::IsNullOrWhiteSpace($lastSuccessfulMedia)) {
                        Write-TranscodeProgressSidecar -SidecarPath $batchSidecarPath -CompletedFullPath $lastSuccessfulMedia
                        Write-Host "Saved last completed clip on cancel: $lastSuccessfulMedia"
                    }
                    Write-Warning 'Batch cancelled during inter-clip wait.'
                    $batchCancelled = $true
                    break
                }
            }
        } catch {
            $errText = if ($_.Exception) { $_.Exception.Message } else { [string]$_ }
            Write-Warning "Clip failed: $mediaFull : $errText"
            $failures.Add("$mediaFull : $errText")
            # Do not retry the same path forever this run; live refresh may replace it via round-robin.
            [void]$completedThisRun.Add($mediaFull)
        }
    }

    Write-Host ''
    if ($batchTimedOut) {
        Write-Warning ("Hybrid batch timed out after {0}s (batch deadline exceeded). Processed={1} (flat={2} fisheye={3} asis={4}) Skipped={5} Failed={6}" -f `
            $BatchTimeoutSec, $processed, $processedFlat, $processedFisheye, $processedAsIs, $skipped, $failures.Count)
        $batchExitCode = 124
    } elseif ($batchCancelled) {
        Write-Host ("Hybrid batch cancelled. Processed={0} (flat={1} fisheye={2} asis={3}) Skipped={4} Failed={5}" -f `
            $processed, $processedFlat, $processedFisheye, $processedAsIs, $skipped, $failures.Count)
    } else {
        Write-Host ("Hybrid batch finished. Processed={0} (flat={1} fisheye={2} asis={3}) Skipped={4} Failed={5}" -f `
            $processed, $processedFlat, $processedFisheye, $processedAsIs, $skipped, $failures.Count)
    }
    if ($failures.Count -gt 0) {
        Write-Host 'Failures:'
        $failures | ForEach-Object { Write-Host "  $_" }
        if ($batchExitCode -eq 0) { $batchExitCode = 1 }
    }
}
catch [System.UnauthorizedAccessException] {
    # First, before the waits below: so the phone has the ended hold (by Bluetooth, else iCloud) before it is unplugged.
    if (Get-Command Release-PlaylistHotspotHoldOnQuit -ErrorAction SilentlyContinue) { Release-PlaylistHotspotHoldOnQuit }
    Write-Warning "Access denied for mutex '$mutexName'."
    $batchFatalError = $true
    if ($batchExitCode -eq 0) { $batchExitCode = 1 }
    Start-Sleep -Seconds 8
}
catch {
    if (Get-Command Release-PlaylistHotspotHoldOnQuit -ErrorAction SilentlyContinue) { Release-PlaylistHotspotHoldOnQuit }
    $errText = if ($_.Exception) { $_.Exception.Message } else { [string]$_ }
    Write-Warning "Batch stopped: $errText"
    $batchFatalError = $true
    if ($batchExitCode -eq 0) { $batchExitCode = 1 }
    Write-Host 'Batch window closing in 12 seconds (check messages above)...'
    Start-Sleep -Seconds 12
}
finally {
    if (Get-Command Release-PlaylistHotspotHoldOnQuit -ErrorAction SilentlyContinue) { Release-PlaylistHotspotHoldOnQuit }
    if ($batchTranscriptActive) {
        try { Stop-Transcript | Out-Null } catch { }
        $batchTranscriptActive = $false
        if (-not [string]::IsNullOrWhiteSpace($batchTranscriptPath)) {
            Write-Host "Batch transcript saved: $batchTranscriptPath"
        }
    }
    if ($companionsStarted) {
        Stop-BatchCompanionBinaries
    }
    if ($batchCancelled -or $batchTimedOut) {
        Stop-HybridBatchFfmpeg
    }
    if (-not $DryRun -and (Get-Command Invoke-DlnaWorkflowQuitCleanup -ErrorAction SilentlyContinue)) {
        # Keep logs only for real errors. Timeout (124) and user cancel (130) purge DLNA-root logs.
        $isTimeoutOrCancel = $batchTimedOut -or $batchCancelled -or
            ($batchExitCode -eq 124) -or ($batchExitCode -eq 130)
        $keepLogsOnError = (-not $isTimeoutOrCancel) -and (
            $batchFatalError -or ($failures.Count -gt 0) -or ($batchExitCode -ne 0)
        )
        try {
            [void](Invoke-DlnaWorkflowQuitCleanup -KeepLogs:$keepLogsOnError)
        } catch {
            Write-Warning ("DLNA quit cleanup failed: {0}" -f $_.Exception.Message)
        }
    } elseif (-not $DryRun -and (Get-Command Obfuscate-DlnaSegmentRootMedia -ErrorAction SilentlyContinue)) {
        # Legacy fallback if hub leaf is older than Invoke-DlnaWorkflowQuitCleanup.
        $isTimeoutOrCancel = $batchTimedOut -or $batchCancelled -or
            ($batchExitCode -eq 124) -or ($batchExitCode -eq 130)
        $keepLogsOnError = (-not $isTimeoutOrCancel) -and (
            $batchFatalError -or ($failures.Count -gt 0) -or ($batchExitCode -ne 0)
        )
        try {
            [void](Obfuscate-DlnaSegmentRootMedia -KeepLogs:$keepLogsOnError)
        } catch {
            Write-Warning ("DLNA root media obfuscate on quit failed: {0}" -f $_.Exception.Message)
        }
        if (Get-Command Remove-DlnaSegmentRootSubst -ErrorAction SilentlyContinue) {
            try { [void](Remove-DlnaSegmentRootSubst) } catch {
                Write-Warning ("DLNA root F: subst cleanup on quit failed: {0}" -f $_.Exception.Message)
            }
        }
    }
    if ($null -ne $mutex -and $mutexAcquired) {
        try { $mutex.ReleaseMutex() | Out-Null } catch { }
        try { $mutex.Dispose() } catch { }
        Write-Host 'Mutex released.'
    }
}

if ($batchExitCode -ne 0) {
    exit $batchExitCode
}
