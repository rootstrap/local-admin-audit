BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Directory lookups (LDAP wrapper mocked)' {
    BeforeEach {
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith { }
    }

    It 'looks an account up by SID and normalizes it' {
        # S-1-5-21-1-2-3-1104 in binary form.
        $sidBytes = [byte[]] (1, 5, 0, 0, 0, 0, 0, 5, 21, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0, 80, 4, 0, 0)
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
            [pscustomobject] @{ distinguishedName = 'CN=John Doe,DC=contoso,DC=com'; sAMAccountName = 'jdoe'; sAMAccountType = 805306368; userAccountControl = 514; objectSid = $sidBytes }
        }

        $result = InModuleScope LocalAdminAudit { Get-LaaDirectoryAccount -Sid 'S-1-5-21-1-2-3-1104' -Server 'dc01' }

        $result.DistinguishedName | Should -Be 'CN=John Doe,DC=contoso,DC=com'
        $result.Name | Should -Be 'jdoe'
        $result.Sid | Should -Be 'S-1-5-21-1-2-3-1104'
        $result.Kind | Should -Be 'User'
        $result.Enabled | Should -BeFalse
        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapPath -eq 'LDAP://dc01' -and $LdapFilter -eq '(objectSid=S-1-5-21-1-2-3-1104)'
        }
    }

    It 'rejects a malformed SID before building the filter' {
        { InModuleScope LocalAdminAudit { Get-LaaDirectoryAccount -Sid 'S-1-5-21-1)(cn=*' } } | Should -Throw
        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 0 -Exactly
    }

    It 'maps account types and enabled state' -TestCases @(
        @{ Type = 805306368; Control = 512; Kind = 'User'; Enabled = $true }
        @{ Type = 805306369; Control = 4098; Kind = 'Computer'; Enabled = $false }
        @{ Type = 268435456; Control = $null; Kind = 'Group'; Enabled = $null }
        @{ Type = 536870912; Control = $null; Kind = 'Group'; Enabled = $null }
        @{ Type = $null; Control = $null; Kind = 'Unknown'; Enabled = $null }
    ) {
        param($Type, $Control, $Kind, $Enabled)
        $entry = [pscustomobject] @{ distinguishedName = 'CN=x'; sAMAccountName = 'x'; sAMAccountType = $Type; userAccountControl = $Control; objectSid = 'S-1-5-21-1-2-3-9' }

        $result = InModuleScope LocalAdminAudit -Parameters @{ Entry = $entry } { param($Entry) ConvertTo-LaaDirectoryAccount -Entry $Entry }

        $result.Kind | Should -Be $Kind
        $result.Enabled | Should -Be $Enabled
    }

    It 'lists group members through memberOf with the DN escaped' {
        InModuleScope LocalAdminAudit { Get-LaaDirectoryGroupMember -DistinguishedName 'CN=IT (EU)\, Admins*,OU=Groups,DC=contoso,DC=com' } | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapPath -eq 'LDAP://' -and $LdapFilter -eq '(memberOf=CN=IT \28EU\29\5c, Admins\2a,OU=Groups,DC=contoso,DC=com)'
        }
    }

    It 'finds a computer DN by DNS host name or short name' {
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
            [pscustomobject] @{ distinguishedName = 'CN=PC1,OU=Workstations,DC=contoso,DC=com' }
        }

        $fqdn = InModuleScope LocalAdminAudit -Parameters @{ Name = 'pc1.contoso.com' } { param($Name) Get-LaaDirectoryComputer -ComputerName $Name }
        InModuleScope LocalAdminAudit -Parameters @{ Name = 'PC1' } { param($Name) Get-LaaDirectoryComputer -ComputerName $Name } | Out-Null

        $fqdn | Should -Be 'CN=PC1,OU=Workstations,DC=contoso,DC=com'
        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapFilter -eq '(&(objectCategory=computer)(dNSHostName=pc1.contoso.com))'
        }
        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapFilter -eq '(&(objectCategory=computer)(sAMAccountName=PC1$))'
        }
    }

    It 'converts binary SIDs' -TestCases @(
        @{ Bytes = [byte[]] (1, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0); Expected = 'S-1-1-0' }
        @{ Bytes = [byte[]] (1, 2, 0, 0, 0, 0, 0, 5, 32, 0, 0, 0, 32, 2, 0, 0); Expected = 'S-1-5-32-544' }
        @{ Bytes = [byte[]] (1, 2, 0, 0); Expected = $null }
    ) {
        param($Bytes, $Expected)
        InModuleScope LocalAdminAudit -Parameters @{ Bytes = $Bytes } { param($Bytes) ConvertTo-LaaSidString -Value $Bytes } | Should -Be $Expected
    }
}
