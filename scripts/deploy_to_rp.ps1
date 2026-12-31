<#
.SYNOPSIS
    Build (optional), upload, and inspect the 8N1 UART FPGA bitstream on rp-f0a15a.local.
.EXAMPLE
    .\scripts\deploy_to_rp.ps1
    .\scripts\deploy_to_rp.ps1 -HostName rp-f0a15a.local -Part xc7z020clg400-1 -SerialPort COM5
#>
param(
    [string]$HostName = "rp-f0a15a.local",
    [string]$User = "root",
    [string]$Part = "xc7z010clg400-1",
    [string]$VivadoBin = "",
    [string]$SerialPort = ""
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$BitPath = Join-Path $Root "build\red_pitaya_uart_top.bit"

if (-not (Test-Path $BitPath)) {
    if ($VivadoBin -eq "") {
        $found = Get-ChildItem -Path C:\Xilinx, D:\Xilinx, C:\AMDDesignTools -Filter vivado.bat -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $found) {
            throw "vivado.bat not found. Install Vivado ML Standard (with Zynq-7000 support) or pass -VivadoBin."
        }
        $VivadoExe = $found.FullName
    } else {
        $VivadoExe = Join-Path $VivadoBin "vivado.bat"
    }
    Write-Host "Building bitstream for $Part using $VivadoExe..."
    & $VivadoExe -mode batch -source (Join-Path $Root "scripts\build_vivado.tcl") -tclargs $Part
    if ($LASTEXITCODE -ne 0) {
        throw "Vivado build failed with exit code $LASTEXITCODE."
    }
}

Write-Host "Probing $User@$HostName..."
ssh "$User@$HostName" "echo MODEL=`$(/opt/redpitaya/bin/monitor -f); cat /opt/redpitaya/fpga/version.txt 2>/dev/null || true; uname -r"
if ($LASTEXITCODE -ne 0) {
    throw "SSH probe to $User@$HostName failed (exit code $LASTEXITCODE). Default password on stock Red Pitaya OS is 'root'."
}

Write-Host "Uploading $BitPath to ${User}@${HostName}:/root/..."
scp $BitPath "${User}@${HostName}:/root/red_pitaya_uart_top.bit"
if ($LASTEXITCODE -ne 0) {
    throw "SCP upload to ${User}@${HostName} failed (exit code $LASTEXITCODE)."
}

Write-Host @"
Uploaded! Load on Red Pitaya according to OS version:
  OS 1.04 or older:     cat /root/red_pitaya_uart_top.bit > /dev/xdevcfg
  OS 2.00 - 2.05-37:    fpgautil -b /root/red_pitaya_uart_top.bit.bin   (convert with bootgen first)
  OS 2.07-43 or newer:  /opt/redpitaya/sbin/overlay.sh v0.94 uart
"@

if ($SerialPort -ne "") {
    python (Join-Path $Root "scripts\rp_uart_hardware_check.py") --host $HostName --serial-port $SerialPort
} else {
    python (Join-Path $Root "scripts\rp_uart_hardware_check.py") --host $HostName
}
