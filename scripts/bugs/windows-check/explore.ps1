# One-off: does an injected finger work on Windows itself, and in BUGS!?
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
$root = $auto::RootElement
function Top($like) {
    foreach ($t in $root.FindAll($scope::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
        if ($t.Current.Name -like $like) { return $t }
    }
}
function FindIn($win, $name) {
    $nc = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $name)
    return $win.FindFirst($scope::Descendants, $nc)
}
function Centre($e) { $r = $e.Current.BoundingRectangle; return @([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)) }

[void][BugsInput]::SetResolution(1920, 1080)
Start-Sleep 3
Note ("screen " + [BugsInput]::ScreenSize())

# 1. Windows' own dialog: does an injected tap press its Cancel button?
$sys = Top 'System Properties'
if ($sys) {
    $cancel = FindIn $sys 'Cancel'
    Note ("System Properties cancel: " + $(if ($cancel) { $cancel.Current.BoundingRectangle }))
    if ($cancel) {
        $c = Centre $cancel
        Note ("tap: " + [BugsInput]::TouchTap($c[0], $c[1]) + " err " + [BugsInput]::LastError)
        Start-Sleep 2
        Note ("System Properties still open: " + ((Top 'System Properties') -ne $null))
    }
} else { Note "no System Properties window" }

# 2. BUGS!
New-Item -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Name welcomed -Value 'true'
$env:QT_SCALE_FACTOR = '1.5'
Start-Process -FilePath C:\bugs\bugs-video-editor.exe -ArgumentList 'C:\media\phone.mp4' | Out-Null
Start-Sleep 40
$w = Top 'BUGS!*'
function Panel() {
    foreach ($n in @('Trim', 'Cut out a part', 'Hide part of the video', 'Picture', 'Sound', 'Crop', 'Caption', 'Text')) {
        $e = FindIn $w $n
        if ($e -and $e.Current.ControlType.ProgrammaticName -eq 'ControlType.Text') { return $n }
    }
    return '?'
}
Note ("panel at start: " + (Panel))
foreach ($try in @(@('quick tap', 'Sound'), @('tap with frames', 'Caption'), @('mouse', 'Picture'))) {
    $e = FindIn $w $try[1]
    $c = Centre $e
    switch ($try[0]) {
        'quick tap' { [void][BugsInput]::TouchTapQuick($c[0], $c[1]) }
        'tap with frames' { [void][BugsInput]::TouchTap($c[0], $c[1]) }
        'mouse' { [BugsInput]::Click($c[0], $c[1]) }
    }
    Start-Sleep 2
    Note ($try[0] + " on " + $try[1] + " -> panel " + (Panel))
    Shot ("t-" + $try[1])
}
# A time box: does a tap put the cursor in it?
$trim = FindIn $w 'Trim'; $c = Centre $trim; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 2
$edits = $w.FindAll($scope::Descendants, (New-Object System.Windows.Automation.PropertyCondition($auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)))
foreach ($e in $edits) { Note ("edit " + $e.Current.BoundingRectangle + " focus " + $e.Current.HasKeyboardFocus) }
$box = $edits | Where-Object { $_.Current.BoundingRectangle.X -gt 1400 } | Select-Object -First 1
if ($box) {
    $c = Centre $box
    [void][BugsInput]::TouchTap($c[0], $c[1]); Start-Sleep 1
    Note ("after finger tap, box focus: " + $box.Current.HasKeyboardFocus)
    [System.Windows.Forms.SendKeys]::SendWait('^a0:03{ENTER}'); Start-Sleep 2
    Note ("typed 0:03 -> " + $box.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value)
    Shot 't-timebox'
}
# Dragging the playhead with a finger.
$head = FindIn $w 'Where the video is'
$c = Centre $head
$before = $head.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
[void][BugsInput]::TouchDrag($c[0], $c[1], $c[0] + 250, $c[1], 20); Start-Sleep 2
$after = $head.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).Current.Value
Note ("finger drag playhead: $before -> $after")
Shot 't-drag'
Get-Process | Where-Object { $_.ProcessName -like 'bugs*' } | Stop-Process -Force
