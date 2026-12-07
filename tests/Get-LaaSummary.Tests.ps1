BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    function script:New-Finding {
        param(
            [string] $Computer,
            [string] $Account,
            [string] $Sid,
            [string] $Type = 'User',
            [string] $Status = 'Expected',
            [string[]] $Flags = @(),
            [switch] $Local,
            [string] $Via
        )
        [pscustomobject] @{
            PSTypeName   = 'LocalAdminAudit.Finding'
            ComputerName = $Computer
            Account      = $Account
            MemberSid    = $Sid
            MemberType   = $Type
            IsLocal      = [bool] $Local
            Via          = $Via
            Status       = $Status
            Flags        = $Flags
        }
    }

    $script:Findings = @(
        New-Finding -Computer 'pc1' -Account '.\Administrator' -Sid 'S-1-5-21-9-9-1-500' -Local
        New-Finding -Computer 'pc2' -Account '.\Administrator' -Sid 'S-1-5-21-9-9-2-500' -Local
        New-Finding -Computer 'pc3' -Account '.\Administrator' -Sid 'S-1-5-21-9-9-3-500' -Local
        New-Finding -Computer 'pc1' -Account 'CONTOSO\Domain Admins' -Sid 'S-1-5-21-1-2-3-512' -Type 'Group'
        New-Finding -Computer 'pc2' -Account 'CONTOSO\Domain Admins' -Sid 'S-1-5-21-1-2-3-512' -Type 'Group'
        New-Finding -Computer 'pc1' -Account 'CONTOSO\jdoe' -Sid 'S-1-5-21-1-2-3-1104' -Status 'Unexpected' -Flags @('DomainUser')
        # jdoe again on pc1 through a group, and on PC2 (other case) only through Domain Admins.
        New-Finding -Computer 'pc1' -Account 'CONTOSO\jdoe' -Sid 'S-1-5-21-1-2-3-1104' -Via 'CONTOSO\IT'
        New-Finding -Computer 'PC2' -Account 'CONTOSO\jdoe' -Sid 'S-1-5-21-1-2-3-1104' -Via 'CONTOSO\Domain Admins'
        New-Finding -Computer 'pc3' -Account 'Everyone' -Sid 'S-1-1-0' -Type 'Unknown' -Status 'Unexpected' -Flags @('BroadGroup')
        New-Finding -Computer 'pc3' -Account '.\support' -Sid 'S-1-5-21-9-9-3-1001' -Status 'Unexpected' -Flags @('LocalAccount') -Local
    )
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Get-LaaSummary -By Account' {
    It 'counts computers per account, most widespread first' {
        $result = @($script:Findings | Get-LaaSummary)

        $result[0].PSObject.TypeNames | Should -Contain 'LocalAdminAudit.AccountSummary'
        $result.Account | Should -Be @('.\Administrator', 'CONTOSO\Domain Admins', 'CONTOSO\jdoe', '.\support', 'Everyone')
        $result.ComputerCount | Should -Be @(3, 2, 2, 1, 1)
    }

    It 'groups local accounts by name, since their SIDs differ per computer' {
        $admin = @($script:Findings | Get-LaaSummary)[0]

        $admin.MemberSid | Should -BeNullOrEmpty
        $admin.Computers | Should -Be @('pc1', 'pc2', 'pc3')
    }

    It 'counts an account once per computer and unexpected when any finding there is' {
        $jdoe = @($script:Findings | Get-LaaSummary | Where-Object Account -eq 'CONTOSO\jdoe')[0]

        $jdoe.MemberSid | Should -Be 'S-1-5-21-1-2-3-1104'
        $jdoe.ComputerCount | Should -Be 2
        $jdoe.UnexpectedComputerCount | Should -Be 1
        $jdoe.Flags | Should -Be @('DomainUser')
    }
}

Describe 'Get-LaaSummary -By Computer' {
    It 'counts expected and unexpected admins per computer, most unexpected first' {
        $result = @(Get-LaaSummary -InputObject $script:Findings -By Computer)

        $result[0].PSObject.TypeNames | Should -Contain 'LocalAdminAudit.ComputerSummary'
        $result.ComputerName | Should -Be @('pc3', 'pc1', 'pc2')
        $result.AdminCount | Should -Be @(3, 3, 3)
        $result.UnexpectedCount | Should -Be @(2, 1, 0)
        $result.ExpectedCount | Should -Be @(1, 2, 3)
        $result[0].UnexpectedAdmins | Should -Be @('.\support', 'Everyone')
        $result[0].Flags | Should -Be @('BroadGroup', 'LocalAccount')
        $result[2].UnexpectedAdmins.Count | Should -Be 0
    }

    It 'returns nothing for no findings' {
        @(Get-LaaSummary -InputObject @() -By Computer).Count | Should -Be 0
    }
}
