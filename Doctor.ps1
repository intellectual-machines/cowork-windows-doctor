<#
  Cowork Windows Doctor
  Read-only health check for running Claude Cowork on Windows.
  Checks virtualisation, Windows features, OneDrive policy blocks, disk, memory,
  the Claude app, power and restart settings. Changes nothing.

  Usage:  powershell -ExecutionPolicy Bypass -File Doctor.ps1 [-Json report.json] [-NoPause]
  License: MIT
#>
[CmdletBinding()]
param(
  [string]$Json,
  [switch]$NoPause
)

$ErrorActionPreference = 'SilentlyContinue'
$results = New-Object System.Collections.ArrayList
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

function Add-Result {
  param([string]$Area, [string]$Check, [ValidateSet('PASS','WARN','FAIL','INFO')][string]$Status, [string]$Detail, [string]$Fix = '')
  [void]$results.Add([pscustomobject]@{ Area = $Area; Check = $Check; Status = $Status; Detail = $Detail; Fix = $Fix })
}

# ---------- Windows ----------
$os = Get-CimInstance Win32_OperatingSystem
$build = [int]$os.BuildNumber
if ($build -ge 19041) { Add-Result 'Windows' 'Version' 'PASS' "$($os.Caption) build $build" }
else { Add-Result 'Windows' 'Version' 'FAIL' "$($os.Caption) build $build" 'Cowork needs Windows 10 build 19041 (2004) or later. Run Windows Update.' }

$arch = $env:PROCESSOR_ARCHITECTURE
Add-Result 'Windows' 'Architecture' 'INFO' $arch

# ---------- CPU virtualisation ----------
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cs  = Get-CimInstance Win32_ComputerSystem
if ($cs.HypervisorPresent) {
  Add-Result 'Virtualisation' 'Hypervisor running' 'PASS' 'A hypervisor is running, so firmware virtualisation is on.'
} elseif ($cpu.VirtualizationFirmwareEnabled) {
  Add-Result 'Virtualisation' 'Firmware (BIOS) virtualisation' 'PASS' "$($cpu.Name.Trim()): enabled in firmware"
} else {
  $hint = if ($cpu.Manufacturer -match 'AMD') { 'Turn on SVM Mode in the BIOS (often OC or Advanced > CPU Configuration).' } else { 'Turn on Intel VT-x / Virtualization Technology in the BIOS.' }
  Add-Result 'Virtualisation' 'Firmware (BIOS) virtualisation' 'FAIL' "$($cpu.Name.Trim()): disabled in firmware" $hint
}

# ---------- Windows features ----------
function Get-FeatureState([string]$name) {
  $f = Get-WindowsOptionalFeature -Online -FeatureName $name
  if ($f) { return [string]$f.State }
  $line = (dism /online /get-featureinfo /featurename:$name 2>$null) | Select-String -Pattern '^State'
  if ($line) { return ($line.ToString() -replace '.*:\s*','') }
  return 'Unknown'
}
foreach ($feat in @(
    @{ Name = 'VirtualMachinePlatform'; Need = $true;  Why = 'Required by the Cowork workspace VM.' },
    @{ Name = 'HypervisorPlatform';     Need = $false; Why = 'Helps some VM setups; harmless to enable.' })) {
  $state = Get-FeatureState $feat.Name
  if ($state -eq 'Enabled') { Add-Result 'Windows features' $feat.Name 'PASS' 'Enabled' }
  elseif ($state -eq 'Unknown' -and -not $isAdmin) { Add-Result 'Windows features' $feat.Name 'WARN' 'Could not read (run as administrator for this check).' }
  elseif ($feat.Need) { Add-Result 'Windows features' $feat.Name 'FAIL' "$state. $($feat.Why)" 'Run Fix.ps1 -EnableVmFeatures (as admin), then restart.' }
  else { Add-Result 'Windows features' $feat.Name 'INFO' "$state. $($feat.Why)" }
}

$hlt = (bcdedit /enum '{current}' 2>$null) | Select-String -Pattern 'hypervisorlaunchtype'
if ($hlt -and $hlt.ToString() -match 'Off') {
  Add-Result 'Windows features' 'Hypervisor launch type' 'FAIL' 'hypervisorlaunchtype is Off' 'As admin: bcdedit /set hypervisorlaunchtype auto, then restart.'
} elseif ($hlt) { Add-Result 'Windows features' 'Hypervisor launch type' 'PASS' ($hlt.ToString().Trim()) }

# ---------- Policy blocks (common after shop "debloat" scripts) ----------
$odKeys = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive','HKLM:\SOFTWARE\Wow6432Node\Policies\Microsoft\Windows\OneDrive'
$odBlocked = @()
foreach ($k in $odKeys) {
  $v = (Get-ItemProperty -Path $k -Name DisableFileSyncNGSC).DisableFileSyncNGSC
  if ($v -eq 1) { $odBlocked += $k }
}
if ($odBlocked.Count) { Add-Result 'Policy' 'OneDrive allowed' 'FAIL' ("Blocked by DisableFileSyncNGSC=1 in: " + ($odBlocked -join '; ')) 'Run Fix.ps1 -UnblockOneDrive (as admin). OneDrive opens then closes by itself while this is set.' }
else { Add-Result 'Policy' 'OneDrive allowed' 'PASS' 'No OneDrive block policy' }

$noMsa = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name NoConnectedUser).NoConnectedUser
if ($noMsa -ge 1) { Add-Result 'Policy' 'Microsoft account sign-in' 'WARN' "NoConnectedUser=$noMsa blocks Microsoft accounts" 'Ask whoever set up the PC; OneDrive and Store sign-in can fail.' }
else { Add-Result 'Policy' 'Microsoft account sign-in' 'PASS' 'Not blocked' }

foreach ($svc in 'wlidsvc','TokenBroker') {
  $s = Get-Service $svc
  if (-not $s) { continue }
  if ($s.StartType -eq 'Disabled') { Add-Result 'Policy' "Service $svc" 'FAIL' "$($s.DisplayName) is Disabled" 'Run Fix.ps1 -RestoreSignInServices (as admin).' }
  else { Add-Result 'Policy' "Service $svc" 'PASS' "$($s.DisplayName): $($s.StartType)" }
}

# ---------- Resources ----------
$sysDrive = $env:SystemDrive
$disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sysDrive'"
$freeGB = [math]::Round($disk.FreeSpace / 1GB, 1)
if ($freeGB -ge 20) { Add-Result 'Resources' "Free space on $sysDrive" 'PASS' "$freeGB GB free" }
elseif ($freeGB -ge 10) { Add-Result 'Resources' "Free space on $sysDrive" 'WARN' "$freeGB GB free (20 GB+ recommended)" 'Free up space; the workspace downloads about 10 GB on first run.' }
else { Add-Result 'Resources' "Free space on $sysDrive" 'FAIL' "$freeGB GB free" 'Cowork needs about 10 GB to set up and 20 GB+ to run comfortably.' }

$ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
if ($ramGB -ge 16) { Add-Result 'Resources' 'Memory' 'PASS' "$ramGB GB" }
elseif ($ramGB -ge 8) { Add-Result 'Resources' 'Memory' 'WARN' "$ramGB GB (16 GB recommended; the VM uses up to 4 GB)" }
else { Add-Result 'Resources' 'Memory' 'FAIL' "$ramGB GB" '8 GB is the minimum.' }

# ---------- Claude app ----------
$pkg = Get-AppxPackage -Name '*Claude*' | Select-Object -First 1
$sq  = Test-Path "$env:LOCALAPPDATA\AnthropicClaude"
if ($pkg) { Add-Result 'Claude app' 'Installed' 'PASS' "$($pkg.Name) $($pkg.Version) (MSIX)" }
elseif ($sq) { Add-Result 'Claude app' 'Installed' 'PASS' 'Installed (classic installer)' }
else { Add-Result 'Claude app' 'Installed' 'WARN' 'Claude desktop app not found' 'Install from claude.ai/download.' }

$bundleRoots = @()
if ($pkg) { $bundleRoots += Join-Path $env:LOCALAPPDATA ("Packages\" + $pkg.PackageFamilyName + "\LocalCache") }
$bundleRoots += "$env:APPDATA\Claude"
$vmBytes = 0
foreach ($r in $bundleRoots) {
  if (Test-Path $r) {
    $vmBytes += (Get-ChildItem $r -Recurse -File -Include *.vhdx,*.img,rootfs* | Measure-Object Length -Sum).Sum
  }
}
if ($vmBytes -gt 0) {
  $vmGB = [math]::Round($vmBytes / 1GB, 1)
  $st = if ($vmGB -ge 9) { 'WARN' } else { 'INFO' }
  Add-Result 'Claude app' 'Workspace disk files' $st "$vmGB GB of VM disk files on the device" 'If near 10 GB: Claude Settings > This computer > System > Storage, or Help > Troubleshooting > Free Up Cowork Disk Space.'
}

# ---------- Unattended running ----------
$sleepAC = (powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE 2>$null) | Select-String 'Current AC Power Setting Index'
if ($sleepAC) {
  $sec = [Convert]::ToInt32(($sleepAC.ToString() -replace '.*0x','0x'), 16)
  if ($sec -eq 0) { Add-Result 'Unattended' 'Sleep when plugged in' 'PASS' 'Never' }
  else { Add-Result 'Unattended' 'Sleep when plugged in' 'WARN' ("After {0} min. Scheduled tasks stop while the PC sleeps." -f [math]::Round($sec/60)) 'Run Fix.ps1 -NoSleep, or Settings > System > Power > Sleep > Never.' }
}

$sid = ([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value
$arso = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\UserARSO\$sid" -Name OptOut).OptOut
$arsoPol = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name DisableAutomaticRestartSignOn).DisableAutomaticRestartSignOn
if ($arsoPol -eq 1) { Add-Result 'Unattended' 'Sign in automatically after updates' 'WARN' 'Disabled by policy' 'Ask whoever manages the PC to allow automatic restart sign-on.' }
elseif ($arso -eq 1) { Add-Result 'Unattended' 'Sign in automatically after updates' 'WARN' 'Off: after an update restart the PC waits at the lock screen and apps do not start.' 'Settings > Accounts > Sign-in options > "Use my sign-in info to automatically finish setting up after an update".' }
elseif ($arso -eq 0) { Add-Result 'Unattended' 'Sign in automatically after updates' 'PASS' 'On' }
else { Add-Result 'Unattended' 'Sign in automatically after updates' 'INFO' 'Not recorded yet (Windows writes this once the setting is changed). Check: Settings > Accounts > Sign-in options > "Use my sign-in info to automatically finish setting up after an update".' }

$runKeys = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run')
$startupClaude = $false
foreach ($rk in $runKeys) { $p = Get-ItemProperty $rk; if ($p.PSObject.Properties.Name -match 'Claude') { $startupClaude = $true } }
$startupTask = Get-ChildItem 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData' | Where-Object { $_.PSChildName -match 'Claude' }
foreach ($t in $startupTask) { Get-ChildItem $t.PSPath | ForEach-Object { if ((Get-ItemProperty $_.PSPath -Name State).State -eq 2) { $startupClaude = $true } } }
if ($startupClaude) { Add-Result 'Unattended' 'Claude starts at sign-in' 'PASS' 'On' }
else { Add-Result 'Unattended' 'Claude starts at sign-in' 'WARN' 'Not found in startup apps' 'Settings > Apps > Startup > Claude > On.' }

$pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
if ($pending) { Add-Result 'Unattended' 'Pending restart' 'WARN' 'Windows is waiting to restart' 'Restart now while you are at the PC, rather than letting it happen while you are away.' }
else { Add-Result 'Unattended' 'Pending restart' 'PASS' 'None' }

# ---------- Output ----------
$order = @{ FAIL = 0; WARN = 1; PASS = 2; INFO = 3 }
$color = @{ FAIL = 'Red'; WARN = 'Yellow'; PASS = 'Green'; INFO = 'Gray' }
Write-Host ''
Write-Host 'Cowork Windows Doctor' -ForegroundColor Cyan
Write-Host ("Run as administrator: {0}" -f $isAdmin)
Write-Host ''
foreach ($r in $results) {
  Write-Host ("[{0}] " -f $r.Status) -ForegroundColor $color[$r.Status] -NoNewline
  Write-Host ("{0} / {1}: {2}" -f $r.Area, $r.Check, $r.Detail)
  if ($r.Fix -and $r.Status -in @('FAIL','WARN')) { Write-Host ("       Fix: {0}" -f $r.Fix) -ForegroundColor DarkGray }
}
$f = @($results | Where-Object Status -eq 'FAIL').Count
$w = @($results | Where-Object Status -eq 'WARN').Count
Write-Host ''
if ($f -eq 0 -and $w -eq 0) { Write-Host 'All clear. Cowork should run on this PC.' -ForegroundColor Green }
elseif ($f -eq 0) { Write-Host "No blockers. $w warning(s) worth a look." -ForegroundColor Yellow }
else { Write-Host "$f blocker(s), $w warning(s). Fix the red items first." -ForegroundColor Red }

if ($Json) {
  $report = [pscustomobject]@{
    tool = 'cowork-windows-doctor'; version = '0.1.1'; ranAt = (Get-Date).ToString('s'); admin = $isAdmin
    summary = [pscustomobject]@{ fail = $f; warn = $w }
    results = ($results | Sort-Object { $order[$_.Status] })
  }
  $jsonText = $report | ConvertTo-Json -Depth 5
  [System.IO.File]::WriteAllText($Json, $jsonText, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host "Report saved: $Json"
}
if (-not $NoPause -and $Host.Name -eq 'ConsoleHost') { Write-Host ''; Read-Host 'Press Enter to close' | Out-Null }
exit ([int]($f -gt 0))
