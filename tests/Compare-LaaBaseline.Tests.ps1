BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    function script:New-Member {
        param([string] $Computer, [string] $Name, [string] $Sid, [string] $Domain = 'CONTOSO', [string] $Type = 'User')
        [pscustomobject] @{
            ComputerName  = $Computer
            MemberName    = $Name
            MemberDomain  = $Domain
            MemberSid     = $Sid
            MemberType    = $Type
            IsLocal       = $false
            IsOrphanedSid = $false
            Method        = 'WinRM'
        }
    }

    function script:New-Result {
        param([string] $Computer, [string] $Status = 'Success', [object[]] $Members = @())
        [pscustomobject] @{
            ComputerName = $Computer
            Status       = $Status
            Online       = $Status -ne 'Unreachable'
            Method       = 'WinRM'
            Message      = $null
            MemberCount  = $Members.Count
            Members      = $Members
        }
    }

    $script:DomainAdmins = @{ Name = 'Domain Admins'; Sid = 'S-1-5-21-1-2-3-512'; Type = 'Group' }
    $script:Baseline = @(
        New-Result -Computer 'pc1' -Members @(
            New-Member -Computer 'pc1' @script:DomainAdmins
            New-Member -Computer 'pc1' -Name 'jdoe' -Sid 'S-1-5-21-1-2-3-1104'
        )
        New-Result -Computer 'pc2' -Members @(New-Member -Computer 'pc2' @script:DomainAdmins)
        New-Result -Computer 'laptop' -Members @(New-Member -Computer 'laptop' @script:DomainAdmins)
        New-Result -Computer 'old-pc' -Members @(New-Member -Computer 'old-pc' @script:DomainAdmins)
    )
    $script:Current = @(
        New-Result -Computer 'PC1' -Members @(
            # Renamed group: same SID, so not a change.
            New-Member -Computer 'PC1' -Name 'Domain Admins (renamed)' -Sid 'S-1-5-21-1-2-3-512' -Type 'Group'
            New-Member -Computer 'PC1' -Name 'asmith' -Sid 'S-1-5-21-1-2-3-1105'
        )
        New-Result -Computer 'pc2' -Members @(
            New-Member -Computer 'pc2' @script:DomainAdmins
            New-Member -Computer 'pc2' -Name 'Everyone' -Domain '' -Sid 'S-1-1-0' -Type 'Unknown'
        )
        New-Result -Computer 'laptop' -Status 'Unreachable'
        New-Result -Computer 'new-pc' -Members @(New-Member -Computer 'new-pc' @script:DomainAdmins)
    )
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Compare-LaaBaseline' {
    It 'reports added and removed memberships and new and lost computers' {
        $result = @($script:Current | Compare-LaaBaseline -Baseline $script:Baseline)

        $result[0].PSObject.TypeNames | Should -Contain 'LocalAdminAudit.BaselineChange'
        $summary = @($result | ForEach-Object { '{0}|{1}|{2}' -f $_.ChangeType, $_.ComputerName, $_.Account })
        $summary | Should -Be @(
            'NewComputer|new-pc|'
            'LostComputer|old-pc|'
            'Added|PC1|CONTOSO\asmith'
            'Removed|pc1|CONTOSO\jdoe'
            'Added|pc2|Everyone'
        )
        ($result | Where-Object ChangeType -eq 'Removed').MemberSid | Should -Be 'S-1-5-21-1-2-3-1104'
        ($result | Where-Object ChangeType -eq 'Added' | Where-Object ComputerName -eq 'pc2').MemberType | Should -Be 'Unknown'
    }

    It 'does not report memberships of a computer that could not be read' {
        $result = @($script:Current | Compare-LaaBaseline -Baseline $script:Baseline)

        @($result | Where-Object ComputerName -eq 'laptop').Count | Should -Be 0
    }

    It 'does not report memberships of a computer unreadable in the baseline' {
        $baseline = @(New-Result -Computer 'pc2' -Status 'AccessDenied')

        $result = @($script:Current[1] | Compare-LaaBaseline -Baseline $baseline)

        $result.Count | Should -Be 0
    }

    It 'falls back to DOMAIN\Name when there is no SID' {
        $baseline = @(New-Result -Computer 'pc1' -Members @(New-Member -Computer 'pc1' -Name 'Helpdesk' -Sid '' -Type 'Group'))
        $current = @(New-Result -Computer 'pc1' -Members @(
                New-Member -Computer 'pc1' -Name 'HELPDESK' -Sid '' -Type 'Group'
                New-Member -Computer 'pc1' -Name 'Helpdesk' -Domain 'FABRIKAM' -Sid '' -Type 'Group'
            ))

        $result = @(Compare-LaaBaseline -Baseline $baseline -InputObject $current)

        $result.Count | Should -Be 1
        $result[0].ChangeType | Should -Be 'Added'
        $result[0].Account | Should -Be 'FABRIKAM\Helpdesk'
        $result[0].MemberSid | Should -BeNullOrEmpty
    }

    It 'compares JSON exports of computer results' {
        $baselinePath = Join-Path -Path $TestDrive -ChildPath 'baseline.json'
        $currentPath = Join-Path -Path $TestDrive -ChildPath 'current.json'
        Set-Content -LiteralPath $baselinePath -Encoding UTF8 -Value (ConvertTo-Json -InputObject $script:Baseline -Depth 5)
        Set-Content -LiteralPath $currentPath -Encoding UTF8 -Value (ConvertTo-Json -InputObject $script:Current -Depth 5)

        $fromFiles = @(Compare-LaaBaseline -BaselinePath $baselinePath -Path $currentPath | ForEach-Object { '{0}|{1}|{2}' -f $_.ChangeType, $_.ComputerName, $_.Account })
        $fromObjects = @($script:Current | Compare-LaaBaseline -Baseline $script:Baseline | ForEach-Object { '{0}|{1}|{2}' -f $_.ChangeType, $_.ComputerName, $_.Account })

        $fromFiles | Should -Be $fromObjects
    }

    It 'compares a single-computer JSON export with flat finding rows, ignoring expanded rows' {
        $baselinePath = Join-Path -Path $TestDrive -ChildPath 'single.json'
        Set-Content -LiteralPath $baselinePath -Encoding UTF8 -Value (ConvertTo-Json -InputObject @($script:Baseline[1]) -Depth 5)
        $findings = @(
            [pscustomobject] @{ ComputerName = 'pc2'; Account = 'CONTOSO\Domain Admins'; MemberName = 'Domain Admins'; MemberDomain = 'CONTOSO'; MemberSid = 'S-1-5-21-1-2-3-512'; MemberType = 'Group'; IsLocal = $false; Via = $null }
            [pscustomobject] @{ ComputerName = 'pc2'; Account = 'CONTOSO\carol'; MemberName = 'carol'; MemberDomain = 'CONTOSO'; MemberSid = 'S-1-5-21-1-2-3-2004'; MemberType = 'User'; IsLocal = $false; Via = 'CONTOSO\Domain Admins' }
        )

        $result = @($findings | Compare-LaaBaseline -BaselinePath $baselinePath)

        $result.Count | Should -Be 0
    }

    It 'requires exactly one baseline and one current run' {
        { Compare-LaaBaseline -InputObject $script:Current } | Should -Throw '*-BaselinePath or -Baseline*'
        { Compare-LaaBaseline -Baseline $script:Baseline } | Should -Throw '*-Path or -InputObject*'
        { Compare-LaaBaseline -Baseline $script:Baseline -BaselinePath 'x.json' -InputObject $script:Current } | Should -Throw '*-BaselinePath or -Baseline*'
    }
}
