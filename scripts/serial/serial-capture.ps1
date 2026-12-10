# SPDX-License-Identifier: GPL-2.0-or-later
param(
  [string]$Port = "COM21",
  [int]$Baud = 115200,
  [int]$Seconds = 75,
  [string]$Log = "$env:USERPROFILE\Documents\Cubietruck\serial-boot.log"
)
try {
  $sp = New-Object System.IO.Ports.SerialPort $Port,$Baud,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
  $sp.ReadTimeout = 400
  $sp.Open()
} catch {
  "ERROR: could not open $Port -> $($_.Exception.Message)"
  "(Is your serial terminal / PuTTY still holding COM21? Close it and retry.)"
  exit 1
}
"=== capturing $Port @ $Baud for $Seconds s (power-cycle the board now) ==="
$sw = [System.IO.StreamWriter]::new($Log, $false)
$end = (Get-Date).AddSeconds($Seconds)
while ((Get-Date) -lt $end) {
  try {
    $chunk = $sp.ReadExisting()
    if ($chunk.Length -gt 0) { [Console]::Write($chunk); $sw.Write($chunk); $sw.Flush() }
    else { Start-Sleep -Milliseconds 80 }
  } catch { Start-Sleep -Milliseconds 80 }
}
$sw.Close(); $sp.Close()
"`n=== capture finished -> $Log ==="
