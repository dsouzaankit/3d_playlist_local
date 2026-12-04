<#
.SYNOPSIS
  Workflow start: put this PC's Wi-Fi on the preferred AP (saved profile matching pcWifiMatch, "5pmY").

.DESCRIPTION
  Run by ..\Start-PlaylistQuestSession.ps1 in the workflow window, before the Quest session starts,
  so the session's network checks (the iPhone hotspot step) see the Wi-Fi the PC ends up on.

   1. Already connected to a matching profile: nothing to do.
   2. Scan (wlanapi WlanScan, through ios_3d_loop_segments' lib\Get-LoopSegmentsWifi.ps1), up to
      -ScanTries times a few seconds apart, until a saved matching profile is in range (5 GHz first).
   3. netsh wlan connect, rescanning when netsh refuses (not in the scan cache), and wait up to
      pcWifiConnectWaitSec for a usable IPv4 on the Wi-Fi adapter.
   4. No IPv4 in time: back to the Wi-Fi the PC was on. None in range: the PC stays where it is.

  Never fails the workflow (always exit 0). Only switches between saved profiles: no passwords.
  Settings (playlist-quest.json): pcWifiJoin (true), pcWifiMatch ("5pmY"), pcWifiConnectWaitSec (25).
  Log: %TEMP%\loopsegments-quest-lantab.log ("Playlist Wi-Fi:" lines).
#>
[CmdletBinding()]
param(
    [int] $ScanTries = 3
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'PlaylistLocalQuestCommon.ps1')

function Write-PcWifi([string] $Message) { Write-QuestLog "Playlist Wi-Fi: $Message" }

try {
    $cfg = Get-PlaylistQuestSettings
    if ($cfg.pcWifiJoin -eq $false) { Write-PcWifi 'off (pcWifiJoin=false).'; exit 0 }
    $match = ([string]$cfg.pcWifiMatch).Trim()
    if (-not $match) { Write-PcWifi 'no pcWifiMatch set - skipped.'; exit 0 }
    $waitSec = 25
    try { $waitSec = [Math]::Max(5, [int]$cfg.pcWifiConnectWaitSec) } catch {}

    $lib = Get-PlaylistLoopSegmentsWifiLib
    if (-not $lib) { Write-PcWifi 'ios_3d_loop_segments windows\lib\Get-LoopSegmentsWifi.ps1 not found - skipped.'; exit 0 }
    . $lib

    $wifi = Get-LoopSegmentsWifiState
    if ($wifi.Current -and $wifi.Current -like "*$match*") {
        Write-PcWifi "already on '$($wifi.Current)' ($((@(Get-PlaylistPcWifiAddresses)) -join ', '))."
        exit 0
    }
    $saved = @($wifi.Profiles | Where-Object { $_ -like "*$match*" })
    # 5 GHz first: the 2.4 GHz twin is slower for the Quest's segment streams.
    $saved = @(@($saved | Where-Object { $_ -match '(?i)5\s*g' }) + @($saved | Where-Object { $_ -notmatch '(?i)5\s*g' }))
    if (-not $saved.Count) { Write-PcWifi "no saved Wi-Fi profile matching '*$match*' - staying on '$($wifi.Current)'."; exit 0 }

    # Hunt: the scan cache often misses a 5 GHz AP while connected elsewhere.
    $inRange = @()
    for ($i = 1; $i -le [Math]::Max(1, $ScanTries); $i++) {
        if (Request-LoopSegmentsWifiScan) { Start-Sleep -Seconds 4 }
        $visible = @((Get-LoopSegmentsWifiState).Visible)
        # A profile is in range when its name or its SSID is listed (profile names usually are the SSID).
        $inRange = @($saved | Where-Object { $visible -contains $_ })
        if ($inRange.Count) { break }
    }
    if (-not $inRange.Count) {
        Write-PcWifi "'*$match*' not in range after $ScanTries scan(s) ($($saved -join ', ')) - staying on '$($wifi.Current)'."
        exit 0
    }

    $before = $wifi.Current
    foreach ($p in $inRange) {
        Write-PcWifi "connecting to '$p' (was '$before'; up to $waitSec s for an IPv4)..."
        $until = (Get-Date).AddSeconds($waitSec)
        $accepted = $false
        $refusal = ''
        while ((Get-Date) -lt $until) {
            if (-not $accepted) {
                $out = (Invoke-LoopSegmentsNetsh wlan connect "name=$p") -join ' '
                if ($out -match '(?i)completed successfully') { $accepted = $true }
                else {
                    $refusal = $out.Trim()
                    [void](Request-LoopSegmentsWifiScan)
                    Start-Sleep -Seconds 3
                    continue
                }
            }
            Start-Sleep -Seconds 2
            $now = Get-LoopSegmentsWifiState
            $ips = @(Get-PlaylistPcWifiAddresses)
            if ($now.Current -eq $p -and $ips.Count) {
                Write-PcWifi "PC on '$p' ($($ips -join ', '))."
                exit 0
            }
        }
        if ($accepted) { Write-PcWifi "'$p' connected but gave no IPv4 in $waitSec s." }
        elseif ($refusal) { Write-PcWifi "'$p' refused: $refusal" }
    }
    if ($before) {
        Write-PcWifi "could not join '*$match*' - back to '$before'."
        [void](Invoke-LoopSegmentsNetsh wlan connect "name=$before")
    }
} catch {
    Write-PcWifi "skipped ($($_.Exception.Message))."
}
exit 0
