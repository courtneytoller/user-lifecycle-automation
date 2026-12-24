# User Lifecycle Automation

A PowerShell project that compares an HR export with a user directory and safely automates joiner, mover and leaver (JML) access changes.

## Why

When people join, change jobs or leave, their access has to change too. Done by hand, this is slow and error-prone: new hires wait for access, promoted employees keep old permissions, and former employees can stay enabled long after they leave. Those gaps are security risks. This project automates the routine changes and holds the risky ones for a person to approve.

## What it does

| Situation | Example | Action |
|---|---|---|
| No change | Groups already match the job title | Nothing |
| Joiner | New hire whose start date has arrived; no account yet | Create the account with role groups (automatic) |
| Future joiner | New hire starting next week | Create a **disabled** account; enable on start date (automatic) |
| Mover | Promoted to Finance Manager; missing new groups | Add routine groups automatically; **hold ERP-Approvers for approval** |
| Excess privilege | Help Desk Technician in Domain-Admins | **Hold for approval**: privileged groups are never changed automatically |
| Leaver | Terminated employee whose account is still enabled | Disable the account and remove all groups (automatic) |
| Bad HR data | Missing or unknown job title | Flag for HR. Never guess access |
| Orphan account | Account with no HR record (e.g., an old contractor) | Flag for security review |

## How it works

The project compares the **desired state** (the HR feed plus the role map) with the **current state** (the directory), and separates deciding from doing:

1. **Plan:** `Get-LifecyclePlan.ps1` reads the HR feed, role map and directory, and outputs a plan: one action per change needed. It never changes anything.
2. **Review:** a person reviews the plan, and can run a dry run (`-WhatIf`) to see exactly what would change.
3. **Apply:** `Invoke-LifecyclePlan.ps1` applies routine changes, holds privileged changes for approval, reports flags, and logs every change.

The HR feed is the source of truth and is only ever read. The directory is what gets changed.

## Safety features

- **Plan and apply are separate**, so changes can be reviewed before they happen.
- **Dry run:** `-WhatIf` shows every change without making any. `-Confirm` asks before each one.
- **Input validation:** missing files and invalid dates are rejected before any work starts.
- **Two kinds of failure:**
  - Run-level problems (a missing file, an unexpected error) stop the whole run.
  - Record-level problems (one person's bad data) are flagged, and everyone else is still processed.
- **Privileged groups** listed in `config/privileged-groups.json` are never changed automatically; they're held for human approval.
- **Disable, never delete:** every automatic change is reversible.
- **Idempotent:** running it again only applies what's new, and reports "Already up to date" when there's nothing to do.
- **Audit log:** every applied change is written to a timestamped log.

## Getting started

### Requirements

- PowerShell 7.4 or later
- Pester 5 or later (for tests)
- PSScriptAnalyzer (for linting)

```powershell
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser
```

### Usage

View the plan (changes nothing):

```powershell
.\src\Get-LifecyclePlan.ps1 | Format-Table
```

Dry run (shows what would change, changes nothing):

```powershell
$plan = .\src\Get-LifecyclePlan.ps1
.\src\Invoke-LifecyclePlan.ps1 -Plan $plan -WhatIf
```

Apply the plan, then review the log:

```powershell
.\src\Invoke-LifecyclePlan.ps1 -Plan $plan
Get-Content .\logs\lifecycle.log
```

See the plan as of a different date:

```powershell
.\src\Get-LifecyclePlan.ps1 -AsOf '2026-11-30' | Format-Table
```

Both scripts have built-in help:

```powershell
Get-Help .\src\Invoke-LifecyclePlan.ps1 -Full
```

## Testing

Run the linter and the tests:

```powershell
Invoke-ScriptAnalyzer -Path ./src -Recurse
Invoke-Pester ./tests -Output Detailed
```

There are 17 Pester tests:

- **Plan tests (9):** one per scenario, plus a rule that every action has a known name. They use a fixed date so results never change.
- **Apply tests (8):** the safety promises. A dry run changes nothing, the original data is never edited, privileged groups are never changed, leavers are disabled, joiners are created, every change is logged, and a second run changes nothing. They run in a temporary folder and never touch real files.

GitHub Actions runs the linter and all tests automatically on every pull request.

## Project structure

```
.github/workflows/ci.yml        CI: runs linting and tests on every pull request
.vscode/settings.json           Shared editor settings (formatting on save)
config/role-map.json            Which groups each job title gets
config/privileged-groups.json   Groups that always need human approval
data/hr-feed.csv                Sample HR export: desired state (fictional)
data/directory.json             Sample directory: current state (fictional)
src/Get-LifecyclePlan.ps1       Compares HR with the directory; outputs a plan
src/Invoke-LifecyclePlan.ps1    Applies the plan safely; supports -WhatIf
tests/                          Pester tests for both scripts
```

`logs/` and `out/` are created when you run the apply script and are ignored by git.

## Notes and limitations

- Uses fictional sample data and a JSON file in place of a real directory.
- In production, the apply steps would call Active Directory cmdlets (`New-ADUser`, `Add-ADGroupMember`, `Remove-ADGroupMember`, `Disable-ADAccount`). Comments in the script mark where each would go.
- New accounts use the employee ID as the username, for practice only.
- Privileged changes and flags are reported, not completed; a person handles them.
- Built as a learning project to practice PowerShell automation.

## License

MIT. See [LICENSE](LICENSE).
