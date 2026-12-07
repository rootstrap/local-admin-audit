BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    $script:DomainSid = 'S-1-5-21-1-2-3'

    function script:New-Member {
        param(
            [string] $Name,
            [string] $Domain = 'CONTOSO',
            [string] $Sid,
            [string] $Type = 'User',
            [switch] $Local,
            [switch] $Orphaned,
            [string] $Computer = 'pc1.contoso.com'
        )
        if ($Local) {
            $Domain = 'PC1'
        }
        [pscustomobject] @{
            PSTypeName    = 'LocalAdminAudit.Member'
            ComputerName  = $Computer
            MemberName    = $Name
            MemberDomain  = $Domain
            MemberSid     = $Sid
            MemberType    = $Type
            IsLocal       = [bool] $Local
            IsOrphanedSid = [bool] $Orphaned
            Method        = 'WinRM'
        }
    }

    function script:New-Result {
        param([string] $Computer = 'pc1.contoso.com', [string] $Status = 'Success', [object[]] $Members = @())
        [pscustomobject] @{
            PSTypeName   = 'LocalAdminAudit.ComputerResult'
            ComputerName = $Computer
            Status       = $Status
            Online       = $true
            Method       = 'WinRM'
            Message      = $null
            MemberCount  = $Members.Count
            Members      = $Members
        }
    }

    function script:New-DirectoryAccount {
        param([string] $Name, [string] $Sid, [string] $Kind = 'User', [object] $Enabled = $true, [string] $Dn)
        if (-not $Dn) {
            $Dn = "CN=$Name,OU=Accounts,DC=contoso,DC=com"
        }
        if ($Kind -eq 'Group') {
            $Enabled = $null
        }
        [pscustomobject] @{ DistinguishedName = $Dn; Name = $Name; Sid = $Sid; Kind = $Kind; Enabled = $Enabled }
    }

    function script:Find-Row {
        param([object[]] $Finding, [string] $Account)
        @($Finding | Where-Object { $_.Account -eq $Account })[0]
    }
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Test-LaaFinding' {
    BeforeEach {
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryComputer -MockWith { }
    }

    Context 'built-in defaults' {
        It 'expects the local RID 500 account and Domain Admins' {
            $members = @(
                New-Member -Name 'Administrator' -Sid 'S-1-5-21-9-9-9-500' -Local
                New-Member -Name 'Domain Admins' -Sid "$($script:DomainSid)-512" -Type 'Group'
            )

            $result = @(New-Result -Members $members | Test-LaaFinding)

            $result.Count | Should -Be 2
            $result[0].PSObject.TypeNames | Should -Contain 'LocalAdminAudit.Finding'
            $result.Account | Should -Be @('.\Administrator', 'CONTOSO\Domain Admins')
            $result.Status | Should -Be @('Expected', 'Expected')
            $result[0].Reason | Should -Be 'Built-in Administrator account (RID 500)'
            $result[1].Reason | Should -Be 'Domain Admins (RID 512)'
            $result[0].Flags.Count | Should -Be 0
            $result[1].Flags.Count | Should -Be 0
        }

        It 'does not expect a domain RID 500 account or an unlisted group' {
            $members = @(
                New-Member -Name 'Administrator' -Sid "$($script:DomainSid)-500"
                New-Member -Name 'IT Staff' -Sid "$($script:DomainSid)-1200" -Type 'Group'
            )

            $result = @(New-Result -Members $members | Test-LaaFinding)

            $result.Status | Should -Be @('Unexpected', 'Unexpected')
            $result[1].Reason | Should -Be 'Not in the expected-admins list'
        }

        It 'accepts member records and skips computers that were not read' {
            $member = New-Member -Name 'Domain Admins' -Sid "$($script:DomainSid)-512" -Type 'Group'
            $records = @(
                $member
                New-Result -Computer 'offline' -Status 'Unreachable'
            )

            $result = @($records | Test-LaaFinding)

            $result.Count | Should -Be 1
            $result[0].ComputerName | Should -Be 'pc1.contoso.com'
        }
    }

    Context 'risk flags' {
        It 'flags broad groups by SID, whatever their name or type' {
            $members = @(
                New-Member -Name 'Everyone' -Domain '' -Sid 'S-1-1-0' -Type 'Unknown'
                New-Member -Name 'Usuarios autentificados' -Domain 'NT AUTHORITY' -Sid 'S-1-5-11' -Type 'Unknown'
                New-Member -Name 'Domain Users' -Sid "$($script:DomainSid)-513" -Type 'Group'
                New-Member -Name 'BUILTIN Users' -Domain 'BUILTIN' -Sid 'S-1-5-32-545' -Type 'Group'
            )

            $result = @(New-Result -Members $members | Test-LaaFinding)

            $result | ForEach-Object {
                $_.Flags | Should -Be @('BroadGroup')
                $_.Status | Should -Be 'Unexpected'
                $_.Reason | Should -BeLike '*broad group*'
            }
        }

        It 'flags a broad group by name when there is no SID' {
            $result = @(New-Member -Name 'Domain Users' -Sid '' -Type 'Group' | Test-LaaFinding)

            $result[0].Flags | Should -Be @('BroadGroup')
        }

        It 'flags an enabled domain user added directly' {
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith {
                New-DirectoryAccount -Name 'jdoe' -Sid $Sid -Enabled $true
            }

            $result = @(New-Member -Name 'jdoe' -Sid "$($script:DomainSid)-1104" | Test-LaaFinding)

            $result[0].Flags | Should -Be @('DomainUser')
            $result[0].AccountEnabled | Should -BeTrue
            $result[0].Status | Should -Be 'Unexpected'
            $result[0].Reason | Should -Be 'Not in the expected-admins list; domain user added directly instead of through a group'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 1 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-1104' }
        }

        It 'does not flag a disabled domain user, but keeps it unexpected' {
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith {
                New-DirectoryAccount -Name 'olduser' -Sid $Sid -Enabled $false
            }

            $result = @(New-Member -Name 'olduser' -Sid "$($script:DomainSid)-1105" | Test-LaaFinding)

            $result[0].Flags.Count | Should -Be 0
            $result[0].AccountEnabled | Should -BeFalse
            $result[0].Status | Should -Be 'Unexpected'
        }

        It 'looks each domain user up once across computers' {
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith {
                New-DirectoryAccount -Name 'jdoe' -Sid $Sid
            }
            $records = @(
                New-Member -Name 'jdoe' -Sid "$($script:DomainSid)-1104" -Computer 'pc1'
                New-Member -Name 'jdoe' -Sid "$($script:DomainSid)-1104" -Computer 'pc2'
            )

            $result = @($records | Test-LaaFinding)

            $result.Count | Should -Be 2
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 1 -Exactly
        }

        It 'still flags domain users when the directory cannot be reached, warning once' {
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith { throw 'The server is not operational.' }
            $records = @(
                New-Member -Name 'jdoe' -Sid "$($script:DomainSid)-1104"
                New-Member -Name 'asmith' -Sid "$($script:DomainSid)-1106"
            )

            $output = @($records | Test-LaaFinding 3>&1)
            $warnings = @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $result = @($output | Where-Object { $_ -isnot [System.Management.Automation.WarningRecord] })

            $result | ForEach-Object { $_.Flags | Should -Be @('DomainUser') }
            $result | ForEach-Object { $_.AccountEnabled | Should -BeNullOrEmpty }
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -BeLike '*not operational*'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 1 -Exactly
        }

        It 'flags orphaned SIDs' {
            $result = @(New-Member -Name "$($script:DomainSid)-1999" -Domain '' -Sid "$($script:DomainSid)-1999" -Type 'Unknown' -Orphaned | Test-LaaFinding)

            $result[0].Flags | Should -Be @('OrphanedSid')
            $result[0].Account | Should -Be 'S-1-5-21-1-2-3-1999'
            $result[0].Reason | Should -BeLike '*orphaned SID*'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 0 -Exactly
        }

        It 'flags non-built-in local accounts but not the RID 500 account' {
            $members = @(
                New-Member -Name 'Administrator' -Sid 'S-1-5-21-9-9-9-500' -Local
                New-Member -Name 'support' -Sid 'S-1-5-21-9-9-9-1001' -Local
                New-Member -Name 'LocalAdmins' -Sid 'S-1-5-21-9-9-9-1002' -Type 'Group' -Local
            )

            $result = @(New-Result -Members $members | Test-LaaFinding)

            $result[0].Flags.Count | Should -Be 0
            $result[1].Flags | Should -Be @('LocalAccount')
            $result[1].Status | Should -Be 'Unexpected'
            $result[2].Flags.Count | Should -Be 0
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 0 -Exactly
        }

        It 'expects the LAPS account and does not flag it' {
            $result = @(New-Member -Name 'LapsAdmin' -Sid 'S-1-5-21-9-9-9-1003' -Local | Test-LaaFinding -Config @{ LapsAccountName = 'lapsadmin' })

            $result[0].Status | Should -Be 'Expected'
            $result[0].Reason | Should -Be 'LAPS-managed local account'
            $result[0].Flags.Count | Should -Be 0
        }

        It 'keeps flags on an allowlisted membership' {
            $result = @(New-Member -Name 'Everyone' -Domain '' -Sid 'S-1-1-0' -Type 'Unknown' | Test-LaaFinding -Config @{ ExpectedMembers = @('S-1-1-0') })

            $result[0].Status | Should -Be 'Expected'
            $result[0].Flags | Should -Be @('BroadGroup')
        }
    }

    Context 'config' {
        It 'matches name and SID patterns from a psd1 file, with optional reasons' {
            $path = Join-Path -Path $TestDrive -ChildPath 'laa.config.psd1'
            Set-Content -LiteralPath $path -Encoding UTF8 -Value @"
@{
    ExpectedMembers = @(
        @{ Name = 'CONTOSO\Workstation Admins'; Reason = 'Desktop support' }
        '*\SCCM-*'
        @{ Sid = '$($script:DomainSid)-1300' }
    )
}
"@
            $members = @(
                New-Member -Name 'workstation admins' -Sid "$($script:DomainSid)-1200" -Type 'Group'
                New-Member -Name 'SCCM-Push' -Domain 'FABRIKAM' -Sid 'S-1-5-21-7-7-7-1201'
                New-Member -Name 'Renamed Group' -Sid "$($script:DomainSid)-1300" -Type 'Group'
                New-Member -Name 'SCCM-Local' -Sid 'S-1-5-21-9-9-9-1004' -Local
            )

            $result = @(New-Result -Members $members | Test-LaaFinding -ConfigPath $path)

            $result.Status | Should -Be @('Expected', 'Expected', 'Expected', 'Unexpected')
            $result[0].Reason | Should -Be 'Desktop support'
            $result[1].Reason | Should -Be "Listed in the config as '*\SCCM-*'"
            $result[2].Reason | Should -Be "Listed in the config as 'S-1-5-21-1-2-3-1300'"
        }

        It 'reads a JSON config' {
            $path = Join-Path -Path $TestDrive -ChildPath 'laa.config.json'
            Set-Content -LiteralPath $path -Encoding UTF8 -Value @'
{
  "UseDefaultExpected": false,
  "ExpectedMembers": [ { "Name": "CONTOSO\\Workstation Admins" } ],
  "Exceptions": [ { "ComputerName": "SQL-*", "Members": [ "CONTOSO\\SQL Admins" ] } ]
}
'@
            $records = @(
                New-Result -Computer 'sql-01.contoso.com' -Members @(
                    New-Member -Name 'Domain Admins' -Sid "$($script:DomainSid)-512" -Type 'Group' -Computer 'sql-01.contoso.com'
                    New-Member -Name 'Workstation Admins' -Sid "$($script:DomainSid)-1200" -Type 'Group' -Computer 'sql-01.contoso.com'
                    New-Member -Name 'SQL Admins' -Sid "$($script:DomainSid)-1201" -Type 'Group' -Computer 'sql-01.contoso.com'
                )
            )

            $result = @($records | Test-LaaFinding -ConfigPath $path)

            $result.Status | Should -Be @('Unexpected', 'Expected', 'Expected')
            $result[2].Reason | Should -Be "Exception for computers like 'SQL-*': 'CONTOSO\SQL Admins'"
        }

        It 'turns off the built-in defaults with UseDefaultExpected = $false' {
            $result = @(New-Member -Name 'Domain Admins' -Sid "$($script:DomainSid)-512" -Type 'Group' | Test-LaaFinding -Config @{ UseDefaultExpected = $false })

            $result[0].Status | Should -Be 'Unexpected'
        }

        It 'applies host-pattern exceptions only to matching computers' {
            $config = @{ Exceptions = @(@{ ComputerName = 'LAB-*'; Members = @(@{ Name = 'CONTOSO\Lab Admins'; Reason = 'Lab' }) }) }
            $records = @(
                New-Member -Name 'Lab Admins' -Sid "$($script:DomainSid)-1400" -Type 'Group' -Computer 'lab-07'
                New-Member -Name 'Lab Admins' -Sid "$($script:DomainSid)-1400" -Type 'Group' -Computer 'pc1.contoso.com'
            )

            $result = @($records | Test-LaaFinding -Config $config)

            $result.Status | Should -Be @('Expected', 'Unexpected')
            $result[0].Reason | Should -Be 'Lab'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryComputer -Times 0 -Exactly
        }

        It 'applies OU exceptions to computers in that OU or below, looking each computer up once' {
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryComputer -MockWith {
                switch ($ComputerName) {
                    'lab-pc.contoso.com' { 'CN=LAB-PC,OU=Bench,OU=Lab,DC=contoso,DC=com' }
                    'pc1.contoso.com' { 'CN=PC1,OU=Workstations,DC=contoso,DC=com' }
                }
            }
            $config = @{ Exceptions = @(@{ OU = 'OU=Lab,DC=contoso,DC=com'; Members = @('CONTOSO\Lab Admins', 'CONTOSO\Lab Techs') }) }
            $records = @(
                New-Member -Name 'Lab Admins' -Sid "$($script:DomainSid)-1400" -Type 'Group' -Computer 'lab-pc.contoso.com'
                New-Member -Name 'Lab Techs' -Sid "$($script:DomainSid)-1401" -Type 'Group' -Computer 'lab-pc.contoso.com'
                New-Member -Name 'Lab Admins' -Sid "$($script:DomainSid)-1400" -Type 'Group' -Computer 'pc1.contoso.com'
                New-Member -Name 'Lab Admins' -Sid "$($script:DomainSid)-1400" -Type 'Group' -Computer 'unknown-pc'
            )

            $result = @($records | Test-LaaFinding -Config $config)

            $result.Status | Should -Be @('Expected', 'Expected', 'Unexpected', 'Unexpected')
            $result[0].Reason | Should -Be "Exception for OU 'OU=Lab,DC=contoso,DC=com': 'CONTOSO\Lab Admins'"
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryComputer -Times 3 -Exactly
        }

        It 'rejects invalid configs' -TestCases @(
            @{ Config = @{ ExpectedMember = @('CONTOSO\x') }; Message = "*Unknown config key 'ExpectedMember'*" }
            @{ Config = @{ ExpectedMembers = @('Helpdesk') }; Message = "*needs a domain part*" }
            @{ Config = @{ ExpectedMembers = @(@{ Name = 'A\b'; Sid = 'S-1-1-0' }) }; Message = '*exactly one of Name or Sid*' }
            @{ Config = @{ ExpectedMembers = @(@{ Name = 'A\b'; Why = 'x' }) }; Message = "*unknown key 'Why'*" }
            @{ Config = @{ Exceptions = @(@{ Members = @('A\b') }) }; Message = '*needs ComputerName or OU*' }
            @{ Config = @{ Exceptions = @(@{ ComputerName = 'x' }) }; Message = '*needs at least one entry in Members*' }
        ) {
            param($Config, $Message)
            $failure = $null
            try {
                New-Member -Name 'x' -Sid 'S-1-1-0' | Test-LaaFinding -Config $Config | Out-Null
            }
            catch {
                $failure = $_
            }
            "$failure" | Should -BeLike $Message
        }

        It 'rejects a config file with another extension' {
            $path = Join-Path -Path $TestDrive -ChildPath 'laa.config.txt'
            Set-Content -LiteralPath $path -Value 'x'

            { New-Member -Name 'x' -Sid 'S-1-1-0' | Test-LaaFinding -ConfigPath $path } | Should -Throw '*must be .psd1 or .json*'
        }

        It 'rejects -ConfigPath together with -Config' {
            { New-Member -Name 'x' -Sid 'S-1-1-0' | Test-LaaFinding -ConfigPath 'a.psd1' -Config @{} } | Should -Throw '*not both*'
        }
    }

    Context '-ExpandGroups' {
        BeforeEach {
            $script:Groups = @{
                'CN=IT Admins,OU=Groups,DC=contoso,DC=com'  = @(
                    New-DirectoryAccount -Name 'alice' -Sid "$($script:DomainSid)-2001"
                    New-DirectoryAccount -Name 'Helpdesk' -Sid "$($script:DomainSid)-2002" -Kind 'Group' -Dn 'CN=Helpdesk,OU=Groups,DC=contoso,DC=com'
                    New-DirectoryAccount -Name 'Domain Users' -Sid "$($script:DomainSid)-513" -Kind 'Group' -Dn 'CN=Domain Users,CN=Users,DC=contoso,DC=com'
                )
                # Helpdesk contains IT Admins again: a loop.
                'CN=Helpdesk,OU=Groups,DC=contoso,DC=com'   = @(
                    New-DirectoryAccount -Name 'bob' -Sid "$($script:DomainSid)-2003" -Enabled $false
                    New-DirectoryAccount -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Kind 'Group' -Dn 'CN=IT Admins,OU=Groups,DC=contoso,DC=com'
                    New-DirectoryAccount -Name 'alice' -Sid "$($script:DomainSid)-2001"
                )
                'CN=Domain Admins,CN=Users,DC=contoso,DC=com' = @(
                    New-DirectoryAccount -Name 'carol' -Sid "$($script:DomainSid)-2004"
                )
            }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith {
                switch ($Sid) {
                    'S-1-5-21-1-2-3-2000' { New-DirectoryAccount -Name 'IT Admins' -Sid $Sid -Kind 'Group' -Dn 'CN=IT Admins,OU=Groups,DC=contoso,DC=com' }
                    'S-1-5-21-1-2-3-512' { New-DirectoryAccount -Name 'Domain Admins' -Sid $Sid -Kind 'Group' -Dn 'CN=Domain Admins,CN=Users,DC=contoso,DC=com' }
                }
            }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -MockWith {
                $script:Groups[$DistinguishedName]
            }
        }

        It 'lists nested members with their group path and stops at membership loops' {
            $member = New-Member -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Type 'Group'

            $result = @($member | Test-LaaFinding -ExpandGroups)

            $result.Account | Should -Be @('CONTOSO\IT Admins', 'CONTOSO\alice', 'CONTOSO\Helpdesk', 'CONTOSO\Domain Users', 'CONTOSO\bob')
            $result.Via | Should -Be @($null, 'CONTOSO\IT Admins', 'CONTOSO\IT Admins', 'CONTOSO\IT Admins', 'CONTOSO\IT Admins > Helpdesk')
            $result.MemberType | Should -Be @('Group', 'User', 'Group', 'Group', 'User')
            $result.Status | Should -Be @('Unexpected', 'Unexpected', 'Unexpected', 'Unexpected', 'Unexpected')
            $result[1].Reason | Should -Be 'Member of CONTOSO\IT Admins, which is not expected'
            $result[4].AccountEnabled | Should -BeFalse
            $result[3].Flags | Should -Be @('BroadGroup')
            # Nested users are not "directly" added.
            $result[1].Flags.Count | Should -Be 0
            # Helpdesk expanded once; IT Admins not expanded again; Domain Users never expanded.
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -Times 2 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -Times 0 -Exactly -ParameterFilter { $DistinguishedName -like 'CN=Domain Users*' }
        }

        It 'marks members of an expected group as expected, unless their own rule matches' {
            $member = New-Member -Name 'Domain Admins' -Sid "$($script:DomainSid)-512" -Type 'Group'

            $result = @($member | Test-LaaFinding -ExpandGroups)

            $result.Account | Should -Be @('CONTOSO\Domain Admins', 'CONTOSO\carol')
            $result[1].Status | Should -Be 'Expected'
            $result[1].Via | Should -Be 'CONTOSO\Domain Admins'
            $result[1].Reason | Should -Be 'Member of CONTOSO\Domain Admins: Domain Admins (RID 512)'
        }

        It 'does not let a broad group inherit Expected from its parent group' {
            $script:Groups['CN=Domain Admins,CN=Users,DC=contoso,DC=com'] = @(
                New-DirectoryAccount -Name 'Domain Users' -Sid "$($script:DomainSid)-513" -Kind 'Group' -Dn 'CN=Domain Users,CN=Users,DC=contoso,DC=com'
            )
            $member = New-Member -Name 'Domain Admins' -Sid "$($script:DomainSid)-512" -Type 'Group'

            $result = @($member | Test-LaaFinding -ExpandGroups)

            $result[1].Account | Should -Be 'CONTOSO\Domain Users'
            $result[1].Status | Should -Be 'Unexpected'
            $result[1].Flags | Should -Be @('BroadGroup')
            $result[1].Reason | Should -Be 'Member of CONTOSO\Domain Admins; broad group: all of its members are local admins'
        }

        It 'applies config rules to nested members' {
            $member = New-Member -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Type 'Group'

            $result = @($member | Test-LaaFinding -ExpandGroups -Config @{ ExpectedMembers = @('CONTOSO\alice') })

            (Find-Row -Finding $result -Account 'CONTOSO\alice').Status | Should -Be 'Expected'
            (Find-Row -Finding $result -Account 'CONTOSO\bob').Status | Should -Be 'Unexpected'
        }

        It 'expands each group once across computers' {
            $records = @(
                New-Member -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Type 'Group' -Computer 'pc1'
                New-Member -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Type 'Group' -Computer 'pc2'
            )

            $result = @($records | Test-LaaFinding -ExpandGroups)

            @($result | Where-Object ComputerName -eq 'pc2').Count | Should -Be 5
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -Times 2 -Exactly
        }

        It 'does not look groups up without -ExpandGroups' {
            $member = New-Member -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Type 'Group'

            $result = @($member | Test-LaaFinding)

            $result.Count | Should -Be 1
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 0 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -Times 0 -Exactly
        }

        It 'passes -Server and -Credential to the directory wrappers' {
            $credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList 'CONTOSO\auditor', (New-Object -TypeName System.Security.SecureString)
            $member = New-Member -Name 'IT Admins' -Sid "$($script:DomainSid)-2000" -Type 'Group'

            $member | Test-LaaFinding -ExpandGroups -Server 'dc01' -Credential $credential | Out-Null

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -Times 1 -Exactly -ParameterFilter { $Server -eq 'dc01' -and $Credential.UserName -eq 'CONTOSO\auditor' }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -Times 2 -Exactly -ParameterFilter { $Server -eq 'dc01' -and $Credential.UserName -eq 'CONTOSO\auditor' }
        }
    }
}

Describe 'examples/laa.config.psd1' {
    It 'is a valid config' {
        $path = Join-Path -Path (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'examples') -ChildPath 'laa.config.psd1'

        $config = InModuleScope LocalAdminAudit -Parameters @{ Path = $path } { param($Path) Import-LaaConfig -Path $Path }

        $config.LapsAccountName | Should -Be 'LapsAdmin'
        @($config.Expected).Count | Should -Be 5
        @($config.Exceptions).Count | Should -Be 2
    }
}
