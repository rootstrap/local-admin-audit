BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    $script:EnabledClause = '(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'
    $script:Now = [datetime]::new(2026, 12, 7, 12, 0, 0, [System.DateTimeKind]::Utc)

    function script:New-AdEntry {
        param(
            [string] $Name,
            [string] $DnsHostName,
            [string] $OperatingSystem = 'Windows 11 Pro',
            [object] $LastLogonTimestamp = $null
        )
        [pscustomobject] @{
            name               = $Name
            dNSHostName        = $DnsHostName
            operatingSystem    = $OperatingSystem
            lastLogonTimestamp = $LastLogonTimestamp
        }
    }
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Get-LaaTarget from Active Directory' {
    BeforeEach {
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Get-Date -MockWith { $script:Now }
    }

    It 'queries enabled computer objects in the current domain by default' {
        Get-LaaTarget | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapPath -eq 'LDAP://' -and
            $LdapFilter -eq '(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))' -and
            $null -eq $Credential
        }
    }

    It 'uses -Server and -SearchBase for the LDAP path' {
        Get-LaaTarget -Server 'dc01.contoso.com' -SearchBase 'OU=PCs,DC=contoso,DC=com' | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapPath -eq 'LDAP://dc01.contoso.com/OU=PCs,DC=contoso,DC=com'
        }
    }

    It 'uses -SearchBase alone for the LDAP path' {
        Get-LaaTarget -SearchBase 'OU=PCs,DC=contoso,DC=com' | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapPath -eq 'LDAP://OU=PCs,DC=contoso,DC=com'
        }
    }

    It 'passes -Credential through to the LDAP wrapper' {
        $credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList 'CONTOSO\auditor', (New-Object -TypeName System.Security.SecureString)

        Get-LaaTarget -Credential $credential | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $null -ne $Credential -and $Credential.UserName -eq 'CONTOSO\auditor'
        }
    }

    It 'adds an operatingSystem exclusion with -ExcludeServers' {
        Get-LaaTarget -ExcludeServers | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapFilter -eq '(&(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))(!(operatingSystem=*Server*)))'
        }
    }

    It 'keeps servers with -IncludeServers' {
        Get-LaaTarget -IncludeServers | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapFilter -notmatch 'operatingSystem'
        }
    }

    It 'rejects -ExcludeServers together with -IncludeServers' {
        { Get-LaaTarget -ExcludeServers -IncludeServers } | Should -Throw '*not both*'
        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 0 -Exactly
    }

    It 'replaces the default clause with -Filter and still applies the other options' {
        Get-LaaTarget -Filter 'name=LAB-*' -ExcludeServers | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapFilter -eq '(&(name=LAB-*)(!(operatingSystem=*Server*)))'
        }
    }

    It 'adds a lastLogonTimestamp cutoff with -ActiveWithinDays' {
        $cutoff = $script:Now.AddDays(-30).ToFileTimeUtc()

        Get-LaaTarget -ActiveWithinDays 30 | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly -ParameterFilter {
            $LdapFilter -eq "(&$($script:EnabledClause)(lastLogonTimestamp>=$cutoff))"
        }
    }

    It 'drops computers older than the cutoff or never logged on' {
        $recent = $script:Now.AddDays(-5).ToFileTimeUtc()
        $stale = $script:Now.AddDays(-31).ToFileTimeUtc()
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
            New-AdEntry -Name 'PC1' -DnsHostName 'pc1.contoso.com' -LastLogonTimestamp $recent
            New-AdEntry -Name 'PC2' -DnsHostName 'pc2.contoso.com' -LastLogonTimestamp $stale
            New-AdEntry -Name 'PC3' -DnsHostName 'pc3.contoso.com'
        }

        $result = @(Get-LaaTarget -ActiveWithinDays 30)

        $result.ComputerName | Should -Be @('pc1.contoso.com')
    }

    It 'returns normalized objects preferring the DNS host name' {
        $logon = $script:Now.AddDays(-2)
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
            New-AdEntry -Name 'PC1' -DnsHostName ' pc1.contoso.com ' -LastLogonTimestamp $logon.ToFileTimeUtc()
            New-AdEntry -Name 'SRV1' -DnsHostName '' -OperatingSystem 'Windows Server 2022 Standard'
        }

        $result = @(Get-LaaTarget)

        $result.Count | Should -Be 2
        $result[0].ComputerName | Should -Be 'pc1.contoso.com'
        $result[0].Source | Should -Be 'ActiveDirectory'
        $result[0].OperatingSystem | Should -Be 'Windows 11 Pro'
        $result[0].LastLogon | Should -Be $logon
        $result[1].ComputerName | Should -Be 'SRV1'
        $result[1].OperatingSystem | Should -Be 'Windows Server 2022 Standard'
        $result[1].LastLogon | Should -BeNullOrEmpty
    }

    It 'removes duplicates case-insensitively' {
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
            New-AdEntry -Name 'PC1' -DnsHostName 'pc1.contoso.com'
            New-AdEntry -Name 'PC1' -DnsHostName 'PC1.CONTOSO.COM'
        }

        @(Get-LaaTarget).Count | Should -Be 1
    }
}

Describe 'Get-LaaTarget from a file' {
    It 'reads one host per line, skipping blanks and comments' {
        $file = Join-Path -Path $TestDrive -ChildPath 'hosts.txt'
        Set-Content -LiteralPath $file -Value @('# workstations', ' pc1 ', '', '   ', 'PC2', 'pc1', 'pc3.contoso.com')

        $result = @(Get-LaaTarget -Path $file)

        $result.ComputerName | Should -Be @('pc1', 'PC2', 'pc3.contoso.com')
        $result | ForEach-Object { $_.Source | Should -Be 'File' }
        $result[0].OperatingSystem | Should -BeNullOrEmpty
        $result[0].LastLogon | Should -BeNullOrEmpty
    }

    It 'returns nothing for an empty text file' {
        $file = Join-Path -Path $TestDrive -ChildPath 'empty.txt'
        Set-Content -LiteralPath $file -Value @()

        @(Get-LaaTarget -Path $file).Count | Should -Be 0
    }

    It 'reads a CSV, preferring DNSHostName over ComputerName and Name' {
        $file = Join-Path -Path $TestDrive -ChildPath 'hosts.csv'
        Set-Content -LiteralPath $file -Value @(
            'Name,DNSHostName,ComputerName,Owner'
            'PC1,pc1.contoso.com,PC1,alice'
            'PC2,,pc2-alias,bob'
            'PC3,,,carol'
            ',,,nobody'
            'pc1,PC1.contoso.com,,dup'
        )

        $result = @(Get-LaaTarget -Path $file)

        $result.ComputerName | Should -Be @('pc1.contoso.com', 'pc2-alias', 'PC3')
    }

    It 'reads a CSV with only a Name column' {
        $file = Join-Path -Path $TestDrive -ChildPath 'names.csv'
        Set-Content -LiteralPath $file -Value @('Name', 'pc1')

        $result = @(Get-LaaTarget -Path $file)

        $result.ComputerName | Should -Be @('pc1')
    }

    It 'fails on a CSV without a usable column' {
        $file = Join-Path -Path $TestDrive -ChildPath 'bad.csv'
        Set-Content -LiteralPath $file -Value @('Host,Owner', 'pc1,alice')

        { Get-LaaTarget -Path $file } | Should -Throw '*DNSHostName, ComputerName or Name*'
    }

    It 'rejects a missing file' {
        { Get-LaaTarget -Path (Join-Path -Path $TestDrive -ChildPath 'nope.txt') } | Should -Throw
    }
}

Describe 'Get-LaaTarget from -ComputerName' {
    It 'trims, skips blanks and dedupes case-insensitively' {
        $result = @(Get-LaaTarget -ComputerName ' pc1 ', 'PC1', '', 'pc2')

        $result.ComputerName | Should -Be @('pc1', 'pc2')
        $result | ForEach-Object { $_.Source | Should -Be 'ComputerName' }
    }

    It 'accepts pipeline input and dedupes across items' {
        $result = @('pc1', 'pc2', 'PC2' | Get-LaaTarget)

        $result.ComputerName | Should -Be @('pc1', 'pc2')
    }

    It 'does not touch Active Directory' {
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith { }

        $names = @('pc1')
        Get-LaaTarget -ComputerName $names | Out-Null

        Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 0 -Exactly
    }
}

Describe 'LDAP wrapper' {
    It 'is not exported' {
        (Get-Command -Module LocalAdminAudit).Name | Should -Not -Contain 'Invoke-LaaLdapSearch'
    }
}
