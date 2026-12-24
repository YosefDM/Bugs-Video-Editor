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
    [string]$Only = ""   # run just these sections, comma-separated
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

function Skip([string]$name, [string]$why) {
    [void]$script:results.Add([pscustomobject]@{
        Section = $script:section; Check = $name; Pass = $null; Detail = $why; Shot = '' })
    Note ("SKIP [{0}] {1} {2}" -f $script:section, $name, $why)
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
        try { if ($t.Current.Name -like '*BUGS! Video Editor' -and $t.Current.ClassName -ne '#32770') { return $t } } catch {}
    }
    return $null
}

function Hwnd() {
    $w = Win
    if ($w) { return [IntPtr]$w.Current.NativeWindowHandle }
    return [IntPtr]::Zero
}

# True when the control's middle is inside the window: cheap, for every control.
function OnScreen($e, $wr) {
    try {
        $c = $e.Current
        if ($c.IsOffscreen) { return $false }
        $r = $c.BoundingRectangle
        if ($r.Width -le 0 -or $r.Height -le 0 -or [double]::IsInfinity($r.X)) { return $false }
        $x = $r.X + $r.Width / 2; $y = $r.Y + $r.Height / 2
        return -not ($x -lt $wr.X -or $x -gt $wr.X + $wr.Width -or $y -lt $wr.Y + 30 -or $y -gt $wr.Y + $wr.Height - 20)
    } catch { return $false }
}

# True when a click on the control's middle lands on it: on screen, and, when it is inside a
# panel that scrolls (a pane), within the part of the pane that shows.
$walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
function InView($e, $wr) {
    if (-not (OnScreen $e $wr)) { return $false }
    try {
        $r = $e.Current.BoundingRectangle; $y = $r.Y + $r.Height / 2
        # Only the side panel on the right scrolls under its own edges.
        if ($r.X + $r.Width / 2 -lt $wr.X + $wr.Width - 470) { return $true }
        $p = $walker.GetParent($e)
        for ($i = 0; $p -and $i -lt 40; $i++) {
            if ($p.Current.ControlType -eq [System.Windows.Automation.ControlType]::Pane) {
                $pr = $p.Current.BoundingRectangle
                if ($pr.Height -gt 0 -and ($y -lt $pr.Y + 4 -or $y -gt $pr.Y + $pr.Height - 4)) { return $false }
            }
            if ($p.Current.ControlType -eq [System.Windows.Automation.ControlType]::Window) { break }
            $p = $walker.GetParent($p)
        }
    } catch {}
    return $true
}

# All controls of BUGS! now on screen.
function Controls() {
    $w = Win
    if (-not $w) { return @() }
    $wr = $w.Current.BoundingRectangle
    $list = New-Object System.Collections.ArrayList
    foreach ($e in $w.FindAll($scope::Descendants, $trueCondition)) {
        if (OnScreen $e $wr) { [void]$list.Add($e) }
    }
    return $list
}

# The first control whose name matches the wildcard pattern, waiting for it up to $wait seconds.
function Find([string]$pattern, [double]$wait = 8, [string]$type = '') {
    $until = (Get-Date).AddSeconds($wait)
    do {
        $w = Win
        $wr = if ($w) { $w.Current.BoundingRectangle } else { $null }
        foreach ($e in Controls) {
            try {
                if ($e.Current.Name -like $pattern -and ($type -eq '' -or $e.Current.ControlType.ProgrammaticName -like "*$type") -and (InView $e $wr)) { return $e }
            } catch {}
        }
        if ($wait -le 0) { break }
        Start-Sleep -Milliseconds 400
    } while ((Get-Date) -lt $until)
    $e = Reveal $pattern
    if ($e -and ($type -eq '' -or $e.Current.ControlType.ProgrammaticName -like "*$type")) { return (Settle $e) }
    return $null
}

function Exists([string]$pattern) { return (Find $pattern 0) -ne $null }

# The part of the picture a control covers, as ffmpeg crop fractions w:h:x:y.
function RegionOf([string]$pattern, [double]$grow = 0.0) {
    $e = Find $pattern 3; $p = Find 'The picture' 3
    if (-not $e -or -not $p) { return '1:1:0:0' }
    $r = $e.Current.BoundingRectangle; $f = $p.Current.BoundingRectangle
    $x = [Math]::Max([double]0, [double](($r.X - $f.X) / $f.Width - $grow)); $y = [Math]::Max([double]0, [double](($r.Y - $f.Y) / $f.Height - $grow))
    $w = [Math]::Min([double](1 - $x), [double]($r.Width / $f.Width + 2 * $grow)); $h = [Math]::Min([double](1 - $y), [double]($r.Height / $f.Height + 2 * $grow))
    return ('{0:F4}:{1:F4}:{2:F4}:{3:F4}' -f $w, $h, $x, $y)
}

# The playhead's position now, read straight from it, without a search.
function HeadNow($head) {
    try { return $head.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value } catch { return $null }
}

# A dialog or window of BUGS! by its name, wherever UI Automation puts it.
function Dialog([string]$name, [double]$wait = 6) {
    $until = (Get-Date).AddSeconds($wait)
    do {
        foreach ($t in Windows) { try { if ($t.Current.Name -eq $name) { return $t } } catch {} }
        $w = Win
        if ($w) {
            $nc = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $name)
            $e = $w.FindFirst($scope::Descendants, $nc)
            if ($e) { return $e }
        }
        Start-Sleep -Milliseconds 400
    } while ((Get-Date) -lt $until)
    return $null
}

# The first control named so inside $parent.
function FindIn($parent, [string]$pattern) {
    if (-not $parent) { return $null }
    foreach ($e in $parent.FindAll($scope::Descendants, $trueCondition)) {
        try { if ($e.Current.Name -like $pattern -and -not $e.Current.IsOffscreen) { return $e } } catch {}
    }
    return $null
}

function ClickOn($e) {
    if (-not $e) { return $false }
    $c = Centre $e
    [BugsInput]::Click($c[0], $c[1])
    Start-Sleep -Milliseconds 900
    return $true
}

# Scrolls the side panel right to its end, for what is at the very bottom of it.
function PanelEnd() {
    $w = Win
    if (-not $w) { return }
    $wr = $w.Current.BoundingRectangle
    for ($i = 0; $i -lt 8; $i++) { [BugsInput]::Scroll([int]($wr.X + $wr.Width - 200), [int]($wr.Y + $wr.Height / 2), -5); Start-Sleep -Milliseconds 250 }
    Start-Sleep 1
}

# The first sticker of the picker under Background, scrolled to: it is the one below Cancel.
function BackdropSticker() {
    for ($i = 0; $i -lt 10; $i++) {
        $cancel = Find 'Cancel' 1
        $below = if ($cancel) { $cancel.Current.BoundingRectangle.Y } else { 0 }
        $sticker = Controls | Where-Object { try { $_.Current.Name -like 'Add sticker: *' -and $_.Current.BoundingRectangle.Y -gt $below + 10 } catch { $false } } | Select-Object -First 1
        $w = Win; $wr = $w.Current.BoundingRectangle
        if ($sticker -and (InView $sticker $wr)) { return (Settle $sticker) }
        [BugsInput]::Scroll([int]($wr.X + $wr.Width - 200), [int]($wr.Y + $wr.Height / 2), -2)
        Start-Sleep -Milliseconds 600
    }
    return $null
}

function Front() {
    $h = Hwnd
    if ($h -ne [IntPtr]::Zero) { [void][BugsInput]::Front($h) }
    Start-Sleep 1
}

# The name of a control now, or '' when it is not on screen.
function NameOf([string]$pattern) {
    $e = Find $pattern 2
    if ($e) { return $e.Current.Name }
    return ''
}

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

# Scrolls the panel a control is in until it is on screen. Gives up when scrolling no longer
# moves it, so a control that cannot be shown costs only a few seconds.
function Reveal([string]$pattern) {
    $w = Win
    if (-not $w) { return $null }
    $lastY = $null; $stuck = 0
    for ($i = 0; $i -lt 14; $i++) {
        $hidden = $null
        $wr = $w.Current.BoundingRectangle
        foreach ($e in $w.FindAll($scope::Descendants, $trueCondition)) {
            try { if ($e.Current.Name -like $pattern) { if (InView $e $wr) { return $e }; $hidden = $e } } catch {}
        }
        if (-not $hidden) { return $null }
        $r = $hidden.Current.BoundingRectangle
        if ($lastY -ne $null -and $r.Y -eq $lastY) { $stuck++; if ($stuck -ge 2) { return $null } } else { $stuck = 0 }
        $lastY = $r.Y
        # The side panel on the right, or the library on the left.
        $x = if ($r.X -gt $wr.X + $wr.Width / 2) { [int]($wr.X + $wr.Width - 200) } else { [int]($wr.X + 200) }
        $y = [int]($wr.Y + $wr.Height / 2)
        $down = ($r.Y -gt $wr.Y + $wr.Height / 2) -or [double]::IsInfinity($r.Y)
        [BugsInput]::Scroll($x, $y, $(if ($down) { -3 } else { 3 }))
        Start-Sleep -Milliseconds 600
    }
    return $null
}

function Settle($e) {
    if (-not $e) { return $e }
    $last = $null
    for ($i = 0; $i -lt 12; $i++) {
        try { $r = $e.Current.BoundingRectangle } catch { return $e }
        if ($last -and $r.X -eq $last.X -and $r.Y -eq $last.Y) { return $e }
        $last = $r
        Start-Sleep -Milliseconds 250
    }
    return $e
}

function Click([string]$pattern, [double]$wait = 8) {
    $e = Find $pattern 2
    if (-not $e) { $e = Find $pattern $wait }
    $e = Settle $e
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

$script:logs = 0
function Stop-Bugs() {
    $running = @(Get-Process | Where-Object { $_.ProcessName -like 'bugs-video-editor*' -or $_.ProcessName -like 'melt*' })
    $running | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep 2
    if ($running.Count -gt 0 -and (Test-Path $LogFile)) {
        $script:logs++
        New-Item -ItemType Directory -Force "$Out\logs" | Out-Null
        Copy-Item $LogFile ("$Out\logs\{0:D2}-{1}.txt" -f $script:logs, $script:running) -ErrorAction SilentlyContinue
    }
}

# Starts BUGS! with these files in Originals, as a fresh start each time unless $keep.
function Start-Bugs([string[]]$files, [hashtable]$environment = @{}, [bool]$keep = $false, [bool]$welcomed = $true, [string[]]$arguments = @()) {
    Stop-Bugs
    if (-not $keep) { Remove-Item -Recurse -Force $Settings -ErrorAction SilentlyContinue }
    if (-not (Test-Path "$Settings\simple")) { New-Item -Path "$Settings\simple" -Force | Out-Null }
    if ($welcomed) { Set-ItemProperty -Path "$Settings\simple" -Name welcomed -Value 'true' }
    if ($files.Count -gt 0) {
        New-ItemProperty -Path "$Settings\simple" -Name originals -PropertyType MultiString -Value $files -Force | Out-Null
    }
    $info = New-Object System.Diagnostics.ProcessStartInfo $Exe
    $info.UseShellExecute = $false
    if ($arguments.Count -gt 0) { $info.Arguments = ($arguments | ForEach-Object { '"' + $_ + '"' }) -join ' ' }
    $info.EnvironmentVariables['QT_SCALE_FACTOR'] = '1.5'
    foreach ($k in $environment.Keys) { $info.EnvironmentVariables[$k] = $environment[$k] }
    [void][System.Diagnostics.Process]::Start($info)
    $script:running = $script:section
    $until = (Get-Date).AddSeconds(90)
    while ((Get-Date) -lt $until -and -not (Win)) { Start-Sleep 1 }
    Start-Sleep 8
    $h = Hwnd
    if ($h -ne [IntPtr]::Zero) { [void][BugsInput]::Front($h) }
    Start-Sleep 2
    return (Win) -ne $null
}

function Quit-Bugs() {
    $w = Win
    if ($w) { try { $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() } catch {} }
    Start-Sleep 2
    if (Exists 'Close anyway') { [void](Click 'Close anyway') }
    $until = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $until -and (Get-Process bugs-video-editor -ErrorAction SilentlyContinue)) { Start-Sleep 1 }
    Stop-Bugs
}

function Open-File([string]$name, [int]$wait = 40) {
    if (-not (Find $name 3)) {
        # After Finish, BUGS! shows Finished; the file is in Originals, under All.
        [void](Click 'Originals' 3); [void](Click 'Show All' 3)
    }
    if (-not (Click $name 15)) { return $false }
    $until = (Get-Date).AddSeconds($wait)
    while ((Get-Date) -lt $until) {
        if ((IsOn $name) -eq $true) {
            if ($name -match '\.(jpg|jpeg|png|heic|heif|webp|bmp|tif|tiff)$' -or (Exists 'Play') -or (Exists 'Pause')) { Start-Sleep 1; return $true }
        }
        Start-Sleep 1
    }
    return $false
}

# Waits for a file opened another way (the command line, a drop) to be the open one.
function Opened([string]$name, [int]$wait = 60) {
    $until = (Get-Date).AddSeconds($wait)
    while ((Get-Date) -lt $until) {
        if ((IsOn $name) -eq $true) { Start-Sleep 2; return $true }
        Start-Sleep 1
    }
    return $false
}

function Tool([string]$name) {
    $ok = Click $name
    if (-not $ok) { Check "the $name tool is there" $false }
    return $ok
}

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
    $seek = if ($at -gt 0) { @('-ss', $at) } else { @() }
    $text = & $Ffmpeg -v error @seek -i $file -frames:v 1 -vf $filter -f null - 2>$null | Out-String
    if ($text -match 'YAVG=([0-9.]+)') { return [double]$Matches[1] }
    return -1
}

# How busy part of a frame is: the average of each pixel against its neighbours. High for sharp
# detail and lines, low for a flat or blurred picture.
function Busyness([string]$file, [double]$at, [string]$crop = '1:1:0:0', [string]$kernel = '0 -1 0 -1 4 -1 0 -1 0') {
    $p = $crop.Split(':')
    $filter2 = "crop=iw*{0}:ih*{1}:iw*{2}:ih*{3},format=gray,convolution='{4}:{4}:{4}:{4}',signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f $p[0], $p[1], $p[2], $p[3], $kernel
    $seek = if ($at -gt 0) { @('-ss', $at) } else { @() }
    $text = & $Ffmpeg -v error @seek -i $file -frames:v 1 -vf $filter2 -f null - 2>$null | Out-String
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
    & $Ffmpeg -v error -y -f lavfi -i 'testsrc2=size=480x270:rate=30:duration=120' -f lavfi -i 'sine=frequency=330:sample_rate=48000:duration=120' @common "$Media\long.mp4"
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
$script:fingerprints = @{}
foreach ($f in $AllMedia) { $script:fingerprints[$f] = (Get-FileHash $f).Hash }

Section 'start' {
    Check 'BUGS! opens with the welcome screen' (Start-Bugs @() @{} $false $false)
    Check 'welcome offers to add videos or photos' (Exists 'Add videos or photos')
    Stop-Bugs
    Check 'BUGS! opens with files in Originals' (Start-Bugs $AllMedia)
    $work = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $wr = (Win).Current.BoundingRectangle
    Check 'the window fits above the taskbar' (($wr.Bottom -le $work.Bottom + 10) -and ($wr.Top -ge $work.Top - 10)) "window $wr, room $work"
    # Still so after starting again, from the size it was left at.
    Quit-Bugs; [void](Start-Bugs $AllMedia @{} $true)
    $wr = (Win).Current.BoundingRectangle
    Check 'and when it starts again' (($wr.Bottom -le $work.Bottom + 10) -and ($wr.Top -ge $work.Top - 10)) "window $wr, room $work"
    foreach ($f in @('clip.mp4', 'photo1.jpg', 'tape.mp4')) { Check "Originals lists $f" (Exists $f) }
}

Section 'library' {
    [void](Start-Bugs $AllMedia)
    [void](Click 'Show Videos'); Check 'Videos shows videos only' ((Exists 'clip.mp4') -and -not (Exists 'photo1.jpg'))
    [void](Click 'Show Photos'); Check 'Photos shows photos only' ((Exists 'photo1.jpg') -and -not (Exists 'clip.mp4'))
    [void](Click 'Show All'); Check 'All shows both' ((Exists 'photo1.jpg') -and (Exists 'clip.mp4'))
    [void](Click 'Finished'); Check 'the Finished tab opens' (Exists 'Open Finished folder')
    [void](Click 'Open Finished folder'); Start-Sleep 4
    $explorer = Windows | Where-Object { try { $_.Current.Name -like '*BUGS! Finished*' } catch { $false } } | Select-Object -First 1
    Check 'Open Finished folder shows the folder' ($explorer -ne $null)
    # Closed as a person would, so Windows' own shell is left alone.
    if ($explorer) { try { $explorer.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() } catch {} }
    Start-Sleep 2
    Front
    [void](Click 'Originals')
    Check 'back on Originals' (Exists 'Add videos or photos')
    Check 'a video opens for editing' (Open-File 'clip.mp4')
    # Taking a file off the list asks first. The X shows while the pointer is over the tile.
    $tile = Find 'noisy.mp4'
    if ($tile) { $r = $tile.Current.BoundingRectangle; [BugsInput]::Move([int]($r.X + $r.Width / 2), [int]($r.Y + 30)) }
    $x = Find 'Take noisy.mp4 off the list' 3
    Check 'the X shows on the tile under the pointer' ($x -ne $null)
    if ($x) {
        [void](ClickOn $x)
        Check 'taking it off asks first' (Exists 'Take it off')
        [void](Click 'Keep it'); Check 'Keep it keeps the file' (Exists 'noisy.mp4')
        $tile = Find 'noisy.mp4'; $r = $tile.Current.BoundingRectangle
        [BugsInput]::Move([int]($r.X + $r.Width / 2), [int]($r.Y + 30))
        [void](Click 'Take noisy.mp4 off the list'); [void](Click 'Take it off')
        Check 'Take it off removes it from Originals' (-not (Exists 'noisy.mp4'))
        Check 'the file itself is still there' (Test-Path "$Media\noisy.mp4")
    }
    # Adding with Windows' own file dialog: type the file's path and press Enter.
    [void](Click 'Add videos or photos'); Start-Sleep 3
    $dialog = Windows | Where-Object { try { $_.Current.ClassName -eq '#32770' } catch { $false } } | Select-Object -First 1
    if (-not $dialog) {
        $wc = New-Object System.Windows.Automation.PropertyCondition($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
        $w = Win; if ($w) { $dialog = $w.FindFirst($scope::Descendants, $wc) }
    }
    Check "Windows' file dialog opens" ($dialog -ne $null) $(if ($dialog) { $dialog.Current.Name })
    if ($dialog) {
        Keys '%n'; Keys "$Media\noisy.mp4"; Keys '{ENTER}'; Start-Sleep 8
        Front
        Check 'the file added in the dialog is in Originals' (Exists 'noisy.mp4')
        Check 'and it is open' (Opened 'noisy.mp4' 30)
    }
}

Section 'player' {
    [void](Start-Bugs $AllMedia); Check 'long.mp4 opens' (Open-File 'long.mp4')
    $v0 = Number 'Where the video is'
    [void](Click 'Play'); Start-Sleep 3
    $v1 = Number 'Where the video is'
    Check 'Play plays: the playhead moves' ($v1 -gt $v0 + 30) "$v0 -> $v1"
    Check 'Play becomes Pause while playing' (Exists 'Pause')
    $head = Find 'Where the video is'
    $forward = Find 'Forward 30 seconds'; $back = Find 'Back 10 seconds'
    $a = HeadNow $head; [void](ClickOn $forward); $b = HeadNow $head
    Check 'Forward 30 jumps ahead' ($b -gt $a + 800) "$a -> $b"
    Check 'and keeps playing' (Exists 'Pause')
    $a = HeadNow $head; [void](ClickOn $back); $b = HeadNow $head
    Check 'Back 10 jumps back' ($b -lt $a - 200) "$a -> $b"
    Check 'and keeps playing' (Exists 'Pause')
    [void](Click 'Pause'); Start-Sleep 1
    $a = Number 'Where the video is'; Start-Sleep 2; $b = Number 'Where the video is'
    Check 'Pause stops' ($a -eq $b) "$a, $b"
    # Each speed, measured over two seconds of playing.
    $c = Centre (Find 'Where the video is'); $s = Find 'Start of the video'; $sr = $s.Current.BoundingRectangle
    [BugsInput]::Click([int]($sr.X + 40), [int]($c[1] + 30)); Start-Sleep 1
    $head = Find 'Where the video is'
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    foreach ($speed in @('1.5', '2', '3', '1')) {
        [void](Click 'Speed * times')
        $name = (Find 'Speed * times').Current.Name
        Check "the speed button shows $speed" ($name -eq "Speed $speed times") $name
        [void](Click 'Play'); Start-Sleep 1
        # Read straight from the playhead, timed by the clock, over three seconds of playing.
        $head = Find 'Where the video is'
        $range = [System.Windows.Automation.RangeValuePattern]::Pattern
        $p1 = $head.GetCurrentPattern($range).Current.Value; $t1 = $clock.Elapsed.TotalSeconds
        Start-Sleep 3
        $p2 = $head.GetCurrentPattern($range).Current.Value; $t2 = $clock.Elapsed.TotalSeconds
        [void](Click 'Pause'); Start-Sleep 1
        $rate = (($p2 - $p1) / 30.0) / ($t2 - $t1)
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
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Trim')
    [void](TypeInto 'Starts at' '0:01'); [void](TypeInto 'Ends at' '0:04')
    Check 'typed times are taken' (((Value 'Starts at') -eq '0:01') -and ((Value 'Ends at') -eq '0:04')) ("{0} to {1}" -f (Value 'Starts at'), (Value 'Ends at'))
    $saved = Finish
    Check 'Finish saves the trimmed video' ($saved -ne $null) $saved
    if ($saved) { $p = Probe $saved; Check 'it is 3 seconds long' (Near $p.Duration 3 0.15) $p.Duration; Check 'it is H.264 with AAC sound' (($p.Video -eq 'h264') -and ($p.Audio -eq 'aac')) "$($p.Video) $($p.Audio)" }
    [void](Click 'Reset trim'); Check 'Reset trim puts it back' (((Value 'Starts at') -eq '0:00') -and ((Value 'Ends at') -eq '0:06')) ("{0} to {1}" -f (Value 'Starts at'), (Value 'Ends at'))
    [void](DragBy 'Start of the video' 120 0)
    Check 'dragging the yellow start handle trims' ((Value 'Starts at') -ne '0:00') (Value 'Starts at')
    [void](Click 'Undo'); Check 'Undo takes it back' ((Value 'Starts at') -eq '0:00') (Value 'Starts at')
    [void](Click 'Redo'); Check 'Redo does it again' ((Value 'Starts at') -ne '0:00') (Value 'Starts at')
}

Section 'cut' {
    [void](Start-Bugs $AllMedia); Check 'long.mp4 opens' (Open-File 'long.mp4')
    [void](Tool 'Cut out')
    [void](TypeInto 'From' '0:20'); [void](TypeInto 'To' '0:25')
    Check 'the red box takes the typed times' (((Value 'From') -eq '0:20') -and ((Value 'To') -eq '0:25')) ("{0} to {1}" -f (Value 'From'), (Value 'To'))
    [void](Click 'Move the start of the red box*earlier'); Check 'Back 10 moves the start of the box earlier' ((Value 'From') -eq '0:10') (Value 'From')
    [void](Click 'Move the end of the red box*later'); Check 'Forward 30 moves the end of the box later' ((Value 'To') -eq '0:55') (Value 'To')
    [void](TypeInto 'From' '0:20'); [void](TypeInto 'To' '0:25')
    $head = Find 'Where the video is'
    [void](Click 'Watch it without this part')
    $seen = @()
    for ($i = 0; $i -lt 30; $i++) { $seen += (HeadNow $head); Start-Sleep -Milliseconds 300 }
    $before = @($seen | Where-Object { $_ -lt 600 }).Count; $inside = @($seen | Where-Object { $_ -gt 610 -and $_ -lt 740 }).Count; $after = @($seen | Where-Object { $_ -ge 750 }).Count
    Check 'Watch it without this part plays up to the red box and on after it, skipping it' (($before -gt 2) -and ($inside -eq 0) -and ($after -gt 2)) ("before {0}, inside {1}, after {2}: {3}" -f $before, $inside, $after, (($seen | Select-Object -Unique) -join ' '))
    Check 'and stops by itself' (-not (Exists 'Pause'))
    [void](Click 'Remove this part'); Start-Sleep 1
    Check 'Remove this part lists it with Put back' (Exists 'Put back')
    $saved = Finish
    Check 'Finish saves without the part' ($saved -ne $null)
    if ($saved) { $p = Probe $saved; Check 'it is 115 seconds long' (Near $p.Duration 115 0.3) $p.Duration }
    [void](Click 'Put back'); Check 'Put back restores it' (-not (Exists 'Put back'))
    Check 'Select another part is offered' (Click 'Select another part')
}

Section 'crop' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Crop')
    foreach ($shape in @(@('Square', 1.0), @('9:16', 0.5625), @('4:5', 0.8))) {
        [void](Click $shape[0])
        $saved = Finish
        if ($saved) { $p = Probe $saved; Check ("{0} saves a {0} video" -f $shape[0]) (Near ($p.Width / $p.Height) $shape[1] 0.03) "$($p.Width)x$($p.Height)" }
        else { Check ("{0} saves" -f $shape[0]) $false }
    }
    [void](Click 'Original')
    [void](DragBy 'Crop box' 40 20)
    [void](Click 'Free'); Check 'Free lets the box be dragged' (Exists 'Crop box')
    [void](Click 'Original')
    [void](Click 'Rotate'); $saved = Finish
    if ($saved) { $p = Probe $saved; Check 'Rotate saves it turned' (($p.Width -eq 360) -and ($p.Height -eq 640)) "$($p.Width)x$($p.Height)" } else { Check 'Rotate saves' $false }
    [void](Click 'Rotate'); [void](Click 'Rotate'); [void](Click 'Rotate')
    [void](Click 'Flip'); $saved = Finish
    if ($saved) {
        # Flipped, the left edge of the saved video is the right edge of the original.
        $left = Brightness $saved 1 '0.1:1:0:0'; $origRight = Brightness "$Media\clip.mp4" 1 '0.1:1:0.9:0'; $origLeft = Brightness "$Media\clip.mp4" 1 '0.1:1:0:0'
        Check 'Flip saves it mirrored' ((Near $left $origRight 25) -and -not (Near $left $origLeft 50)) "left $left, original right $origRight, original left $origLeft"
    } else { Check 'Flip saves' $false }
}

Section 'hide' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Hide')
    [void](Click 'Hide a part'); Start-Sleep 1
    Check 'Hide a part adds one, with a box on the picture' (Exists 'Hide box')
    [void](TypeInto 'From' '0:01'); [void](TypeInto 'To' '0:03')
    [void](Click 'Whole picture'); [void](Click 'Black')
    $saved = Finish
    if ($saved) {
        $during = Brightness $saved 2; $after = Brightness $saved 4.5
        Check 'Black hides the picture for those seconds only' (($during -lt 25) -and ($after -gt 60)) "during $during, after $after"
        $vol = MeanVolume $saved; Check 'the sound plays on' ($vol -gt -60) "$vol dB"
    } else { Check 'Hide saves' $false }
    [void](Click 'Blur'); $saved = Finish
    if ($saved) {
        $sharp = Busyness "$Media\clip.mp4" 2; $blurred = Busyness $saved 2; $later = Busyness $saved 4.5
        Check 'Blur smudges the picture for those seconds' (($blurred -lt $sharp * 0.5) -and ($later -gt $sharp * 0.6)) "original $sharp, blurred $blurred, after $later"
    } else { Check 'Blur saves' $false }
    [void](DragBy 'Hide box' -60 -40)
    [void](Click 'Hide another part'); Check 'a second part can be added' (Exists 'Hidden part*')
    [void](Click 'Remove'); [void](Click 'Remove')
    Check 'Remove takes them away' (-not (Exists 'Hide box'))
}

Section 'picture' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Picture')
    [void](DragSlider 'Light:*' 0.9)
    $name = (Find 'Light:*').Current.Name
    Check 'the light slider moves' ($name -notlike '*as it was*') $name
    $saved = Finish
    if ($saved) { $a = Brightness "$Media\clip.mp4" 2; $b = Brightness $saved 2; Check 'Lighter saves a lighter video' ($b -gt $a + 12) "$a -> $b" } else { Check 'Lighter saves' $false }
    [void](Click 'Back to as it was'); Check 'Back to as it was resets it' ((Find 'Light:*').Current.Name -like '*as it was*')
    # An old tape: the scan, then the held picture over the tear.
    Check 'the old tape opens' (Open-File 'tape.mp4')
    [void](Tool 'Picture')
    [void](Click 'Clean up an old tape'); Start-Sleep 1
    Check 'Clean up an old tape switches on' (IsOn 'Clean up an old tape')
    $saved = Finish
    if ($saved) {
        $p = Probe $saved
        Check 'what was saved is the tape' ((Split-Path $saved -Leaf) -like 'tape*') (Split-Path $saved -Leaf)
        Check 'the cleaned-up tape saves at full length' (Near $p.Duration 6 0.15) $p.Duration
        $kernel = '0 -1 0 0 2 0 0 -1 0'
        $torn = Busyness "$Media\tape.mp4" (95.5 / 30) '1:0.85:0:0' $kernel
        $held = Busyness $saved (95.5 / 30) '1:0.85:0:0' $kernel
        Check 'the torn frames are covered' ($held -lt $torn * 0.35) "original $torn, saved $held"
    } else { Check 'the cleaned-up tape saves' $false }
}

Section 'sound' {
    [void](Start-Bugs $AllMedia); Check 'noisy.mp4 opens' (Open-File 'noisy.mp4')
    [void](Tool 'Sound')
    [void](DragSlider 'Volume:*' 0.6)
    $name = (Find 'Volume:*').Current.Name
    Check 'the volume slider moves' ($name -notlike '*as it was*') $name
    $saved = Finish
    if ($saved) { $a = MeanVolume "$Media\noisy.mp4"; $b = MeanVolume $saved; Check 'Louder saves it louder' ($b -gt $a + 3) "$a -> $b dB" } else { Check 'Louder saves' $false }
    [void](Click 'Undo')
    [void](Click 'Take out static'); Check 'Take out static switches on' (IsOn 'Take out static')
    $saved = Finish
    if ($saved) { $a = MeanVolume "$Media\noisy.mp4"; $b = MeanVolume $saved; Check 'Take out static saves it with less hiss' ($b -lt $a - 2) "$a -> $b dB" } else { Check 'Take out static saves' $false }
    [void](Click 'Clearer voices'); Check 'Clearer voices switches on' (IsOn 'Clearer voices')
    $saved = Finish
    if ($saved) { $p = Probe $saved; Check 'Clearer voices saves with sound' (($p.Audio -eq 'aac') -and (Near $p.Duration 6 0.15)) "$($p.Audio) $($p.Duration)" } else { Check 'Clearer voices saves' $false }
}

Section 'caption' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Caption')
    [void](TypeInto 'Name' 'Moshe Cohen'); [void](TypeInto 'Second line*' 'Bar Mitzvah')
    foreach ($style in @('Bar', 'Center', 'Bold')) {
        [void](Click $style)
        $saved = Finish
        if ($saved) {
            $region = '0.7:0.25:0.15:0.7'
            $a = Brightness "$Media\clip.mp4" 1 $region; $b = Brightness $saved 1 $region
            $c = Busyness "$Media\clip.mp4" 1 $region; $d = Busyness $saved 1 $region
            Check "the $style caption is drawn on the saved video" ((-not (Near $a $b 4)) -or (-not (Near $c $d 0.5))) "brightness $a -> $b, detail $c -> $d"
        } else { Check "the $style caption saves" $false }
    }
}

Section 'text' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Text')
    [void](Click 'Add text'); Start-Sleep 1
    [void](TypeInto 'Words' 'Shalom' $false)
    $h = Hwnd; [void][BugsInput]::Front($h)
    Check 'the words show on the picture' (Exists 'Words on the picture: Shalom')
    [void](Click 'Size Large')
    $colour = Find 'Colour *'; if ($colour) { $c = Centre $colour; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    [void](DragBy 'Words on the picture: Shalom' 0 -120)
    $region = RegionOf 'Words on the picture: Shalom'
    $wr = (Find 'Words on the picture: Shalom').Current.BoundingRectangle; $pr = (Find 'The picture').Current.BoundingRectangle
    Note "  words at $wr, picture at $pr, region $region"
    $saved = Finish
    if ($saved) {
        $a = Brightness "$Media\clip.mp4" 1 $region; $b = Brightness $saved 1 $region
        $c = Busyness "$Media\clip.mp4" 1 $region; $d = Busyness $saved 1 $region
        Check 'the words are on the saved video, where they were put' ((-not (Near $a $b 6)) -or (-not (Near $c $d 1))) "at $region brightness $a -> $b, detail $c -> $d"
    } else { Check 'Text saves' $false }
    [void](Click 'Words on the picture: Shalom')
    [void](Click 'Remove this text'); Check 'Remove this text takes it off' (-not (Exists 'Words on the picture:*'))
}

Section 'savepicture' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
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
    [void](Start-Bugs $AllMedia); Check 'long.mp4 opens' (Open-File 'long.mp4')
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
    [void](Start-Bugs $AllMedia); Check 'photo1.jpg opens' (Open-File 'photo1.jpg')
    [void](Tool 'Crop'); [void](Click 'Rotate')
    $saved = Finish 60
    if ($saved) { $s = ImageSize $saved; Check 'a turned photo saves turned' (($s[0] -eq 1200) -and ($s[1] -eq 1600)) "$($s[0])x$($s[1])" } else { Check 'the photo saves' $false }
    [void](Tool 'Lighter'); [void](DragSlider 'Light:*' 0.8)
    $saved = Finish 60
    if ($saved) { $a = Brightness "$Media\photo1.jpg" 0; $b = Brightness $saved 0; Check 'a lighter photo saves lighter' ($b -gt $a + 12) "$a -> $b" } else { Check 'a lighter photo saves' $false }
}

Section 'collage' {
    [void](Start-Bugs $AllMedia)
    [void](Click 'Make a collage'); Start-Sleep 2
    [void](Click 'Show Photos')
    foreach ($f in @('photo1.jpg', 'photo2.png', 'photo3.jpg')) { [void](Click $f) }
    Check 'three photos picked' ((Find 'Make collage').Current.IsEnabled)
    [void](Click 'Make collage'); Start-Sleep 6
    Check 'Make collage opens the collage' ((Find 'Collage photo 3' 10) -ne $null)
    foreach ($layout in @('Mosaic', 'Grid', 'Columns')) { [void](Click "Layout $layout"); Check "the $layout layout can be picked" (Exists "Layout $layout") }
    [void](Click "4 $Times 6"); Start-Sleep 2
    [void](Click 'Heart'); Start-Sleep 2
    [void](DragSlider 'Space between photos' 0.7); [void](DragSlider 'Rounded corners' 0.6)
    $bg = Find 'Background *'; if ($bg) { $c = Centre $bg; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    [void](Click 'Choose one'); Start-Sleep 1
    $sticker = BackdropSticker
    if ($sticker) { [void](ClickOn $sticker); Start-Sleep 2 }
    Check 'a sticker can go behind the photos' (Exists 'Take it away')
    [void](Click 'Add text'); Start-Sleep 1
    $phrase = FindAll 'Add *' | Where-Object { $_.Current.Name -notin @('Add text', 'Add videos or photos') -and $_.Current.Name -notlike 'Add sticker:*' } | Select-Object -First 1
    if ($phrase) { $c = Centre $phrase; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 1 }
    [void](Click 'Front'); [void](Click 'Back')
    Check 'text added to the collage can be brought forward and back' (Exists 'Remove')
    [void](Click 'Shuffle the photos'); Start-Sleep 2
    $saved = Finish 120
    if ($saved) {
        $s = ImageSize $saved
        Check 'the 4 x 6 collage saves at print size' ((Near ($s[0] / $s[1]) (4 / 6) 0.01) -and ($s[0] -ge 1100)) "$($s[0])x$($s[1]) at $($s[2]) dpi"
        Check 'it is marked to print at 4 x 6 inches' (Near ($s[0] / [Math]::Max(1, $s[2])) 4 0.1) "$($s[2]) dpi"
    } else { Check 'the collage saves' $false }
    [void](TypeInto 'Wide' '5'); [void](TypeInto 'High' '5')
    $saved = Finish 120
    if ($saved) { $s = ImageSize $saved; Check 'a typed size saves at that size' (Near ($s[0] / $s[1]) 1 0.01) "$($s[0])x$($s[1])" } else { Check 'the typed size saves' $false }
    # Leaving with a change not saved asks first; Stay stays.
    [void](Click 'Shuffle the photos'); Start-Sleep 2
    PanelEnd; [void](Click 'Back to my photos'); Check 'leaving with a change not saved asks first' (Exists 'Stay')
    [void](Click 'Stay'); Check 'Stay keeps the collage' (Exists 'Collage photo 1')
}

Section 'header' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Click 'Switch to dark mode'); Check 'dark mode switches on' (Exists 'Switch to light mode')
    [void](Click 'Switch to light mode'); Check 'and off' (Exists 'Switch to dark mode')
    [void](Click 'About BUGS!'); $about = Dialog 'About BUGS! Video Editor'
    Check 'About opens' ($about -ne $null)
    $made = FindIn $about '*Made for Levi by Yosef*'
    $close = FindIn $about 'Close'
    if ($close) { [void](ClickOn $close) } else { Keys '{ESC}' }
    Check 'About closes' (-not (Exists 'About BUGS! Video Editor'))
    # Close clears the screen and keeps the changes for when the file is opened again.
    [void](Tool 'Crop'); [void](Click 'Rotate')
    [void](Click 'Close')
    Check 'Close clears the screen' ((-not (Exists 'Rotate')) -and -not (Exists 'Play'))
    Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    $saved = Finish
    if ($saved) { $p = Probe $saved; Check 'the change is still there when it opens again' (($p.Width -eq 360) -and ($p.Height -eq 640)) "$($p.Width)x$($p.Height)" } else { Check 'it saves after opening again' $false }
    # Closing BUGS! itself with a change not finished asks first.
    [void](Tool 'Crop'); [void](Click 'Flip')
    $w = Win
    try { $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() } catch {}
    Start-Sleep 2
    Check 'closing BUGS! with a change not finished asks first' ((Dialog 'Close without finishing?' 4) -ne $null -or (Exists 'Close anyway'))
    [void](Click 'Keep editing'); Check 'Keep editing stays open' ((Win) -ne $null -and (Exists 'Flip'))
    [void](Click 'Combine clips'); Start-Sleep 10
    Check 'Combine clips opens Advanced' ((Find 'Back to Simple' 10) -ne $null)
    [void](Click 'Back to Simple'); Start-Sleep 5
    Check 'Back to Simple returns' ((Find 'Combine clips' 10) -ne $null -and (Exists 'Trim'))
    $w = Win
    try { $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() } catch {}
    Start-Sleep 2
    [void](Click 'Close anyway'); Start-Sleep 4
    Check 'Close anyway closes BUGS!' (-not (Get-Process bugs-video-editor -ErrorAction SilentlyContinue))
}

Section 'usb' {
    # A USB stick: a small virtual disk, which Windows treats as a drive of its own, at X:.
    $vhd = 'C:\usbstick.vhdx'
    function Run-Diskpart([string]$commands) {
        $commands | Out-File -Encoding ascii "$env:TEMP\diskpart.txt"
        & "$env:SystemRoot\System32\diskpart.exe" /s "$env:TEMP\diskpart.txt" | Out-String
    }
    Remove-Item $vhd -Force -ErrorAction SilentlyContinue
    $made = Run-Diskpart "create vdisk file=`"$vhd`" maximum=300 type=expandable`r`nselect vdisk file=`"$vhd`"`r`nattach vdisk`r`ncreate partition primary`r`nformat fs=ntfs quick label=STICK`r`nassign letter=X"
    Start-Sleep 4
    Check 'a USB-like drive X: is ready' (Test-Path 'X:\') $(if (-not (Test-Path 'X:\')) { $made })
    if (Test-Path 'X:\') {
        Copy-Item "$Media\clip.mp4" 'X:\wedding.mp4' -Force
        [void](Start-Bugs @() @{} $false $true @('X:\wedding.mp4'))
        Check 'a file on drive X: opens' (Opened 'wedding.mp4')
        [void](Click 'Close')
        # Pulled out: the tile says so.
        [void](Run-Diskpart "select vdisk file=`"$vhd`"`r`ndetach vdisk")
        Start-Sleep 14
        Check 'with the stick taken out, the tile shows Missing' (Exists 'wedding.mp4, missing') (NameOf 'wedding.mp4*')
        [void](Click 'wedding.mp4, missing'); Start-Sleep 1
        Check 'tapping it says it cannot be found' ((Toast) -like "*can't find*") (Toast)
        # Put back, at another letter, as in another USB port.
        [void](Run-Diskpart "select vdisk file=`"$vhd`"`r`nattach vdisk")
        Start-Sleep 4
        [void](Run-Diskpart "select volume X`r`nremove letter=X`r`nassign letter=Y")
        Start-Sleep 4
        Check 'the stick is back as Y:' ((Test-Path 'Y:\wedding.mp4') -and -not (Test-Path 'X:\'))
        Start-Sleep 14
        Check 'the file is found again on Y:, not Missing' (Exists 'wedding.mp4') (NameOf 'wedding.mp4*')
        Check 'and it opens from there' (Open-File 'wedding.mp4')
        Quit-Bugs
        [void](Start-Bugs @() @{} $true)
        Check 'after starting again it is still found' (Exists 'wedding.mp4') (NameOf 'wedding.mp4*')
        Stop-Bugs
        [void](Run-Diskpart "select vdisk file=`"$vhd`"`r`ndetach vdisk")
    }
}

Section 'touch' {
    # Levi's laptop has a touch screen. Each finger action is tried on its own; the mouse moves
    # between them, so one that fails does not spoil the next.
    [void](Start-Bugs $AllMedia); Check 'long.mp4 opens' (Open-File 'long.mp4')
    [void](Tap 'Sound'); Check 'a finger tap picks a tool' (Exists 'Clearer voices')
    [void](Click 'Trim')
    [void](Tap 'Starts at')
    $box = Find 'Starts at'
    Check 'a finger tap gives a time box the keyboard' ($box -and $box.Current.HasKeyboardFocus)
    Keys '^a'; Keys '0:05'; Keys '{ENTER}'
    Check 'and the time typed with the keyboard is taken' ((Value 'Starts at') -eq '0:05') (Value 'Starts at')
    [void](Click 'Reset trim')
    $d0 = Number 'Where the video is'; [void](DragBy 'Where the video is' 250 0 $true); $d1 = Number 'Where the video is'
    Check 'a finger drags the playhead' (($d0 -ne $null) -and [Math]::Abs($d1 - $d0) -gt 30) "$d0 -> $d1"
    $e0 = Value 'Ends at'; [void](DragBy 'End of the video' -150 0 $true); $e1 = Value 'Ends at'
    Check 'a finger drags the yellow handles' (($e0 -ne $null) -and $e1 -ne $e0) "$e0 -> $e1"
    [void](Click 'Reset trim')
    [void](Click 'Picture')
    [void](DragSlider 'Light:*' 0.85 $true)
    $light = NameOf 'Light:*'
    Check 'a finger drags a slider' (($light -ne '') -and $light -notlike '*as it was*') $light
    [void](Click 'Back to as it was')
    [void](Tap 'Play'); Start-Sleep 2; Check 'a finger tap plays' (Exists 'Pause'); [void](Click 'Pause')
    [void](Click 'Crop'); [void](Click 'Square'); Start-Sleep 1
    $crop = Find 'Crop box'
    $x0 = if ($crop) { $crop.Current.BoundingRectangle.X } else { $null }
    [void](DragBy 'Crop box' 60 0 $true)
    $crop = Find 'Crop box'
    $x1 = if ($crop) { $crop.Current.BoundingRectangle.X } else { $null }
    Check 'a finger drags the crop box' (($x0 -ne $null) -and $x1 -ne $x0) "$x0 -> $x1"
    [void](Click 'Original')
    [void](Click 'Text'); [void](Click 'Add text'); Keys 'Mazel'
    [void](Click 'Text')
    [void](Tap 'Words'); Keys ' Tov'
    Check 'a finger tap in the words box lets more be typed' (Exists 'Words on the picture: Mazel Tov') (NameOf 'Words on the picture:*')
    [void](Tap 'clip.mp4'); Start-Sleep 3
    Check 'a finger tap on a tile opens it' ((IsOn 'clip.mp4') -eq $true)
    [void](Tap 'noisy.mp4'); Start-Sleep 3
    Check 'after a finger tap the X shows on that tile' (Exists 'Take noisy.mp4 off the list')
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
    Check 'long.mp4 opens' (Open-File 'long.mp4'); [void](Click 'Play'); Start-Sleep 2
    Check 'BUGS! still plays and responds with bugs on screen' (Exists 'Pause'); [void](Click 'Pause')
    [void][BugsInput]::SysCommand((Hwnd), 0x0B10); Start-Sleep 3
    $ask = Dialog 'Turn off the bugs'
    Check 'the menu item asks for the code' ($ask -ne $null)
    if ($ask) {
        Keys '1234'; Keys '{ENTER}'; Start-Sleep 2
        $answer = Dialog 'Bugs'
        $text = ''
        if ($answer) { foreach ($e in $answer.FindAll($scope::Descendants, $trueCondition)) { $text += $e.Current.Name + ' ' } }
        Check 'a wrong code is refused' ($text -like "*That isn*t the code*") $text
        Keys '{ENTER}'
    }
}


Section 'drags' {
    [void](Start-Bugs $AllMedia); Check 'long.mp4 opens' (Open-File 'long.mp4')
    # The red box: its middle moves it, its edges move one end.
    [void](Tool 'Cut out'); [void](TypeInto 'From' '0:20'); [void](TypeInto 'To' '0:30')
    $f0 = Value 'From'; [void](DragBy 'Red box' 80 0); $f1 = Value 'From'; $t1 = Value 'To'
    Check 'dragging the red box moves it' (($f1 -ne $f0) -and ($t1 -ne '0:30')) "from $f0 to $f1, to $t1"
    $a = Value 'From'; [void](DragBy 'Start of the red box' -60 0)
    Check 'dragging its start edge moves the start' ((Value 'From') -ne $a) ("{0} -> {1}" -f $a, (Value 'From'))
    $b = Value 'To'; [void](DragBy 'End of the red box' 60 0)
    Check 'dragging its end edge moves the end' ((Value 'To') -ne $b) ("{0} -> {1}" -f $b, (Value 'To'))
    # The purple part on the strip.
    [void](Tool 'Hide'); [void](Click 'Hide a part'); [void](TypeInto 'From' '0:10'); [void](TypeInto 'To' '0:20')
    $h0 = Value 'From'; [void](DragBy 'Hidden part 1 on the strip' 80 0)
    Check 'dragging the purple part moves it' ((Value 'From') -ne $h0) ("{0} -> {1}" -f $h0, (Value 'From'))
    $a = Value 'From'; [void](DragBy 'Start of hidden part 1' -50 0)
    Check 'dragging its start edge moves the start' ((Value 'From') -ne $a) ("{0} -> {1}" -f $a, (Value 'From'))
    $b = Value 'To'; [void](DragBy 'End of hidden part 1' 50 0)
    Check 'dragging its end edge moves the end' ((Value 'To') -ne $b) ("{0} -> {1}" -f $b, (Value 'To'))
    # The hide box on the picture: a corner resizes it, the middle moves it.
    $r0 = (Find 'Hide box').Current.BoundingRectangle
    $corner = Find 'Hide corner bottom right'
    if ($corner) { $cc = Centre $corner; [BugsInput]::Drag($cc[0] - 6, $cc[1] - 6, $cc[0] - 126, $cc[1] - 86, 25); Start-Sleep 1 }
    $r1 = (Find 'Hide box').Current.BoundingRectangle
    Check 'a corner resizes the hide box' ($r1.Width -lt $r0.Width - 40) "$($r0.Width) -> $($r1.Width)"
    [void](DragBy 'Hide box' 60 40)
    $r2 = (Find 'Hide box').Current.BoundingRectangle
    Check 'the middle moves the hide box' ($r2.X -gt $r1.X + 20) "$($r1.X) -> $($r2.X)"
    [void](Click 'Remove')
    # The crop box: a corner makes it smaller, and the saved video is that size.
    [void](Tool 'Crop'); [void](Click 'Free')
    $c0 = (Find 'Crop box').Current.BoundingRectangle
    $corner = Find 'Crop corner top left'
    if ($corner) { $cc = Centre $corner; [BugsInput]::Drag($cc[0] + 10, $cc[1] + 10, $cc[0] + 160, $cc[1] + 100, 25); Start-Sleep 1 }
    $c1 = (Find 'Crop box').Current.BoundingRectangle
    Check 'a corner resizes the crop box' ($c1.Width -lt $c0.Width - 60) "$($c0.Width) -> $($c1.Width)"
    [void](DragBy 'Crop box' -40 -30)
    $c2 = (Find 'Crop box').Current.BoundingRectangle
    Check 'the middle moves the crop box' ($c2.X -lt $c1.X - 10) "$($c1.X) -> $($c2.X)"
    [void](Tool 'Cut out'); [void](Click 'Remove this part')
    $saved = Finish
    if ($saved) { $p = Probe $saved; Check 'the saved video is cropped to the box' (($p.Width -lt 470) -and ($p.Height -lt 265)) "$($p.Width)x$($p.Height)" } else { Check 'the cropped video saves' $false }
}

Section 'options' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    # Space in a time box is typed, it does not play.
    [void](Tool 'Trim'); [void](Click 'Starts at'); Keys ' '; Start-Sleep 1
    Check 'Space in a time box does not play' (-not (Exists 'Pause'))
    Keys '{ESC}'; Keys '^a0:00{ENTER}'
    [void](Tool 'Crop')
    foreach ($shape in @(@('16:9', 1.7778), @('Original', 1.7778))) {
        [void](Click $shape[0]); $saved = Finish
        if ($saved) { $p = Probe $saved; Check ("{0} saves at {0}" -f $shape[0]) (Near ($p.Width / $p.Height) $shape[1] 0.03) "$($p.Width)x$($p.Height)" } else { Check ("{0} saves" -f $shape[0]) $false }
    }
    # Every font, two text boxes, and a second line.
    [void](Tool 'Text'); [void](Click 'Add text'); Keys 'Shalom'
    $looks = @{}
    foreach ($font in @('Clean', 'Rounded', 'Classic', 'Headline', 'Handwritten', 'Fancy')) {
        Check "the $font font can be picked" (Click $font)
    }
    $region = RegionOf 'Words on the picture: Shalom' 0.02
    [void](Click 'Clean'); $saved = Finish; if ($saved) { $looks['Clean'] = Busyness $saved 1 $region }
    [void](Click 'Words on the picture: Shalom')
    [void](Click 'Fancy'); $saved = Finish; if ($saved) { $looks['Fancy'] = Busyness $saved 1 $region }
    Check 'a different font looks different on the saved video' (($looks.Count -eq 2) -and -not (Near $looks['Clean'] $looks['Fancy'] 0.05)) ("Clean {0}, Fancy {1}" -f $looks['Clean'], $looks['Fancy'])
    [void](Click 'Add text'); Keys 'Mazel'; Keys '{ENTER}'; Keys 'Tov'
    $labels = FindAll 'Words on the picture:*'
    Check 'a second text box can be added' ($labels.Count -eq 2) (($labels | ForEach-Object { $_.Current.Name }) -join ' | ')
    Check 'Enter starts a second line' (($labels | Where-Object { $_.Current.Name -match "Mazel\s+Tov" -and $_.Current.Name -match "`n|`r" }).Count -eq 1)
    [void](Click 'Remove this text'); [void](Click 'Words on the picture:*'); [void](Click 'Remove this text')
    # A caption, then taken away again.
    [void](Tool 'Caption'); [void](TypeInto 'Name' 'Moshe Cohen')
    $with = Finish
    [void](Click 'Name'); Keys '^a'; Keys '{DEL}'; Keys '{ENTER}'
    $without = Finish
    if ($with -and $without) {
        $a = Brightness "$Media\clip.mp4" 1 '1:0.25:0:0.75'; $b = Brightness $with 1 '1:0.25:0:0.75'; $c = Brightness $without 1 '1:0.25:0:0.75'
        Check 'clearing the name takes the caption away' ((-not (Near $a $b 4)) -and (Near $a $c 4)) "original $a, with $b, without $c"
    } else { Check 'the caption saves with and without' $false }
}

Section 'collage2' {
    [void](Start-Bugs $AllMedia)
    [void](Click 'Make a collage'); [void](Click 'Show Photos')
    [void](Click 'photo1.jpg'); [void](Click 'photo2.png')
    [void](Click 'Make collage'); Start-Sleep 6
    Check 'a two-photo collage opens' (Exists 'Collage photo 2')
    # Every size: the saved picture has that shape, and a print size prints at that size.
    $sizes = @(@('Square', 1, 0), @('Story', (9 / 16), 0), @('Wide', (16 / 9), 0), @('4:5', 0.8, 0),
               @("6 $Times 4", 1.5, 6), @("5 $Times 7", (5 / 7), 5), @("8 $Times 10", 0.8, 8))
    foreach ($size in $sizes) {
        [void](Click $size[0]); Start-Sleep 2
        $saved = Finish 120
        if ($saved) {
            $i = ImageSize $saved
            $ok = Near ($i[0] / $i[1]) $size[1] 0.02
            if ($size[2] -gt 0) { $ok = $ok -and (Near ($i[0] / [Math]::Max(1, $i[2])) $size[2] 0.15) }
            Check ("the {0} collage saves at that size" -f ($size[0] -replace [string]$Times, 'x')) $ok "$($i[0])x$($i[1]) at $($i[2]) dpi"
        } else { Check ("the {0} collage saves" -f ($size[0] -replace [string]$Times, 'x')) $false }
    }
    # Each shape cuts the corners off.
    [void](Click 'Square')
    foreach ($shape in @('Circle', 'Star', 'Heart')) {
        [void](Click $shape); Start-Sleep 2
        $saved = Finish 120
        if ($saved) {
            $corner = Brightness $saved 0 '0.05:0.05:0:0'; $middle = Brightness $saved 0 '0.1:0.1:0.45:0.45'
            Check "the $shape shape cuts the corners off" (-not (Near $corner $middle 3)) "corner $corner, middle $middle"
        } else { Check "the $shape collage saves" $false }
    }
    [void](Click 'None')
    # A photo: tap it, zoom it with the slider and the wheel, move it, make it big, take it out.
    [void](Click 'Collage photo 1'); Start-Sleep 1
    Check 'tapping a photo selects it' (Exists 'Take this photo out')
    [void](DragSlider 'Zoom' 0.8); Check 'the zoom slider zooms' ((Number 'Zoom') -gt 1.05) (Number 'Zoom')
    $z = Number 'Zoom'; $c = Centre (Find 'Collage photo 1'); [BugsInput]::Scroll($c[0], $c[1], 3); Start-Sleep 1
    Check 'the mouse wheel zooms too' ((Number 'Zoom') -ne $z) ("{0} -> {1}" -f $z, (Number 'Zoom'))
    [BugsInput]::Drag($c[0], $c[1], $c[0] + 60, $c[1] + 30, 20); Start-Sleep 1
    Check 'the photo can be moved in its frame' (Exists 'Take this photo out')
    [void](Click 'Make it the big photo'); Check 'Make it the big photo' (Exists 'This is the big photo')
    [void](Click 'Done'); Check 'Done lets go of the photo' (-not (Exists 'Take this photo out'))
    [void](Click 'Collage photo 2'); [void](Click 'Take this photo out'); Start-Sleep 2
    Check 'Take this photo out leaves one photo' (-not (Exists 'Collage photo 2'))
    [void](Click 'Originals'); [void](Click 'Show Photos')
    [void](Click 'photo3.jpg'); Start-Sleep 3
    Check 'tapping a photo in the list adds it to the collage' (Exists 'Collage photo 2')
    # A sticker on top: move it, resize it, turn it, bring it forward and back, remove it.
    [void](Click 'Add sticker: *'); Start-Sleep 2
    $item = Find 'On the collage: sticker*'
    Check 'a sticker goes on the collage' ($item -ne $null)
    if ($item) {
        $r0 = $item.Current.BoundingRectangle
        [void](DragBy 'On the collage: sticker*' 70 40); $r1 = (Find 'On the collage: sticker*').Current.BoundingRectangle
        Check 'the sticker can be dragged' ($r1.X -ne $r0.X) "$($r0.X) -> $($r1.X)"
        [void](DragBy 'Resize' 50 50); $r2 = (Find 'On the collage: sticker*').Current.BoundingRectangle
        Check 'the corner dot resizes it' ($r2.Width -gt $r1.Width + 10) "$($r1.Width) -> $($r2.Width)"
        [void](DragBy 'Turn' 60 0); Check 'the knob turns it' (Exists 'On the collage: sticker*')
        [void](Click 'Front'); [void](Click 'Back')
        [void](Click 'Remove'); Check 'Remove takes the sticker off' (-not (Exists 'On the collage: sticker*'))
    }
    # Words on the collage, in another font and colour.
    [void](Click 'Add text'); Start-Sleep 1
    $phrase = FindAll 'Add *' | Where-Object { $_.Current.Name -notin @('Add text', 'Add videos or photos') -and $_.Current.Name -notlike 'Add sticker:*' } | Select-Object -First 1
    if ($phrase) { [void](ClickOn $phrase) }
    $words = Find 'On the collage: *' 3
    Check 'a ready phrase goes on the collage' ($words -ne $null -and $words.Current.Name -notlike '*sticker*') $(if ($words) { $words.Current.Name })
    [void](Click 'Fancy'); $colour = FindAll 'Colour *' | Select-Object -Last 1; if ($colour) { [void](ClickOn $colour) }
    $saved = Finish 120
    Check 'the collage with all of that saves' ($saved -ne $null) $saved
    # Leaving with a change not saved asks, and Leave it leaves.
    [void](Click 'Shuffle the photos'); Start-Sleep 2
    PanelEnd; [void](Click 'Back to my photos'); Check 'leaving asks first' (Exists 'Leave it')
    [void](Click 'Leave it'); Start-Sleep 2
    Check 'Leave it leaves the collage' (-not (Exists 'Collage photo 1'))
}

Section 'undo' {
    [void](Start-Bugs $AllMedia); Check 'long.mp4 opens' (Open-File 'long.mp4')
    [void](Tool 'Crop'); $w0 = (Find 'Crop box').Current.BoundingRectangle.Width
    [void](Click 'Square'); $w1 = (Find 'Crop box').Current.BoundingRectangle.Width
    [void](Click 'Undo'); $w2 = (Find 'Crop box').Current.BoundingRectangle.Width
    [void](Click 'Redo'); $w3 = (Find 'Crop box').Current.BoundingRectangle.Width
    Check 'Crop: undo and redo' (($w1 -lt $w0 - 20) -and (Near $w2 $w0 2) -and (Near $w3 $w1 2)) "$w0, $w1, $w2, $w3"
    [void](Click 'Original')
    [void](Tool 'Hide'); [void](Click 'Hide a part'); $a = Exists 'Hidden part 1 on the strip'
    [void](Click 'Undo'); $b = Exists 'Hidden part 1 on the strip'; [void](Click 'Redo'); $c = Exists 'Hidden part 1 on the strip'
    Check 'Hide: undo and redo' ($a -and -not $b -and $c)
    [void](Click 'Hidden part 1 on the strip'); [void](Click 'Remove')
    [void](Tool 'Picture'); [void](DragSlider 'Light:*' 0.85); $a = NameOf 'Light:*'
    [void](Click 'Undo'); $b = NameOf 'Light:*'; [void](Click 'Redo'); $c = NameOf 'Light:*'
    Check 'Lighter: undo and redo' (($a -notlike '*as it was*') -and ($b -like '*as it was*') -and ($c -eq $a)) "$a | $b | $c"
    [void](Click 'Clean up an old tape'); $a = IsOn 'Clean up an old tape'
    [void](Click 'Undo'); $b = IsOn 'Clean up an old tape'; [void](Click 'Redo'); $c = IsOn 'Clean up an old tape'
    Check 'Clean up an old tape: undo and redo' ($a -and -not $b -and $c)
    [void](Tool 'Sound'); [void](Click 'Clearer voices'); $a = IsOn 'Clearer voices'
    [void](Click 'Undo'); $b = IsOn 'Clearer voices'; [void](Click 'Redo'); $c = IsOn 'Clearer voices'
    Check 'Sound: undo and redo' ($a -and -not $b -and $c)
    [void](Tool 'Caption'); [void](TypeInto 'Name' 'Levi'); $a = Value 'Name'
    [void](Click 'Undo'); $b = Value 'Name'; [void](Click 'Redo'); $c = Value 'Name'
    Check 'Caption: undo and redo' (($a -eq 'Levi') -and ($b -eq '') -and ($c -eq 'Levi')) "$a | $b | $c"
    [void](Tool 'Text'); [void](Click 'Add text'); Keys 'Hi'; $h = Hwnd; Front
    [void](Tool 'Trim'); [void](Tool 'Text')
    $a = Exists 'Words on the picture: Hi'; [void](Click 'Undo'); $b = Exists 'Words on the picture: Hi'; [void](Click 'Redo'); $c = Exists 'Words on the picture: Hi'
    Check 'Text: undo and redo' ($a -and -not $b -and $c)
    [void](Tool 'Cut out'); [void](TypeInto 'From' '0:10'); [void](TypeInto 'To' '0:12'); [void](Click 'Remove this part')
    $a = Exists 'Put back'; [void](Click 'Undo'); $b = Exists 'Put back'; [void](Click 'Redo'); $c = Exists 'Put back'
    Check 'Cut out: undo and redo' ($a -and -not $b -and $c)
}

Section 'files' {
    [void](Start-Bugs $AllMedia); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Picture'); [void](DragSlider 'Light:*' 0.85); $clipLight = NameOf 'Light:*'
    Check 'long.mp4 opens' (Open-File 'long.mp4'); [void](Tool 'Picture')
    Check 'another file opens without the first one changes' ((NameOf 'Light:*') -like '*as it was*') (NameOf 'Light:*')
    Check 'clip.mp4 opens' (Open-File 'clip.mp4'); [void](Tool 'Picture')
    Check 'going back to the first file keeps its changes' ((NameOf 'Light:*') -eq $clipLight) "$clipLight -> $(NameOf 'Light:*')"
    $saved = Finish
    [void](Click 'Finished')
    $name = if ($saved) { Split-Path $saved -Leaf } else { '' }
    Check 'the saved video is in Finished' ($name -ne '' -and (Exists $name)) $name
    if ($name) { [void](Click $name); Check 'tapping it in Finished opens it' (Opened $name 30) }
    # Closing BUGS! and starting it again keeps both lists.
    $w = Win; try { $w.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close() } catch {}
    Start-Sleep 2; if (Exists 'Close anyway') { [void](Click 'Close anyway') }; Start-Sleep 3
    [void](Start-Bugs @() @{} $true)
    Check 'Originals are still listed after starting again' ((Exists 'clip.mp4') -and (Exists 'photo1.jpg'))
    [void](Click 'Finished')
    Check 'Finished still lists the saved video' ($name -ne '' -and (Exists $name))
}

Section 'dragdrop' {
    New-Item -ItemType Directory -Force "$Media\drop" | Out-Null
    Copy-Item "$Media\clip.mp4" "$Media\drop\dropped.mp4" -Force
    [void](Start-Bugs @())
    $bugs = Win
    try { $bugs.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).SetWindowVisualState('Normal') } catch {}
    try { $t = $bugs.GetCurrentPattern([System.Windows.Automation.TransformPattern]::Pattern); $t.Move(600, 40); $t.Resize(1300, 980) } catch {}
    Start-Sleep 2
    $source = Join-Path $PSScriptRoot 'dragsource.ps1'
    $report = "$Out\dragsource.txt"
    $drag = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $source, "$Media\drop\dropped.mp4", $report) -PassThru
    Start-Sleep 5
    $form = Windows | Where-Object { try { $_.Current.Name -eq 'Drag this file' } catch { $false } } | Select-Object -First 1
    Check 'a window to drag the file from is open' ($form -ne $null)
    # First onto a plain Windows window that takes files, to know whether this computer lets a
    # drag through at all.
    $plain = "$Out\droptarget.txt"
    $target = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'droptarget.ps1'), $plain) -PassThru
    Start-Sleep 5
    $pw = Windows | Where-Object { try { $_.Current.Name -eq 'Drop a file here' } catch { $false } } | Select-Object -First 1
    if ($form -and $pw) {
        $f = $form.Current.BoundingRectangle; $p = $pw.Current.BoundingRectangle
        [BugsInput]::DragSlowly([int]($f.X + $f.Width / 2), [int]($f.Y + $f.Height / 2), [int]($p.X + $p.Width / 2), [int]($p.Y + $p.Height / 2)); Start-Sleep 3
        $got = (Get-Content $plain -ErrorAction SilentlyContinue) -join ', '
        Note "  a plain Windows window got: $got; the drag says: $((Get-Content $report -ErrorAction SilentlyContinue) -join ', ')"
        $script:dragsWork = $got -like '*dropped.mp4*'
        if (-not $script:dragsWork) { Skip 'dragging a file onto BUGS!' "this computer does not let a drag through even to a plain Windows window ($got)" }
        Remove-Item $report -ErrorAction SilentlyContinue
    }
    if (-not $target.HasExited) { Stop-Process -Id $target.Id -Force }
    Start-Sleep 1
    if ($form -and $script:dragsWork) {
        $f = $form.Current.BoundingRectangle
        # Onto the library, under its buttons, where a person drops files.
        $add = Find 'Add videos or photos' 3
        $t = if ($add) { $a = $add.Current.BoundingRectangle; @([int]($a.X + $a.Width / 2), [int]($a.Y + $a.Height + 260)) } else { @(800, 700) }
        [BugsInput]::DragSlowly([int]($f.X + $f.Width / 2), [int]($f.Y + $f.Height / 2), $t[0], $t[1]); Start-Sleep 6
        Front
        $how = (Get-Content $report -ErrorAction SilentlyContinue) -join ', '
        Check 'a file dragged onto BUGS! is added' (Exists 'dropped.mp4') "drag: $how, dropped at $($t[0]),$($t[1])"
        Check 'and opens' (Opened 'dropped.mp4' 20)
    }
    if (-not $drag.HasExited) { Stop-Process -Id $drag.Id -Force }
}

Section 'heic' {
    # An iPhone photo: stored as a grid of tiles, as iPhones do. Nokia's public HEIF sample C007.
    $heic = "$Media\iphone.heic"
    try { Invoke-WebRequest -UseBasicParsing -Uri 'https://raw.githubusercontent.com/nokiatech/heif_conformance/master/conformance_files/C007.heic' -OutFile $heic } catch {}
    Check 'the iPhone photo sample downloaded' (Test-Path $heic)
    if (Test-Path $heic) {
        $script:fingerprints[$heic] = (Get-FileHash $heic).Hash
        [void](Start-Bugs @() @{} $false $true @($heic))
        Check 'an iPhone photo opens' (Opened 'iphone.heic' 90)
        [void](Tool 'Crop'); [void](Click 'Rotate')
        $saved = Finish 120
        if ($saved) { $i = ImageSize $saved; Check 'it saves as a full-size picture' (($i[0] -eq 1440) -and ($i[1] -eq 2560)) "$($i[0])x$($i[1]) $(Split-Path $saved -Leaf)" } else { Check 'the iPhone photo saves' $false }
    }
}

Section 'missing' {
    Copy-Item "$Media\clip.mp4" "$Media\gone.mp4" -Force
    [void](Start-Bugs @() @{} $false $true @("$Media\long.mp4", "$Media\gone.mp4"))
    Start-Sleep 4
    Remove-Item "$Media\gone.mp4" -Force -ErrorAction SilentlyContinue
    Check 'the file could be taken away (it was not held open)' (-not (Test-Path "$Media\gone.mp4"))
    Start-Sleep 13
    Check 'a file deleted while listed shows as missing' (Exists 'gone.mp4, missing')
    [void](Click 'gone.mp4, missing'); Start-Sleep 1
    $toast = Toast
    Check 'opening it says it cannot be found' ($toast -like "*can't find*") $toast
}

Section 'encoder' {
    # Levi's laptop has Intel graphics, so Finish tries its encoder first. This computer has none:
    # forced to try anyway, Finish must notice and save again with the normal encoder.
    [void](Start-Bugs $AllMedia @{ BUGS_HARDWARE_ENCODER = '1' }); Check 'clip.mp4 opens' (Open-File 'clip.mp4')
    [void](Tool 'Picture'); [void](DragSlider 'Light:*' 0.8)
    $saved = Finish 300
    if ($saved) { $p = Probe $saved; Check 'when the graphics encoder fails, Finish saves with the normal one' (($p.Video -eq 'h264') -and (Near $p.Duration 6 0.15)) "$($p.Video) $($p.Duration)" } else { Check 'Finish saves after the graphics encoder fails' $false }
    Stop-Bugs
    $log = Get-Content (Get-ChildItem "$Out\logs\*-encoder.txt" | Select-Object -Last 1).FullName -ErrorAction SilentlyContinue | Out-String
    Check 'the log shows it fell back' ($log -match 'retrying in software')
}

Section 'originals' {
    $changed = @()
    foreach ($f in $script:fingerprints.Keys) {
        if ((Test-Path $f) -and (Get-FileHash $f).Hash -ne $script:fingerprints[$f]) { $changed += $f }
    }
    Check 'no original was changed by anything above' ($changed.Count -eq 0) ($changed -join ', ')
}

Stop-Bugs

# ---------------------------------------------------------------- the report

$passed = @($script:results | Where-Object { $_.Pass -eq $true }).Count
$failed = @($script:results | Where-Object { $_.Pass -eq $false })
$skipped = @($script:results | Where-Object { $_.Pass -eq $null }).Count
$lines = @("# BUGS! on Windows", "", "$passed passed, $($failed.Count) failed, $skipped could not be tried on this computer, on a $([BugsInput]::ScreenSize()) screen at 150%.", "")
$current = ''
foreach ($r in $script:results) {
    if ($r.Section -ne $current) { $current = $r.Section; $lines += ""; $lines += "## $current"; $lines += "" }
    $lines += ("- {0} {1}{2} ({3})" -f $(if ($r.Pass -eq $null) { 'SKIP' } elseif ($r.Pass) { 'PASS' } else { '**FAIL**' }), $r.Check, $(if ($r.Detail) { ": " + $r.Detail } else { '' }), $r.Shot)
}
$lines | Out-File -Encoding utf8 "$Out\results.md"
Copy-Item $LogFile "$Out\shotcut-log.txt" -ErrorAction SilentlyContinue
Note "$passed passed, $($failed.Count) failed, $skipped skipped"
if ($failed.Count -gt 0) { exit 1 }
exit 0
