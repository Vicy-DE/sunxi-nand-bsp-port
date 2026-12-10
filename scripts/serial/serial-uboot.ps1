# SPDX-License-Identifier: GPL-2.0-or-later
param(
  [string]$Port = "COM21",
  [int]$Baud = 115200,
  [int]$InterruptSeconds = 30,   # spam window to catch the 1s autoboot
  [int]$CaptureSeconds = 75,     # capture after sending commands
  [string]$CmdFile = "",         # file with one u-boot command per line
  [string]$Log = "$env:USERPROFILE\Documents\Cubietruck\serial-uboot.log"
)
$ErrorActionPreference = "Stop"
$cmds = @()
if ($CmdFile -ne "" -and (Test-Path $CmdFile)) { $cmds = Get-Content $CmdFile }

$sp = New-Object System.IO.Ports.SerialPort $Port,$Baud,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
$sp.ReadTimeout = 300
$sp.WriteTimeout = 1000
$all = New-Object System.Text.StringBuilder
function Drain { try { $d = $sp.ReadExisting(); if ($d) { [void]$all.Append($d); Write-Host -NoNewline $d } } catch {} }

try {
  $sp.Open()
  Write-Host "=== serial-uboot: spamming SPACE to catch autoboot (bootdelay=1) ==="
  Write-Host ">>> POWER-CYCLE THE BOARD NOW <<<"
  $deadline = (Get-Date).AddSeconds($InterruptSeconds)
  $atPrompt = $false
  while ((Get-Date) -lt $deadline) {
    try { $sp.Write(" ") } catch {}
    Start-Sleep -Milliseconds 40
    Drain
    if ($all.ToString() -match "sun7i#") { $atPrompt = $true; break }
  }
  if (-not $atPrompt) {
    Write-Host "`n!!! never saw sun7i# prompt within $InterruptSeconds s !!!"
  } else {
    Write-Host "`n=== reached sun7i# prompt ==="
    Start-Sleep -Milliseconds 200
    $sp.Write("`r"); Start-Sleep -Milliseconds 400; Drain
    foreach ($c in $cmds) {
      if ($c.Trim() -eq "") { continue }
      Write-Host "`n>>> SEND: $c"
      $sp.Write($c); $sp.Write("`r")
      Start-Sleep -Milliseconds 700
      Drain
    }
  }
  Write-Host "`n=== capturing for $CaptureSeconds s ==="
  $cap = (Get-Date).AddSeconds($CaptureSeconds)
  while ((Get-Date) -lt $cap) { Drain; Start-Sleep -Milliseconds 200 }
} finally {
  if ($sp.IsOpen) { $sp.Close() }
  Set-Content -Path $Log -Value $all.ToString() -Encoding UTF8
  Write-Host "`n=== saved -> $Log ($($all.Length) bytes) ==="
}
