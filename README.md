# Cowork Windows Doctor

One double-click tells you why Claude Cowork won't start on a Windows PC, and what to change.

Built from a real setup, December 2026: a new desktop where Cowork could not run commands and OneDrive opened and closed by itself. Two Windows settings were behind it: Virtual Machine Platform was off, and a policy blocked OneDrive. The other checks cover settings that can cause the same trouble; they did not fail on that PC.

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
| Windows features | Virtual Machine Platform, Hypervisor Platform, hypervisor launch type | The workspace needs Virtual Machine Platform. It was off on the PC this was built on |
| Policy | OneDrive block (`DisableFileSyncNGSC`), Microsoft-account block, sign-in services | With the block set, OneDrive starts and quits at once. Disabled sign-in services can stop a Microsoft account from working |
| Resources | Free space on the system drive, memory | First run downloads about 10 GB; the VM uses up to 4 GB of memory |
| Claude app | Installed, size of workspace disk files | Spot a workspace disk close to its limit, 10 GB by default |
| Unattended | Sleep, automatic sign-in after updates, Claude at startup, pending restart | Scheduled tasks need the PC awake and signed in |

## What Fix.ps1 can change

| Switch | Change |
|---|---|
| `-EnableVmFeatures` | Turns on Virtual Machine Platform and Hypervisor Platform (restart needed) |
| `-UnblockOneDrive` | Removes `DisableFileSyncNGSC` |
| `-RestoreSignInServices` | Sets `wlidsvc` and `TokenBroker` from Disabled to Manual. Does not start them |
| `-NoSleep` | Never sleep when plugged in |
| `-All` | All of the above |

Nothing else. Every change is printed and written to `fix-log.txt`. A change that fails is written there as FAILED, and the script ends with exit code 1.

## Tested on

| Where | What |
|---|---|
| One PC: Windows 11 Pro build 26300, Ryzen 9 9950X, 24 Dec 2026 | `Doctor.ps1` 0.1.0, as administrator: 15 passed, 1 warning, 0 blockers |
| GitHub's Windows Server 2022 and 2025 machines, on every push | `Doctor.ps1` and each switch of `Fix.ps1`, with the faults planted first. See `.github/workflows/windows.yml` |

`Fix.ps1` has not been run on a home PC. The two settings on the PC above were fixed with separate one-off scripts.

## Not affiliated

An independent community tool. Not made or endorsed by Anthropic.

## License

MIT
