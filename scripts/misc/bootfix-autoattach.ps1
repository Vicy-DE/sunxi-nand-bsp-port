# SPDX-License-Identifier: GPL-2.0-or-later
param([int]$Timeout = 120)
if (-not $env:SUDO_PASS) { "ERROR: set the SUDO_PASS environment variable (WSL sudo password)"; exit 1 }
$u = "C:\Program Files\usbipd-win\usbipd.exe"
$line = (& $u list | Select-String '1f3a:efe8')
if (-not $line) { "ERROR: FEL device 1f3a:efe8 not present. Put the board in FEL (remove SD + power-cycle) and retry."; exit 1 }
$busid = ($line.Line.Trim() -split '\s+')[0]
$state = ($line.Line -split '\s+')[-1]
"FEL device busid=$busid state=$state"
if ($state -ne 'Shared' -and $state -ne 'Attached') {
  "binding (approve UAC if prompted)..."
  Start-Process -FilePath $u -ArgumentList 'bind','--busid',$busid -Verb RunAs -Wait -WindowStyle Hidden
  Start-Sleep 1
}
"=== starting usbipd auto-attach (background, re-attaches across FEL->FES re-enumeration) ==="
$aa = Start-Process -FilePath $u -ArgumentList 'attach','--wsl','--busid',$busid,'--auto-attach' -PassThru -WindowStyle Hidden
Start-Sleep 3
"=== running bootfix (writes boot0/boot1; auto-attach should survive the stage1->stage2 re-open) ==="
wsl -d Debian -e bash -lc "CT=`$(find ~ -maxdepth 4 -type d -name CT_NandBoot 2>/dev/null | head -1); cd `"`$CT`"; echo ${env:SUDO_PASS} | sudo -S timeout $Timeout ./bootfix 2>&1 | tail -45; echo bootfix-rc=`${PIPESTATUS[0]}"
"=== stopping auto-attach ==="
Stop-Process -Id $aa.Id -ErrorAction SilentlyContinue
& $u detach --busid $busid 2>&1 | Out-Null
"=== done ==="
