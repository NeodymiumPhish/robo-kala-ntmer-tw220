<#
.SYNOPSIS
Run ON THE ROBO & KALA (Ntmer TW220) TABLET, in Windows, from an elevated PowerShell:
    powershell -ExecutionPolicy Bypass -File .\collect-tw220-firmware.ps1 -Dest D:\tw220-fw

Read-only. It:
  1. Copies the device-signed Qualcomm firmware the Linux DTS expects out of the Windows DriverStore,
  2. Writes a SHA-256 manifest,
  3. Reports Secure Boot state and whether db holds the 2023 Microsoft UEFI CA (needed by shim 16.1),
  4. Reports BitLocker status (never prints or saves the recovery key).

Copy the -Dest folder to your Linux build host or tablet and install it with firmware/install-firmware.sh.
NOTE: qccdsp8280.mbn (CDSP) is backed up by this script for reference only -- NEVER install it onto Linux!
      Starting the CDSP hangs/resets the TW220.
#>
param(
    [Parameter(Mandatory = $true)][string]$Dest
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $Dest | Out-Null

# Names referenced by sc8280xp-ntmer-tw220.dts (firmware-name = "qcom/sc8280xp/Ntmer/tw220/...")
$wanted = @(
    'qcadsp8280.mbn',     # audio DSP (also battery/USB-C VBUS & Type-C via pmic_glink)
    'qccdsp8280.mbn',     # compute DSP (backup only -- do NOT install to Linux; triggers reset)
    'qcslpi8280.mbn',     # sensors DSP
    'qcdxkmsuc8280.mbn',  # GPU zap shader
    'qcvss8280.mbn'       # video codec (iris)
)
# Protection-domain maps used by the in-kernel pd-mapper / remoteprocs
$extraPatterns = @('*adsp*.jsn', '*cdsp*.jsn', '*slpi*.jsn', '*battmgr*.jsn')

$repo = Join-Path $env:WINDIR 'System32\DriverStore\FileRepository'
$found = @{}
foreach ($name in $wanted) {
    $hits = Get-ChildItem -Path $repo -Recurse -Filter $name -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending
    if ($hits) {
        $src = $hits[0]
        Copy-Item $src.FullName -Destination (Join-Path $Dest $name) -Force
        $found[$name] = $src.FullName
        if ($hits.Count -gt 1) { Write-Host "note: $name has $($hits.Count) copies; took newest: $($src.FullName)" }
    } else {
        Write-Warning "missing: $name"
    }
}
foreach ($pat in $extraPatterns) {
    Get-ChildItem -Path $repo -Recurse -Filter $pat -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Group-Object Name | ForEach-Object {
            Copy-Item $_.Group[0].FullName -Destination (Join-Path $Dest $_.Name) -Force
            $found[$_.Name] = $_.Group[0].FullName
        }
}

$manifest = Join-Path $Dest 'MANIFEST.txt'
"Collected $(Get-Date -Format s) from $env:COMPUTERNAME" | Out-File -Encoding utf8 $manifest
(Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model | Format-List | Out-String).Trim() |
    Out-File -Append -Encoding utf8 $manifest
foreach ($f in Get-ChildItem $Dest -File | Where-Object Name -ne 'MANIFEST.txt') {
    $h = (Get-FileHash $f.FullName -Algorithm SHA256).Hash
    "$h  $($f.Name)  <=  $($found[$f.Name])" | Out-File -Append -Encoding utf8 $manifest
}
Get-Content $manifest

Write-Host "`n--- Secure Boot ---"
try {
    Write-Host "Secure Boot enabled: $(Confirm-SecureBootUEFI)"
    $db = [System.Text.Encoding]::ASCII.GetString((Get-SecureBootUEFI -Name db).Bytes)
    foreach ($ca in 'Microsoft Corporation UEFI CA 2011', 'Microsoft UEFI CA 2023', 'Windows UEFI CA 2023') {
        Write-Host ("db contains '{0}': {1}" -f $ca, $db.Contains($ca))
    }
    $dbx = (Get-SecureBootUEFI -Name dbx).Bytes.Length
    Write-Host "dbx size: $dbx bytes"
} catch {
    Write-Warning "Secure Boot query failed (run elevated): $_"
}

Write-Host "`n--- BitLocker (status only) ---"
try {
    Get-BitLockerVolume -MountPoint $env:SystemDrive |
        Select-Object MountPoint, VolumeStatus, ProtectionStatus, EncryptionPercentage | Format-List
    Write-Host "If protection is On: make sure the recovery key is saved (aka.ms/myrecoverykey) BEFORE touching boot settings."
} catch {
    Write-Warning "BitLocker query failed (run elevated): $_"
}
