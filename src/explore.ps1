# explore.ps1
# Loads the HR feed, role map, and directory, then compares one employee's groups. 

$hr = Import-Csv (Join-Path $PSScriptRoot '../data/hr-feed.csv')
$roles = Get-Content (Join-Path $PSScriptRoot '../config/role-map.json') -Raw | ConvertFrom-Json
$dir = Get-content (Join-Path $PSScriptRoot '../data/directory.json') -Raw | ConvertFrom-Json

Write-Host "HR Records: $($hr.Count)"
Write-Host "Directory accounts: $($dir.Count)"

$id = 'E1003'
$person = $hr | Where-Object EmployeeId -eq $id
$account = $dir | Where-Object EmployeeId -eq $id
$shouldHave = $roles.($person.JobTitle)

Write-Host " `nComparing groups for $($person.FirstName) $($person.LastName) ($id):"
Compare-Object $shouldHave $account.Groups