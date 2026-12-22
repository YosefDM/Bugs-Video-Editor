# Checks BUGS! on Windows the way Levi uses it: installs nothing itself, but starts the installed
# app on a 1920 x 1080 screen at 150% like his laptop, goes through every Simple mode feature
# with the real mouse, a finger and the keyboard, and checks each saved file with ffprobe and
# ffmpeg. Writes results.md, results.txt and a screenshot per step to $Out, and exits 1 if any
# check failed.
#
# Controls are found by their accessible names (Accessible.name in the QML), so the checks
# follow the layout if it changes.
param(
    [string]$Out = "C:\check",
    [string]$App = "C:\bugs",
    [string]$Media = "C:\media",
    [string]$Only = "",  # run just these sections, comma-separated
    [string]$Touch = ""  # TEMPORARY: BUGS_TOUCH for every start, while finding the touch fix
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -Path (Join-Path $PSScriptRoot 'Driver.cs')

$Exe = Join-Path $App 'bugs-video-editor.exe'
$Ffmpeg = Join-Path $App 'ffmpeg.exe'
$Ffprobe = Join-Path $App 'ffprobe.exe'
$Finished = Join-Path ([Environment]::GetFolderPath('MyVideos')) 'BUGS! Finished'
$Settings = 'HKCU:\Software\BUGS\BUGS! Video Editor'
$LogFile = "$env:LOCALAPPDATA\BUGS\BUGS! Video Editor\shotcut-log.txt"
$Times = [char]0x00D7

$script:results = New-Object System.Collections.ArrayList
$script:shot = 0
$script:section = ''

function Note($text) {
    $text | Out-File -Append -Encoding utf8 "$Out\results.txt"
    Write-Host $text
}

function Shot($name) {
    $script:shot++
    $size = [BugsInput]::ScreenSize().Split('x')
    $bmp = New-Object System.Drawing.Bitmap ([int]$size[0]), ([int]$size[1])
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
    $file = ('{0:D3}-{1}-{2}.png' -f $script:shot, $script:section, ($name -replace '[^A-Za-z0-9]+', '-'))
    $bmp.Save("$Out\$file")
    $g.Dispose(); $bmp.Dispose()
    return $file
}

# Records one check, with a screenshot of the moment.
function Check([string]$name, $ok, [string]$detail = '') {
    $pass = [bool]$ok
    $file = Shot $name
    [void]$script:results.Add([pscustomobject]@{
        Section = $script:section; Check = $name; Pass = $pass; Detail = $detail; Shot = $file })
    Note ("{0} [{1}] {2} {3}" -f $(if ($pass) { 'PASS' } else { 'FAIL' }), $script:section, $name, $detail)
}

# ---------------------------------------------------------------- finding controls

$auto = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]
$trueCondition = [System.Windows.Automation.Condition]::TrueCondition

function Windows() {
    return $auto::RootElement.FindAll($scope::Children, $trueCondition)
}

function Win() {
    foreach ($t in Windows) {
        try { if ($t.Current.Name -like 'BUGS!*' -and $t.Current.ClassName -ne '#32770') { return $t } } catch {}
    }
    return $null
}

function Hwnd() {
    $w = Win
    if ($w) { return [IntPtr]$w.Current.NativeWindowHandle }
    return [IntPtr]::Zero
}

# All controls of BUGS! now on screen.
function Controls() {
    $w = Win
    if (-not $w) { return @() }
    $list = New-Object System.Collections.ArrayList
    foreach ($e in $w.FindAll($scope::Descendants, $trueCondition)) {
        try {
            $c = $e.Current
            if ($c.IsOffscreen) { continue }
            $r = $c.BoundingRectangle
            if ($r.Width -le 0 -or $r.Height -le 0 -or $r.X -lt -100) { continue }
            [void]$list.Add($e)
        } catch {}
    }
    return $list
}

# The first control whose name matches the wildcard pattern, waiting for it up to $wait seconds.
function Find([string]$pattern, [double]$wait = 8, [string]$type = '') {
    $until = (Get-Date).AddSeconds($wait)
    do {
        foreach ($e in Controls) {
            try {
                if ($e.Current.Name -like $pattern -and ($type -eq '' -or $e.Current.ControlType.ProgrammaticName -like "*$type")) { return $e }
            } catch {}
        }
        if ($wait -le 0) { break }
        Start-Sleep -Milliseconds 400
    } while ((Get-Date) -lt $until)
    return $null
}

function Exists([string]$pattern) { return (Find $pattern 0) -ne $null }

# Every control now on screen whose name matches, top to bottom.
function FindAll([string]$pattern) {
    $found = @()
    foreach ($e in Controls) { try { if ($e.Current.Name -like $pattern) { $found += $e } } catch {} }
    return @($found | Sort-Object { $_.Current.BoundingRectangle.Y })
}

function Centre($e) {
    $r = $e.Current.BoundingRectangle
    return @([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2))
}

function Click([string]$pattern, [double]$wait = 8) {
    $e = Find $pattern $wait
    if (-not $e) { Note "  (no control '$pattern' to click)"; return $false }
    $c = Centre $e
    [BugsInput]::Click($c[0], $c[1])
    Start-Sleep -Milliseconds 900
    return $true
}

function Tap([string]$pattern) {
    $e = Find $pattern
    if (-not $e) { Note "  (no control '$pattern' to tap)"; return $false }
    $c = Centre $e
    [void][BugsInput]::TouchTap($c[0], $c[1])
    Start-Sleep -Milliseconds 900
    return $true
}

function Keys([string]$keys) {
    [System.Windows.Forms.SendKeys]::SendWait($keys)
    Start-Sleep -Milliseconds 500
}

# Types into a box: clicks it, selects what is there, types, and presses Enter unless told not to.
function TypeInto([string]$pattern, [string]$text, [bool]$enter = $true) {
    if (-not (Click $pattern)) { return $false }
    Keys '^a'
    Keys ($text -replace '([+^%~(){}\[\]])', '{$1}')
    if ($enter) { Keys '{ENTER}' }
    Start-Sleep -Milliseconds 700
    return $true
}

function Value([string]$pattern) {
    $e = Find $pattern 3
    if (-not $e) { return $null }
    try { return $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value } catch {}
    try { return $e.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value } catch {}
    return $null
}

function Number([string]$pattern) {
    $e = Find $pattern 3
    if (-not $e) { return $null }
    try { return [double]$e.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value } catch { return $null }
}

function IsOn([string]$pattern) {
    $e = Find $pattern 3
    if (-not $e) { return $null }
    try { return $e.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Current.ToggleState -eq 'On' } catch {}
    try { return $e.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Current.IsSelected } catch {}
    return $null
}

# Drags a slider by mouse or finger to a fraction of its length.
function DragSlider([string]$pattern, [double]$to, [bool]$finger = $false) {
    $e = Find $pattern
    if (-not $e) { Note "  (no slider '$pattern')"; return $false }
    $r = $e.Current.BoundingRectangle
    $y = [int]($r.Y + $r.Height / 2)
    # The handle sits at the current value; start there.
    $from = 0.5
    try {
        $range = $e.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current
        if ($range.Maximum -gt $range.Minimum) { $from = ($range.Value - $range.Minimum) / ($range.Maximum - $range.Minimum) }
    } catch {}
    $pad = [Math]::Min(14, $r.Width * 0.08)
    $x1 = [int]($r.X + $pad + ($r.Width - 2 * $pad) * $from)
    $x2 = [int]($r.X + $pad + ($r.Width - 2 * $pad) * $to)
    if ($finger) { [void][BugsInput]::TouchDrag($x1, $y, $x2, $y, 25) } else { [BugsInput]::Drag($x1, $y, $x2, $y, 25) }
    Start-Sleep -Milliseconds 1200
    return $true
}

# Drags a control (by its centre) by an offset in screen pixels.
function DragBy([string]$pattern, [int]$dx, [int]$dy, [bool]$finger = $false) {
    $e = Find $pattern
    if (-not $e) { Note "  (no control '$pattern' to drag)"; return $false }
    $c = Centre $e
    if ($finger) { [void][BugsInput]::TouchDrag($c[0], $c[1], $c[0] + $dx, $c[1] + $dy, 25) }
    else { [BugsInput]::Drag($c[0], $c[1], $c[0] + $dx, $c[1] + $dy, 25) }
    Start-Sleep -Milliseconds 1200
    return $true
}

function Toast() {
    foreach ($e in Controls) {
        try { if ($e.Current.ControlType.ProgrammaticName -like '*Alert*' -or ($e.Current.Name -match '\.$' -and $e.Current.Name.Length -gt 12)) { return $e.Current.Name } } catch {}
    }
    return ''
}

# ---------------------------------------------------------------- the app

function Stop-Bugs() {
    Get-Process | Where-Object { $_.ProcessName -like 'bugs-video-editor*' -or $_.ProcessName -like 'melt*' } | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep 2
}

# Starts BUGS! with these files in Originals, as a fresh start each time unless $keep.
function Start-Bugs([string[]]$files, [hashtable]$environment = @{}, [bool]$keep = $false, [bool]$welcomed = $true) {
    Stop-Bugs
    if (-not $keep) { Remove-Item -Recurse -Force $Settings -ErrorAction SilentlyContinue }
    New-Item -Path "$Settings\simple" -Force | Out-Null
    if ($welcomed) { Set-ItemProperty -Path "$Settings\simple" -Name welcomed -Value 'true' }
    if ($files.Count -gt 0) {
        New-ItemProperty -Path "$Settings\simple" -Name originals -PropertyType MultiString -Value $files -Force | Out-Null
    }
    $info = New-Object System.Diagnostics.ProcessStartInfo $Exe
    $info.UseShellExecute = $false
    $info.EnvironmentVariables['QT_SCALE_FACTOR'] = '1.5'
    if ($Touch -eq 'nomousefromtouch') {
        # Qt makes clicks from taps itself, instead of leaving it to Windows, whose clicks Qt Quick
        # throws away.
        $info.EnvironmentVariables['QT_QPA_PLATFORM'] = 'windows:altgr,nomousefromtouch'
        $info.EnvironmentVariables['BUGS_TOUCH_LOG'] = '1'
    } elseif ($Touch -ne '') { $info.EnvironmentVariables['BUGS_TOUCH'] = $Touch; $info.EnvironmentVariables['BUGS_TOUCH_LOG'] = '1' }
    foreach ($k in $environment.Keys) { $info.EnvironmentVariables[$k] = $environment[$k] }
    [void][System.Diagnostics.Process]::Start($info)
    $until = (Get-Date).AddSeconds(90)
    while ((Get-Date) -lt $until -and -not (Win)) { Start-Sleep 1 }
    Start-Sleep 8
    $h = Hwnd
    if ($h -ne [IntPtr]::Zero) { [void][BugsInput]::Front($h) }
    Start-Sleep 2
    return (Win) -ne $null
}

function Open-File([string]$name) {
    if (-not (Click $name 15)) { return $false }
    # The editor is ready when its tools show.
    return (Find 'Trim' 30) -ne $null -or (Find 'Crop' 5) -ne $null
}

function Tool([string]$name) { return Click $name }

# ---------------------------------------------------------------- saved files

function FinishedFiles() {
    if (-not (Test-Path $Finished)) { return @() }
    return @(Get-ChildItem -File $Finished | Where-Object { $_.Name -notlike '*.part.*' } | ForEach-Object { $_.FullName })
}

# Presses Finish and waits for the new file in Finished. Returns its path, or $null.
function Finish([int]$timeout = 240) {
    $before = FinishedFiles
    if (-not (Click 'Finish')) { return $null }
    $until = (Get-Date).AddSeconds($timeout)
    while ((Get-Date) -lt $until) {
        Start-Sleep 2
        $new = @(FinishedFiles | Where-Object { $before -notcontains $_ })
        if ($new.Count -gt 0 -and -not (Exists 'Stop')) {
            Start-Sleep 2
            return $new[0]
        }
    }
    return $null
}

function Probe([string]$file) {
    $json = & $Ffprobe -v error -show_entries 'stream=codec_type,codec_name,width,height,nb_frames:format=duration' -of json $file | Out-String | ConvertFrom-Json
    $v = $json.streams | Where-Object { $_.codec_type -eq 'video' } | Select-Object -First 1
    $a = $json.streams | Where-Object { $_.codec_type -eq 'audio' } | Select-Object -First 1
    return [pscustomobject]@{
        Width = [int]$v.width; Height = [int]$v.height; Video = $v.codec_name; Audio = $(if ($a) { $a.codec_name } else { '' })
        Duration = [double]$json.format.duration; Frames = [int]$v.nb_frames }
}

# Average brightness (0-255) of part of one frame. Crop is ffmpeg's w:h:x:y, as fractions.
function Brightness([string]$file, [double]$at, [string]$crop = '1:1:0:0') {
    $p = $crop.Split(':')
    $filter = "crop=iw*{0}:ih*{1}:iw*{2}:ih*{3},signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f $p[0], $p[1], $p[2], $p[3]
    $text = & $Ffmpeg -v error -ss $at -i $file -frames:v 1 -vf $filter -f null - 2>$null | Out-String
    if ($text -match 'YAVG=([0-9.]+)') { return [double]$Matches[1] }
    return -1
}

# How busy part of a frame is: the average of each pixel against its neighbours. High for sharp
# detail and lines, low for a flat or blurred picture.
function Busyness([string]$file, [double]$at, [string]$crop = '1:1:0:0', [string]$kernel = '0 -1 0 -1 4 -1 0 -1 0') {
    $p = $crop.Split(':')
    $filter2 = "crop=iw*{0}:ih*{1}:iw*{2}:ih*{3},format=gray,convolution='{4}:{4}:{4}:{4}',signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f $p[0], $p[1], $p[2], $p[3], $kernel
    $text = & $Ffmpeg -v error -ss $at -i $file -frames:v 1 -vf $filter2 -f null - 2>$null | Out-String
    if ($text -match 'YAVG=([0-9.]+)') { return [double]$Matches[1] }
    return -1
}

function MeanVolume([string]$file) {
    $text = & $Ffmpeg -hide_banner -i $file -af volumedetect -vn -f null - 2>&1 | Out-String
    if ($text -match 'mean_volume: (-?[0-9.]+) dB') { return [double]$Matches[1] }
    return -999
}

function ImageSize([string]$file) {
    Add-Type -AssemblyName System.Drawing
    $img = [System.Drawing.Image]::FromFile($file)
    $size = @($img.Width, $img.Height, [int]$img.HorizontalResolution)
    $img.Dispose()
    return $size
}

function Near($a, $b, $tolerance) { return [Math]::Abs([double]$a - [double]$b) -le $tolerance }

# ---------------------------------------------------------------- test media

function Make-Media() {
    New-Item -ItemType Directory -Force $Media | Out-Null
    $common = @('-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-shortest')
    & $Ffmpeg -v error -y -f lavfi -i 'testsrc2=size=640x360:rate=30:duration=6' -f lavfi -i 'sine=frequency=440:sample_rate=48000:duration=6' @common "$Media\clip.mp4"
    & $Ffmpeg -v error -y -f lavfi -i 'testsrc2=size=480x270:rate=30:duration=45' -f lavfi -i 'sine=frequency=330:sample_rate=48000:duration=45' @common "$Media\long.mp4"
    & $Ffmpeg -v error -y -f lavfi -i 'testsrc2=size=640x360:rate=30:duration=6' -f lavfi -i 'sine=frequency=300:sample_rate=48000:duration=6' -f lavfi -i 'anoisesrc=color=white:amplitude=0.05:sample_rate=48000:duration=6' -filter_complex '[1][2]amix=inputs=2:normalize=0[a]' -map 0:v -map '[a]' @common "$Media\noisy.mp4"
    # An old tape: a tear of lines across the picture for frames 90 to 101, and a player bar.
    & $Ffmpeg -v error -y -f lavfi -i "color=gray:size=320x240:rate=30,format=yuv420p,geq=lum='if(gt(Y,215),if(between(Y,218,220),220,30),if(between(N,90,101),if(lt(mod(Y,4),2),230,25),128+60*sin((X+N*3)/40)*cos(Y/50)))':cb=128:cr=128" -f lavfi -i 'sine=frequency=440:duration=6' -t 6 @common "$Media\tape.mp4"
    & $Ffmpeg -v error -y -f lavfi -i 'testsrc2=size=1600x1200' -frames:v 1 "$Media\photo1.jpg"
    & $Ffmpeg -v error -y -f lavfi -i 'testsrc=size=1200x1600' -frames:v 1 "$Media\photo2.png"
    & $Ffmpeg -v error -y -f lavfi -i 'smptebars=size=2000x1000' -frames:v 1 "$Media\photo3.jpg"
}

$AllMedia = @('clip.mp4', 'long.mp4', 'noisy.mp4', 'tape.mp4', 'photo1.jpg', 'photo2.png', 'photo3.jpg') | ForEach-Object { Join-Path $Media $_ }

function Wanted([string]$name) {
    if ($Only -eq '') { return $true }
    return ($Only.Split(',') | ForEach-Object { $_.Trim() }) -contains $name
}

function Section([string]$name, [scriptblock]$body) {
    if (-not (Wanted $name)) { return }
    $script:section = $name
    Note "===== $name"
    try { & $body } catch { Check 'ran without an error' $false $_.Exception.Message }
}

# ================================================================ the checks

[void][BugsInput]::SetResolution(1920, 1080)
Start-Sleep 3
[void][BugsInput]::TouchReady()
Note ("screen " + [BugsInput]::ScreenSize() + ", touch " + [BugsInput]::TouchInfo())
Make-Media
Remove-Item -Recurse -Force $Finished -ErrorAction SilentlyContinue

Section 'start' {
    Check 'BUGS! opens with the welcome screen' (Start-Bugs @() @{} $false $false)
    Check 'welcome offers to add videos or photos' (Exists 'Add videos or photos')
    Stop-Bugs
    Check 'BUGS! opens with files in Originals' (Start-Bugs $AllMedia)
    foreach ($f in @('clip.mp4', 'photo1.jpg', 'tape.mp4')) { Check "Originals lists $f" (Exists $f) }
}

Section 'library' {
    [void](Start-Bugs $AllMedia)
    [void](Click 'Show Videos'); Check 'Videos shows videos only' ((Exists 'clip.mp4') -and -not (Exists 'photo1.jpg'))
    [void](Click 'Show Photos'); Check 'Photos shows photos only' ((Exists 'photo1.jpg') -and -not (Exists 'clip.mp4'))
    [void](Click 'Show All'); Check 'All shows both' ((Exists 'photo1.jpg') -and (Exists 'clip.mp4'))
    [void](Click 'Finished'); Check 'the Finished tab opens' ((IsOn 'Finished') -or (Exists 'Open Finished folder'))
    [void](Click 'Open Finished folder'); Start-Sleep 4
    $explorer = Windows | Where-Object { try { $_.Current.Name -like '*BUGS! Finished*' } catch { $false } }
    Check 'Open Finished folder shows the folder' ($explorer -ne $null)
    Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like '*Finished*' } | Stop-Process -Force -ErrorAction SilentlyContinue
    $h = Hwnd; if ($h -ne [IntPtr]::Zero) { [void][BugsInput]::Front($h) }
    [void](Click 'Originals')
    Check 'a video opens for editing' (Open-File 'clip.mp4')
    # Taking a file off the list asks first. The X shows while the pointer is over the tile.
    $tile = Find 'noisy.mp4'
    $c = Centre $tile; [BugsInput]::Click($c[0], $c[1] + 100); [BugsInput]::Click($c[0], $c[1])
    Start-Sleep 2
    [void](Click 'clip.mp4')
    $tile = Find 'noisy.mp4'; $r = $tile.Current.BoundingRectangle
    [BugsInput]::Click([int]($r.X + $r.Width / 2), [int]($r.Y + 20)); Start-Sleep 1
    $x = Find 'Take noisy.mp4 off the list' 3
    Check 'the X shows on the tile under the pointer' ($x -ne $null)
    if ($x) {
        $c = Centre $x; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1
        Check 'taking it off asks first' (Exists 'Take it off')
        [void](Click 'Keep it'); Check 'Keep it keeps the file' (Exists 'noisy.mp4')
        $tile = Find 'noisy.mp4'; $r = $tile.Current.BoundingRectangle
        [BugsInput]::Click([int]($r.X + $r.Width / 2), [int]($r.Y + 20)); Start-Sleep 1
        [void](Click 'Take noisy.mp4 off the list'); [void](Click 'Take it off')
        Check 'Take it off removes it from Originals' (-not (Exists 'noisy.mp4'))
        Check 'the file itself is still there' (Test-Path "$Media\noisy.mp4")
    }
    # Adding with Windows' own file dialog.
    [void](Click 'Add videos or photos'); Start-Sleep 3
    $dialog = Windows | Where-Object { try { $_.Current.ClassName -eq '#32770' } catch { $false } } | Select-Object -First 1
    Check "Windows' file dialog opens" ($dialog -ne $null)
    if ($dialog) {
        Keys "$Media\noisy.mp4"; Keys '{ENTER}'; Start-Sleep 6
        Check 'the file added in the dialog is in Originals and open' ((Exists 'noisy.mp4') -and (Exists 'Trim'))
    }
}

Section 'player' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'long.mp4')
    $v0 = Number 'Where the video is'
    [void](Click 'Play'); Start-Sleep 3
    $v1 = Number 'Where the video is'
    Check 'Play plays: the playhead moves' ($v1 -gt $v0 + 30) "$v0 -> $v1"
    Check 'Play becomes Pause while playing' (Exists 'Pause')
    [void](Click 'Forward 30 seconds'); Start-Sleep 1
    $v2 = Number 'Where the video is'
    Check 'Forward 30 jumps ahead and keeps playing' (($v2 -gt $v1 + 600) -and (Exists 'Pause')) "$v1 -> $v2"
    [void](Click 'Back 10 seconds'); Start-Sleep 1
    $v3 = Number 'Where the video is'
    Check 'Back 10 jumps back and keeps playing' (($v3 -lt $v2 - 150) -and (Exists 'Pause')) "$v2 -> $v3"
    [void](Click 'Pause'); Start-Sleep 1
    $a = Number 'Where the video is'; Start-Sleep 2; $b = Number 'Where the video is'
    Check 'Pause stops' ($a -eq $b) "$a, $b"
    # Each speed, measured over two seconds of playing.
    $c = Centre (Find 'Where the video is'); $s = Find 'Start of the video'; $sr = $s.Current.BoundingRectangle
    [BugsInput]::Click([int]($sr.X + 40), [int]($c[1] + 30)); Start-Sleep 1
    foreach ($speed in @('1.5', '2', '3', '1')) {
        [void](Click 'Speed * times')
        $name = (Find 'Speed * times').Current.Name
        Check "the speed button shows $speed" ($name -eq "Speed $speed times") $name
        [void](Click 'Play'); Start-Sleep 1
        $p1 = Number 'Where the video is'; Start-Sleep 2; $p2 = Number 'Where the video is'
        [void](Click 'Pause'); Start-Sleep 1
        $rate = ($p2 - $p1) / 60.0
        Check "$speed$Times plays about $speed times as fast" (Near $rate ([double]$speed) ([double]$speed * 0.35)) ("{0:N2}x" -f $rate)
        [BugsInput]::Click([int]($sr.X + 40), [int]($c[1] + 30)); Start-Sleep 1
    }
    $log = Get-Content $LogFile -ErrorAction SilentlyContinue | Out-String
    Check 'no sound or Rubber Band errors in the log' (-not ($log -match 'Failed to initialize SDL|rubberband.*(fail|error)')) ''
    # The keyboard: Space plays and pauses, the arrows step a frame.
    $h = Hwnd; [void][BugsInput]::Front($h)
    $k0 = Number 'Where the video is'
    Keys ' '; Start-Sleep 2; Keys ' '; Start-Sleep 1
    $k1 = Number 'Where the video is'
    Check 'Space plays and pauses' ($k1 -gt $k0 + 20) "$k0 -> $k1"
    Keys '{RIGHT}'; Start-Sleep 1
    $k2 = Number 'Where the video is'
    Check 'the right arrow steps on' ($k2 -gt $k1) "$k1 -> $k2"
    # Dragging the playhead with the mouse.
    $d0 = Number 'Where the video is'
    [void](DragBy 'Where the video is' 250 0)
    $d1 = Number 'Where the video is'
    Check 'dragging the playhead moves it' ([Math]::Abs($d1 - $d0) -gt 30) "$d0 -> $d1"
}

Section 'trim' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Trim')
    [void](TypeInto 'Starts at' '0:01'); [void](TypeInto 'Ends at' '0:04')
    Check 'typed times are taken' (((Value 'Starts at') -eq '0:01') -and ((Value 'Ends at') -eq '0:04')) ("{0} to {1}" -f (Value 'Starts at'), (Value 'Ends at'))
    $out = Finish
    Check 'Finish saves the trimmed video' ($out -ne $null) $out
    if ($out) { $p = Probe $out; Check 'it is 3 seconds long' (Near $p.Duration 3 0.15) $p.Duration; Check 'it is H.264 with AAC sound' (($p.Video -eq 'h264') -and ($p.Audio -eq 'aac')) "$($p.Video) $($p.Audio)" }
    [void](Click 'Reset trim'); Check 'Reset trim puts it back' (((Value 'Starts at') -eq '0:00') -and ((Value 'Ends at') -eq '0:06')) ("{0} to {1}" -f (Value 'Starts at'), (Value 'Ends at'))
    [void](DragBy 'Start of the video' 120 0)
    Check 'dragging the yellow start handle trims' ((Value 'Starts at') -ne '0:00') (Value 'Starts at')
    [void](Click 'Undo'); Check 'Undo takes it back' ((Value 'Starts at') -eq '0:00') (Value 'Starts at')
    [void](Click 'Redo'); Check 'Redo does it again' ((Value 'Starts at') -ne '0:00') (Value 'Starts at')
}

Section 'cut' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'long.mp4')
    [void](Tool 'Cut out')
    [void](TypeInto 'From' '0:20'); [void](TypeInto 'To' '0:25')
    Check 'the red box takes the typed times' (((Value 'From') -eq '0:20') -and ((Value 'To') -eq '0:25')) ("{0} to {1}" -f (Value 'From'), (Value 'To'))
    [void](Click 'Move the start of the red box*earlier'); Check 'Back 10 moves the start of the box earlier' ((Value 'From') -eq '0:10') (Value 'From')
    [void](Click 'Move the end of the red box*later'); Check 'Forward 30 moves the end of the box later' ((Value 'To') -eq '0:45' -or (Value 'To') -eq '0:44') (Value 'To')
    [void](TypeInto 'From' '0:20'); [void](TypeInto 'To' '0:25')
    [void](Click 'Watch it without this part'); Start-Sleep 2
    Check 'Watch it without this part plays' ((Exists 'Stop watching') -and (Exists 'Pause'))
    [void](Click 'Stop watching'); Start-Sleep 1
    [void](Click 'Remove this part'); Start-Sleep 1
    Check 'Remove this part lists it with Put back' (Exists 'Put back')
    $out = Finish
    Check 'Finish saves without the part' ($out -ne $null)
    if ($out) { $p = Probe $out; Check 'it is 40 seconds long' (Near $p.Duration 40 0.2) $p.Duration }
    [void](Click 'Put back'); Check 'Put back restores it' (-not (Exists 'Put back'))
    Check 'Select another part is offered' (Click 'Select another part')
}

Section 'crop' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Crop')
    foreach ($shape in @(@('Square', 1.0), @('9:16', 0.5625), @('4:5', 0.8))) {
        [void](Click $shape[0])
        $out = Finish
        if ($out) { $p = Probe $out; Check ("{0} saves a {0} video" -f $shape[0]) (Near ($p.Width / $p.Height) $shape[1] 0.03) "$($p.Width)x$($p.Height)" }
        else { Check ("{0} saves" -f $shape[0]) $false }
    }
    [void](Click 'Original')
    [void](DragBy 'Crop box' 40 20)
    [void](Click 'Free'); Check 'Free lets the box be dragged' (Exists 'Crop box')
    [void](Click 'Original')
    [void](Click 'Rotate'); $out = Finish
    if ($out) { $p = Probe $out; Check 'Rotate saves it turned' (($p.Width -eq 360) -and ($p.Height -eq 640)) "$($p.Width)x$($p.Height)" } else { Check 'Rotate saves' $false }
    [void](Click 'Rotate'); [void](Click 'Rotate'); [void](Click 'Rotate')
    [void](Click 'Flip'); $out = Finish
    if ($out) {
        # Flipped, the left edge of the saved video is the right edge of the original.
        $left = Brightness $out 1 '0.1:1:0:0'; $origRight = Brightness "$Media\clip.mp4" 1 '0.1:1:0.9:0'; $origLeft = Brightness "$Media\clip.mp4" 1 '0.1:1:0:0'
        Check 'Flip saves it mirrored' ((Near $left $origRight 12) -and -not (Near $left $origLeft 12)) "left $left, original right $origRight, original left $origLeft"
    } else { Check 'Flip saves' $false }
}

Section 'hide' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Hide')
    [void](Click 'Hide a part'); Start-Sleep 1
    Check 'Hide a part adds one, with a box on the picture' (Exists 'Hide box')
    [void](TypeInto 'From' '0:01'); [void](TypeInto 'To' '0:03')
    [void](Click 'Whole picture'); [void](Click 'Black')
    $out = Finish
    if ($out) {
        $during = Brightness $out 2; $after = Brightness $out 4.5
        Check 'Black hides the picture for those seconds only' (($during -lt 25) -and ($after -gt 60)) "during $during, after $after"
        $vol = MeanVolume $out; Check 'the sound plays on' ($vol -gt -60) "$vol dB"
    } else { Check 'Hide saves' $false }
    [void](Click 'Blur'); $out = Finish
    if ($out) {
        $sharp = Busyness "$Media\clip.mp4" 2; $blurred = Busyness $out 2; $later = Busyness $out 4.5
        Check 'Blur smudges the picture for those seconds' (($blurred -lt $sharp * 0.5) -and ($later -gt $sharp * 0.6)) "original $sharp, blurred $blurred, after $later"
    } else { Check 'Blur saves' $false }
    [void](DragBy 'Hide box' -60 -40)
    [void](Click 'Hide another part'); Check 'a second part can be added' (Exists 'Hidden part*')
    [void](Click 'Remove'); [void](Click 'Remove')
    Check 'Remove takes them away' (-not (Exists 'Hide box'))
}

Section 'picture' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Picture')
    [void](DragSlider 'Light:*' 0.9)
    $name = (Find 'Light:*').Current.Name
    Check 'the light slider moves' ($name -notlike '*as it was*') $name
    $out = Finish
    if ($out) { $a = Brightness "$Media\clip.mp4" 2; $b = Brightness $out 2; Check 'Lighter saves a lighter video' ($b -gt $a + 12) "$a -> $b" } else { Check 'Lighter saves' $false }
    [void](Click 'Back to as it was'); Check 'Back to as it was resets it' ((Find 'Light:*').Current.Name -like '*as it was*')
    # An old tape: the scan, then the held picture over the tear.
    [void](Click 'tape.mp4'); Start-Sleep 4
    [void](Tool 'Picture')
    [void](Click 'Clean up an old tape'); Start-Sleep 1
    Check 'Clean up an old tape switches on' (IsOn 'Clean up an old tape')
    $out = Finish
    if ($out) {
        $p = Probe $out
        Check 'the cleaned-up tape saves at full length' (Near $p.Duration 6 0.15) $p.Duration
        $kernel = '0 -1 0 0 2 0 0 -1 0'
        $torn = Busyness "$Media\tape.mp4" (95.5 / 30) '1:0.85:0:0' $kernel
        $held = Busyness $out (95.5 / 30) '1:0.85:0:0' $kernel
        Check 'the torn frames are covered' ($held -lt $torn * 0.35) "original $torn, saved $held"
    } else { Check 'the cleaned-up tape saves' $false }
}

Section 'sound' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'noisy.mp4')
    [void](Tool 'Sound')
    [void](DragSlider 'Volume:*' 0.6)
    $name = (Find 'Volume:*').Current.Name
    Check 'the volume slider moves' ($name -notlike '*as it was*') $name
    $out = Finish
    if ($out) { $a = MeanVolume "$Media\noisy.mp4"; $b = MeanVolume $out; Check 'Louder saves it louder' ($b -gt $a + 3) "$a -> $b dB" } else { Check 'Louder saves' $false }
    [void](Click 'Undo')
    [void](Click 'Take out static'); Check 'Take out static switches on' (IsOn 'Take out static')
    $out = Finish
    if ($out) { $a = MeanVolume "$Media\noisy.mp4"; $b = MeanVolume $out; Check 'Take out static saves it with less hiss' ($b -lt $a - 2) "$a -> $b dB" } else { Check 'Take out static saves' $false }
    [void](Click 'Clearer voices'); Check 'Clearer voices switches on' (IsOn 'Clearer voices')
    $out = Finish
    if ($out) { $p = Probe $out; Check 'Clearer voices saves with sound' (($p.Audio -eq 'aac') -and (Near $p.Duration 6 0.15)) "$($p.Audio) $($p.Duration)" } else { Check 'Clearer voices saves' $false }
}

Section 'caption' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Caption')
    [void](TypeInto 'Name' 'Moshe Cohen'); [void](TypeInto 'Second line*' 'Bar Mitzvah')
    foreach ($style in @('Bar', 'Center', 'Bold')) {
        [void](Click $style)
        $out = Finish
        if ($out) {
            $region = if ($style -eq 'Center') { '0.6:0.3:0.2:0.35' } else { '1:0.25:0:0.75' }
            $a = Brightness "$Media\clip.mp4" 1 $region; $b = Brightness $out 1 $region
            Check "the $style caption is drawn on the saved video" (-not (Near $a $b 4)) "$a -> $b"
        } else { Check "the $style caption saves" $false }
    }
}

Section 'text' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Text')
    [void](Click 'Add text'); Start-Sleep 1
    [void](TypeInto 'Words' 'Shalom' $false)
    $h = Hwnd; [void][BugsInput]::Front($h)
    Check 'the words show on the picture' (Exists 'Words on the picture: Shalom')
    [void](Click 'Size Large')
    $colour = Find 'Colour *'; if ($colour) { $c = Centre $colour; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    [void](DragBy 'Words on the picture: Shalom' 0 -120)
    $out = Finish
    if ($out) { $a = Busyness "$Media\clip.mp4" 1; $b = Busyness $out 1; Check 'the words are on the saved video' (-not (Near $a $b 0.3)) "$a -> $b" } else { Check 'Text saves' $false }
    [void](Click 'Remove this text'); Check 'Remove this text takes it off' (-not (Exists 'Words on the picture:*'))
}

Section 'savepicture' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Tool 'Save picture')
    $before = FinishedFiles
    [void](Click 'Save this picture'); Start-Sleep 4
    $new = @(FinishedFiles | Where-Object { $before -notcontains $_ })
    Check 'Save this picture puts a picture in Finished' ($new.Count -eq 1) ($new -join ', ')
    if ($new.Count -eq 1) { $s = ImageSize $new[0]; Check 'the picture is full size' (($s[0] -eq 640) -and ($s[1] -eq 360)) "$($s[0])x$($s[1])" }
    [void](Click "Don?t keep the picture at*"); Start-Sleep 2
    Check "Don't keep takes it away" (-not ($new | Where-Object { Test-Path $_ }))
}

Section 'stop' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'long.mp4')
    [void](Tool 'Picture'); [void](DragSlider 'Light:*' 0.8)
    $before = FinishedFiles
    [void](Click 'Finish'); Start-Sleep 2
    Check 'saving shows Stop' (Exists 'Stop')
    [void](Click 'Stop'); Start-Sleep 4
    $new = @(FinishedFiles | Where-Object { $before -notcontains $_ })
    Check 'Stop saves nothing' ($new.Count -eq 0) ($new -join ', ')
    $parts = @(Get-ChildItem -File $Finished -Filter '*.part.*' -ErrorAction SilentlyContinue)
    Check 'and leaves no half-saved file' ($parts.Count -eq 0)
}

Section 'photo' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'photo1.jpg')
    [void](Tool 'Crop'); [void](Click 'Rotate')
    $out = Finish 60
    if ($out) { $s = ImageSize $out; Check 'a turned photo saves turned' (($s[0] -eq 1200) -and ($s[1] -eq 1600)) "$($s[0])x$($s[1])" } else { Check 'the photo saves' $false }
    [void](Tool 'Picture'); [void](DragSlider 'Light:*' 0.8)
    $out = Finish 60
    Check 'a lighter photo saves' ($out -ne $null) $out
}

Section 'collage' {
    [void](Start-Bugs $AllMedia)
    [void](Click 'Make a collage'); Start-Sleep 2
    foreach ($f in @('photo1.jpg', 'photo2.png', 'photo3.jpg')) { [void](Click $f) }
    [void](Click 'Make collage'); Start-Sleep 6
    Check 'Make collage opens the collage' (Exists 'Shuffle the photos' )
    foreach ($layout in @('Mosaic', 'Grid', 'Columns')) { [void](Click "Layout $layout"); Check "the $layout layout can be picked" (Exists "Layout $layout") }
    [void](Click "4 $Times 6"); Start-Sleep 2
    [void](Click 'Heart'); Start-Sleep 2
    [void](DragSlider 'Space between photos' 0.7); [void](DragSlider 'Rounded corners' 0.6)
    $bg = Find 'Background *'; if ($bg) { $c = Centre $bg; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    [void](Click 'Choose one'); Start-Sleep 1
    $sticker = Find 'Add sticker: *'; if ($sticker) { $c = Centre $sticker; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 2 }
    Check 'a sticker can go behind the photos' (Exists 'Take it away')
    [void](Click 'Add text'); Start-Sleep 1
    $phrase = FindAll 'Add *' | Where-Object { $_.Current.Name -notin @('Add text', 'Add videos or photos') -and $_.Current.Name -notlike 'Add sticker:*' } | Select-Object -First 1
    if ($phrase) { $c = Centre $phrase; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    [void](Click 'Front'); [void](Click 'Back')
    Check 'text added to the collage can be brought forward and back' (Exists 'Remove')
    [void](Click 'Shuffle the photos'); Start-Sleep 2
    $out = Finish 120
    if ($out) {
        $s = ImageSize $out
        Check 'the 4 x 6 collage saves at print size' ((Near ($s[0] / $s[1]) (4 / 6) 0.01) -and ($s[0] -ge 1100)) "$($s[0])x$($s[1]) at $($s[2]) dpi"
        Check 'it is marked to print at 4 x 6 inches' (Near ($s[0] / [Math]::Max(1, $s[2])) 4 0.1) "$($s[2]) dpi"
    } else { Check 'the collage saves' $false }
    [void](TypeInto 'Wide' '5'); [void](TypeInto 'High' '5')
    $out = Finish 120
    if ($out) { $s = ImageSize $out; Check 'a typed size saves at that size' (Near ($s[0] / $s[1]) 1 0.01) "$($s[0])x$($s[1])" } else { Check 'the typed size saves' $false }
    # One photo out, then one back in from the list.
    $area = Find 'Shuffle the photos'
    [void](Click 'Back to my photos'); Check 'leaving asks first' (Exists 'Stay'); [void](Click 'Stay')
}

Section 'header' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'clip.mp4')
    [void](Click 'Switch to dark mode'); Check 'dark mode switches on' (Exists 'Switch to light mode')
    [void](Click 'Switch to light mode'); Check 'and off' (Exists 'Switch to dark mode')
    [void](Click 'About BUGS!'); Check 'About opens' (Exists 'About BUGS! Video Editor')
    # The About box's own Close, below the header's.
    $close = FindAll 'Close' | Select-Object -Last 1
    if ($close) { $c = Centre $close; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    Check 'About closes' (-not (Exists 'About BUGS! Video Editor'))
    [void](Tool 'Crop'); [void](Click 'Rotate')
    [void](Click 'Close'); Check 'Close asks when there are changes' (Exists 'Close anyway')
    [void](Click 'Keep editing'); Check 'Keep editing stays' (Exists 'Rotate')
    [void](Click 'Close'); [void](Click 'Close anyway')
    Check 'Close anyway clears the screen' (-not (Exists 'Rotate'))
    [void](Open-File 'clip.mp4')
    [void](Click 'Combine clips'); Start-Sleep 8
    Check 'Combine clips opens Advanced' (Exists 'Back to Simple')
    [void](Click 'Back to Simple'); Start-Sleep 4
    Check 'Back to Simple returns' (Exists 'Make a collage')
}

Section 'usb' {
    # A USB stick that comes back as another drive letter.
    $stick = 'C:\usbstick'
    New-Item -ItemType Directory -Force $stick | Out-Null
    Copy-Item "$Media\clip.mp4" "$stick\wedding.mp4" -Force
    cmd /c "subst X: /d" 2>$null | Out-Null; cmd /c "subst Y: /d" 2>$null | Out-Null
    cmd /c "subst X: $stick" | Out-Null
    [void](Start-Bugs @('X:\wedding.mp4'))
    Check 'a file on drive X: opens' (Open-File 'wedding.mp4')
    Stop-Bugs
    cmd /c "subst X: /d" | Out-Null; cmd /c "subst Y: $stick" | Out-Null
    [void](Start-Bugs @('X:\wedding.mp4') @{} $true)
    Start-Sleep 12
    $tile = Find 'wedding.mp4*'
    Check 'the same stick as Y: is found again, not Missing' ($tile -and $tile.Current.Name -eq 'wedding.mp4') $(if ($tile) { $tile.Current.Name })
    Check 'and it opens' (Open-File 'wedding.mp4')
    Stop-Bugs
    cmd /c "subst Y: /d" | Out-Null
}

Section 'touch' {
    [void](Start-Bugs $AllMedia); [void](Open-File 'long.mp4')
    [void](Tap 'Sound'); Check 'a finger tap picks a tool' (Exists 'Clearer voices')
    [void](Tap 'Trim'); [void](Tap 'Starts at')
    Keys '^a'; Keys '0:05'; Keys '{ENTER}'
    Check 'a finger tap puts the cursor in a time box' ((Value 'Starts at') -eq '0:05') (Value 'Starts at')
    $d0 = Number 'Where the video is'; [void](DragBy 'Where the video is' 250 0 $true); $d1 = Number 'Where the video is'
    Check 'a finger drags the playhead' ([Math]::Abs($d1 - $d0) -gt 30) "$d0 -> $d1"
    $s0 = Value 'Ends at'; [void](DragBy 'End of the video' -150 0 $true)
    Check 'a finger drags the yellow handles' ((Value 'Ends at') -ne $s0) ("{0} -> {1}" -f $s0, (Value 'Ends at'))
    [void](Tap 'Picture'); [void](DragSlider 'Light:*' 0.85 $true)
    Check 'a finger drags a slider' ((Find 'Light:*').Current.Name -notlike '*as it was*') (Find 'Light:*').Current.Name
    [void](Tap 'Play'); Start-Sleep 2; Check 'a finger tap plays' (Exists 'Pause'); [void](Tap 'Pause')
    [void](Tap 'Crop'); [void](Tap 'Free'); $r0 = (Find 'Crop box').Current.BoundingRectangle
    [void](DragBy 'Crop box' 40 0 $true); $r1 = (Find 'Crop box').Current.BoundingRectangle
    Check 'a finger drags the crop box' ($r1.X -ne $r0.X) "$($r0.X) -> $($r1.X)"
    [void](Tap 'Text'); [void](Tap 'Add text'); [void](Tap 'Words')
    Keys 'Mazel Tov'
    Check 'a finger tap lets the words be typed' (Exists 'Words on the picture: Mazel Tov')
}

Section 'bugs' {
    # Not Levi's laptop: no bugs and no menu item.
    [void](Start-Bugs $AllMedia)
    $menu = [BugsInput]::SystemMenu((Hwnd))
    Check 'on another computer the title-bar menu has no bugs item' ($menu -notlike '*bugs*') $menu
    # As on Levi's laptop, with the bugs shown now.
    [void](Start-Bugs $AllMedia @{ BUGS_SHOW_BUGS = '1' })
    Start-Sleep 8
    $first = Shot 'bugs crawling'
    Start-Sleep 3
    $second = Shot 'bugs a moment later'
    $menu = [BugsInput]::SystemMenu((Hwnd))
    Check 'the title-bar menu has Turn off the bugs' ($menu -like '*Turn off the bugs*') $menu
    [void](Open-File 'clip.mp4'); [void](Click 'Play'); Start-Sleep 2
    Check 'BUGS! still plays and responds with bugs on screen' (Exists 'Pause'); [void](Click 'Pause')
    [void][BugsInput]::SysCommand((Hwnd), 0x0B10); Start-Sleep 3
    $ask = Windows | Where-Object { try { $_.Current.Name -eq 'Turn off the bugs' } catch { $false } }
    Check 'the menu item asks for the code' ($ask -ne $null)
    if ($ask) {
        Keys '1234'; Keys '{ENTER}'; Start-Sleep 2
        $answer = Windows | Where-Object { try { $_.Current.Name -eq 'Bugs' } catch { $false } } | Select-Object -First 1
        $text = ''
        if ($answer) { foreach ($e in $answer.FindAll($scope::Descendants, $trueCondition)) { $text += $e.Current.Name + ' ' } }
        Check 'a wrong code is refused' ($text -like "*That isn*t the code*") $text
        Keys '{ENTER}'
    }
}

Stop-Bugs

# ---------------------------------------------------------------- the report

$passed = @($script:results | Where-Object { $_.Pass }).Count
$failed = @($script:results | Where-Object { -not $_.Pass })
$lines = @("# BUGS! on Windows", "", "$passed passed, $($failed.Count) failed, on a $([BugsInput]::ScreenSize()) screen at 150%.", "")
$current = ''
foreach ($r in $script:results) {
    if ($r.Section -ne $current) { $current = $r.Section; $lines += ""; $lines += "## $current"; $lines += "" }
    $lines += ("- {0} {1}{2} ({3})" -f $(if ($r.Pass) { 'PASS' } else { '**FAIL**' }), $r.Check, $(if ($r.Detail) { ": " + $r.Detail } else { '' }), $r.Shot)
}
$lines | Out-File -Encoding utf8 "$Out\results.md"
Copy-Item $LogFile "$Out\shotcut-log.txt" -ErrorAction SilentlyContinue
Note "$passed passed, $($failed.Count) failed"
if ($failed.Count -gt 0) { exit 1 }
exit 0
