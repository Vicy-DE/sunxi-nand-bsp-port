# SPDX-License-Identifier: GPL-2.0-or-later
param(
  [string]$Port = "COM21",
  [int]$Baud = 115200,
  [int]$Seconds = 14,
  [string]$Send = "`r`n"
)
$sp = New-Object System.IO.Ports.SerialPort $Port,$Baud,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
$sp.ReadTimeout = 500
$sp.NewLine = "`n"
try {
  $sp.Open()
  Write-Host "=== probing $Port @ $Baud for $Seconds s ==="
  # send a few newlines / interrupts to wake a prompt
  for ($i=0; $i -lt 3; $i++) { $sp.Write($Send); Start-Sleep -Milliseconds 300 }
  $deadline = (Get-Date).AddSeconds($Seconds)
  $buf = ""
  while ((Get-Date) -lt $deadline) {
    try { $buf += $sp.ReadExisting() } catch {}
    # keep nudging mid-window in case a prompt needs a keypress
    if (((Get-Date).Second % 4) -eq 0) { $sp.Write("`r") }
    Start-Sleep -Milliseconds 250
  }
  Write-Host "----- received -----"
  Write-Host $buf
  Write-Host "----- end ($($buf.Length) bytes) -----"
} finally {
  if ($sp.IsOpen) { $sp.Close() }
}
