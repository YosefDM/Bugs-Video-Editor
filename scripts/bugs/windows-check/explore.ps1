# One-off: what the Windows runner allows for checking BUGS!. Screen size, finding the app's
# controls by name, mouse and touch input. Writes everything to $Out.
param([string]$Out = "C:\check")
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $Out | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes
Add-Type -Path (Join-Path $PSScriptRoot 'Driver.cs')

function Shot($name) {
    $size = [BugsInput]::ScreenSize().Split('x')
    $bmp = New-Object System.Drawing.Bitmap ([int]$size[0]), ([int]$size[1])
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size)
    $bmp.Save("$Out\$name.png")
    $g.Dispose(); $bmp.Dispose()
}

function Note($text) { $text | Out-File -Append -Encoding utf8 "$Out\explore.txt"; Write-Host $text }
Note ("screen before: " + [BugsInput]::ScreenSize())
Note ("modes: " + [BugsInput]::Modes())
$r = [BugsInput]::SetResolution(1920, 1080)
Start-Sleep 3
Note ("SetResolution: $r, now " + [BugsInput]::ScreenSize())
if (Get-Command Set-DisplayResolution -ErrorAction SilentlyContinue) {
    Set-DisplayResolution -Width 1920 -Height 1080 -Force
    Start-Sleep 3
    Note ("Set-DisplayResolution: now " + [BugsInput]::ScreenSize())
} else { Note "no Set-DisplayResolution" }

New-Item -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Name welcomed -Value 'true'
$env:QT_SCALE_FACTOR = '1.5'
$p = Start-Process -FilePath C:\bugs\bugs-video-editor.exe -ArgumentList 'C:\media\phone.mp4' -PassThru
Start-Sleep 40
Shot 'e1-opened'

Note ("process $($p.Id) exited: $($p.HasExited) main window: $($p.MainWindowHandle) '$($p.MainWindowTitle)'")
Note ("bugs processes: " + ((Get-Process | Where-Object { $_.ProcessName -like 'bugs*' -or $_.ProcessName -like 'melt*' } | ForEach-Object { "$($_.ProcessName):$($_.Id)" }) -join ' '))
Note ("windows:`n" + [BugsInput]::Windows())
$auto = [System.Windows.Automation.AutomationElement]
$root = $auto::RootElement
$cond = New-Object System.Windows.Automation.PropertyCondition($auto::ProcessIdProperty, $p.Id)
$tops = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
foreach ($t in $tops) { Note ("UIA top: pid " + $t.Current.ProcessId + " '" + $t.Current.Name + "' " + $t.Current.ClassName) }
$bugsWindow = $tops | Where-Object { $_.Current.Name -like 'BUGS!*' } | Select-Object -First 1
if ($bugsWindow) { $cond = New-Object System.Windows.Automation.PropertyCondition($auto::ProcessIdProperty, $bugsWindow.Current.ProcessId) }
$wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)
"windows: $($wins.Count)" | ForEach-Object { Note $_ }
foreach ($w in $wins) {
    "WINDOW " + $w.Current.Name + " " + $w.Current.BoundingRectangle | ForEach-Object { Note $_ }
    $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    "  descendants: $($all.Count)" | ForEach-Object { Note $_ }
    foreach ($e in $all) {
        $c = $e.Current
        $patterns = ($e.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName -replace 'PatternIdentifiers.Pattern','' }) -join ','
        "{0}`t{1}`t{2}`t{3}`t{4}" -f $c.ControlType.ProgrammaticName, $c.Name, $c.BoundingRectangle, $c.IsOffscreen, $patterns | Out-File -Append "$Out\uia.txt"
    }
}

function Find($name) {
    $nc = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, $name)
    foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, $cond)) {
        $e = $w.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $nc)
        if ($e) { return $e }
    }
    return $null
}
function Centre($e) {
    $r = $e.Current.BoundingRectangle
    return @([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2))
}

$picture = Find 'Picture'
"Picture found: $($picture -ne $null) " + $(if ($picture) { $picture.Current.BoundingRectangle }) | ForEach-Object { Note $_ }
if ($picture) { $c = Centre $picture; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 2; Shot 'e2-mouse-picture' }

$sound = Find 'Sound'
"touch ready: " + [BugsInput]::TouchReady() + " error " + [BugsInput]::LastError | ForEach-Object { Note $_ }
if ($sound) {
    $c = Centre $sound
    "touch tap Sound: " + [BugsInput]::TouchTap($c[0], $c[1]) + " error " + [BugsInput]::LastError | ForEach-Object { Note $_ }
    Start-Sleep 2; Shot 'e3-touch-sound'
}
$trim = Find 'Trim'
if ($trim) { $c = Centre $trim; [BugsInput]::Click($c[0], $c[1]); Start-Sleep 2 }
$box = Find 'Starts at'
"Starts at found: $($box -ne $null)" | ForEach-Object { Note $_ }
Shot 'e4-trim'
if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
