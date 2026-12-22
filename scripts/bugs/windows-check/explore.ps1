# One-off: why a finger does nothing in BUGS! on Windows. Runs BUGS! with taps turned into clicks
# (as now) and with Qt Quick taking touch itself, logging where each event goes.
param([string]$Out = "C:\check")
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -Path (Join-Path $PSScriptRoot 'Driver.cs')
function Note($text) { $text | Out-File -Append -Encoding utf8 "$Out\explore.txt"; Write-Host $text }
function Shot($name) {
    $size = [BugsInput]::ScreenSize().Split('x')
    $bmp = New-Object System.Drawing.Bitmap ([int]$size[0]), ([int]$size[1])
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
    $bmp.Save("$Out\$name.png"); $g.Dispose(); $bmp.Dispose()
}
$auto = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]
function Win() {
    foreach ($t in $auto::RootElement.FindAll($scope::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($t.Current.Name -like 'BUGS!*') { return $t }
    }
}
function Find($name) {
    $nc = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $name)
    return (Win).FindFirst($scope::Descendants, $nc)
}
function Centre($e) { $r = $e.Current.BoundingRectangle; return @([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)) }
function Panel() {
    foreach ($pair in @(@('Clearer voices', 'Sound'), @('Clean up an old tape', 'Picture'), @('Rotate', 'Crop'), @('Reset trim', 'Trim'), @('Remove this part', 'Cut out'))) {
        if (Find $pair[0]) { return $pair[1] }
    }
    return '?'
}

[void][BugsInput]::SetResolution(1920, 1080)
Start-Sleep 3
[void][BugsInput]::TouchReady()
New-Item -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Name welcomed -Value 'true'
$env:QT_SCALE_FACTOR = '1.5'
$env:BUGS_TOUCH_LOG = '1'
$log = "$env:LOCALAPPDATA\BUGS\BUGS! Video Editor\shotcut-log.txt"

foreach ($mode in @('mouse', 'native')) {
    $env:BUGS_TOUCH = $mode
    Note "===== $mode"
    Start-Process -FilePath C:\bugs\bugs-video-editor.exe -ArgumentList 'C:\media\phone.mp4' | Out-Null
    Start-Sleep 40
    Note ("panel at start: " + (Panel))
    $c = Centre (Find 'Sound')
    Note ("finger tap Sound: " + [BugsInput]::TouchTap($c[0], $c[1]))
    Start-Sleep 2
    Note ("panel: " + (Panel))
    $c = Centre (Find 'Picture')
    Note ("finger tap Picture: " + [BugsInput]::TouchTap($c[0], $c[1]))
    Start-Sleep 2
    Note ("panel: " + (Panel))
    Shot "$mode-1-tools"
    # Back to Trim with the mouse, then a finger in the time box.
    $c = Centre (Find 'Trim'); [BugsInput]::Click($c[0], $c[1]); Start-Sleep 2
    $edits = (Win).FindAll($scope::Descendants, (New-Object System.Windows.Automation.PropertyCondition($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)))
    $box = $edits | Where-Object { $_.Current.BoundingRectangle.X -gt 1400 } | Select-Object -First 1
    $c = Centre $box
    Note ("finger tap time box: " + [BugsInput]::TouchTap($c[0], $c[1]))
    Start-Sleep 1
    Note ("time box has the keyboard: " + $box.Current.HasKeyboardFocus)
    [System.Windows.Forms.SendKeys]::SendWait('^a0:03{ENTER}'); Start-Sleep 2
    Note ("typed 0:03, box says " + $box.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value)
    Shot "$mode-2-timebox"
    # Dragging the playhead and the start handle with a finger.
    foreach ($name in @('Where the video is', 'Start of the video')) {
        $e = Find $name
        $c = Centre $e
        $v1 = $e.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
        [void][BugsInput]::TouchDrag($c[0], $c[1], $c[0] + 200, $c[1], 25); Start-Sleep 2
        $v2 = (Find $name).GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
        Note ("finger drag '$name': $v1 -> $v2")
    }
    Shot "$mode-3-drags"
    # The brightness slider, by finger.
    $c = Centre (Find 'Picture'); [BugsInput]::Click($c[0], $c[1]); Start-Sleep 2
    $sliders = (Win).FindAll($scope::Descendants, (New-Object System.Windows.Automation.PropertyCondition($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Slider)))
    $light = $sliders | Where-Object { $_.Current.BoundingRectangle.X -gt 1400 } | Select-Object -First 1
    if ($light) {
        $r = $light.Current.BoundingRectangle
        $v1 = $light.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
        [void][BugsInput]::TouchDrag([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2), [int]($r.X + $r.Width * 0.85), [int]($r.Y + $r.Height / 2), 25)
        Start-Sleep 2
        $v2 = $light.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
        Note ("finger drag light slider: $v1 -> $v2")
    } else { Note "no light slider found" }
    Shot "$mode-4-slider"
    Get-Process | Where-Object { $_.ProcessName -like 'bugs*' } | Stop-Process -Force
    Start-Sleep 3
    Copy-Item $log "$Out\$mode-log.txt" -ErrorAction SilentlyContinue
}
