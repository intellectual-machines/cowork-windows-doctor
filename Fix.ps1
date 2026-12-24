<#
  Cowork Windows Doctor - Fix
  Applies only the fixes you name. Run as administrator. Each change is printed and logged.
  A change that fails is logged as FAILED, and the script then ends with exit code 1.

  Switches:
    -EnableVmFeatures      Turn on VirtualMachinePlatform and HypervisorPlatform (restart needed)
    -UnblockOneDrive       Remove DisableFileSyncNGSC=1 so OneDrive can run
    -RestoreSignInServices Set wlidsvc and TokenBroker from Disabled to Manual (does not start them)
    -NoSleep               Never sleep when plugged in (display can still turn off)
    -All                   All of the above
    -WhatIf                Show what would change, change nothing

  License: MIT
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
  [switch]$EnableVmFeatures,
  [switch]$UnblockOneDrive,
  [switch]$RestoreSignInServices,
  [switch]$NoSleep,
  [switch]$All,
  [string]$Log = (Join-Path $PSScriptRoot 'fix-log.txt')
)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host 'Run this as administrator (right-click > Run as administrator).' -ForegroundColor Red; exit 2 }
if ($All) { $EnableVmFeatures = $UnblockOneDrive = $RestoreSignInServices = $NoSleep = $true }
if (-not ($EnableVmFeatures -or $UnblockOneDrive -or $RestoreSignInServices -or $NoSleep)) {
  Write-Host 'Nothing selected. Use -All or name the fixes, for example: Fix.ps1 -EnableVmFeatures -UnblockOneDrive'; exit 0
}

function Log([string]$m) { $line = "{0}  {1}" -f (Get-Date -Format s), $m; Write-Host $line; Add-Content -Path $Log -Value $line }
$ErrorActionPreference = 'Stop'   # so a failed change lands in its catch block, never in the success line
$restart = $false
$failed = $false

if ($EnableVmFeatures) {
  foreach ($f in 'VirtualMachinePlatform','HypervisorPlatform') {
    try {
      $s = (Get-WindowsOptionalFeature -Online -FeatureName $f).State
      if ($s -eq 'Enabled') { Log "$f already enabled"; continue }
      if ($PSCmdlet.ShouldProcess($f, 'Enable Windows feature')) {
        $r = Enable-WindowsOptionalFeature -Online -FeatureName $f -All -NoRestart
        if ($r.RestartNeeded) { $restart = $true }
        Log "$f enabled (restart needed: $($r.RestartNeeded))"
      }
    } catch { $failed = $true; Log "$f : FAILED, $($_.Exception.Message)" }
  }
}

if ($UnblockOneDrive) {
  foreach ($k in 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive','HKLM:\SOFTWARE\Wow6432Node\Policies\Microsoft\Windows\OneDrive') {
    $v = (Get-ItemProperty -Path $k -Name DisableFileSyncNGSC -ErrorAction SilentlyContinue).DisableFileSyncNGSC
    if ($null -eq $v) { Log "$k : no block"; continue }
    try {
      if ($PSCmdlet.ShouldProcess("$k\DisableFileSyncNGSC", 'Remove value')) {
        Remove-ItemProperty -Path $k -Name DisableFileSyncNGSC
        Log "$k : removed DisableFileSyncNGSC (was $v)"
      }
    } catch { $failed = $true; Log "$k : FAILED, $($_.Exception.Message)" }
  }
  Log 'Start OneDrive from the Start menu (not as administrator) to sign in.'
}

if ($RestoreSignInServices) {
  foreach ($svc in 'wlidsvc','TokenBroker') {
    $s = Get-Service $svc -ErrorAction SilentlyContinue
    if (-not $s) { Log "$svc not present"; continue }
    if ($s.StartType -ne 'Disabled') { Log "$svc already $($s.StartType)"; continue }
    try {
      if ($PSCmdlet.ShouldProcess($svc, 'Set startup type to Manual')) {
        Set-Service $svc -StartupType Manual
        Log "$svc : Disabled -> Manual"
      }
    } catch { $failed = $true; Log "$svc : FAILED, $($_.Exception.Message)" }
  }
}

if ($NoSleep) {
  try {
    if ($PSCmdlet.ShouldProcess('Active power plan', 'Sleep on AC = never')) {
      powercfg /change standby-timeout-ac 0 | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "powercfg exit code $LASTEXITCODE" }
      Log 'Sleep when plugged in: never'
    }
  } catch { $failed = $true; Log "Sleep when plugged in: FAILED, $($_.Exception.Message)" }
}

if ($restart) { Log 'Restart Windows to finish.' }
if ($failed) { Log 'Finished, but at least one change FAILED. See the lines above.'; exit 1 }
Log 'Done. Run Doctor.ps1 again to confirm.'
exit 0
