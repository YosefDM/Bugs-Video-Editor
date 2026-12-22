# One-off: does an injected finger reach a plain Windows window, and does it reach Qt in BUGS!?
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
[void][BugsInput]::SetResolution(1920, 1080)
Start-Sleep 3
Note ("touch before: " + [BugsInput]::TouchInfo())
Note ("injection ready: " + [BugsInput]::TouchReady())
Note ("touch after: " + [BugsInput]::TouchInfo())

# A plain Windows Forms button.
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Touch check'; $form.StartPosition = 'Manual'; $form.Location = New-Object System.Drawing.Point(200, 200); $form.Size = New-Object System.Drawing.Size(400, 300)
$button = New-Object System.Windows.Forms.Button
$button.Text = 'Tap me'; $button.Location = New-Object System.Drawing.Point(100, 100); $button.Size = New-Object System.Drawing.Size(200, 80)
$script:clicks = 0
$button.Add_Click({ $script:clicks++ })
$form.Controls.Add($button)
$form.Show(); $form.Activate()
for ($i = 0; $i -lt 20; $i++) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
$p = $button.PointToScreen((New-Object System.Drawing.Point(100, 40)))
Note ("finger tap on the Forms button: " + [BugsInput]::TouchTap($p.X, $p.Y))
for ($i = 0; $i -lt 30; $i++) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
Note ("Forms button clicks after finger: $script:clicks")
[BugsInput]::Click($p.X, $p.Y)
for ($i = 0; $i -lt 30; $i++) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
Note ("Forms button clicks after mouse: $script:clicks")
$form.Close()

# BUGS!, with Qt's input logging.
New-Item -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Force | Out-Null
Set-ItemProperty -Path 'HKCU:\Software\BUGS\BUGS! Video Editor\simple' -Name welcomed -Value 'true'
$env:QT_SCALE_FACTOR = '1.5'
$env:QT_LOGGING_RULES = 'qt.qpa.input*=true;qt.qpa.events.touch*=true;qt.pointer*=true;qt.quick.touch*=true;qt.widgets.gestures*=true'
Start-Process -FilePath C:\bugs\bugs-video-editor.exe -ArgumentList 'C:\media\phone.mp4' -RedirectStandardError "$Out\bugs-stderr.txt" -RedirectStandardOutput "$Out\bugs-stdout.txt" | Out-Null
Start-Sleep 40
$auto = [System.Windows.Automation.AutomationElement]
$root = $auto::RootElement
$w = $null
foreach ($t in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) { if ($t.Current.Name -like 'BUGS!*') { $w = $t } }
$nc = New-Object System.Windows.Automation.PropertyCondition($auto::NameProperty, 'Sound')
$e = $w.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $nc)
$r = $e.Current.BoundingRectangle
Note ("finger tap on Sound: " + [BugsInput]::TouchTap([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)))
Start-Sleep 3
Shot 'x-after-finger'
Get-Process | Where-Object { $_.ProcessName -like 'bugs*' } | Stop-Process -Force
Start-Sleep 2
Copy-Item "$env:LOCALAPPDATA\BUGS\BUGS! Video Editor\shotcut-log.txt" $Out -ErrorAction SilentlyContinue
