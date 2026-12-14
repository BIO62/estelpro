# Принтерийн порт харах хэрэгсэл (товчлууртай цонх)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

function Get-PrinterData {
    $rows = @()
    try {
        $printers = Get-Printer -ErrorAction Stop
        foreach ($pr in $printers) {
            $port = Get-PrinterPort -Name $pr.PortName -ErrorAction SilentlyContinue
            $ip = $port.PrinterHostAddress
            if (-not $ip -and $pr.PortName -match '(\d{1,3}\.){3}\d{1,3}') { $ip = $Matches[0] }
            $type = switch -Regex ($pr.PortName) {
                '^USB'                  { 'USB кабель' }
                '^LPT'                  { 'LPT (параллель)' }
                '^COM'                  { 'COM (сериал)' }
                '^WSD'                  { 'Сүлжээ (WSD)' }
                '^(PORTPROMPT|nul|FILE)'{ 'Виртуал' }
                '(\d{1,3}\.){3}\d{1,3}' { 'Сүлжээ (TCP/IP)' }
                default                 { 'Бусад' }
            }
            $rows += [PSCustomObject]@{
                'Принтер'  = $pr.Name
                'Порт'     = $pr.PortName
                'Төрөл'    = $type
                'IP хаяг'  = $ip
                'Порт №'   = $port.PortNumber
                'Төлөв'    = "$($pr.PrinterStatus)"
                'Драйвер'  = $pr.DriverName
            }
        }
    } catch {
        foreach ($pr in Get-WmiObject Win32_Printer) {
            $rows += [PSCustomObject]@{
                'Принтер' = $pr.Name; 'Порт' = $pr.PortName; 'Төрөл' = ''
                'IP хаяг' = ''; 'Порт №' = ''; 'Төлөв' = "$($pr.PrinterStatus)"; 'Драйвер' = $pr.DriverName
            }
        }
    }
    return $rows
}

# --- Цонх ---
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Принтерийн порт харах'
$form.Size = New-Object System.Drawing.Size(1000, 520)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point(10, 60)
$grid.Size = New-Object System.Drawing.Size(965, 380)
$grid.Anchor = 'Top,Bottom,Left,Right'
$grid.ReadOnly = $true
$grid.AllowUserToAddRows = $false
$grid.SelectionMode = 'FullRowSelect'
$grid.MultiSelect = $false
$grid.AutoSizeColumnsMode = 'Fill'
$grid.RowHeadersVisible = $false
$form.Controls.Add($grid)

$status = New-Object System.Windows.Forms.Label
$status.Location = New-Object System.Drawing.Point(10, 450)
$status.Size = New-Object System.Drawing.Size(965, 25)
$status.Anchor = 'Bottom,Left,Right'
$form.Controls.Add($status)

function New-Btn($text, $x, $w) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object System.Drawing.Point($x, 12)
    $b.Size = New-Object System.Drawing.Size($w, 36)
    $form.Controls.Add($b)
    return $b
}

$btnShow  = New-Btn 'Принтер харах'   10  150
$btnPing  = New-Btn 'IP шалгах (Ping)' 170 160
$btnTest  = New-Btn 'Тест хуудас'      340 140
$btnCopy  = New-Btn 'Хуулах'           490 110
$btnCsv   = New-Btn 'CSV хадгалах'     610 140
$btnQueue = New-Btn 'Принтерийн тохиргоо' 760 215

function Get-Selected {
    if ($grid.SelectedRows.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show('Эхлээд хүснэгтээс принтер сонгоно уу.', 'Анхааруулга') | Out-Null
        return $null
    }
    return $grid.SelectedRows[0]
}

$btnShow.Add_Click({
    $form.Cursor = 'WaitCursor'
    $data = Get-PrinterData
    $table = New-Object System.Data.DataTable
    if ($data.Count -gt 0) {
        $data[0].PSObject.Properties.Name | ForEach-Object { [void]$table.Columns.Add($_) }
        foreach ($r in $data) { [void]$table.Rows.Add(@($r.PSObject.Properties.Value | ForEach-Object { "$_" })) }
    }
    $grid.DataSource = $table
    $status.Text = "Нийт $($data.Count) принтер олдлоо.  ($(Get-Date -Format 'HH:mm:ss'))"
    $form.Cursor = 'Default'
})

$btnPing.Add_Click({
    $row = Get-Selected; if (-not $row) { return }
    $ip = $row.Cells['IP хаяг'].Value
    if (-not $ip) {
        [System.Windows.Forms.MessageBox]::Show('Энэ принтер IP хаяггүй (USB эсвэл виртуал).', 'Ping') | Out-Null
        return
    }
    $form.Cursor = 'WaitCursor'
    $ok = Test-Connection -ComputerName $ip -Count 2 -Quiet
    $form.Cursor = 'Default'
    $msg = if ($ok) { "$ip  -  ХОЛБОГДСОН (хариу өгч байна)" } else { "$ip  -  ХАРИУ АЛГА (унтраалттай эсвэл сүлжээнд байхгүй)" }
    [System.Windows.Forms.MessageBox]::Show($msg, 'Ping үр дүн') | Out-Null
})

$btnTest.Add_Click({
    $row = Get-Selected; if (-not $row) { return }
    $name = $row.Cells['Принтер'].Value
    $p = Get-CimInstance Win32_Printer | Where-Object { $_.Name -eq $name }
    if ($p) {
        $r = Invoke-CimMethod -InputObject $p -MethodName PrintTestPage
        if ($r.ReturnValue -eq 0) { $status.Text = "Тест хуудас илгээлээ: $name" }
        else { $status.Text = "Тест хуудас илгээж чадсангүй (код $($r.ReturnValue))" }
    }
})

$btnCopy.Add_Click({
    if (-not $grid.DataSource) { return }
    $text = ($grid.DataSource | ForEach-Object { "$($_['Принтер'])`t$($_['Порт'])`t$($_['IP хаяг'])" }) -join "`r`n"
    [System.Windows.Forms.Clipboard]::SetText("Принтер`tПорт`tIP`r`n" + $text)
    $status.Text = 'Хүснэгтийг санах ойд хууллаа (Ctrl+V-ээр буулгана).'
})

$btnCsv.Add_Click({
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.Filter = 'CSV файл (*.csv)|*.csv'
    $dlg.FileName = "printers_$(Get-Date -Format 'yyyyMMdd').csv"
    if ($dlg.ShowDialog() -eq 'OK') {
        Get-PrinterData | Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
        $status.Text = "Хадгаллаа: $($dlg.FileName)"
    }
})

$btnQueue.Add_Click({
    $row = Get-Selected; if (-not $row) { return }
    $name = $row.Cells['Принтер'].Value
    Start-Process rundll32.exe -ArgumentList "printui.dll,PrintUIEntry /p /n `"$name`""
})

$form.Add_Shown({ $btnShow.PerformClick() })
[void]$form.ShowDialog()
