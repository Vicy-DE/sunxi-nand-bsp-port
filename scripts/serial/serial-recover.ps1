# SPDX-License-Identifier: GPL-2.0-or-later
param(
  [string]$Port = "COM21",
  [int]$Baud = 115200,
  [string]$Log = "$env:USERPROFILE\Documents\Cubietruck\serial-recover.log",
  [int]$WaitSecs = 280
)
$sp = New-Object System.IO.Ports.SerialPort $Port,$Baud,([System.IO.Ports.Parity]::None),8,([System.IO.Ports.StopBits]::One)
$sp.ReadTimeout = 80
try { $sp.Open() } catch { "ERROR opening $Port : $($_.Exception.Message)"; exit 1 }
$sw = [System.IO.StreamWriter]::new($Log, $false)
$buf = ""
$gotPrompt = $false
"=== continuously sending SPACE until u-boot prompt appears (power-cycle the board any time in the next $WaitSecs s) ==="
$deadline = (Get-Date).AddSeconds($WaitSecs)
while ((Get-Date) -lt $deadline -and -not $gotPrompt) {
  # burst of spaces to reliably hit the 1s autoboot window
  for ($k = 0; $k -lt 6; $k++) { $sp.Write(" ") }
  Start-Sleep -Milliseconds 40
  try { $c = $sp.ReadExisting() } catch { $c = "" }
  if ($c.Length) {
    [Console]::Write($c); $sw.Write($c); $sw.Flush(); $buf += $c
    if ($buf.Length -gt 6000) { $buf = $buf.Substring($buf.Length - 3000) }
  }
  if ($buf -match "=>\s") { $gotPrompt = $true }
}
if ($gotPrompt) {
  "`n=== u-boot prompt hit -> injecting modprobe.blacklist=sunxi_nand ==="
  Start-Sleep -Milliseconds 500
  try { $sp.ReadExisting() | Out-Null } catch {}   # drain stray spaces
  $sp.Write("`r"); Start-Sleep -Milliseconds 300
  $sp.Write("setenv extraargs modprobe.blacklist=sunxi_nand`r"); Start-Sleep -Milliseconds 700
  $sp.Write("boot`r")
} else {
  "`n=== timed out without seeing the '=>' prompt ==="
}
$end = (Get-Date).AddSeconds(80)
while ((Get-Date) -lt $end) {
  try { $c = $sp.ReadExisting(); if ($c.Length) { [Console]::Write($c); $sw.Write($c); $sw.Flush() } else { Start-Sleep -Milliseconds 80 } }
  catch { Start-Sleep -Milliseconds 80 }
}
$sw.Close(); $sp.Close()
"`n=== recover done -> $Log ==="
