# Cowork Windows Doctor

One double-click tells you why Claude Cowork won't start on a Windows PC, and what to change.

Built from a real setup: a new desktop where Cowork could not run commands, OneDrive opened and closed by itself, and the PC slept through scheduled tasks. Every check below caught something real on that machine or appears in public Cowork issue reports.

## Use

1. Download this repo (green **Code** button > **Download ZIP**) and unzip it.
2. Double-click **Run-Doctor.bat** and click **Yes** on the Windows prompt.
3. Read the list. Red items block Cowork. Yellow items are worth fixing.

The check is **read-only**. It writes one file, `doctor-report.json`, next to itself.

To apply fixes, run PowerShell as administrator in this folder:

```powershell
.\Fix.ps1 -WhatIf -All      # show what would change
.\Fix.ps1 -EnableVmFeatures # or name only the fixes you want
```

## What it checks

| Area | Check | Why it matters |
|---|---|---|
| Windows | Version and build | Cowork needs Windows 10 build 19041 or later |
| Virtualisation | Firmware virtualisation (SVM / VT-x), hypervisor running | The workspace is a VM |
| Windows features | Virtual Machine Platform, Hypervisor Platform, hypervisor launch type | Off by default on some installs; often switched off by "debloat" scripts |
| Policy | OneDrive block (`DisableFileSyncNGSC`), Microsoft-account block, sign-in services | OneDrive starts and quits at once; sign-in drops with 0x8004def4 |
| Resources | Free space on the system drive, memory | First run downloads about 10 GB; the VM uses up to 4 GB of memory |
| Claude app | Installed, size of workspace disk files | Spot a workspace disk close to its 10 GB cap |
| Unattended | Sleep, automatic sign-in after updates, Claude at startup, pending restart | Scheduled tasks need the PC awake and signed in |

## What Fix.ps1 can change

| Switch | Change |
|---|---|
| `-EnableVmFeatures` | Turns on Virtual Machine Platform and Hypervisor Platform (restart needed) |
| `-UnblockOneDrive` | Removes `DisableFileSyncNGSC=1` |
| `-RestoreSignInServices` | Sets `wlidsvc` and `TokenBroker` from Disabled to Manual |
| `-NoSleep` | Never sleep when plugged in |
| `-All` | All of the above |

Nothing else. Every change is printed and written to `fix-log.txt`.

## Tested on

Windows 11 Pro build 26300 (Ryzen 9 9950X desktop), run as administrator: 16 checks passed, 0 blockers. Before its fixes the same PC had 2 blockers (Virtual Machine Platform off, OneDrive blocked by policy) and a 15-minute sleep timer.

## Not affiliated

An independent community tool. Not made or endorsed by Anthropic.

## License

MIT
