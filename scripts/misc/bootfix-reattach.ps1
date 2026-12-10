# SPDX-License-Identifier: GPL-2.0-or-later
param([int]$Timeout = 120)
if (-not $env:SUDO_PASS) { "ERROR: set the SUDO_PASS environment variable (WSL sudo password)"; exit 1 }
$u = "C:\Program Files\usbipd-win\usbipd.exe"
& $u attach --wsl --busid 10-1 2>&1 | Out-Null
Start-Sleep 1
"=== device state ==="; & $u list | Select-String '1f3a:efe8'
"=== starting background re-attach watcher (busid 10-1) ==="
$watcher = Start-Job -ScriptBlock {
  $u = "C:\Program Files\usbipd-win\usbipd.exe"
  $end = (Get-Date).AddSeconds(160)
  while ((Get-Date) -lt $end) {
    $l = (& $u list 2>$null | Select-String '10-1\s')
    if (-not $l -or ($l.Line -notmatch 'Attached')) {
      & $u attach --wsl --busid 10-1 2>&1 | Out-Null
    }
    Start-Sleep -Milliseconds 250
  }
}
Start-Sleep 1
"=== running bootfix (watcher survives the FEL->FES re-enumeration) ==="
wsl -d Debian -e bash -lc "CT=`$(find ~ -maxdepth 4 -type d -name CT_NandBoot 2>/dev/null | head -1); cd `"`$CT`"; echo ${env:SUDO_PASS} | sudo -S timeout $Timeout ./bootfix 2>&1 | tail -50; echo bootfix-rc=`${PIPESTATUS[0]}"
"=== stopping watcher ==="
Stop-Job $watcher -ErrorAction SilentlyContinue; Remove-Job $watcher -Force -ErrorAction SilentlyContinue
"=== done ==="
