# Get-LifecyclePlan.ps1
# Compares the HR feed (desired state) with the directory (current state
# and decides what should happen for each employee. Makes NO changes.

# --- Errors Stop Everything ---
$ErrorActionPreference = 'Stop'

# --- Load the data ---
$hr = Import-Csv (Join-Path $PSScriptRoot '../data/hr-feed.csv')
$roles = Get-Content (Join-Path $PSScriptRoot '../config/role-map.json') -Raw | ConvertFrom-json
$dir = Get-Content (Join-Path $PSScriptRoot '../data/directory.json') -Raw | ConvertFrom-json

# --- Decide what to do for each person in HR ---
$plan = foreach ($person in $hr){
    $id = $person.EmployeeId

    # Step 1: Look up their account (may be $null, and that's OK)
    $account = $dir | Where-Object EmployeeId -eq $id
    
    #Step 2: Leavers come first. Nost urgent, and needs no other data.
    if($person.Status -eq 'Terminated'){
        if($null -ne $account -and $account.Enabled){
            [pscustomobject]@{ EmployeeId = $id; Action = 'Disable'; Detail = 'Terminated: disable account and remove all groups'}
        }
        continue
    }

    # Step 3: Missing job title
    if([string]:: IsNullOrWhiteSpace($person.JobTitle)){
        [pscustomobject]@{ EmployeeId = $id; Action = 'FlagHR'; Detail = 'Missing job title' }
        continue
    }

    # Steps 4 and 5: Look up the groups for this job. Nothing found means an unknown title.
    $shouldHave = $roles.($person.JobTitle)
    if($null -eq $shouldhave){
        [pscustomobject]@{ EmployeeId = $id; Action = 'FlagHR'; Detail = "Unknown job title: $($person.JobTitle)"}
        continue
    }

    #Step 6: No account means a joiner
    if($null -eq $account){
        [pscustomobject]@{ EmployeeId = $id; Action = 'Create'; Detail = "Create account with groups: $($shouldHave -join ', ')"}
        continue
    }

    # Step 7: Compare should-have vs. has
    $differences = Compare-Object $shouldHave $account.groups
    if( -not $differences){
        [pscustomobject]@{ EmployeeId = $id; Action = 'NoChange'; Detail = 'Groups match role'}
        continue
    }
    foreach($diff in $differences){
        if ($diff.SideIndicator -eq '<='){
            [pscustomobject]@{ EmployeeId = $id; Action = 'AddGroup'; Detail = $diff.InputObject}
        }
        else{
            [pscustomobject]@{ EmployeeId = $id; Action = 'RemoveGroup'; Detail = $diff.InputObject}
        }
    }
}

# --- After the loop: accounts with no HR record (orphans) ---
$orphans = foreach($account in $dir){
    if($hr.EmployeeId -notcontains $account.EmployeeId){
        [pscustomobject]@{ EmployeeId = $account.EmployeeId; Action = 'FlagHR'; Detail = "Account '$($account.Username)' has no HR record"}
    }
}

#--- Show the plan ---
@($plan) + @($orphans) | Format-Table -AutoSize