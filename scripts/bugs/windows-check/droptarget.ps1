# For the Windows check: a plain Windows window that takes a dropped file and writes down which
# file it got, to tell whether this computer lets a drag through at all.
param([string]$Report = "$env:TEMP\droptarget.txt")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Drop a file here'
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point(40, 620)
$form.Size = New-Object System.Drawing.Size(420, 260)
$form.TopMost = $true
$form.AllowDrop = $true
$form.Add_DragEnter({
    param($sender, $e)
    if ($e.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { $e.Effect = [System.Windows.Forms.DragDropEffects]::Copy }
})
$form.Add_DragDrop({
    param($sender, $e)
    ($e.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop) -join ', ') | Out-File -Encoding ascii $Report
})
[System.Windows.Forms.Application]::Run($form)
