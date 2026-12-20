#Requires -Version 5.1
<#
.SYNOPSIS
  Explorer context menu: run one clip through the hybrid workflow (auto flat / fisheye / as-is).

.DESCRIPTION
  Same per-clip routing as run_batch_vr_hybrid.ps1 (already-3D name -> as-is, else
  Resolve-HybridWorkflowRoute.ps1 with hybrid_workflow.json); segments go to ...\3d_fullsbs_trans\hybrid.
    fisheye -> Run-V360PrepareFisheye.ps1 -ContextMenu -FollowUpBatch hybrid (owns resume, follow-up, quit cleanup)
    flat    -> Run-TranscodeFfmpeg.ps1 -ContextMenu (template AVS, Full_SBS)
    asis    -> Run-SegmentCopyAsIs.ps1 (-c copy)
  Resume: PotPlayer RememberFiles + 5s key override. On success with 2+ clips in media_files.txt the
  rest of the queue continues in run_batch_vr_hybrid.ps1 -ResumeAfter. Space=pause export, Enter=cancel.

.EXAMPLE
  .\Run-HybridContextMenu.ps1 -LiteralPath "E:\media\clip.mp4" -DryRun
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $LiteralPath,
    [int] $WorkflowTimeoutSec = 5400,
    [switch] $NoPause,
    # Print the route and the command only.
    [switch] $DryRun
)

$ErrorActionPreference = 'Stop'
try { $PSNativeCommandUseErrorActionPreference = $false } catch { }

$exitCode = 0
$ownsQuit = $false
try {
    . (Join-Path $PSScriptRoot 'Invoke-LeafFfmpegControl.ps1')
    . (Join-Path $PSScriptRoot 'Resolve-FisheyePlaylistMedia.ps1')
    . (Join-Path $PSScriptRoot 'Resolve-HybridWorkflowRoute.ps1')
    . (Join-Path $PSScriptRoot 'Get-PotPlayerRegistrySeek.ps1')

    $clicked = [System.IO.Path]::GetFullPath($LiteralPath)
    if (-not (Test-Path -LiteralPath $clicked -PathType Leaf)) { throw "Input not found: $clicked" }
    $media = Resolve-StandardizedMediaPath -MediaFullPath $clicked
    if ($media -ne $clicked) { Write-Host "Standardized variant found; using: $media (clicked: $clicked)" }

    if (Test-Skip3dFormattedMediaName -FullPath $media) {
        $suffix = [string](Get-HybridWorkflowConfig -MediaFullPath $media).AsisSegmentSuffix
        if ([string]::IsNullOrWhiteSpace($suffix)) { $suffix = Get-AsIsDlnaSegmentSuffix -FullPath $media }
        $route = @{ Kind = 'asis'; Suffix = $suffix; Reason = 'already-3D name -> stream copy' }
    } else {
        $route = Resolve-HybridWorkflowRoute -MediaFullPath $media
    }
    Write-Host ("Hybrid route: {0} (suffix {1}): {2}" -f $route.Kind, $route.Suffix, $route.Reason)

    # Placeholder path in a dry run: Ensure-DlnaSegmentRoot would create the store.
    $outDir = if ($DryRun) { 'M:\m1_media\3d_fullsbs_trans\hybrid' } else { Get-DlnaSegmentOutputDirectory -Kind hybrid }

    if ($route.Kind -eq 'fisheye') {
        $childArgs = @(
            '-File', (Join-Path $PSScriptRoot 'Run-V360PrepareFisheye.ps1'),
            '-LiteralPath', $clicked, '-ContextMenu', '-FollowUpBatch', 'hybrid',
            '-WorkflowTimeoutSec', "$WorkflowTimeoutSec",
            '-SegmentNameSuffix', $route.Suffix, '-SegmentOutputDirectory', $outDir
        )
        if ($NoPause) { $childArgs += '-NoPause' }
    } else {
        $ssMs = [int64](Get-SeekMsForRememberedPath -TargetPath $media -AlternatePaths @($clicked))
        if (-not $DryRun) {
            $quick = Get-QuickSeekOverrideMs
            if ($null -ne $quick) { $ssMs = [int64]$quick }
        }
        # -OrchestratorPid: the child leaves the DLNA quit cleanup to this script.
        $childArgs = @(
            '-File', '', '-LiteralPath', '', '-NoPause',
            '-SsMsOverride', "$ssMs",
            '-TranscodeTimeoutSec', "$WorkflowTimeoutSec",
            '-OrchestratorPid', "$PID",
            '-SegmentNameSuffix', $route.Suffix, '-OutputDirectory', $outDir
        )
        if ($route.Kind -eq 'flat') {
            $childArgs[1] = Join-Path $PSScriptRoot 'Run-TranscodeFfmpeg.ps1'
            $childArgs[3] = $clicked
            $childArgs += @('-ContextMenu', '-SkipOrchestrator')
        } else {
            $childArgs[1] = Join-Path $PSScriptRoot 'Run-SegmentCopyAsIs.ps1'
            $childArgs[3] = $media
            $childArgs += '-AllowEnterCancel'
        }
    }

    if ($DryRun) {
        Write-Host "[DryRun] powershell.exe $(Format-FisheyeHandoffArgumentLine $childArgs)"
    } else {
        $ownsQuit = $route.Kind -ne 'fisheye'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass @childArgs
        $exitCode = [int]$LASTEXITCODE
        Write-Host ("Hybrid {0} finished (exit {1}): {2}" -f $route.Kind, $exitCode, $media)
    }
} catch {
    Write-Warning "Hybrid context menu failed: $_"
    $exitCode = 1
    if (-not $ownsQuit -and -not $DryRun -and -not $NoPause) { Start-Sleep -Seconds 12 }
} finally {
    if ($ownsQuit) {
        $followUp = $false
        try {
            if ($exitCode -eq 0) {
                $followUp = [bool](Start-FisheyeBatchQueueFollowUp -CompletedMediaFullPath $media `
                    -ScriptDir $PSScriptRoot -Workflow hybrid)
            }
        } catch {
            Write-Warning "Hybrid queue follow-up failed: $_"
        }
        if (-not $followUp) {
            try {
                Write-Host 'Context-menu quit: obfuscating AppData store...'
                [void](Invoke-ContextMenuDlnaQuitCleanup -ExitCode $exitCode)
            } catch {
                Write-Warning "Context-menu DLNA quit cleanup failed: $_"
            }
        }
        if (-not $NoPause -and $exitCode -ne 130) {
            Write-Host 'Closing in 8 seconds...'
            Start-Sleep -Seconds 8
        }
    }
}
exit $exitCode
