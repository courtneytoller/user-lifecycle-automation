Describe 'Invoke-LifecyclePlan' {

    BeforeAll {
        $planScript = Join-Path $PSScriptRoot '../src/Get-LifecyclePlan.ps1'
        $applyScript = Join-Path $PSScriptRoot '../src/Invoke-LifecyclePlan.ps1'
        $sampleDirectory = Join-Path $PSScriptRoot '../data/directory.json'
    }

    BeforeEach {
        #Every test gets a fresh output file and log in Pester's scratch folder
        $output = Join-Path $TestDrive 'directory.after.json'
        $log = Join-Path $TestDrive 'lifecycle.log'
        Remove-Item -Path $output, $log -ErrorAction SilentlyContinue

        $plan = & $planScript -AsOf '2026-12-01'
        $common = @{ OutputPath = $output; LogPath = $log; WarningAction = 'SilentlyContinue' }
    }

    It 'makes no changes during a dry run' {
        & $applyScript -Plan $plan @common -WhatIf
        Test-Path $output | Should -BeFalse
        Test-Path $log | Should -BeFalse
    }

    It 'never edits the original sample data' {
        $before = Get-FileHash $sampleDirectory
        & $applyScript -Plan $plan @common
        (Get-FileHash $sampleDirectory).Hash | Should -Be $before.Hash
    }
    

    It 'never changes privileged groups' {
        & $applyScript -Plan $plan @common
        $after = Get-Content $output -Raw | ConvertFrom-Json

        $james = $after | Where-Object EmployeeId -eq 'E1002'
        $james.Groups | Should -Contain 'Domain-Admins'

        $tom = $after | Where-Object EmployeeId -eq 'E1004'
        $tom.Groups | Should -Contain 'Finance-Managers'
        $tom.Groups | Should -Not -Contain 'ERP-Approvers'
    }

    It 'disables leavers and removes all their groups' {
        & $applyScript -Plan $plan @common
        $after = Get-Content $output -Raw | ConvertFrom-Json

        $sarah = $after | Where-Object EmployeeId -eq 'E1005'
        $sarah.Enabled | Should -BeFalse
        @($sarah.Groups).Count | Should -Be 0
    }

    It 'creates joiner as enabled with their role groups' {
        & $applyScript -Plan $plan @common
        $after = Get-Content $output -Raw | ConvertFrom-Json

        $priya = $after | Where-Object EmployeeId -eq 'E1003'
        $priya.enabled | Should -BeTrue
        $priya.Groups | Should -Contain 'Parks-Staff'
    }

    It 'pre-provisions future joiners as disabled' {
        $earlyPlan = & $planScript -AsOf '2026-11-30'
        & $applyScript -Plan $earlyPlan @common
        $after = Get-Content $output -Raw | ConvertFrom-Json

        $priya = $after | Where-Object EmployeeId -eq 'E1003'
        $priya.Enabled | Should -BeFalse 
    }

    It 'logs every applied change' {
        & $applyScript -Plan $plan @common 
        $appliedLines = @(Get-Content $log | Where-Object { $_ -clike '*APPLIED*' })
        $appliedLines.Count | Should -Be 3
    }

    It 'is idempotent: a second run changes nothing' {
        & $applyScript -Plan $plan @common
        $afterFirstRun = Get-Content $output -Raw

        $plan2 = & $planScript -AsOf '2026-12-01' -DirectoryPath $output
        & $applyScript -Plan $plan2 @common -DirectoryPath $output

        Get-Content $output -Raw | Should -Be $afterFirstRun
        Get-Content $log | Select-Object -Last 1 | Should -BeLike '*applied=0*'
    }
}