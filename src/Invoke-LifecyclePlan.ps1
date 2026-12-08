<#
.SYNOPSIS
    Applies a lifecycle plan to a copy of the directory, safely.

.DESCRIPTION
    Takes the plan from Get-Lifecycle.ps1 and applies routine changes.
    Changes involving privileged groups are skipped and reported for human approval,
    Flags are reported for review. Every applied change is written to a log.
    Supports - WhatIf (dry run) and -Confirm (ask before each change).
    Practice version: reads the directory JSON and saves the results to a separate
    output file. If never edits the original sample data.

.PARAMETER Plan
    The plan items produced by Get-Lifecycle.ps1

.PARAMETER DirectoryPath
     The directory snapshot to apply changes to.

.PARAMETER PrivilegedGroupsPath
    JSON list of groups that always need human approval.

.PARAMETER OutputPath
     Where to save the directory after changes.

.PARAMETER Log Path
    $plan = .\src\Get-LifecyclePlan.ps1
    .\src\Invoke-LifecyclePlan.ps1 -Plan $plan -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [object[]]$Plan,

    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$DirectoryPath = (Join-Path $PSScriptRoot '../data/directory.json'),

    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$PrivilegedGroupsPath = (Join-Path $PSScriptRoot '../config/privileged-groups.json'),

    [string]$OutputPath = (Join-Path $PSScriptRoot '../out/directory.after.json'),

    [string]$LogPath = (Join-Path $PSScriptRoot '../logs/lifecycle.log')
)

$ErrorActionPreference = 'Stop'

# -- Helper: add a timestamped line to the log (skipped during a dry run) ---
function Write-LifecycleLog {
    param([string]$Message)
    if (-not $WhatIfPreference) {
        $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
        Add-Content -Path $LogPath -Value $line -WhatIf:$false
    }
}

#--- Setup ---
$directory = @(Get-Content $DirectoryPath -Raw | ConvertFrom-Json)
$privileged = Get-Content $PrivilegedGroupsPath -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Path (Split-Path $OutputPath), (Split-Path $LogPath) -Force -WhatIf:$false | Out-Null

$applied = 0
$needsReview = 0

#--- Apply each plan item ---
foreach ($item in $Plan) {
    $id = $item.EmployeeId
    $account = $directory | Where-Object EmployeeId -EQ $id
    if ($item.Action -eq 'NoChange') {
        continue
    }
    elseif ($item.Action -in 'FlagHR', 'FlagOrphan') {
        # Never automatic: a person must look into these
        Write-Warning "$id needs review: $($item.Detail)"
        Write-LifecycleLog "NEEDS REVIEW $id $($item.Detail)"
        $needsReview++
    }
    elseif ($item.Action -in 'AddGroup', 'RemoveGroup') {
        $group = $item.Groups[0]

        if ($privileged -contains $group) {
            # Privileged groups always need a human
            Write-Warning "$id needs approval: $($item.Action) $group (privileged group)"
            Write-LifecycleLog "NEEDS APPROVAL $id $($item.Action) $group"
            $needsReview++
        }
        elseif ($item.Action -eq 'AddGroup') {
            if ($account.Groups -contains $group) { continue } # Already done (idempotent)
            if ($PSCmdlet.ShouldProcess($account.Username, "Add to group $group")) {
                # Real world: Add-ADGroupMember -Identity $group -Members $account.Username
                $account.Groups = @($account.Groups) + $group
                Write-LifecycleLog "APPLIED $id Added to $group"
                $applied++
            }
        }
        else {
            if ($account.Groups -notcontains $group) { continue } # Already done (idempotent)
            if ($PSCmdlet.ShouldProcess($account.Username, "Remove from group $group")) {
                # Real world: Remove-ADGroupMember -Identity $group -Members $account.Username
                $account.Groups = @($account.Groups | Where-Object { $_ -ne $group })
                Write-LifecycleLog "APPLIED $id Removed from $group"
                $applied++
            }
        }
    }
    elseif ($item.Action -eq 'Disable') {
        if (-not $account.Enabled) { continue }  # Already done (idempotent)
        if ($PSCmdlet.ShouldProcess($account.Username, 'Disable account and remove all groups')) {
            # Real world: Disable-ADAccount, then Remove-ADGroupMember for each group
            $removed = $account.Groups -join ', '
            $account.Enabled = $false
            $account.Groups = @()
            Write-LifecycleLog "APPLIED $id Disabled; removed groups: $removed"
            $applied++
        }
    }
    elseif ($item.Action -in 'Create', 'PreProvision') {
        if ($null -ne $account) { continue }  # Already exists (idempotent)

        # Split the role's groups into routine vs. privileged
        $standard = @($item.Groups | Where-Object { $privileged -notcontains $_ })
        $held = @($item.Groups | Where-Object { $privileged -contains $_ })
        $enabled = $item.Action -eq 'Create' # PreProvision means disabled

        if ($PSCmdlet.ShouldProcess($id, "$($item.Action) account")) {
            # Real world: New-ADUser ... -Enabled $enabled, then Add-ADGroupMember
            $directory += [pscustomobject]@{ EmployeeId = $id; Username = $id.ToLower(); Enabled = $enabled; Groups = $standard }
            Write-LifecycleLog "APPLIED $id  $($item.Action): enabled=$enabled; groups: $($standard -join ', ')"
            $applied++

        }
        foreach ($group in $held) {
            Write-Warning "$id needs approval: AddGroup $group (privileged group)"
            Write-LifecycleLog "NEEDS APPROVAL $id AddGroup $group"
            $needsReview++
        }

    }
    else {
        # Never ignore an instruction we don't understand
        throw "Unknown plan action '$($item.Action)' for $id"
    }
}

# --- Save and Summarize --
if (-not $WhatIfPreference) {
    ConvertTo-Json -InputObject $directory -Depth 5 | Set-Content -Path $OutputPath
    Write-LifecycleLog "RUN COMPLETE applied=$applied  needsReview=$needsReview"
}

if ($WhatIfPreference) { $status = 'Dry run: no changes made' }
elseif ($applied -eq 0) { $status = 'Already up to date' }
else { $status = 'Changes applied' }

[pscustomobject]@{ Status = $status; Applied = $applied; NeedsReview = $needsReview }
