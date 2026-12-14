#requires -Version 5.1
<#
.SYNOPSIS
    Interactive path configuration wizard for CyberArk Lab.
.DESCRIPTION
    Prompts for machine-specific paths (VMware, ISOs, installers, VM storage)
    and the VMnet name, then updates exactly those values in
    Config\LabConfig.psd1. Run once before Deploy-Lab.ps1 on a new machine.

    Save edits the values in place: every other key, VM definition and comment
    in LabConfig.psd1 stays as it is. A backup of the previous file is written
    to Config\LabConfig.psd1.bak.

    The lab network (192.168.100.0/24, gateway, DNS and the VM IP addresses)
    is shown read-only: those addresses are also hard-coded in other files
    (CyberArkConfig.psd1, Helpers\Setup-client.iss, the DC DNS records, the
    PTA/PSMP/Conjur scripts), so changing them here alone breaks the lab.
    Set VMnet8 to 192.168.100.0/24 in VMware's Virtual Network Editor instead.
#>

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$ConfigPath = Join-Path $PSScriptRoot "Config\LabConfig.psd1"
if (-not (Test-Path $ConfigPath)) {
    [System.Windows.Forms.MessageBox]::Show(
        "Config not found:`n$ConfigPath`n`nRun from the repo root.",
        "CyberArk Lab Setup", 'OK', 'Error') | Out-Null
    exit 1
}
$Config = Import-PowerShellDataFile $ConfigPath

# ── config editing (in place, text based) ─────────────────────────────────────
function ConvertTo-PsdString {
    # Escape a value for a double-quoted PowerShell string: ` first, then $ and ".
    param([string]$Value)
    return $Value.Replace('`', '``').Replace('$', '`$').Replace('"', '`"')
}

function Set-PsdValue {
    <#
      Replace the value of  <Key> = "<old>"  in the psd1 text. The key must occur
      exactly once as an assignment line (all keys this form edits are unique in
      LabConfig.psd1). Returns the new text, or $null if the key was not found
      exactly once.
    #>
    param([string]$Text, [string]$Key, [string]$Value)
    $pattern = '(?m)^(?<pre>[ \t]*' + [regex]::Escape($Key) + '[ \t]*=[ \t]*)"(?:[^"`]|`.)*"'
    $found = [regex]::Matches($Text, $pattern)
    if ($found.Count -ne 1) { return $null }
    $escaped = ConvertTo-PsdString $Value
    return [regex]::Replace($Text, $pattern, { param($m) $m.Groups['pre'].Value + '"' + $escaped + '"' })
}

# ── helpers ───────────────────────────────────────────────────────────────────
function Add-Label {
    param($parent, $text, $x, $y, $w = 160, $h = 20)
    $lbl           = New-Object System.Windows.Forms.Label
    $lbl.Text      = $text
    $lbl.Location  = New-Object System.Drawing.Point($x, ($y + 3))
    $lbl.Size      = New-Object System.Drawing.Size($w, $h)
    $lbl.TextAlign = "MiddleLeft"
    $parent.Controls.Add($lbl)
    return $lbl
}

function Add-TextBox {
    param($parent, $value, $x, $y, $w = 200, [switch]$ReadOnly)
    $tb          = New-Object System.Windows.Forms.TextBox
    $tb.Text     = $value
    $tb.Location = New-Object System.Drawing.Point($x, $y)
    $tb.Size     = New-Object System.Drawing.Size($w, 23)
    if ($ReadOnly) { $tb.ReadOnly = $true; $tb.TabStop = $false }
    $parent.Controls.Add($tb)
    return $tb
}

function Add-BrowseButton {
    param($parent, $tb, $x, $y, [switch]$File, $filter = "All Files (*.*)|*.*")
    $btn           = New-Object System.Windows.Forms.Button
    $btn.Text      = "Browse..."
    $btn.Location  = New-Object System.Drawing.Point($x, ($y - 1))
    $btn.Size      = New-Object System.Drawing.Size(76, 25)
    $btn.FlatStyle = "System"
    if ($File) {
        $btn.Add_Click({
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Filter = $filter
            if ($tb.Text -and (Test-Path (Split-Path $tb.Text -Parent -ErrorAction SilentlyContinue))) {
                $dlg.InitialDirectory = Split-Path $tb.Text -Parent
            }
            if ($dlg.ShowDialog() -eq 'OK') { $tb.Text = $dlg.FileName }
        }.GetNewClosure())
    } else {
        $btn.Add_Click({
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            if ($tb.Text -and (Test-Path $tb.Text)) { $dlg.SelectedPath = $tb.Text }
            if ($dlg.ShowDialog() -eq 'OK') { $tb.Text = $dlg.SelectedPath }
        }.GetNewClosure())
    }
    $parent.Controls.Add($btn)
    return $btn
}

function New-GroupBox {
    param($parent, $text, $x, $y, $w, $h)
    $gb          = New-Object System.Windows.Forms.GroupBox
    $gb.Text     = $text
    $gb.Location = New-Object System.Drawing.Point($x, $y)
    $gb.Size     = New-Object System.Drawing.Size($w, $h)
    $gb.Font     = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $parent.Controls.Add($gb)
    return $gb
}

# layout constants
$GX  = 20    # groupbox x
$GW  = 706   # groupbox width
$LX  = 10    # label x inside groupbox
$LW  = 170   # label width (path sections)
$TX  = 185   # textbox x (path sections)
$TW  = 360   # textbox width (path sections)
$BX  = 553   # browse button x
$ROW = 30    # row height

# ── form (no scroll -- sized to fit all sections) ─────────────────────────────
$form                 = New-Object System.Windows.Forms.Form
$form.Text            = "CyberArk Lab - Machine Setup"
$form.ClientSize      = New-Object System.Drawing.Size(748, 825)
$form.StartPosition   = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox     = $false
$form.Font            = New-Object System.Drawing.Font("Segoe UI", 9)
$form.BackColor       = [System.Drawing.Color]::FromArgb(245, 245, 245)

# ── VMware ────────────────────────────────────────────────────────────────────
$y0 = 8
$gbVM = New-GroupBox $form "VMware Workstation" $GX $y0 $GW 145
$r = 25
Add-Label $gbVM "Workstation install folder:" $LX $r $LW
$tbVMWPath = Add-TextBox $gbVM $Config.VMware.WorkstationPath $TX $r $TW
Add-BrowseButton $gbVM $tbVMWPath $BX $r

$r += $ROW
Add-Label $gbVM "VM storage folder:" $LX $r $LW
$tbVMFolder = Add-TextBox $gbVM $Config.VMware.DefaultVMFolder $TX $r $TW
Add-BrowseButton $gbVM $tbVMFolder $BX $r

$r += $ROW
Add-Label $gbVM "Template folder:" $LX $r $LW
$tbTmplFolder = Add-TextBox $gbVM $Config.VMware.TemplateFolder $TX $r $TW
Add-BrowseButton $gbVM $tbTmplFolder $BX $r

$r += $ROW
Add-Label $gbVM "Template VM name:" $LX $r $LW
$tbTmplName = Add-TextBox $gbVM $Config.VMware.TemplateName $TX $r 180

# ── ISOs ─────────────────────────────────────────────────────────────────────
$isoFilter = "ISO files (*.iso)|*.iso|All files (*.*)|*.*"
$y1 = $y0 + 145 + 6
$gbISO = New-GroupBox $form "ISO Files" $GX $y1 $GW 130
$r = 25
Add-Label $gbISO "Windows Server ISO:" $LX $r $LW
$tbWinISO = Add-TextBox $gbISO $Config.ISOs.WindowsServer $TX $r $TW
Add-BrowseButton $gbISO $tbWinISO $BX $r -File -filter $isoFilter

$r += $ROW
Add-Label $gbISO "Rocky Linux ISO:" $LX $r $LW
$tbRockyISO = Add-TextBox $gbISO $Config.ISOs.RockyLinux $TX $r $TW
Add-BrowseButton $gbISO $tbRockyISO $BX $r -File -filter $isoFilter

$r += $ROW
Add-Label $gbISO "RHEL 9 ISO (Conjur only):" $LX $r $LW
$tbRhelISO = Add-TextBox $gbISO $Config.ISOs.RHEL9 $TX $r $TW
Add-BrowseButton $gbISO $tbRhelISO $BX $r -File -filter $isoFilter

# ── CyberArk installers ───────────────────────────────────────────────────────
$y2 = $y1 + 130 + 6
$gbCA = New-GroupBox $form "CyberArk Installer Media" $GX $y2 $GW 60
$r = 25
Add-Label $gbCA "Installers base folder:" $LX $r $LW
$tbCABase = Add-TextBox $gbCA $Config.CyberArkMedia.BasePath $TX $r $TW
Add-BrowseButton $gbCA $tbCABase $BX $r

# ── Network ───────────────────────────────────────────────────────────────────
$y3 = $y2 + 60 + 6
$gbNet = New-GroupBox $form "Network  (addresses fixed: set VMnet8 to 192.168.100.0/24 in the Virtual Network Editor)" $GX $y3 $GW 130

# two columns: left half / right half
$NLW = 115   # network label width
$NTW = 165   # network textbox width
$C1L = 10;  $C1T = $C1L + $NLW + 5    # col-1 label x, textbox x
$C2L = 350; $C2T = $C2L + $NLW + 5    # col-2 label x, textbox x

$r = 25
Add-Label $gbNet "VMnet name:" $C1L $r $NLW
$tbVMNet = Add-TextBox $gbNet $Config.Network.VMNetName $C1T $r $NTW
Add-Label $gbNet "Subnet mask:" $C2L $r $NLW
Add-TextBox $gbNet $Config.Network.SubnetMask $C2T $r $NTW -ReadOnly | Out-Null

$r += $ROW
Add-Label $gbNet "Subnet (CIDR):" $C1L $r $NLW
Add-TextBox $gbNet $Config.Network.Subnet $C1T $r $NTW -ReadOnly | Out-Null
Add-Label $gbNet "Gateway:" $C2L $r $NLW
Add-TextBox $gbNet $Config.Network.Gateway $C2T $r $NTW -ReadOnly | Out-Null

$r += $ROW
Add-Label $gbNet "DNS / DC01 IP:" $C1L $r $NLW
Add-TextBox $gbNet $Config.Network.DNS $C1T $r $NTW -ReadOnly | Out-Null

# ── VM IP Addresses (read-only, every VM in LabConfig) ────────────────────────
$y4 = $y3 + 130 + 6
$gbIPs = New-GroupBox $form "VM IP Addresses  (read-only, also hard-coded in other lab files)" $GX $y4 $GW 190

$vmLines = foreach ($vm in $Config.VMs) {
    "{0,-9} {1,-16} {2}" -f $vm.Name, $vm.IPAddress, ((@($vm.Role)) -join ' / ')
}
$tbVMList            = New-Object System.Windows.Forms.TextBox
$tbVMList.Multiline  = $true
$tbVMList.ReadOnly   = $true
$tbVMList.TabStop    = $false
$tbVMList.ScrollBars = "Vertical"
$tbVMList.Font       = New-Object System.Drawing.Font("Consolas", 9)
$tbVMList.Location   = New-Object System.Drawing.Point($LX, 25)
$tbVMList.Size       = New-Object System.Drawing.Size(($GW - 20), 150)
$tbVMList.Text       = ($vmLines -join "`r`n")
$gbIPs.Controls.Add($tbVMList)

# ── status + buttons ─────────────────────────────────────────────────────────
$yB = $y4 + 190 + 8

$lblStatus           = New-Object System.Windows.Forms.Label
$lblStatus.Location  = New-Object System.Drawing.Point(20, $yB)
$lblStatus.Size      = New-Object System.Drawing.Size(700, 20)
$lblStatus.ForeColor = [System.Drawing.Color]::DimGray
$lblStatus.Text      = "Save updates only the editable fields in Config\LabConfig.psd1 (backup: LabConfig.psd1.bak)."
$form.Controls.Add($lblStatus)

$btnOK             = New-Object System.Windows.Forms.Button
$btnOK.Text        = "Save && Close"
$btnOK.Size        = New-Object System.Drawing.Size(120, 30)
$btnOK.Location    = New-Object System.Drawing.Point(608, ($yB + 30))
$btnOK.BackColor   = [System.Drawing.Color]::FromArgb(0, 120, 212)
$btnOK.ForeColor   = [System.Drawing.Color]::White
$btnOK.FlatStyle   = "Flat"
$btnOK.FlatAppearance.BorderSize = 0
$form.Controls.Add($btnOK)
$form.AcceptButton = $btnOK

$btnCancel           = New-Object System.Windows.Forms.Button
$btnCancel.Text      = "Cancel"
$btnCancel.Size      = New-Object System.Drawing.Size(80, 30)
$btnCancel.Location  = New-Object System.Drawing.Point(518, ($yB + 30))
$btnCancel.FlatStyle = "System"
$form.Controls.Add($btnCancel)
$form.CancelButton   = $btnCancel

# ── save ─────────────────────────────────────────────────────────────────────
$btnOK.Add_Click({
    $vmrunDerived = Join-Path $tbVMWPath.Text "vmrun.exe"

    $missing = @()
    if (-not (Test-Path $tbVMWPath.Text))  { $missing += "VMware folder: $($tbVMWPath.Text)" }
    if (-not (Test-Path $tbVMFolder.Text)) { $missing += "VM storage: $($tbVMFolder.Text)" }
    if (-not (Test-Path $tbWinISO.Text))   { $missing += "Windows ISO: $($tbWinISO.Text)" }

    if ($missing.Count -gt 0) {
        $ans = [System.Windows.Forms.MessageBox]::Show(
            "Paths not found:`n`n" + ($missing -join "`n") + "`n`nSave anyway?",
            "Missing paths", 'YesNo', 'Warning')
        if ($ans -eq 'No') { return }
    }

    # key -> new value; RHEL9 is optional (older configs may not have it)
    $edits = [ordered]@{
        WorkstationPath = $tbVMWPath.Text
        VMRunPath       = $vmrunDerived
        DefaultVMFolder = $tbVMFolder.Text
        TemplateFolder  = $tbTmplFolder.Text
        TemplateName    = $tbTmplName.Text
        WindowsServer   = $tbWinISO.Text
        RockyLinux      = $tbRockyISO.Text
        RHEL9           = $tbRhelISO.Text
        BasePath        = $tbCABase.Text
        VMNetName       = $tbVMNet.Text
    }
    $optional = @('RHEL9')

    try {
        $text = [System.IO.File]::ReadAllText($ConfigPath)
        $notFound = @()
        foreach ($key in $edits.Keys) {
            $new = Set-PsdValue -Text $text -Key $key -Value $edits[$key]
            if ($null -eq $new) {
                if ($optional -contains $key -and [string]::IsNullOrEmpty($edits[$key])) { continue }
                $notFound += $key
                continue
            }
            $text = $new
        }
        if ($notFound.Count -gt 0) {
            [System.Windows.Forms.MessageBox]::Show(
                "Not saved. These keys were not found exactly once in LabConfig.psd1:`n`n" +
                ($notFound -join "`n") + "`n`nEdit the file by hand or restore it from git.",
                "Error", 'OK', 'Error') | Out-Null
            return
        }

        # the result must still be a valid data file before it replaces the old one
        $tmp = [System.IO.Path]::ChangeExtension([System.IO.Path]::GetTempFileName(), '.psd1')
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($tmp, $text, $utf8NoBom)
        try { Import-PowerShellDataFile $tmp | Out-Null } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }

        Copy-Item $ConfigPath "$ConfigPath.bak" -Force
        [System.IO.File]::WriteAllText($ConfigPath, $text, $utf8NoBom)
        $lblStatus.Text      = "Saved to $ConfigPath"
        $lblStatus.ForeColor = [System.Drawing.Color]::Green
        $form.DialogResult   = 'OK'
        $form.Close()
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            "Failed to save (LabConfig.psd1 unchanged):`n$($_.Exception.Message)",
            "Error", 'OK', 'Error') | Out-Null
    }
})

$btnCancel.Add_Click({ $form.Close() })
$form.ShowDialog() | Out-Null
