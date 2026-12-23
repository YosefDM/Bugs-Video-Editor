# For the Windows check: a small window that starts dragging the file it is given as soon as the
# mouse is pressed on it, handing it over as Explorer does (a list of files).
param([string]$File, [string]$Report = "$env:TEMP\dragsource.txt")
"started" | Out-File -Encoding ascii $Report
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Drag this file'
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point(40, 300)
$form.Size = New-Object System.Drawing.Size(420, 260)
$form.TopMost = $true
$label = New-Object System.Windows.Forms.Label
$label.Dock = 'Fill'
$label.TextAlign = 'MiddleCenter'
$label.Text = [System.IO.Path]::GetFileName($File)
$label.Add_MouseDown({
    $data = New-Object System.Windows.Forms.DataObject
    $data.SetData([System.Windows.Forms.DataFormats]::FileDrop, [string[]]@($File))
    "dragging" | Out-File -Encoding ascii -Append $Report
    $effect = $label.DoDragDrop($data, [System.Windows.Forms.DragDropEffects]::Copy)
    "ended: $effect" | Out-File -Encoding ascii -Append $Report
})
$form.Controls.Add($label)
[System.Windows.Forms.Application]::Run($form)
