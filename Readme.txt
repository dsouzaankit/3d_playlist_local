Run sequence:

# Script layout (flat / fisheye / hybrid)
#   Scripts root:      the folder holding 3d_playlist_local\, py_venv1\, setup_venv.bat, AutoHotkey\,
#                      ("iOS apps"\ optional). Default P:\all_scripts, but ANY drive/path works
#                      (see "Moving the scripts root to another drive" below). Written as <root> here.
#   Canonical scripts: <root>\3d_playlist_local  (robocopy source at batch start)
#                      F:\all_scripts hub is retired — do not sync or run from F:\all_scripts
#   Deploy:            <root>\3d_playlist_local -> each {media}\3d_playlist_local
#                      (+ parent run_batch_*.ps1 launchers beside media_files.txt)
#   Web companion hub: P:\p_cld_media\web_compann_plst\ (no local source media; skipped if P: is absent)
#                      ios_3d_loop_segments pCloud companion Ctrl+Shift+H overwrites media_files.txt
#                      with selected video Drive paths (absolute P:\…); run any run_batch_*.ps1 beside the list.
#                      Deploy hub: setup_script_files.py (copies 3 launchers + 3d_playlist_local\).
#   Other deps:        <root>\py_venv1, <root>\setup_venv.bat, <root>\AutoHotkey
#
# Moving the scripts root to another drive (e.g. P:\all_scripts -> I:\all_scripts):
#   1. Copy the whole scripts folder to the new location first (any drive / any path).
#   2. From the NEW copy run:  <newroot>\py_venv1\Scripts\python.exe <newroot>\3d_playlist_local\setup_script_files.py
#        [MEDIA_ROOT ...] [--hub PATH | --no-hub]
#      It records the new root in %LOCALAPPDATA%\3d_playlist_local\all_scripts_root.txt and redeploys
#      the 3 launchers to every media folder under MEDIA_ROOT (default: PLAYLIST_MEDIA_ROOTS, else F:\f1_media, E:\e1_media,
#      D:\d1_media, P:\p_cld_media, L:\pcld_ios_media; missing roots are skipped).
#   3. Run any run_batch_*.ps1 beside media_files.txt as before. The console prints "Scripts root: ...".
#   How launchers find <root> (individual_transcode\Resolve-AllScriptsRoot.ps1; the run_batch_*.ps1
#   launchers carry an inline copy because they run before 3d_playlist_local is synced):
#     ALL_SCRIPTS_ROOT env var (process, then User) -> walk up from the running script ->
#     <same drive as the launcher>:\all_scripts (I: media uses I:\all_scripts with no setup step) ->
#     %LOCALAPPDATA%\3d_playlist_local\all_scripts_root.txt -> <any ready drive>:\all_scripts -> P:\all_scripts.
#     A folder counts only if it has 3d_playlist_local\individual_transcode\ AND setup_venv.bat or py_venv1\.
#     Running a launcher from the master copy (or the drive scan) re-registers the pointer, so the copy
#     you set up or ran last wins for media on drives WITHOUT their own <drive>:\all_scripts. Pin one with: setx ALL_SCRIPTS_ROOT I:\all_scripts
#   The launchers export ALL_SCRIPTS_ROOT to child scripts (companion AutoHotkey, hybrid_workflow.json,
#   "iOS apps"\ios_3d_loop_segments for the Quest session).
#   global_rand_3d_playlist uses the same lookup (it loads Resolve-AllScriptsRoot.ps1), starting from its own folder.
#   setup_venv.bat uses its own folder (%~dp0) and rebuilds py_venv1 only when its python is missing or
#   broken (a copied venv still runs: pyvenv.cfg home= is the base Python on C:). It calls the venv python
#   directly (a copied activate.bat still points at the old drive). Requires `py -3.12` on the PC.
#   The dummy M: DLNA output letter needs no setup (another free letter is used when M: is taken).
#
# Running on another PC:
#   Needs: Python 3.12 (py -3.12), PowerShell 7, StreamTo3D (its ffmpeg is used when none is on PATH), AviSynth+,
#   PotPlayer, AutoHotkey v2 (optional). Then steps 1-3 above. Everything else is found or detected; what differs
#   is set per PC with environment variables (setx NAME "value", then open a new window). They are not kept in a
#   file here because this folder is synced between PCs. Not set = the defaults in brackets.
#     ALL_SCRIPTS_ROOT       scripts root [found on any drive, see above]
#     PLAYLIST_MEDIA_ROOTS   media roots, ';' between them: setup_script_files.py, Cleanup-TranscodeLogs.ps1, LAN
#                            bitrate sidecars [the F: E: D: P: L: folders above; missing ones are skipped]
#     PLAYLIST_WEB_HUB       web companion hub folder, 0 = none [P:\p_cld_media\web_compann_plst]
#     STREAMTO3D_ROOT        StreamTo3D folder [%ProgramFiles%\StreamTo3D]; also rewrites the GUI template's plugin paths
#     STREAMTO3D_CLICKS      flat batch: click positions in the StreamTo3D window, which depend on screen resolution and
#                            scaling. Read them with get_cursor_pos_manual.py; names in batch_convert_streamTo3D.py
#     FFMPEG_VIDEO_ENCODER   pin the encoder [first that passes a 2-frame test: av1_qsv, av1_nvenc, av1_amf, hevc_qsv,
#                            hevc_nvenc, hevc_amf, libx264 (CPU, may be slower than realtime)]
#     The encoder choice is in individual_transcode\Resolve-VideoEncoder.ps1. Where this file says av1_qsv, read "the
#     chosen encoder"; its quality and speed notes were measured on Intel only.
#   Virtual / cloud drives (e.g. Icedrive): Defender may quarantine the compiled AutoHotkey *.exe
#   (Trojan:Win32/Bearfoos.B!ml, false positive) while it syncs, so robocopy reports exit 8 for that file.
#   Restore / allow it in Windows Security, or run with -SkipCompanionBinaries.
#                      Skybox PC client: no longer used (not started, mapped or quit by any workflow).
#   Context menu:      run individual_transcode\Install-ContextMenu.ps1 (flat / fisheye) and Install-HybridContextMenu.ps1 (hybrid) once per user from the deploy copy you want Explorer to use
# Logs/cleanup:  individual_transcode\LOGS.md (full catalog + purge commands);
#                  Cleanup-TranscodeLogs.ps1 (all deploy copies' *.log by default, including media_folder_watcher / hybrid;
#                    also deletes 3d_playlist_local\standardized\ copies; -NoStandardized skips)
#   AVS purge:     Purge-OldAvs.ps1 (beside this Readme / orchestrator)
#                  standalone/double-click = full purge of .\avs; workflows pass -KeepCount 50 (newest only)
#
# Manual refresh of a media-side deploy copy (same flags as batch robocopy):
#   robocopy <root>\3d_playlist_local {media}\3d_playlist_local /E /XF *.log /XD ai ign .git standardized avs op_logs transcode_logs
#   /XF keeps local *.log; /XD skips chat dumps, ign\, .git, media/runtime trees so P:/L: cloud sync stays light.
#
# LAN / bandwidth: if DLNA or segment viewing stalls from network bandwidth issues, reboot routers
#   using scripts in <root>\5g_router_reboot
#
# Source media accessibility (flat / fisheye / hybrid):
#   Before each clip: Test-Path on the queue item; if missing/inaccessible (e.g. network drive
#     mapping lost), warn [Missing], skip that clip, continue the live queue (not a hard abort).
#   Mid-encode / prepare: child non-zero (ffmpeg/prepare IO fail) -> warn / record failure, continue
#     next clip (no retry). Fisheye/hybrid batch exit 1 if any clip failed; flat logs failures and
#     may still exit 0 when the queue empties.
#   Hung read on a dead share: no short "drive lost" timeout. -BatchTimeoutSec (default 5400s)
#     wall-clock deadline kills the child/ffmpeg (exit 124) and stops the batch. Enter cancel = 130.
#   No automatic remount of source UNC/mapped drives. Ensure-DlnaSegmentRoot only keeps dummy
#     subst M: for DLNA *output*, not input media.
#
# DLNA segment root (flat / fisheye / hybrid): M:\m1_media\3d_fullsbs_trans
#   Ensure-DlnaSegmentRoot always stores under %AppData%\3d_playlist_local. During the run,
#   Explorer dummy M: is subst'd to %AppData%\m1_media_dlna_subst + junction so the path
#   stays M:\m1_media\3d_fullsbs_trans. Never writes onto a real M: volume. If a real M: (or a
#   subst to some other folder) is already mapped, a free D–Z letter is chosen for that run
#   ({letter}:\m1_media\3d_fullsbs_trans).
#   All three workflows (flat orchestrator, fisheye batch, hybrid batch) call
#   Ensure-DlnaSegmentRoot and write under the mapped letter.
#   av1_qsv GPU encode stays on for all minute-segment exports (flat DLNA, fisheye pass-1+2,
#     hybrid routes). Encoder is still -c:v av1_qsv CBR; only fps resample was removed.
#     Integer CFR 24/25/30/50/60. NTSC 29.97/23.976/59.94 tagged 30/24/60 via AVS AssumeFPS
#     (no DirectShow fps=/convertfps, no ffmpeg -vf fps= — those blend via AviSynth/QSV VPP
#     and look soft). QSV rejects NTSC rates.
#   DLNA minute slots are .mkv (3d_op_%02d[_Suffix].mkv), not .mp4: Matroska remuxes mixed
#     sources with -c copy (as-is: already-3D or >4K), tolerates wrap-2 overwrite while the player reads the
#     sibling slot, and carries av1_qsv without MP4 brand/moov pain. Pass-1 mezzanine stays
#     fragmented .fisheye.frag.mp4 so the file can grow while chase reads it. Prefer MP4 for
#     phone/progressive export (ios_3d_loop_segments), not DLNA minute slots.
#   Pass-1 fisheye eye is capped at 1920 px (Run-FisheyeV360.ps1 -FisheyeMaxEyeSize; 0 = native).
#     A native 3840 eye from a 4K source ran ~0.37x; pass-2 chase then catches the mezzanine edge
#     and 3d_op_* segments come out shorter than 60s.
#   GPU use: the av1_qsv encode, and the pass-1 flat->fisheye remap (below). Decoding (no -hwaccel;
#     AviSynth reads the source) runs on the CPU.
#   Pass-1 fisheye remap on the GPU (Run-FisheyeV360.ps1 -FisheyeV360Backend auto|gpu|cpu, default auto;
#     env FISHEYE_V360_BACKEND): a per-clip GLSL user shader (port of v360 flat->fisheye math, both SBS
#     eyes in one pass) run by ffmpeg's libplacebo filter on Vulkan, replacing CPU crop/v360/overlay/hstack.
#     About 2x faster pass 1 (Arc 140V: 4K SBS .avs 1.09x -> 2.26x, 1080p flat 2.4x -> 4.9x); output
#     matches CPU v360 (PSNR ~45-47 dB, same colours and background).
#     Needs a "full" ffmpeg (libplacebo + Vulkan + AviSynth). The StreamTo3D ffmpeg is "essentials", so the
#     encode uses another: -GpuFfmpeg, else env FISHEYE_GPU_FFMPEG, else -Ffmpeg if capable, else the gyan
#     full build StreamFab ships (Program Files\StreamFab\StreamFab\ffmpeg.exe), else Virtual Desktop
#     Streamer's. Each candidate is probed (filters + a 1-frame Vulkan run); none -> CPU v360 (auto).
#     ffprobe and pass 2 stay on the StreamTo3D ffmpeg.
#     libplacebo must run with sigmoid=0:disable_linear=1:dithering=none, or the shader's background and
#     colours land in a different light space (black came out Y=3, saturated colours shifted).
#     Shaders go to %TEMP%\3d_playlist_local_fisheye_shaders\<sha256 of output path>.glsl (no clip names),
#     pruned after 2 days. Frames still round-trip Vulkan -> system memory -> QSV (no Vulkan/QSV
#     zero-copy on Windows). Run-TranscodeFfmpeg.ps1 -Fisheye (direct .avs fisheye) still uses CPU v360.
#   Pass-1 decode stays on the CPU by default (FISHEYE_GPU_DECODE=1 opts in to Vulkan video decode, frames kept
#     on the GPU; codecs the GPU cannot decode, e.g. VP9, fall back to software; never for .avs input).
#     4K H.264, Core Ultra 7 258V: GPU decode alone cuts pass-1 CPU 4x (0.60 -> 0.14 CPU-s per media-s), but run
#     beside pass 2 it made pass 2 slower (1.02x -> 0.90x; with pass 1 capped at 1.5x, 0.97x -> 0.85x) - CPU and
#     iGPU share one power budget and pass 2 is the bottleneck. May be worth trying on a PC with a discrete GPU.
#     The GPU filtergraph has no hwupload: libplacebo uploads CPU frames itself (faster: 1080p 4.87x -> 5.83x,
#     4K SBS .avs 2.26x -> 3.04x, same output).
#   Pass-2 CPU use (StreamTo3D/AviSynth runs inside the segment-export ffmpeg; its filters - MVTools, DePan,
#     MaskTools - are CPU-only, so pass 2 is CPU-bound while the GPU idles). Two fixes, both PC agnostic:
#     1. Prefetch = logical CPU count: Export-StreamTo3DGuiAvs (StreamTo3DGuiTemplate.ps1) rewrites the GUI's
#        fixed Prefetch(4) per clip to [Environment]::ProcessorCount (env STREAMTO3D_PREFETCH 1-256 overrides).
#     2. EcoQoS off (individual_transcode\Set-FfmpegCpuPlacement.ps1, env FFMPEG_CPU_PLACEMENT highqos|off):
#        right after Start-Process, segment exports (Run-TranscodeFfmpeg.ps1) and pass 1 (Run-FisheyeV360.ps1)
#        opt out of Windows power throttling. Without it "Balanced" kept the work on the efficiency cores.
#        Affinity is never changed. Per process only, no system setting. Each launch logs "CPU placement (...)".
#     Core Ultra 7 258V (4 P + 4 LP-E), 20s of a 1920 fisheye eye, av1_qsv pass-2 settings:
#       Prefetch 4, default ......................... 0.50x (4 E-cores at 100%, P-cores idle)
#       Prefetch 4, pinned to P-cores ............... 0.80x (E-cores idle)
#       Prefetch 4, EcoQoS off ...................... 0.76x
#       Prefetch 8, EcoQoS off (current) ............ 1.09-1.11x, all 8 cores 100%  (60s segment ~55s)
#       Prefetch 12, EcoQoS off ..................... 1.02x (more threads than CPUs does not help)
#     Pass 1 (GPU remap) also needs a little CPU for decode, so live pass 2 lands slightly under that.
#   Portability of the GPU remap: -GpuFfmpeg / FISHEYE_GPU_FFMPEG point at any full ffmpeg; the StreamFab /
#     Virtual Desktop paths are only extra candidates, each probed, and a PC without Vulkan falls back to CPU v360.
#   Run start (all 3): Ensure-DlnaSegmentRoot -Force recreates empty flat/fisheye/hybrid/fisheye_temp
#     trees and restores any <sha256>.tmp media and .avs (via .dlna_obf_map.json) from a prior quit.
#   Run quit (all 3 finally: success / abort / timeout): Invoke-DlnaWorkflowQuitCleanup
#     obfuscates media and .avs to <sha256(relativePath)>.tmp (scrambled .dlna_obf_map.json;
#     includes fisheye_temp\avs\*.avs), then Remove-DlnaSegmentRootSubst (clears dummy subst M:
#     + junction; Explorer icon goes away). Idempotent. Next start recreates dummy M:.
#     Hybrid/fisheye robocopy re-invoke wrapper also runs quit cleanup so stale media-side
#     deploy copies cannot leave M: subst / clear segment names behind.
#     Explorer context-menu quit obfuscates the AppData store before the close pause. It skips that
#     obfuscate only when a follow-up batch process actually started (that process quits later).
#     Hard-kill of the console window still skips finally (no cleanup until next manual
#     Cleanup-DlnaSegmentRoot / quit cleanup).
#       flat:   Run-TranscodeOrchestrator.ps1
#       fisheye: run_batch_fisheye_v360.ps1
#       hybrid: run_batch_vr_hybrid.ps1
#   On error (all 3): same obfuscate, but -KeepLogs retains *.log / logs\ (including fisheye_temp\logs).
#     Triggers: clip/child failures, fatal batch stop (exit 1).
#     Batch timeout (124) and user cancel (130) purge DLNA-root logs like clean success.
#     Subst cleanup still runs on those exits.
#   Manual delete (former quit clear): Cleanup-DlnaSegmentRoot.ps1 (beside this Readme)
#     (script; calls function Clear-DlnaSegmentRootContents in individual_transcode\) - covers
#     flat+fisheye+hybrid+fisheye_temp\avs under the shared root. Playlist-local transcode_logs\
#     are never under this root.
#   Delete old/existing segment exports only (all workflows): Cleanup-DlnaSegmentExports.ps1 (beside this Readme)
#     (calls Remove-DlnaWorkflowSegmentExports in individual_transcode\Invoke-LeafFfmpegControl.ps1)
#     Deletes 3d_op_*.mkv in flat\ fisheye\ hybrid\ (Full_SBS / LR_180_FISHEYE / LR_180 as-is, context menu
#     too) plus their quit-obfuscated <sha256>.tmp / _dlna_obf_* copies, and drops those .dlna_obf_map.json
#     entries. Keeps fisheye_temp\avs, logs and the folder tree. Reads the %AppData%\3d_playlist_local store
#     directly (no subst M:, no restore). Stops leaf export ffmpeg first.
#       .\Cleanup-DlnaSegmentExports.ps1 -DryRun              # list files + sizes, delete nothing
#       .\Cleanup-DlnaSegmentExports.ps1                      # delete
#       -IncludeFisheyeTemp   also pass-1 mezzanines (fisheye_temp\*.fisheye.frag.mp4)
#       -IncludeLegacyRoots   also <drive>:\{m1_media,f1_media,k1_media}\3d_fullsbs_trans
#       -Root <path[]>  -NoStopLeafExport  -NoPause
#   Which one: Cleanup-DlnaSegmentExports.ps1 for routine "clear old segments / free space before a run"
#     (keeps .avs + logs for debugging, no side effects). Cleanup-DlnaSegmentRoot.ps1 for a clean slate
#     (e.g. after a crash): wipes everything under the root - segments, hidden .tmp copies, fisheye_temp
#     mezzanines + avs, logs (unless -KeepLogs), .dlna_obf_map.json - and maps M: / restores hidden media
#     first. Its -DryRun gives counts only; the exports script lists each file with its size.
#     Both stop leaf export ffmpeg first (-NoStopLeafExport skips) and recreate the empty folder tree.
#
#
# Console controls (Space / Enter) — see matrix below; implementation in:
#   individual_transcode\Invoke-LeafFfmpegControl.ps1   (leaf ffmpeg detect, NtSuspend; 3d_op_%02d.mkv pattern)
#   individual_transcode\Invoke-BatchPotPlayerGate.ps1  (Invoke-BatchConsoleControlPoll: native Enter + ReadKey)
#
# Keys apply only in the listed CONTROL window (click that PowerShell title bar first). Hidden child shells
# (Run-TranscodeFfmpeg, batch prepare -ChaseSync) do not receive your keystrokes — use the parent window.
#
# | Workflow step | Script / launcher | Control window | Space | Enter | Poll implementation |
# |---------------|-------------------|----------------|-------|-------|---------------------|
# | Flat step 1 (StreamTo3D GUI) | run_batch_convert_streamTo3D.ps1 | that console | — | — | no key poll (Ctrl+C only) |
# | Flat transcode queue | Run-TranscodeOrchestrator.ps1 | orchestrator window | pause leaf DLNA export | cancel current child clip | inline ReadKey (Space + Enter same handler) |
# | Flat context menu .avs | Run-TranscodeFfmpeg.ps1 | visible transcode console | pause leaf export | cancel clip (AllowEnterCancel / -ContextMenu) | Invoke-TranscodeConsoleKeyPoll + deadline |
# | Fisheye batch queue | run_batch_fisheye_v360.ps1 | batch window | pause leaf export | cancel clip or inter-clip wait | Invoke-BatchConsoleControlPoll |
# | Fisheye batch prepare (per clip) | Run-V360PrepareFisheye.ps1 -ChaseSync (hidden) | batch window (not prepare) | same as batch row | same as batch row | batch parent polls; hidden shell Space-only |
# | Fisheye context menu | Run-V360PrepareFisheye.ps1 (visible) | prepare window | pause during pass-2 rounds | cancel clip (AllowEnterCancel when not -ChaseWorker) | Invoke-TranscodeConsoleKeyPoll in prepare waits |
# | Hybrid context menu | Run-HybridContextMenu.ps1 (visible) | that window | pause leaf export | cancel clip | the flat / fisheye / as-is child polls in the same console |
# | Hybrid batch queue | run_batch_vr_hybrid.ps1 | batch window | pause leaf export | cancel clip or inter-clip wait | Invoke-BatchConsoleControlPoll (same as fisheye) |
# | Fisheye / flat pass-2 inline | Run-TranscodeFfmpeg.ps1 (inside prepare or child) | parent control window | pause while export ffmpeg running | cancel when parent wires -AllowEnterCancel | Invoke-TranscodeConsoleKeyPoll + -WorkflowDeadlineUtc |
#
# Space (all workflows that poll): pause/resume pass-2 DLNA export ffmpeg only — cmd line contains 3d_op_
#   (legacy 3d_op_%02d.mkv / 3d_op_00.mkv / 3d_op_01.mkv, or Skybox-suffixed 3d_op_%02d_LR_180_FISHEYE.mkv / 3d_op_%02d_Full_SBS.mkv).
#   Pass-1 mezzanine (*.fisheye.frag.mp4) is never paused.
#   Flat orchestrator: one long export ffmpeg per .avs (pause mid segment-mux).
#   Fisheye pass-2: ~60s chase rounds (-readrate 1); pause only while a round's export process is alive.
#   Between chase rounds or while only watching segments already on disk: Space arms a pending pause (below).
# Enter: stop prepare shell + ffmpeg tree (fisheye batch), orchestrator child (flat queue), or Explorer
#   context-menu transcode/prepare (-ContextMenu / -AllowEnterCancel); exit 130 / batch cancel.
#   Cancelling a batch (or its timeout) stops every export ffmpeg on the PC (cmd line contains 3d_op_), so a
#   right-click clip or another workflow running at the same time loses its export too.
# Deadline: -BatchTimeoutSec / -WorkflowTimeoutSec / -WorkflowDeadlineUtc still tick while export is paused (exit 124).
# Start paused (hybrid batch, fisheye batch, flat orchestrator, right-click entries): at the start (after the Quest session) the run
#   arms a pending pause: "Batch starts paused: the leaf export pauses as soon as it starts (pass-1 keeps running);
#   Space resumes" ("Orchestrator ..." for the flat queue, "Clip ..." for a right-click run; the batch that follows it does not pause again). Everything before the export runs as usual (pass-1
#   mezzanine, prepare, as-is copy); the export ffmpeg (3d_op_*) is suspended within ~1 s of starting
#   ("[leaf-export] Paused as soon as it started (pending pause)"), then Space resumes it as usual. The key polls
#   apply it (Invoke-LeafFfmpegArmedPause, from Invoke-BatchConsoleControlPoll / Invoke-TranscodeConsoleKeyPoll and
#   the orchestrator's wait loops). Skipped with -DryRun, with no interactive keyboard (input redirected), or with
#   $env:PLAYLIST_START_PAUSED = '0'. Enable-WorkflowStartPause in individual_transcode\Invoke-LeafFfmpegControl.ps1.
# Pending pause by hand: Space while no export runs (pass-1, between fisheye chase rounds) arms the same pending
#   pause ("No DLNA export running yet - it pauses as soon as it starts"); Space again before it starts drops it.
#   Send-PlaylistLocalSpaceKey.ps1 (the Quest tiles' key sender) presses the key in EVERY 3d_playlist_local window it
#   finds, not only the -ProcessId ones: with two workflows open, a tile press reaches both.
# Messages: [leaf-export] Paused/Resumed N DLNA export ffmpeg process(es)...
#
# RGB webcam off + no PC sleep (laptop) while a workflow runs: Windows Hello face unlock then uses the IR webcam alone and
#   works in low light, and closing the lid or leaving the PC idle does not stop the workflow (battery or plugged in).
#   Start-PlaylistQuestSession.ps1 runs individual_transcode\Invoke-PlaylistPcHolds.ps1 -Hold first, with or without the
#   Quest session; the quit cleanup releases it (a killed window: End session / the natural-end watcher / the tool itself).
#   The work is in the shared windows_tools repo (github.com/dsouzaankit/windows_tools; $env:WINDOWS_TOOLS_REPO, else
#   <scripts root>\windows_tools), also used by the Loop Segments companion and global_rand_3d_playlist. Once the last of
#   them ends, your sleep settings are back at once and the webcam 30 min later. Details: windows_tools\README.md.
#   The same call keeps hotspot_hold.txt on the phone up to date (by Bluetooth): the iPhone's unplug automation then leaves
#   Personal Hotspot on while a workflow runs and the PC's Wi-Fi is on it. iPhone setup: windows_tools\README.md.
#   At the end it goes back first, before the rest of the cleanup, so the phone has it before you unplug it.
#   By hand: double-click <windows_tools>\Toggle-RgbWebcam.cmd, Toggle-PcAwake.cmd or Toggle-HotspotHold.cmd (same folder).
#   A hotspot hold toggled by hand lasts 90 minutes or until toggled again, also through End session.
#   Webcam one-time setup (one UAC prompt): <windows_tools>\Set-RgbWebcam.ps1 -Register. Never stops a workflow.
#   Off: $env:PLAYLIST_RGB_WEBCAM = '0' / $env:PLAYLIST_PC_AWAKE = '0', or "rgbWebcamOff": false / "pcAwake": false in
#   individual_transcode\quest\playlist-quest.json.
#
# Quest headset (optional; needs quest_tools): hybrid / fisheye batch, the flat orchestrator and the right-click Hybrid entry call
#   individual_transcode\Start-PlaylistQuestSession.ps1 at start (not -DryRun), as early as possible: right after
#   the duplicate-run check, before the companions and the PotPlayer start-clip gate, so the PC Wi-Fi switch, the
#   iPhone hotspot and the Quest pages come up while a start clip is picked. In the background it holds the
#   Quest proximity sensor off and opens the Quest control page in Quest Browser; this window prints a sign-in
#   link to the same page for the PC (optional, nothing opens there). Once the headset is awake and the page is open,
#   the XR player page (below) opens too: served from this PC and opened in Quest Browser next to the control
#   page, whose tab then comes back to the front. "player": "none" (individual_transcode\quest\playlist-quest.json) or $env:PLAYLIST_QUEST_PLAYER =
#   none skips it. (SKYBOX VR Player as the Quest player - "skybox" - was removed 2026-11-23: WebXR in Quest Browser
#   replaced it, and SKYBOX reset its passthrough on every launch. A leftover "skybox" opens the XR page.)
#   Every quit (End session or natural end) first closes the XR page's Quest Browser tabs
#   (quest\Close-PlaylistLocalQuestXrTabs.ps1, from Invoke-DlnaWorkflowQuitCleanup before the rename, so it stops
#   reading the segments), and after the workflow is gone
#   the Quest tabs / history are cleaned, the sensor goes back on and the Quest Wi-Fi off ("wifiOffOnExit": false in
#   quest_tools' quest-tools.json leaves it on).
#   "Natural end" = any exit of the workflow window: queue done (orchestrator "live playlist/disk queue empty"),
#   batch timeout (124), Enter cancel (130) or an error - all reach finally. The headset step is the hidden
#   Start-PlaylistLocalQuestSession.ps1 -CleanupWhenGone watcher: it polls every 3 s until the workflow PID and every
#   other registered workflow are gone (so the 8 / 12 s close pause after an error delays it), skips it while the Loop
#   Segments companion runs (its quit does it), and kills a cleanup still running after 180 s (log: "timed out").
#   Hard kill of the console window: finally is skipped, so the XR tabs are not closed before the rename (and no DLNA
#   quit cleanup, above), but the watcher only checks the PID, so the headset cleanup still runs.
#   The control page's Space button = Space
#   here; its End session button stops everything running: the XR page (its tabs closed), Enter in every
#   3d_playlist_local window (an Enter that did not get through is retried every 5 s, up to 3 times; Enter again
#   after 60 s; killed after ~3 min), then the Loop Segments companion
#   (its own quit cleans up the Quest, L: and the phone) - or, without the companion, the Quest cleanup itself
#   (tabs, history, sensor on, Wi-Fi off). Quest history is deleted once either way. End session runs its helpers at
#   above-normal priority (a fisheye run slowed them down to timeouts). Phone not answering at cleanup: the helper page
#   that clears Quest Browser's Recently closed list is served from this PC (port controlPort + 1, default 18767).
#   A workflow already in its own quit cleanup gets 600 s (cleanupExitSec) instead of 180 s before End session kills it.
#   The control page also warns when the encode runs well below real time, or when the laptop is on battery with its
#   lid closed (likely cause of a drop to about 1/6 speed): plug it in, or open the lid.
#   Headset not worn at quit: quest_tools' after-quit history helper (Invoke-QuestHistoryRetry.ps1) finishes that cleanup when it is next worn.
#   Headset off adb at quit (Wi-Fi off, asleep, out of range): the same helper does the whole cleanup once it is back on adb.
#   A new workflow start stops any such helper first (log: "stopped the last quit's history helper"), so it cannot
#   close the new run's control page / Quest Browser or switch Wi-Fi off mid-run; the new run's quit cleans instead.
#   Off: $env:PLAYLIST_QUEST_SESSION='0', or "session": false in individual_transcode\quest\playlist-quest.json.
#   PC Wi-Fi: off by default (the PC stays on whatever network it is on). With "pcWifiJoin": true, first the workflow window joins a saved Wi-Fi on the router whitelist, quest_tools' wifiWhitelist
#     (["5pmY", "3pKe"] in quest_tools\quest-tools.json; the Loop Segments companion keeps its own 5pmY match: text in the profile
#     name / SSID, in preference order, 5 GHz first within one; exact names in wifiIgnore, e.g. ATT-WIFI-3pKe_2.4GHz,
#     are skipped) when one is in range (scans
#     up to 3 times; netsh, saved profiles only). Already on one: nothing. Not joined (none in range, no saved one, or no IPv4
#     within 25 s): the PC's Wi-Fi moves onto the iPhone hotspot, so the PC and the Quest share it (Ethernet is not
#     touched). The PC joins the hotspot's Wi-Fi, its saved profile (named like the iPhone on USB, else containing
#     "pcWifiIphoneHotspot", "iPhone"; join it once by hand so the profile exists), not the USB tether (Apple Mobile
#     Device Ethernet): that link often stays down after the iPhone re-enumerates (a Trust prompt, a replug). Hotspot
#     already in range: joined at once. When the iPhone answers over USB (pymobiledevice3 usbmux list, or this PC has
#     a 172.20.10.x address), the switch waits for the hotspot step below: it turns Hotspot on and joins its Wi-Fi once
#     that name is in range, which proves Personal Hotspot really is on - a carrier that blocks Hotspot leaves the PC
#     on its Wi-Fi (log: "hotspot's Wi-Fi never came into range ... staying on Wi-Fi"). When the iPhone does not
#     answer (not plugged in, locked, untrusted, USB service stuck), the window waits, since leaving would strand the
#     PC and the Quest with no shared network (and the PC with no Wi-Fi internet: pCloud P: included): Enter
#     disconnects now; unlocking / plugging in the iPhone (checked every ~5 s) hands over to the hotspot step, and
#     Hotspot turned on by hand (checked every ~15 s) is joined. No keyboard (input redirected): stays on it. "pcWifiLeaveOther": false
#     stays on / goes back to the other Wi-Fi instead. individual_transcode\quest\Connect-PlaylistPcWifi.ps1 (-DryRun logs the decision only), using
#     Loop Segments' windows\lib\Get-LoopSegmentsWifi.ps1. Log: "Playlist Wi-Fi:" lines. Off by default (the Wi-Fi is left alone); on: "pcWifiJoin": true.
#     Why a whitelist rather than any router in range: on these APs mDNS works (the Quest resolves <COMPUTERNAME>.local
#     there; see the mDNS check below, done on 5pmY), and we have their admin credentials, so their settings (channel,
#     client isolation, reboot) are ours to fix. Add an AP to wifiWhitelist only when both hold for it. On an unknown router either can fail: mDNS / client-to-client traffic is often blocked, and
#     nothing there can be changed. mDNS is how the PC learns the Quest's wireless-debugging port, which is random and
#     changes after Wi-Fi off or a reboot (adb mdns services -> _adb-tls-connect._tcp, quest_tools lib\QuestAdb.ps1;
#     before that it tries the last address and port that worked). Client isolation off is needed for that lookup and
#     for every connection to the Quest (adb, control page, XR page, DLNA); it alone does not make mDNS work, since
#     some routers still drop multicast between Wi-Fi clients - on 5pmY both were checked.
#   iPhone hotspot: off by default (the workflow never turns Hotspot on). With "hotspotScreen": true, when this PC has a 172.20.10.x address (iPhone Personal Hotspot, USB tether or Wi-Fi), or an iPhone
#     is on USB with Hotspot still off, the session also runs the iPhone shortcut "Hotspot Screen On" (Loop Segments'
#     windows\usb\Open-IphoneHotspotScreen.ps1, over USB; phone unlocked). The shortcut turns Hotspot on, then opens its
#     Settings screen so iOS advertises the hotspot and the Quest can find it (the one shortcut that turns Hotspot
#     on, here and in the Loop Segments companion; only the iPhone's unplug automation turns it off, with "Hotspot Off
#     Unless Held"; Loop Segments must open the shortcut link, since
#     over USB the PC can only start an app - why no built-in iOS app can, and the automation workarounds: Loop
#     Segments windows\README.md, "iPhone Personal Hotspot"); as soon as the Quest shows on
#     adb over the hotspot, or this PC's Wi-Fi joins it (a joined client keeps it advertised), the phone goes to the
#     Home Screen (waits up to hotspotScreenQuestWaitSec, 600 s, for the Quest; stops when the workflow ends). Nothing runs when the Quest is already on the hotspot, or while the PC's Wi-Fi is connected to an
#     AP on wifiWhitelist (5pmY, 3pKe; the Quest stays on that AP and reaches the PC there; routing is left to Windows).
#     Any other Wi-Fi or Ethernet does not stop it. Off by default; on: "hotspotScreen": true.
#     Log "hotspot screen - no iPhone on USB - but Windows still lists the iPhone": the shortcut never reached the
#     phone (pymobiledevice3 usbmux list is []). Usually the phone was locked (iOS blocks USB data until unlocked):
#     unlock it, tap Trust with the passcode if it asks. Still not listed: admin PowerShell
#     Restart-Service 'Apple Mobile Device Service', then replug.
#   Phone LAN page: whatever drive the workflow runs from, the session also opens the Loop Segments phone LAN page
#     (pcloud_web_companion\lan_config.json, else phoneLanHost) on the headset like the companion's Open on Quest,
#     after the control page and before the XR page - if the phone answers there (any HTTP reply, checked for up to
#     companionLanPageProbeSec, 30 s, once the control page has opened). If the open fails
#     because the Quest cannot reach the phone, the phone's Wi-Fi is reset (through this PC's Bluetooth) and the page opened once more, as the
#     companion does; off: "questPhoneWifiReset": false in loop-segments-windows.json. Page off: "companionLanPage": false. Its origin is in quest_tools' shared origin list,
#     so every quit (natural end, End session, the companion's quit, the after-quit helper) closes its tabs and
#     deletes its history; an open still pending at quit is stopped first so it cannot reopen the page after that.
#   Details: individual_transcode\quest\README.md (workflow session, Session Control tile, End session, settings).
#   Where things live: every playlist piece is in this repo, individual_transcode\quest\ (session start, End
#     session, the Space / Enter key sender, its control page tiles PlaylistControlTiles.ps1, its settings
#     playlist-quest.json; the segment bitrate rule in individual_transcode\Get-QuestLanSegmentBitrate.ps1).
#     The Quest control page itself is one shared page hosted by quest_tools (QuestControlHost.ps1, port 18766):
#     this repo adds its Session Control tile while a workflow runs, the Loop Segments companion adds its SKYBOX /
#     phone LAN tiles while it runs, one page and one Quest tab either way. The Loop Segments repo is not needed (except
#     for the PC Wi-Fi and iPhone hotspot steps above);
#     its older loop-segments-windows.json questPlaylist* keys are still read when playlist-quest.json lacks a key.
#   Generic headset layer (adb, finding the headset, proximity sensor, keep-awake, Wi-Fi off, Quest Browser
#   DevTools, the control page host, the end-of-session cleanup, SKYBOX database): the quest_tools repo ($env:QUEST_TOOLS_REPO, else <scripts root>\quest_tools,
#   else a quest_tools folder next to this repo), loaded by both this repo's quest\ scripts and Loop Segments'. One
#   checkout for both; its settings (adb, controlPort, close tabs / clear history / Wi-Fi off at the end) are
#   quest_tools\quest-tools.json. Setup (adb, developer mode, wireless adb) and adb trouble: quest_tools\README.md.
#   By hand: pwsh -File <scripts root>\quest_tools\Invoke-QuestHeadset.ps1 (read-only status; -ResetAdb, -EnableProximity, ...).
#   adb hangs (adb devices / connect / even kill-server never return, PowerShell windows freeze with them; headset
#   still on USB or listed by mDNS): the adb server is stuck (seen: two adb.exe running). The session's keep-awake
#   helper (Loop Segments Watch-LoopSegmentsQuestLanTab.ps1, through quest_tools) resets it by itself once `adb devices` times out (10 s):
#   kills that adb.exe, starts a fresh server, reconnects; this repo's Quest scripts only read `adb devices` (10 s
#   timeout) and pick the headset up again after that. By hand: taskkill /F /IM adb.exe, then adb mdns services and
#   adb connect <ip:port> from its _adb-tls-connect line (the port changes on every reboot / wireless debugging
#   toggle), or Invoke-QuestHeadset.ps1 -ResetAdb. See quest_tools\README.md, "How the PC finds the headset" > adb server hung.
#
# Quest XR page (individual_transcode\xr: xr-player.html + xr-app.js, this project's playlists; ported from
#   ios_3d_loop_segments' /xr). The engine - xr-components.js and the vendored A-Frame 1.6.0 aframe.min.js - is shared:
#   quest_tools\xr is the one editable copy (see quest_tools\README.md "XR player engine"; Loop Segments bundles a copy
#   generated by quest_tools\xr\Sync-QuestXrEngine.ps1). serve_xr_page.py serves it from there (--engine-dir, else
#   found like quest_tools itself). Do not upgrade A-Frame casually.
#   Server: xr\serve_xr_page.py (stdlib Python; py_venv1) on port xrPort (playlist-quest.json; older questPlaylistXrPort; default 18768), all interfaces,
#     read-only, no login. Serves /xr, the A-Frame assets and the DLNA segments straight from the store
#     %APPDATA%\3d_playlist_local\{hybrid,fisheye,flat}\3d_op_NN[_Suffix].mkv (HTTP Range; opened with full share flags
#     so the quit rename and the wrap-2 rewrite still work while the headset streams). Stops when the workflow (and every
#     other registered workflow) is gone. Each finished segment of a folder a page is watching is copied within ~1 s
#     to %TEMP%\playlist-xr-snapshots (newest 4 per folder kept, cleared at start) and played from the copy:
#     segment_wrap 2 at ~1x (flat: 20 s burst + 1.2x catch-up) truncates the watched slot before its last seconds
#     play, which used to stall the page near the end of each minute with no advance. Copies are made eagerly, not on
#     request, because the page drifts a few seconds behind the writer every minute (load + buffering ~100 Mbit/s):
#     on-demand copies failed once it lagged ~50 s. A version with no copy left gets 410 instead of the new bytes.
#     Leftovers of an earlier run are copied on request only, so they do not push this run's copies out.
#     The page moves to the next segment on a media error (up to 3 in a row, debug ring: media-error) and after a
#     6 s stall within 8 s of the end, or 20 s anywhere (stall-advance). Mid-segment freezes that cleared only on
#     Pause / Play: at ~80 Mbit/s Quest Browser can sit on an empty buffer until the <video> is paused and played
#     again, so after 3 s without progress the page does that itself, and at 6 s seeks to the same spot (a fresh
#     Range request), before the 20 s skip (playback-nudge / playback-nudge-ok). waiting / stalled / resumed are
#     logged with the seconds buffered ahead (playback-waiting, ahead: 0 = the buffer ran dry); the server copies
#     playback-*, stall-advance and media-error lines into playlist-xr-server.log ("XR page:"), so they outlive the
#     run (the debug ring is memory only). Many nudges with ahead: 0 = Wi-Fi headroom: lower the segment bitrate cap.
#     Every play / pause is logged with what did it (playback-play / playback-pause, source: left|right pinch,
#     left|right trigger, tap, button, load, replay, launch, nudge, auto-resume, home, ended, exit-vr, native-controls, or
#     external = Quest / the browser). A pause the page did not ask for (wantPlay still true) is played again after
#     2 s, up to 3 tries 2 s apart (playback-auto-resume / -failed); a pause by pinch, tap or button is left alone.
#     Loop Segments' own page has the same nudge. "Still being written" comes from os.stat:
#     Windows lists a file ffmpeg has open as 0 bytes with its open time, so xr_lists.json used to call the slot being
#     muxed finished; Launch / next-segment then played it live and stalled at the write head. xr_lists.json now
#     reports the real size and growing=true; the page waits (up to 90 s) for it to finish. Loop Segments never needed this: the iPhone writes each segment to
#     op_NN.staging.mp4 (not listed) and swaps it into the slot only when complete, so a clip stays whole for ~120 s.
#     The fix lives only here (serve_xr_page.py + xr-app.js), not in the shared quest_tools engine.
#     Playback heartbeat: each /media request (the page's <video> fetching a segment; at most every 15 s) writes
#     %TEMP%\quest-media-activity-playlist.json, in quest_tools' shared format (quest_tools README "Quest media
#     activity", lib\QuestMediaActivity.ps1). The Loop Segments companion's keep-awake reads it and, while a request came
#     in the last 3 min, resets the phone's Keep Alive to 60 min every 10 min: otherwise the phone's LAN server, so
#     the L: mount and a workflow running from L:\archive, stops 60 min after Loop Segments was last in front
#     (ios_3d_loop_segments windows\quest\README.md "Keep Alive while the Quest plays"). Snapshot lines in the log
#     are no proof of playback: the watcher keeps copying for 10 min after the page's last request.
#     Log %TEMP%\playlist-xr-server.log; quest steps in %TEMP%\loopsegments-quest-lantab.log
#     ("Playlist XR:"). By hand: quest\Start-PlaylistLocalQuestXr.ps1 -WorkflowPid <pid> -ServeOnly, or
#     py -3 xr\serve_xr_page.py, then http://<pc>:18768/xr?mode=hybrid|fisheye|flat.
#     First run: Windows Firewall asks to allow python.exe - allow it on private networks or the headset cannot connect.
#   Page: playlists Hybrid / Fisheye / Flat = those folders, oldest segment first; Launch starts on the newest finished
#     segment, and at each end it plays the next one written after it (waits while that slot is still being muxed).
#     Playback a whole lap behind the writer (it runs up to 1.2x) continues with the newer version of the slot it just
#     played, skipping the overwritten minute; it used to freeze there until the other slot was finished (~45 s).
#     A wait longer than ~2 s (a short hybrid pass-2 chunk ends before the next round is written) replays the last
#     two finished chunks it played, oldest first, from their server snapshot copies (playback-replay, source
#     replay, label "replay while the next segment is written"); the new slot cuts in as soon as it is finished.
#     A replay whose copy is gone (410) is dropped. Before this the headset held a frozen frame for up to ~20 s.
#     Leftovers of an earlier run: a slot older than its folder's running workflow (registeredUtc in
#     %TEMP%\loopsegments-playlist-session.json, name = folder) is listed with stale=true. Until this run has a finished
#     slot the playlist is just those, looped back-to-back (label "previous run"); then the next clip end switches to
#     this run and they drop out for good (two slots of this run count as a finished one: at a changeover both look
#     unfinished for ~2.5 s, which used to bring unplayable leftovers back, and 4 errors in a row closed AR / VR). Before this, a new run still standardizing showed the previous run's last minute and
#     then "Waiting for the next segment..." for 90 s per clip. No leftovers either: the list fills in by itself (checked
#     every 3 s), and if Launch was pressed playback starts on the first segment.
#     Workflow timeout countdown: top-left badge "workflow timeout in H:MM:SS" (amber in the last 10 min, red once
#     reached) - the running workflow's -BatchTimeoutSec deadline (deadlineUtc in the session file, xr_lists.json
#     deadlineMs), counted on the PC clock and still ticking while export is paused. Prefixed with the mode when the
#     page shows another playlist than the running workflow's; hidden with -BatchTimeoutSec 0 or no workflow running.
#     Compared with Loop Segments' XR page (ios_3d_loop_segments, ios/LoopSegments/Resources/xr-app.js):
#       - New run: both start at slot 00 (its SegmentExporter minuteIndex = 0, slot = minuteIndex % 2; ffmpeg
#         segment numbering starts at 0). Its Stop deletes loop/; a natural finish leaves op_00/op_01, so the next
#         export's page loops the old contents too.
#       - Old -> new: it plays by name (op_00 -> op_01 -> ...), so new content shows when the loop reaches a slot
#         that was swapped in. Here the hybrid suffix changes with the route (_00_LR_180_FISHEYE vs _00_Full_SBS),
#         so old vs new goes by mtime vs the workflow start, and the switch comes at the end of the clip playing when
#         the new run's first slot finishes (up to ~60 s, never mid-clip) - never later than by name.
#       - Slot being written: it never lists one (op_NN.staging.mp4, swapped in atomically); here ffmpeg writes the
#         slot in place, so the page waits for it to finish (growing) and plays a snapshot copy.
#       - Following the live run: it plays index + 1; here the next slot written after the current one (wait <= 90 s).
#       - Media error: it drops back to the file list; here it skips ahead (up to 3 in a row).
#     Projection Auto from the Skybox suffix: _LR_180_FISHEYE = fisheye 180 (equidistant circle per eye), _LR_180 = VR180
#     half sphere, _Full_SBS / none = flat screen; the Projection picker overrides it. Enter AR = passthrough.
#     Enter AR is 3D too (left dome on WebGL layer 1, right on layer 2, as in VR). The iOS page kept AR mono (its
#     build 345: layers 1/2 blanked Quest AR video while it still edited the XR cameras by hand); that is gone since
#     its eye-layer rewrite. (SBS 3D off = one picture to both eyes, in VR and AR.)
#     Checked on Quest 3 (2026-11-22): <COMPUTERNAME>.local resolves on the headset, the page is a secure context,
#     AV1 + AAC .mkv plays at 1x (no dropped frames), Enter AR keys the green background with each eye on its own
#     half, next segment loads in AR, VR right after AR shows video (xr-enabled-fixed at ticks 1), Chroma off and
#     Fullscreen fine.
#     Chroma keys the fisheye background (below). xr_debug.json keeps the page's debug ring (see the iOS repo's
#     .cursor/skills/xr-debug).
#     Times shown are the PC's local time, never UTC: the shared engine stamps debug lines in UTC, so the server
#     rewrites the stamp on arrival (2026-12-07T14:45:36.123Z -> 2026-12-07T20:15:36.123+05:30) in xr_debug.json
#     and playlist-xr-server.log.
#     Start screen: centred when it fits; taller than the window (the Quest browser's), it starts at the title and
#     scrolls (it used to clip the top, so the page seemed to begin mid-sentence at "Flat ="). Launch Engine and the
#     playlist status sit right under the title; the paths, Quest secure-origin flag, chroma and projection notes are
#     in a collapsed Help section (with the xr_lists.json / xr_debug.json links), so at 1280x720 it fits unscrolled.
#     "3D conversion" (start screen) / "3D" (playback bar): StreamTo3D IPD frame stretch, detect scenes, stabilize
#     eye views via xr_avs_settings.json; applied from the next minute segment (see "StreamTo3D GUI template").
#     Each slider has -/+ buttons (one step per tap: 1%, threshold 1%, stabilize 0.5%); taps within 0.5 s save
#     once, so several taps cost one export restart. Only this project's page has the panel (not Loop Segments').
#     Close: the Close button, the 3D button again, or a click anywhere outside the panel (that click only closes
#     it: no play/pause toggle, no button under it pressed).
#     A help line under each setting says what it does (frame stretch = one eye shifted sideways like a wider IPD;
#     detect scenes = both eyes show the same frame for a split second at a cut, since one eye is a moment behind
#     and would still show the old shot; % = how much of the picture must change, lower catches more cuts, 100%
#     almost never triggers; stabilize = camera shake/pan/zoom cancelled in the second eye to ease eye strain,
#     Full = every frame, a % skips frames the motion can't be measured on, lower skips more). Where a change starts: the first segment made with new values is tagged
#     "new 3D from here: ..." in the file list; a notice + label line show when it starts playing; the panel
#     says "uses this from m:ss of the clip (slot NN), since hh:mm; first segment with it: <file> (finished ...)".
#     Looks: the list entry gets a purple bar on its left edge and the tag in light purple under the file name;
#     the notice is a purple pill, top centre (under the timeout countdown), for 8 s. The 2D page / preview only:
#     Enter AR / Enter VR hides the web page, so neither shows in the headset's immersive view.
#     Its times are the PC's local time with a zone label (e.g. 8:15:36 PM IST; /xr_avs_settings.json pcTimezone),
#     not the headset's zone: a Quest left on UTC showed UTC.
#   Push to the headset: quest\Start-PlaylistLocalQuestXr.ps1 (session step 4) waits for the control page open and an
#     awake headset, then opens http://<host>:<port>/xr?mode=<workflow> in-process with quest_tools'
#     Open-QuestPage (no sign-in; the control page's tab ends up in front), then isSecureContext is read and, when false,
#     the origin is added to Quest Browser chrome://flags #unsafely-treat-insecure-origin-as-secure (helper tab: this
#     server's /xr-assets/lsclean) and the browser restarts once (WebXR needs a secure context).
#   Host (quest_tools Resolve-QuestPcHost; the flag lists exact origins, so a new DHCP address means one more flag add +
#     browser restart):
#     xrHost (playlist-quest.json; older questPlaylistXrHost) / $env:PLAYLIST_XR_HOST = auto (default): <COMPUTERNAME>.local, then <COMPUTERNAME>, when the headset
#     resolves it to this PC (adb shell ping), else this PC's IPv4 on the route to the headset; ip = always the IPv4;
#     <name> = that name (e.g. a router DNS name). A name that then fails to load falls back to the IPv4 once.
#     Never Clash's fake IP (198.18.x.x), also when the Quest charges from this PC and adb uses USB (quest_tools README).
#     Mid-run: opened on a name, Start-PlaylistLocalQuestXr.ps1 keeps running until the workflow ends; when the page has
#     fetched no media for 45 s, Quest Browser is in front and the headset fails to resolve the name twice 15 s apart
#     (the .local lookup can stop working mid-run: DNS_PROBE_FINISHED_NXDOMAIN after a return from Virtual Desktop),
#     it opens the page on the IPv4 and closes the name-origin tabs. Never while another app is in front.
#     Most reliable static option: a DHCP reservation for this PC in the router (the IPv4 then never changes).
#     Checked on Wi-Fi EDNA (2026-12-04): the headset never resolves <COMPUTERNAME>.local or <COMPUTERNAME> (adb shell
#     ping: unknown host, 3 tries), so auto lands on the IPv4. The PC itself does see the headset over mDNS (dns-sd -B
#     _adb-tls-connect._tcp), so the answers are lost on the way back: likely the router's multicast handling (IGMP
#     snooping / multicast-to-unicast / client isolation). Not Clash Verge: same result with its TUN mode (Mihomo
#     adapter, 198.18.0.1, which also shows up in the PC's own .local answers) switched off.
#     Checked on Wi-Fi ATT-WIFI-5pmY_5GHz (2026-12-04, TUN mode on): the headset resolves <COMPUTERNAME>.local to
#     this PC's LAN IPv4 (not 198.18.0.1) every try, and the bare name through the router's DNS (routerlogin.net).
#     Checked on the iPhone hotspot (2026-12-05, 172.20.10.x, TUN mode on): <COMPUTERNAME>.local resolves to this PC's
#     hotspot IPv4 every try (3/3 replies); the bare name does not resolve (the hotspot has no local DNS names).
#     Test by hand: adb shell "ping -c 1 -W 3 <COMPUTERNAME>.local" (the check auto uses).
#   Quit: every XR origin opened is registered in quest_tools' shared origin list (%TEMP%\quest-browser-origins.json,
#     owner 3d_playlist_local-xr), so every Quest cleanup - this workflow's quit, End session, a running Loop Segments
#     companion's quit, the after-quit helper - closes its tabs and deletes its history.
#
# Fisheye background color (fisheye + hybrid workflows, Explorer v360 prepare too): the area around each eye's fisheye
#   circle. run_batch_fisheye_v360.ps1 / run_batch_vr_hybrid.ps1 -FisheyeBackgroundColor black (default) | green | red | blue,
#   or a persistent default: setx FISHEYE_BACKGROUND_COLOR green. The launcher exports FISHEYE_BACKGROUND_COLOR so every
#   child uses it: Run-FisheyeV360.ps1 (pass-1 mezzanine) and Run-TranscodeFfmpeg.ps1 -Fisheye take -FisheyeBackgroundColor
#   too (individual_transcode\Resolve-FisheyeBackgroundColor.ps1). Colors are pure (#00FF00 / #FF0000 / #0000FF; ffmpeg's
#   own 'green' is #008000). The XR page turns Chroma on with that key color, so with Enter AR the room (passthrough) shows
#   around the fisheye picture. Black turns Chroma on with key #000000, which the engine treats as a brightness
#   (luma) key: pixels darker than ~15/255 go transparent, ~28/255 and up stay solid (quest_tools\xr\xr-components.js).
#   Black is the default, so the XR page opens with Chroma on and key #000000 unless another color is set. Every page
#   load sets Chroma + key from this setting (overriding the last picked key), for all clips (Hybrid / Fisheye / Flat),
#   so dark scenes and letterbox bars show the room too; unticking Chroma lasts until the next reload.
#   Pick a color the video itself does not use much.
#   To change the key on the page, use the Black / Green swatches next to either Key picker (launch page
#   and playback bar). Quest Browser's own color dialog can't leave #000000: its hue/saturation sliders do nothing at
#   brightness 0, so its preview and Set button stay black. For red / blue / any other key, tap Green first, then
#   open the picker: from pure green its sliders work. Use its preset row if it has one to land exactly on #FF0000 /
#   #0000FF (a dragged slider is rarely exact, and the key must match the transcoded background).
#
# Why different poll code paths: flat orchestrator never shared the fisheye batch wait loop. Orchestrator uses one
# ReadKey for Space+Enter; fisheye batch uses Invoke-BatchConsoleControlPoll (Win32 Enter queue + ReadKey fallback).
# run_batch_convert_streamTo3D.ps1 has no transcode wait loop — keys are documented under orchestrator / fisheye batch.

# =============================================================================
# FLAT workflow (StreamTo3D SBS -> playlist .avs -> DLNA segments)
# =============================================================================
# Setup: setup_script_files.py or copy run_batch_convert_streamTo3D.ps1 beside media_files.txt
#   run_batch_convert_streamTo3D.ps1 robocopies hub -> .\3d_playlist_local (/E; /XF *.log keeps local logs).
#   Paths use $PSScriptRoot (safe for double-click / System32 cwd).
#   Space / Enter: no key poll in this step (see top console matrix).

# 1. Batch listings + StreamTo3D GUI convert
# StreamTo3D > Settings > Conversion > Ffmpeg Options: -h
# StreamTo3D > Settings > Format > 3D File Name Pattern: (?i).*((_3D)|(\.SBS\.)|(\.TB\.)|(\.HSBS\.)|(\.HTB\.)|(\.3DA\.)).*
# Batch/hybrid detect broader already-3D tokens via Test-Skip3dFormattedMediaName (SBS/FISHEYE/VR180/Full_SBS/…)
# and remux them with Run-SegmentCopyAsIs (-c copy -re) into ...\hybrid\ as 3d_op_%02d_LR_180.mkv (not skipped from the queue).
# StreamTo3D > Convert > 'Select 2D Video...' dialog > Filter: List (.txt) > .\media_files.txt
# StreamTo3D > Convert > 'Select Dest. Dir...' dialog > .\op_logs

.\run_batch_convert_streamTo3D.ps1 (ignore .\3d_playlist_local\*.ps1!)
(stable internet connection required!)

# 2. Move StreamTo3D AVS exports + refresh playlists (after step 1 GUI convert)
#   moves new avs from C:\ProgramData\StreamTo3D\... to .\3d_playlist_local\avs
#   sorts avs list (rand_combo priority up to 30, mtime asc within groups) + regenerates playlist.m3u and playlist_potplayer.dpl
#   .\3d_playlist_local\gen_dpl.py  (also run from batch step 1 at end)

# 3. Transcode queue (flat SBS .avs -> DLNA segments)
#   Double-click .\3d_playlist_local\Run-TranscodeOrchestrator.ps1 beside playlist.m3u
#   Walks playlist.m3u; continues after current clip through the live tail (new items appended are picked up;
#   reloads playlist + .\avs before each clip; no wrap while the tail has work). When the tail is empty,
#   resets the cursor to the oldest live item (skips paths already completed this run); if still empty,
#   waits one idle poll (-LiveQueueIdlePollSec, default 20s) then finishes (or Enter / BatchTimeoutSec).
#   Each .avs -> Run-TranscodeFfmpeg.ps1 child -> 3d_op_%02d_Full_SBS.mkv
#   av1_qsv integer CFR (24/25/30/50/60); NTSC 29.97 tagged 30 via AssumeFPS (QSV rejects 29.97).
#   DLNA segments: -segment_time 60 -segment_wrap 2 (~60s per file, two-slot rotation; one encode per clip)
#   Clips shorter than 60s only mux 3d_op_00; Copy-DlnaWrapSlotIfShortClip copies 00 -> 01 so both slots refresh
#   -BatchTimeoutSec 5400 default (entire queue wall-clock; same semantics as fisheye batch)
#   Child wait heartbeat: source_duration/5s per clip (Get-FisheyePrepareHeartbeat.ps1; -PrepareHeartbeatDivisor)
#   Keys: orchestrator window — Space=pause leaf export; Enter=cancel clip (see top matrix). Deadline applies while paused.
#   PotPlayer DPL playname/playtime for queue anchor + per-clip seek (30s backoff on playtime)
#   Per-clip -ss also uses PotPlayer RememberFiles registry (Get-PotPlayerRegistrySeek.ps1)
#   Context menu (Install-ContextMenu.ps1):
#     .mp4/.mkv/.mov/.m4v/.avi/.wmv/.ts/.m2ts/.webm -> flat or fisheye prepare (RememberFiles + 5s key override; standardized if present)
#     .avs -> flat SBS transcode; successful .avs may hand off to orchestrator
#     Start position of the clicked clip (flat, fisheye and hybrid entries; Get-PotPlayerRegistrySeek.ps1):
#       1. key within 5 s: 0 = start, 1 = 10 min, 2 = 15 min, 3 = 30 min, 4 = 45 min
#       2. HKCU\SOFTWARE\DAUM\PotPlayerMini64\RememberFiles: position saved for the same path (standardized copy, then clicked file)
#       3. same file name in any folder (furthest position wins, so same-named videos can mix up)
#       4. none: from the beginning
#       Saved position at the end: flat / as-is skip the clip (exit 0, queue moves on); fisheye encodes about the last 5 s.
#       Press 0 to run the whole clip. Later clips of the hybrid follow-up batch start from the beginning.
#   Output: M:\m1_media\3d_fullsbs_trans\flat\3d_op_%02d_Full_SBS.mkv
#   AVS purge: Purge-OldAvs.ps1 — workflows keep newest 50 under .\avs at start of
#     run_batch_convert_streamTo3D.ps1, Run-TranscodeOrchestrator.ps1, and run_batch_vr_hybrid.ps1;
#     running Purge-OldAvs.ps1 alone does a full .\avs purge

# =============================================================================
# HYBRID workflow (per-clip asis / flat / fisheye from resolution + bitrate + codec)
# =============================================================================
# Recommended: .\run_batch_vr_hybrid.ps1 beside media_files.txt (setup_script_files.py deploys it with the other batch launchers)
#   Same PotPlayer gate, live media_files.txt queue, -BatchTimeoutSec 5400, Space/Enter, resume sidecar as fisheye batch.
#   Startup: Purge-OldAvs.ps1 -KeepCount 50 under .\avs (standalone purge = full wipe).
#   av1_qsv integer CFR (same as flat / fisheye): 24/25/30/50/60; NTSC 29.97 tagged 30 via AssumeFPS.
#   Minute-segment encode bitrate (flat + fisheye pass-2): -SegmentVideoBitrateMbps, else
#     LOOP_SEGMENTS_SEGMENT_VIDEO_BITRATE_MBPS, else the PC -> Quest LAN test the Quest control page runs on
#     the headset at workflow start (%TEMP%\loopsegments-quest-lan-throughput.json: 80% of measured, 5-80 Mbps,
#     under 12 h old; read by every encode: each ~1 min fisheye chase round, and each flat clip once at its start - a
#     running flat clip keeps its bitrate, a new result applies from the next clip (no mid-clip restart: see "Flat export
#     cut short" below); the hybrid batch only pins a value you chose, otherwise it passes
#     its sidecar result as -SegmentVideoBitrateFallbackMbps below the Quest result), else lan_recommended_segment_bitrate.json /
#     scripts\lan_throughput.json from Measure-LoopSegmentsLanThroughput.ps1 (under L:\pcld_ios_media or PLAYLIST_MEDIA_ROOTS;
#     default recommend = 80% of measured LAN Mbps). -SkipLanBitrateCap ignores sidecars (falls back to ~30M).
#     Hard cap 80M on every source (explicit/env/LAN/sidecar): av1_qsv CBR at ~100M pads frames to the budget
#     but codes them at a far worse QP -> blocky / "hazy" output (33 dB vs 42 dB at <=95M, 2560x720@24).
#     Haze that comes and goes with the LAN test result is this, not rclone L: VFS caching (AVS decode is bit-exact).
#   Flat export cut short: StreamTo3D's ordered source often fails when AviSynth opens a clip mid-way (-ss > 0):
#     "ordered-source cache is faulted ... decoder reseed at frame 0 failed", 0 frames, ffmpeg still exits 0 with
#     "Output file is empty". From 0 it always opens. Seen Dec 2026 on two clips (24/1 and variable-rate H.264),
#     source on pCloud or local alike; how often varies (most seek points one hour, few the next); a frame or a
#     few seconds later fails just as often, so retrying does not help. Bitrate changes used to restart a running
#     flat clip that way (two clips cut at 1:03 and 3:06 and counted as completed); now only an XR page StreamTo3D
#     settings change restarts mid-clip. A flat export that exits 0 more than 5 s before the clip's end (the
#     Duration ffmpeg printed) fails instead: "Export ended early at m:ss of m:ss (<stderr reason>)", exit 1, so
#     the batch logs the clip as failed rather than "Clip completed", and moves on.
#   Per clip: if already-3D (Test-Skip3dFormattedMediaName) OR resolution above asisAboveReferencePx
#     (2K-4K only when the picture is 3D, see sbsContentCheckMaxReferencePx below)
#     -> Run-SegmentCopyAsIs (-c copy -re) into ...\hybrid\ with asisSegmentSuffix (default LR_180).
#     Config: hybrid_workflow.json (HYBRID_WORKFLOW_CONFIG, {media}\hybrid_workflow.json, or
#     .\3d_playlist_local\hybrid_workflow.json from hub robocopy):
#       asisAboveReferencePx (default 2048) — SBS coded width when w>=2*h, else longer edge; ref > threshold
#       sbsContentCheckMaxReferencePx (default 3840, 0 = off) / sbsContentMinSsim (default 0.75) — for
#         2K < ref <= 4K the picture decides (4K 2D vs 3K SBS / Half-SBS 4K look alike by size): left/right and
#         top/bottom halves compared with SSIM at 128x72 over ~6 s from 40% in. Best >= 0.75 -> 3D -> as-is;
#         else 2D -> flat/fisheye by bitrate. Check fails -> as-is. Above 4K -> as-is without a check.
#         Flat, look-alike halves (e.g. a test pattern) can still read as 3D. A 3D token in the name (SBS, _3D, ...) forces as-is.
#       Caveats (3d_loop_segments, which copied any one file from the Explorer right-click menu, was retired Dec 2026):
#         - As-is copy runs from the hybrid / fisheye batch and the right-click Hybrid entry; the flat and fisheye
#           right-click entries always re-encode.
#         - 3D files at or below asisAboveReferencePx (e.g. 1080p Half-SBS) get no picture check: without a 3D token
#           in the name they are taken for 2D and converted again. Add a token first (movie_HSBS.mkv, movie_SBS.mkv).
#           The fisheye batch goes by the name (or folder) token alone, at any resolution.
#         - As-is segments are always tagged LR_180, so the XR page's Projection Auto shows them as a VR180 half
#           sphere: for a flat SBS movie set the Projection picker to flat by hand.
#         - No stop when Wi-Fi goes idle (3d_loop_segments had one): -BatchTimeoutSec, Enter or End session ends it.
#       flatNonHevcAv1MaxKbps (default 4000) / flatHevcAv1MaxKbps (default 2000) — below -> flat, else fisheye
#         These only pick the projection; they are not a quality bar. Source bitrate to aim for so 2D->3D shows little
#         pixelation in the headset (rules of thumb, not measured here; 24-30 fps, H.264 | HEVC/AV1):
#           720p 4-5 | 2.5-3 Mbps, 1080p 8 | 4-5 Mbps, 1440p 14-16 | 8-10 Mbps, 4K 35-40 | 18-25 Mbps
#         About 50% more for 50/60 fps, and again for grain, dark scenes or fast motion. A higher segment bitrate does not
#         remove blocks already in the source, nor does a high-bitrate re-encode of a poor original.
#         Clips between the threshold and these numbers go to fisheye: if they look blocky there, raise
#         flatNonHevcAv1MaxKbps (e.g. 6000-8000) so they go to flat.
#       defaultKindWhenBitrateUnknown (asis|flat|fisheye, default fisheye)
#       asisSegmentSuffix (default LR_180)
#     As-is remux ignores encode bitrate / -maxrate caps; -BatchTimeoutSec / -WorkflowDeadlineUtc still apply;
#     -TranscodeTimeoutSec -1.
#     Else Resolve-HybridWorkflowRoute (bitrate + codec using the flat* thresholds above):
#     fisheye -> Run-V360PrepareFisheye.ps1 -AutoChaseTranscode -ChaseSync -SegmentNameSuffix LR_180_FISHEYE
#               -SegmentOutputDirectory M:\m1_media\3d_fullsbs_trans\hybrid
#     flat    -> Per-clip .avs from individual_transcode\StreamTo3D.gui.template.avs (StreamTo3D GUI
#               2D->3D / MDepan; see "StreamTo3D GUI template" below), source path + fps filled in.
#               Already full SBS (w >= 2h-8) or no GUI template -> passthrough
#               passthrough_sbs.template.avs: DirectShowSource + AssumeFPS integer + StackHorizontal if 2D.
#               then Run-TranscodeFfmpeg -SegmentNameSuffix Full_SBS -OutputDirectory ...\hybrid
#   Context menu (common video types) -> Hybrid (auto flat / fisheye / as-is): Run-HybridContextMenu.ps1
#     Own installer: individual_transcode\Install-HybridContextMenu.ps1 (remove: Uninstall-HybridContextMenu.ps1);
#     Install-ContextMenu.ps1 / Uninstall-ContextMenu.ps1 handle only the flat and fisheye entries.
#     Both installers register PowerShell 7 (pwsh.exe) when it is installed, else powershell.exe; re-run them after installing it.
#     Same route as the batch for the clicked clip (standardized copy if present), PotPlayer RememberFiles resume +
#     5s key override, 5400 s limit, segments in ...\hybrid. Starts the Quest session (control page, XR page, sensor / webcam / sleep holds)
#     like the batch, with the clicked clip; the export starts paused until Space (from the window or the Quest control page). The flat / fisheye entries start none.
#     Enter cancels the clicked clip and closes the window; the batch does not start.
#     On success with 2+ clips in media_files.txt: run_batch_vr_hybrid.ps1 -ResumeAfter continues in the same window and
#     process (no PotPlayer gate, no second start pause, new 5400 s), so the Quest pages stay open across the handoff
#     (PLAYLIST_QUEST_SESSION_CONTINUE; only the XR countdown changes).
#     The session's PC Wi-Fi check runs before the encode starts (about 15 s, more if it has to connect).
#     Closing the window ends the batch too. $env:PLAYLIST_QUEST_SESSION = '0' skips the Quest part (webcam / sleep holds stay). -DryRun prints the route and command only.
#   Minute segments multiplexed to one folder (Skybox tokens): ...\hybrid\3d_op_%02d_Full_SBS.mkv /
#     ...\hybrid\3d_op_%02d_LR_180_FISHEYE.mkv / ...\hybrid\3d_op_%02d_LR_180.mkv (as-is). Suffix switches keep the prior pair until the new encode
#   Clips / chase rounds shorter than 60s: Copy-DlnaWrapSlotIfShortClip copies the written slot onto the other
#     (00->01 or 01->00) so wrap-2 always has two files (flat Full_SBS, fisheye pass-2, as-is LR_180)
#     writes (>=1 MiB); Sync-DlnaHybridSegmentHandoff then retires inactive leaves one-by-one toward two
#     playable files; clip end -Finalize clears other-suffix leaves only when active has >=1 ready file
#     (otherwise holds the prior pair so hybrid is never emptied).
#   Ref: https://skybox.xyz/support/How-to-Adjust-2D&3D&VR-Video-Formats
#   Flat AVS written as 3d_playlist_local\avs\StreamTo3D.flat_temp.{source}.avs

# =============================================================================
# StreamTo3D GUI template (individual_transcode\StreamTo3D.gui.template.avs)
# =============================================================================
# A StreamTo3D GUI output .avs with placeholders; used by hybrid flat, the context-menu Full-SBS wrap
# and fisheye pass-2 (StreamTo3DGuiTemplate.ps1). Needs a licensed StreamTo3D install (plugins load from
# C:\Program Files\StreamTo3D\tools).
#   StreamTo3D GUI Tools paths (6.2.3; the GUI is only needed to save a new GUI output .avs):
#     AviSynth+                 C:\Program Files (x86)\AviSynth+   (override; see below)
#     MVTools (library path 1)  C:\Program Files\StreamTo3D\tools\MvTools\x64   (mvtools2, DePan, DePanEstimate)
#     MaskTools (library path 2) C:\Program Files\StreamTo3D\tools\MaskTools\x64
#     FFmpeg                    C:\Program Files\StreamTo3D\tools\FFmpeg\ffmpeg-9.0.2-essentials_build\bin
#     MPC-HC                    C:\Program Files\StreamTo3D\tools\K-Lite_Codec_Pack\MPC-HC64\mpc-hc64.exe
#     PotPlayer                 C:\Program Files\DAUM\PotPlayer\PotPlayerMini64.exe
#     VLC                       C:\Program Files\VideoLAN\VLC\vlc.exe
#     Custom media player       C:\Program Files\mpc-3d\mpc-3d64.exe
#     PC screen capture         C:\Program Files\StreamTo3D\tools\ScreenCaptureRecorder
#     Effective MVTools (6.2)   C:\Program Files\StreamTo3D\components\Stereo Input\StreamTo3DDeterministicMVTools2.dll
#     Advanced Audio Routing / ordered file input: C:\Program Files\StreamTo3D (components\)
#   ffmpeg for the batch scripts: the user PATH should hold the FFmpeg bin above. Its folder name carries the
#     version, so a StreamTo3D update leaves a stale PATH entry; Resolve-FfmpegExecutable
#     (Invoke-LeafFfmpegControl.ps1) then falls back to the newest tools\FFmpeg\ffmpeg-*\bin\ffmpeg.exe and
#     warns "ffmpeg not on PATH". Update the PATH entry to the new folder to silence it.
#   AviSynth+ has no path box in Tools. The installer records C:\Program Files\StreamTo3D\tools\AviSynth+
#     (docs + uninstaller only), but its plugins go to C:\Program Files (x86)\AviSynth+\plugins64+; the GUI
#     checks <path>\plugins64+\DirectShowSource.dll, so after an update/reinstall it can say "AviSynth+: not found"
#     or "configured path is not usable".
#     Fix: .\individual_transcode\Repair-StreamTo3DAviSynthPath.ps1 (does both steps below; UAC prompt for the
#     junction only; close StreamTo3D first for the override; -CheckOnly reports without changing anything,
#     including the last tools check from the log). Safe to re-run after any StreamTo3D/AviSynth+ update.
#     By hand (admin PowerShell, once): junction the default path's plugins64+ to the real folder, so both the
#     installer default ("managed") and the override below pass:
#       cmd /c mklink /J "C:\Program Files\StreamTo3D\tools\AviSynth+\plugins64+" "C:\Program Files (x86)\AviSynth+\plugins64+"
#     Undo: rmdir "C:\Program Files\StreamTo3D\tools\AviSynth+\plugins64+" (removes the link only). Re-create it if a
#     StreamTo3D/AviSynth+ reinstall deletes the tools\AviSynth+ folder.
#     Also set (StreamTo3D closed; the app can drop it back to "managed" on its own, which the junction covers):
#     in HKCU\Software\IWAHDK\StreamTo3D the REG_BINARY (UTF-8 + NUL) values
#     toolInstallation.<hash>.avisynth.mode_h3956435959 = override and
#     toolInstallation.<hash>.avisynth.path_h3955476889 = C:\Program Files (x86)\AviSynth+
#     (MVTools / MaskTools: same .libraryPath1 / .libraryPath2 .mode / .path pairs; <hash> may change per install).
#     Check: last "Supporting tools check complete" in %USERPROFILE%\AppData\LocalLow\IWAHDK\StreamTo3D\streamto3d.log
#     lists AviSynth+ under Ready. Batch runs don't use this setting: ffmpeg loads C:\Windows\System32\AviSynth.dll,
#     which autoloads DirectShowSource from the (x86)\AviSynth+\plugins64+ folder.
#   Placeholders filled per clip:
#     __STREAMTO3D_SOURCE__    every DirectShowSource("...") path -> clip (fisheye: mezzanine) path
#     __STREAMTO3D_FPS_NUM__   GUI fps numerator variable (first AssumeFPS arg) -> ffprobe rate num
#     __STREAMTO3D_FPS_DEN__   GUI fps denominator variable (second AssumeFPS arg) -> ffprobe rate den
#     Exact source rate keeps the GUI's fps=/convertfps=true from DirectShow-blending frames.
#     Plain text replace into a new per-clip .avs each run; the template file is never changed.
#     ffprobe rate unreadable -> 30000/1001. Fisheye frame size: mezzanine, else source if not probe-able yet.
#     Errors (no AVS written): clip path containing " ; template missing a placeholder (rebuild with
#     ConvertTo-StreamTo3DGuiTemplate).
#   Added line before Prefetch: AssumeFPS(Last, Round(FrameRate(Last)), 1) — integer CFR for av1_qsv.
#   Everything else (depth, output layout, 16:9 crop, threads) is the GUI's own settings; frame stretch,
#     scene detection and stabilization too, unless changed from the XR page (below). Current template defaults:
#     IPD frame stretch 4% (set in the GUI; a rebuild takes the GUI's values), detect scenes on at 10%,
#     stabilize on at Full;
#     e.g. the 16:9 crop turns 640x480 into 1280x360 SBS.
#   XR page overrides (individual_transcode\StreamTo3DLiveSettings.ps1): the Quest XR page's "3D conversion"
#     panel (also "3D" in the playback bar) sets IPD frame stretch (0-30%), Detect scenes (+ threshold 1-100%)
#     and Stabilize eye views (+ threshold, 0 = full). Saved by serve_xr_page.py to
#     %LOCALAPPDATA%\3d_playlist_local\streamto3d-avs-settings.json (overrides only; Reset = template values;
#     kept across runs). Run-TranscodeFfmpeg.ps1 writes them into the clip's AVS before each ffmpeg start;
#     a flat export checks the file every 2 s and restarts at the next minute-segment boundary (-ss at the
#     finished segment's end, next wrap slot); fisheye pass-2 rounds restart every minute anyway. So the segment
#     after the one being written uses the new values. A restart can fail to open the clip mid-way (see "Flat
#     export cut short"): the clip then ends there and the batch logs it as failed.
#     The variables are found through the template's diagnostic labels ("Frame stretch: " ...), present in
#     StreamTo3D 6.0.8+ GUI output; an older GUI output has none, so the panel says so and nothing changes.
#     Status for the panel: %TEMP%\loopsegments-streamto3d-avs-status.json (also in xr_lists.json as avs3d).
#     It keeps "from" / "since" while the values stay the same (a fisheye round each minute no longer moves it);
#     a change records firstSegment (file name + mtime) once that segment is finished: flat = the restarted
#     export's first segment-list row, fisheye = the round's slot file. Depth Guided sub-options: not exposed.
#     Persistence: only that settings file, on this PC, until Reset (also survives reboots and template rebuilds).
#     The page stores nothing (no localStorage): it reads the PC's values each time the panel opens, so every
#     headset / browser sees the same. The status file is overwritten by each export; until a new run's first
#     export starts it still describes the last run (the panel then says no export is running).
#   Rebuild after changing GUI settings (save one GUI output .avs, then from P:\all_scripts\3d_playlist_local):
#     . .\individual_transcode\StreamTo3DGuiTemplate.ps1
#     ConvertTo-StreamTo3DGuiTemplate -GuiAvsPath '<GUI output>.avs'
#     One click instead: double-click individual_transcode\Rebuild-StreamTo3DGuiTemplate.cmd and pick the
#     GUI output .avs, or drop the .avs onto it (same as running StreamTo3DGuiTemplate.ps1 directly).
#     The .cmd uses PowerShell 7 (pwsh.exe) when it is installed, else powershell.exe.
#     Overwrites individual_transcode\StreamTo3D.gui.template.avs; the next run uses it.
#     It says whether the new template supports the XR page 3D conversion settings, and warns when saved XR
#     overrides would still replace the new GUI values (Reset to template in the panel to use the GUI's).
#     -TemplateOutPath '<path>.avs' writes elsewhere (the workflow only reads individual_transcode\).
#     No DirectShowSource path, no AssumeFPS(num,den), or no numeric fps value -> error; current template kept.
#   Skipped (passthrough_sbs.template.avs instead): template missing (warning),
#     clip already full SBS (w >= 2h-8), or -PassthroughOnly on Export-FlatPassthroughAvsFromTemplate /
#     Export-AvsFromFisheyeTemplate.
#   Console: one line per clip names the template used and why (Write-AvsTemplateChoice), e.g.
#     AVS template: StreamTo3D.gui.template.avs (StreamTo3D GUI 2D->3D)
#     AVS template: passthrough_sbs.template.avs (already full SBS 2560x720 | StreamTo3D.gui.template.avs missing | -PassthroughOnly)
#     Flat / context menu: printed in that console. Fisheye: in the prepare window / log; the hybrid batch
#     echoes it from the hidden prepare log (first 15 min of the clip). Prepare header lists both templates.

# =============================================================================
# FISHEYE workflow (v360 mezzanine; StreamTo3D GUI template AVS, not the GUI app; no op_logs / ProgramData AVS)
# =============================================================================
# Recommended after setup: .\run_batch_fisheye_v360.ps1 beside media_files.txt
#   Same sync/listings preamble as flat step 1; selective_stdize.ps1 via Start-Process pwsh (visible, non-blocking; survives batch timeout/kill).
#   Opens PotPlayer fisheye_batch_potplayer.dpl for start clip.
#   fisheye_batch.m3u / fisheye_batch_potplayer.dpl rebuilt each batch run from media_files.txt; when the
#   eligible path list is unchanged (same paths, same order), prior playname/playtime/topindex are preserved
#   if playname still resolves to a list entry (basename match). Empty/broken playname or playname not in list
#   resets playname/playtime even when the m3u is unchanged. List add/remove/reorder always resets playname/playtime.
#   Does not touch flat playlist_potplayer.dpl.
#   During the run, the batch continues after the current clip through the live media_files.txt tail
#   (new items appended are picked up; no wrap while the tail has work). When the tail is empty, resets the
#   cursor to the oldest live item (skips completed-this-run paths). If still empty, waits one idle poll
#   (-LiveQueueIdlePollSec, default 20s; separate from -MediaFolderWatcherPollSec) then finishes
#   (or until BatchTimeoutSec / Enter).
#   AutoHotkey companions from <root>\AutoHotkey (or -SkipPotPlayer / -SkipCompanionBinaries).
#   -BatchTimeoutSec 5400 entire queue; prepare children get -WorkflowDeadlineUtc (not per-clip timeout).
#   DPL playtime (first batch clip only, 30s backoff): pass-1 mezzanine -SsSec; pass-2 from mezzanine t=0.
#   -SkipPotPlayerSeek: pass-1 and pass-2 start at 0s for every clip.
#   Per clip: if already-3D (Test-Skip3dFormattedMediaName) -> Run-SegmentCopyAsIs (-c copy -re) into
#     ...\hybrid\ with Skybox suffix LR_180 (Get-AsIsDlnaSegmentSuffix; skips prepare/chase). As-is
#     remux ignores encode bitrate / -maxrate caps; batch deadline still applies.
#     Else Run-V360PrepareFisheye.ps1 -AutoChaseTranscode -ChaseSync (inline pass-2 in hidden prepare shell).
#   -InterClipWaitSec 0 disables inter-clip DLNA buffer (default 0 in script; set 60 if you want minute gap).
#   Pass 1: Run-FisheyeV360.ps1 -LiteralPath ... -> fisheye_temp\{base}.fisheye.frag.mp4 (av1_qsv 50M fragmented, preset medium)
#     (no F:\f1_media\fisheye_test defaults; omitted -OutputDirectory writes beside the input)
#     av1_qsv integer CFR (24/25/30/50/60); NTSC 29.97 tagged 30 via AssumeFPS (QSV rejects 29.97).
#   Pass 2: Run-TranscodeFfmpeg.ps1 chase -> M:\m1_media\3d_fullsbs_trans\fisheye\3d_op_%02d_LR_180_FISHEYE.mkv (av1_qsv 75M, readrate 1)
#     same integer CFR snap as pass 1 / flat.
#     60-second DLNA segments: -segment_time 60 -segment_wrap 2 -reset_timestamps 1
#     Chase (fisheye_temp\avs): each round -t 60 max; alternates -segment_start_number 0 then 1
#     Short rounds are normal on clips under ~3 min (a round stops at pass-1's write head); the
#       other slot keeps the previous chunk, so the XR page plays every chunk once, in order.
#     Chase end: if the whole clip was one round, copy that slot onto the other (00<->01) so the
#       previous clip does not linger; after 2+ rounds both slots already hold this clip's end.
#       (No end-of-clip re-encode: it replayed up to the last 120s and held up the next clip.)
#     Context-menu / -ChaseWorker: same chase logic; see individual_transcode\LOGS.md
#   AVS: fisheye_temp\avs\StreamTo3D.fisheye_temp.{source}.avs from the StreamTo3D GUI template (2D->3D on the
#     mezzanine); passthrough_sbs.template.avs if the GUI template is missing or the mezzanine is already full SBS.
#   Context menu (common video types) -> Prepare v360 fisheye + chase DLNA segments:
#     standardized\{filename} under 3d_playlist_local used when present (generate_media_listings_lcl.py / selective_stdize.ps1)
#     -WorkflowTimeoutSec 5400 default (same wall-clock as -BatchTimeoutSec, one clip from prepare start; no duration scaling)
#     pass-1 RememberFiles resume (+ 5s key override); pass-2 hidden background worker (shared deadline; TranscodeTimeoutSec -1)
#     prepare window wait heartbeat: source_duration/5s (Get-FisheyePrepareHeartbeat.ps1; same as batch) + chase transcript tail
#   Keys: batch control window — Space=pause leaf export; Enter=cancel clip/batch (see top matrix). Hidden prepare does not receive keys.
#     prepare window waits for hidden pass-2 worker then auto-closes in 8s on success (Enter cancels while waiting)
#     on success with 2+ clips in media_files.txt: 3d_playlist_local\run_batch_fisheye_v360.ps1 -ResumeAfter (SkipPotPlayer, SkipPotPlayerSeek; no PotPlayer gate); last clip wraps to first; see fisheye_context_handoff.log
#     pass-2 worker is detached while prepare waits (closing prepare early does not stop pass-2)

# VR: For appropriate clicks, point controller cursor downwards/outside the screen to deactivate it and only keep host mouse active!
# VR: Click coordinates hold true even when host screen is disabled (VR screen-only mode)!
# if no 'Converting: ...' process loop, restart app and retry!
# Batch processing time depends on input media count
# Do Not change window or use key/mouse inputs during Gui initialization!
#   Flat StreamTo3D error logs: .\op_logs (ignore them)
# Playlists / PotPlayer:
#   - 3d_playlist_local\playlist.m3u (flat orchestrator input; F6 + F3 to refresh as needed)
#   - 3d_playlist_local\playlist_potplayer.dpl
# StreamTo3D automation + avs transfer cannot run in parallel, else .avs mixes between multiple destination folders!
# Filenames containing `3d` are ignored by StreamTo3D regex: (?i).*((3D)|(\.SBS\.)|(\.TB\.)|(\.HSBS\.)|(\.HTB\.)|(\.3DA\.)).*
# May not format vertical videos correctly!
# Standardization using ffmpeg appears thread-safe but can overload system!
# Vertical videos will be gradually standardized and prioritized during 2nd flat batch attempt (after 1st successful attempt)!
# 'media_files.txt' will auto-refresh on batch runs! (generate_media_listings_lcl.py at every batch start, -DryRun too)
#   Recursive walk of the media root, but one media_files.txt PER FOLDER listing only that folder's own files
#   (oldest first) - not one combined list; a launcher queues only its own folder's list.
#   Listed: .mp4 .wmv .ts .mkv only (.webm / .m4v / .avi skipped); macOS ._name sidecars ignored;
#   3d_playlist_local\standardized\<same name> listed instead of the original when present.
# Folder watcher (both workflows): Watch-MediaFolderPlaylists.ps1
#   Polls media root in background; on new/changed media or flat .avs refreshes media_files.txt,
#   fisheye_batch.m3u/_potplayer.dpl, and playlist.m3u/playlist_potplayer.dpl (via gen_dpl.py).
#   Auto-started by run_batch_fisheye_v360.ps1, run_batch_vr_hybrid.ps1, and run_batch_convert_streamTo3D.ps1 (one instance per media root).
#   Fisheye/hybrid batch and flat orchestrator both continue after the current clip through the live playlist tail;
#   on empty tail they reset the cursor to the oldest live item, then one idle poll (-LiveQueueIdlePollSec, default 20s) if still empty.
#   Manual: .\3d_playlist_local\Watch-MediaFolderPlaylists.ps1 [-Once] [-PollSeconds 60] [-Foreground]
#   Polls recursively every 60 s; keeps running after the batch ends (stop its hidden pwsh.exe, or powershell.exe without PowerShell 7, to end it).
#   Opt out: -SkipMediaFolderWatcher on either batch script (also not started with -DryRun). Logs: individual_transcode\transcode_logs\media_folder_watcher\

# optional/as-needed
# <root>\global_rand_3d_playlist\purge_old_data.py
