# Get-LifecyclePlan.ps1
# Compares the HR feed (desired state) with the directory (current state)
# and decides what should happen for each employee. Makes NO changes.

<#
.SYNOPSIS
    Build a joiner/mover/leaver plan by comparing the HR feed with the directory.

.DESCRIPTION
    Reads the HR feed (desired state), the role map, and the directory (current state),
    then outputs one planned action per change needed. Makes NO changes

.PARAMETER HrFeedPath
    Path to the HR CSV export.

.PARAMETER DirectoryPath
    Path to the directory JSON snapshot.


.PARAMETER RoleMapPath
    Path to the role map JSON that defines which groups each job title gets.

.PARAMETER AsOf
    The date to treat as "today". Defaults to the current date.

.EXAMPLE
    .\src\Get-LifecyclePlan.ps1

.EXAMPLE
    .\src\Get-LifecyclePlan.ps1 -AsOf '2026-11-30'

#>
[CmdletBinding()]

param(
    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$HrFeedPath = (Join-Path $PSScriptRoot '../data/hr-feed.csv'),

    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$DirectoryPath = (Join-Path $PSScriptRoot '../data/directory.json'),

    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$RoleMapPath = (Join-Path $PSScriptRoot '../config/role-map.json'),

    [datetime]$AsOf = (Get-Date).Date
)

$ErrorActionPreference = 'Stop'

# --- Helper: build one plan card with a consistent shape ---
function New-PlanItem {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Only builds an object in memory; changes nothing.')]
    param (
        [Parameter(Mandatory)][string]$EmployeeId,
        [Parameter(Mandatory)][string]$Action,
        [Parameter(Mandatory)][string]$Detail,
        [string[]]$Groups = @()
    )
    [pscustomobject]@{ EmployeeId = $EmployeeId; Action = $Action; Groups = $Groups; Detail = $Detail }
}

# --- Load the data ---
$hr = Import-Csv $HrFeedPath
$roles = Get-Content $RoleMapPath -Raw | ConvertFrom-Json
$dir = Get-Content $DirectoryPath -Raw | ConvertFrom-Json



# --- Decide what to do for each person in HR ---
$plan = foreach ($person in $hr) {
    $id = $person.EmployeeId

    # Step 1: Look up their account (may be $null, and that's OK)
    $account = $dir | Where-Object EmployeeId -EQ $id

    #Step 2: Leavers come first. Most urgent, and needs no other data.
    if ($person.Status -eq 'Terminated') {
        if ($null -ne $account -and $account.Enabled) {
            New-PlanItem -EmployeeId $id -Action 'Disable' -Detail 'Terminated: disable account and remove all groups'
        }
        continue
    }

    # Step 3: Missing job title
    if ([string]::IsNullOrWhiteSpace($person.JobTitle)) {
        New-PlanItem -EmployeeId $id -Action 'FlagHR' -Detail 'Missing job title'
        continue
    }

    # Steps 4 and 5: Look up the groups for this job. Nothing found means an unknown title.
    $shouldHave = $roles.($person.JobTitle)
    if ($null -eq $shouldHave) {
        New-PlanItem -EmployeeId $id -Action 'FlagHR' -Detail "Unknown job title: $($person.JobTitle)"
        continue
    }

    # Step 5b: Start date must be a real date
    try {
        $startDate = [datetime]$person.StartDate
    }
    catch {
        New-PlanItem -EmployeeId $id -Action 'FlagHR' -Detail "Invalid start date: '$($person.StartDate)'"
        continue
    }

    #Step 6: No account means a joiner. Future start dates get a disabled account.
    if ($null -eq $account) {
        $groupList = $shouldHave -join ', '
        if ($startDate -gt $AsOf) {
            New-PlanItem -EmployeeId $id -Action 'PreProvision' -Groups $shouldHave -Detail "Create DISABLED account with groups: $groupList. Enable on $($startDate.ToString('yyyy-MM-dd'))"
        }
        else {
            New-PlanItem -EmployeeId $id -Action 'Create' -Groups $shouldHave -Detail "Create account with groups: $groupList"
        }

        continue
    }

    # Step 7: Compare should-have vs. has
    $differences = Compare-Object $shouldHave $account.Groups
    if ( -not $differences) {
        New-PlanItem -EmployeeId $id -Action 'NoChange' -Detail 'Groups match role'
        continue
    }
    foreach ($diff in $differences) {
        if ($diff.SideIndicator -eq '<=') {
            New-PlanItem -EmployeeId $id -Action 'AddGroup' -Groups $diff.InputObject -Detail "Add $($diff.InputObject)"
        }
        else {
            New-PlanItem -EmployeeId $id -Action 'RemoveGroup' -Groups $diff.InputObject -Detail "Remove $($diff.InputObject)"
        }
    }
}

# --- After the loop: accounts with no HR record (orphans) ---
$orphans = foreach ($account in $dir) {
    if ($hr.EmployeeId -notcontains $account.EmployeeId) {
        New-PlanItem -EmployeeId $account.EmployeeId -Action 'FlagOrphan' -Detail "Account '$($account.Username)' has no HR record"
    }
}

#--- Show the plan ---
@($plan) + @($orphans)
