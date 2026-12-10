# SPDX-License-Identifier: GPL-2.0-or-later
param(
  [string]$Port = "COM21",
  [int]$Baud = 115200,
  [int]$ReadSeconds = 10,
  [string]$CmdFile = ""
)
$sp = New-Object System.IO.Ports.SerialPort $Port,$Baud,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
$sp.ReadTimeout = 300
$all = New-Object System.Text.StringBuilder
function Drain { try { $d=$sp.ReadExisting(); if($d){[void]$all.Append($d); Write-Host -NoNewline $d} } catch {} }
try {
  $sp.Open()
  $sp.Write("`r"); Start-Sleep -Milliseconds 500; Drain
  foreach($c in (Get-Content $CmdFile)){
    if($c.Trim() -eq ""){continue}
    $sp.Write($c); $sp.Write("`r")
    Start-Sleep -Milliseconds 1500; Drain
  }
  $deadline=(Get-Date).AddSeconds($ReadSeconds)
  while((Get-Date) -lt $deadline){ Drain; Start-Sleep -Milliseconds 200 }
} finally { if($sp.IsOpen){$sp.Close()} }
