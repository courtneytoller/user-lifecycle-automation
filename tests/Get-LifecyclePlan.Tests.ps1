Describe ' Get-LifecyclePlan' {
    BeforeAll {
        #Run the plan ONCE with a fixed date so results never change
        $script = Join-Path $PSScriptRoot '../src/Get-LifecyclePlan.ps1'
        $plan = & $script -AsOf '2026-12-01'
    }

    It 'makes no change for E1001 (groups already match)' {
        $item = $plan | Where-Object EmployeeId -EQ 'E1001'
        $item.Action | Should -Be 'NoChange'
    }

    It 'removes excess Domain-Admins from E1002' {
        $item = $plan | Where-Object EmployeeId -EQ 'E1002'
        $item.Action | Should -Be 'RemoveGroup'
        $item.Groups | Should -Contain 'Domain-Admins'
    }

    It 'creates an account for E1003 once the start date arrives' {
        $item = $plan | Where-Object EmployeeId -EQ 'E1003'
        $item.Action | Should -Be 'Create'
    }

    It 'adds both missing groups for E1004 (mover)' {
        $items = @($plan | Where-Object EmployeeId -EQ 'E1004')
        $items.count | Should -Be 2
        $items.Groups | Should -Contain 'Finance-Managers'
        $items.Groups | Should -Contain 'ERP-Approvers'
    }

    It 'disables E1005 (terminated)' {
        $item = $plan | Where-Object EmployeeId -EQ 'E1005'
        $item.Action | Should -Be 'Disable'
    }

    It 'flags E1006 for a missing job title' {
        $item = $plan | Where-Object EmployeeId -EQ 'E1006'
        $item.Action | Should -Be 'FlagHR'
        $item.Detail | Should -Be 'Missing job title'
    }

    It 'flags E1007 for an unknown job title' {
        $item = $plan | Where-Object EmployeeId -EQ 'E1007'
        $item.Action | Should -Be 'FlagHR'
        $item.Detail | Should -BeLike 'Unknown job title*'
    }

    It 'flags E9001 as an orphan account' {
        $item = $plan | Where-Object EmployeeId -EQ 'E9001'
        $item.Action | Should -Be 'FlagOrphan'
    }

    It 'only uses known action names' {
        $known = 'NoChange', 'AddGroup', 'RemoveGroup', 'Create', 'PreProvision', 'Disable', 'FlagHR', 'FlagOrphan'
        foreach ($item in $plan) {
            $item.Action | Should -BeIn $known
        }
    }
}
