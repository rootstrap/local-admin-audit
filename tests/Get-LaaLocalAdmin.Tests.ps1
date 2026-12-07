BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    $script:Pc1 = 'pc1'
    $script:Pc1Fqdn = 'pc1.contoso.com'
    $script:OfflinePc = 'offline-pc'
    $script:WorkgroupIp = '10.0.0.5'
    $script:Loopback = '127.0.0.1'
    $script:InvalidHost = 'laa-test.invalid'
    $script:SlowAndOdd = @('slow-pc', 'odd-pc')
    $script:GroupQuery = '*FROM Win32_Group WHERE LocalAccount = TRUE AND SID = ''S-1-5-32-544''*'

    function script:New-CimAccount {
        param([string] $ClassName, [string] $Name, [string] $Domain, [string] $Sid)
        [pscustomobject] @{ ClassName = $ClassName; Name = $Name; Domain = $Domain; SID = $Sid }
    }
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Get-LaaLocalAdmin' {
    BeforeEach {
        # Run the per-host work inline so the wrapper mocks below apply (mocks do not cross runspaces).
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaParallel -MockWith {
            foreach ($item in $InputObject) {
                [pscustomobject] @{
                    InputObject  = $item
                    Output       = @(& (Get-Module -Name LocalAdminAudit) { param($Name, $Splat) Get-LaaComputerAdmin -ComputerName $Name @Splat } $item $Arguments)
                    ErrorMessage = $null
                    TimedOut     = $false
                }
            }
        }
        Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 5985, 135, 445 }
        Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { [pscustomobject] @{ Protocol = $Protocol } }
        Mock -ModuleName LocalAdminAudit -CommandName Close-LaaCimSession -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
            New-CimAccount -ClassName 'Win32_Group' -Name 'Administrators' -Domain 'PC1' -Sid 'S-1-5-32-544'
        } -ParameterFilter { $Query -like $script:GroupQuery }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
            New-CimAccount -ClassName 'Win32_UserAccount' -Name 'Administrator' -Domain 'PC1' -Sid 'S-1-5-21-9-9-9-500'
            New-CimAccount -ClassName 'Win32_Group' -Name 'Domain Admins' -Domain 'CONTOSO' -Sid 'S-1-5-21-1-2-3-512'
            New-CimAccount -ClassName 'Win32_UserAccount' -Name 'jdoe' -Domain 'CONTOSO' -Sid 'S-1-5-21-1-2-3-1104'
        } -ParameterFilter { $Query -like 'ASSOCIATORS OF*' }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -MockWith {
            [pscustomobject] @{ Name = 'Users'; Path = 'WinNT://CONTOSO/PC1/Users'; Sid = 'S-1-5-32-545' }
            [pscustomobject] @{ Name = 'Administrators'; Path = 'WinNT://CONTOSO/PC1/Administrators'; Sid = 'S-1-5-32-544' }
        }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -MockWith {
            [pscustomobject] @{ Name = 'Administrator'; Path = 'WinNT://CONTOSO/PC1/Administrator'; ClassName = 'User'; Sid = 'S-1-5-21-9-9-9-500' }
            [pscustomobject] @{ Name = 'Domain Admins'; Path = 'WinNT://CONTOSO/Domain Admins'; ClassName = 'Group'; Sid = 'S-1-5-21-1-2-3-512' }
        }
    }

    Context 'success over WinRM' {
        It 'returns a Success record with normalized members' {
            $result = @(Get-LaaLocalAdmin -ComputerName $script:Pc1Fqdn)

            $result.Count | Should -Be 1
            $result[0].PSObject.TypeNames | Should -Contain 'LocalAdminAudit.ComputerResult'
            $result[0].ComputerName | Should -Be 'pc1.contoso.com'
            $result[0].Status | Should -Be 'Success'
            $result[0].Online | Should -BeTrue
            $result[0].Method | Should -Be 'WinRM'
            $result[0].Message | Should -BeNullOrEmpty
            $result[0].MemberCount | Should -Be 3

            $members = $result[0].Members
            $members[0].PSObject.TypeNames | Should -Contain 'LocalAdminAudit.Member'
            $members.ComputerName | Should -Be @('pc1.contoso.com', 'pc1.contoso.com', 'pc1.contoso.com')
            $members.MemberName | Should -Be @('Administrator', 'Domain Admins', 'jdoe')
            $members.MemberDomain | Should -Be @('PC1', 'CONTOSO', 'CONTOSO')
            $members.MemberSid | Should -Be @('S-1-5-21-9-9-9-500', 'S-1-5-21-1-2-3-512', 'S-1-5-21-1-2-3-1104')
            $members.MemberType | Should -Be @('User', 'Group', 'User')
            $members.IsLocal | Should -Be @($true, $false, $false)
            $members.IsOrphanedSid | Should -Be @($false, $false, $false)
            $members.Method | Should -Be @('WinRM', 'WinRM', 'WinRM')
        }

        It 'finds the group by SID and closes the CIM session' {
            Get-LaaLocalAdmin -ComputerName $script:Pc1 | Out-Null

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 1 -Exactly -ParameterFilter { $Protocol -eq 'WinRM' -and $ComputerName -eq 'pc1' }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -Times 1 -Exactly -ParameterFilter { $Query -like $script:GroupQuery }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Close-LaaCimSession -Times 1 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -Times 0 -Exactly
        }

        It 'returns a Success record with no members for an empty group' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith { } -ParameterFilter { $Query -like 'ASSOCIATORS OF*' }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1

            $result.Status | Should -Be 'Success'
            $result.MemberCount | Should -Be 0
            @($result.Members).Count | Should -Be 0
        }
    }

    Context 'method order and fallback' {
        It 'falls back from WinRM to DCOM' {
            Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { throw 'The WinRM client cannot process the request.' } -ParameterFilter { $Protocol -eq 'WinRM' }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1

            $result.Status | Should -Be 'Success'
            $result.Method | Should -Be 'Dcom'
            $result.Members.Method | Should -Be @('Dcom', 'Dcom', 'Dcom')
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 1 -Exactly -ParameterFilter { $Protocol -eq 'WinRM' }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 1 -Exactly -ParameterFilter { $Protocol -eq 'Dcom' }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -Times 0 -Exactly
        }

        It 'falls back to ADSI when both CIM methods fail' {
            Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { throw 'RPC server is unavailable.' }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1

            $result.Status | Should -Be 'Success'
            $result.Method | Should -Be 'Adsi'
            $result.Members.MemberName | Should -Be @('Administrator', 'Domain Admins')
            $result.Members.MemberDomain | Should -Be @('PC1', 'CONTOSO')
            $result.Members.IsLocal | Should -Be @($true, $false)
            $result.Members.MemberType | Should -Be @('User', 'Group')
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 2 -Exactly
        }

        It 'skips methods whose port is closed' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 445 }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1

            $result.Method | Should -Be 'Adsi'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 0 -Exactly
        }

        It 'uses only the methods given, in the given order' {
            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1 -Method Adsi, WinRM

            $result.Method | Should -Be 'Adsi'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 0 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -Times 1 -Exactly -ParameterFilter {
                ($Port -join ',') -eq '445,5985'
            }
        }

        It 'returns Error with every method message when all methods fail' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 5985, 445 }
            Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { throw 'WinRM broke' }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -MockWith { throw 'ADSI broke' }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1

            $result.Status | Should -Be 'Error'
            $result.Online | Should -BeTrue
            $result.Method | Should -BeNullOrEmpty
            $result.Message | Should -BeLike '*WinRM: WinRM broke*'
            $result.Message | Should -BeLike '*Dcom: TCP 135 closed*'
            $result.Message | Should -BeLike '*Adsi: ADSI broke*'
            $result.MemberCount | Should -Be 0
        }

        It 'returns Error when the Administrators SID is not found' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith { } -ParameterFilter { $Query -like $script:GroupQuery }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1 -Method WinRM

            $result.Status | Should -Be 'Error'
            $result.Message | Should -BeLike '*S-1-5-32-544*not found*'
        }
    }

    Context 'access denied' {
        It 'returns AccessDenied and stops the fallback' {
            Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith {
                throw (New-Object -TypeName System.UnauthorizedAccessException -ArgumentList 'Access is denied.')
            }

            $result = Get-LaaLocalAdmin -ComputerName $script:Pc1

            $result.Status | Should -Be 'AccessDenied'
            $result.Online | Should -BeTrue
            $result.Method | Should -Be 'WinRM'
            $result.Message | Should -BeLike '*Access is denied*'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 1 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -Times 0 -Exactly
        }

        It 'recognizes E_ACCESSDENIED from ADSI' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 445 }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -MockWith {
                throw (New-Object -TypeName System.Runtime.InteropServices.COMException -ArgumentList 'Zugriff verweigert', -2147024891)
            }

            (Get-LaaLocalAdmin -ComputerName $script:Pc1).Status | Should -Be 'AccessDenied'
        }
    }

    Context 'unreachable hosts' {
        It 'returns Unreachable without trying any method' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { }

            $result = Get-LaaLocalAdmin -ComputerName $script:OfflinePc -ProbeTimeoutMilliseconds 300

            $result.Status | Should -Be 'Unreachable'
            $result.Online | Should -BeFalse
            $result.Message | Should -Be 'No response on TCP 5985, 135, 445 within 300 ms.'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq 'offline-pc' -and $TimeoutMilliseconds -eq 300
            }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 0 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -Times 0 -Exactly
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -Times 0 -Exactly
        }
    }

    Context 'localized group name' {
        It 'queries CIM members with the name returned for S-1-5-32-544' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
                New-CimAccount -ClassName 'Win32_Group' -Name 'Administradores' -Domain 'PC1' -Sid 'S-1-5-32-544'
            } -ParameterFilter { $Query -like $script:GroupQuery }

            (Get-LaaLocalAdmin -ComputerName $script:Pc1).Status | Should -Be 'Success'

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -Times 1 -Exactly -ParameterFilter {
                $Query -eq "ASSOCIATORS OF {Win32_Group.Domain='PC1',Name='Administradores'} WHERE AssocClass = Win32_GroupUser ResultRole = PartComponent"
            }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -Times 0 -Exactly -ParameterFilter { $Query -like '*Administrators*' }
        }

        It 'escapes quotes in CIM group names' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
                New-CimAccount -ClassName 'Win32_Group' -Name "Admin's" -Domain 'PC1' -Sid 'S-1-5-32-544'
            } -ParameterFilter { $Query -like $script:GroupQuery }

            Get-LaaLocalAdmin -ComputerName $script:Pc1 | Out-Null

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -Times 1 -Exactly -ParameterFilter {
                $Query -like "*Name='Admin\'s'}*"
            }
        }

        It 'picks the ADSI group by SID, not by name' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 445 }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -MockWith {
                [pscustomobject] @{ Name = 'Administrators'; Path = 'WinNT://WORKGROUP/PC1/Administrators'; Sid = 'S-1-5-21-9-9-9-1001' }
                [pscustomobject] @{ Name = 'Administratoren'; Path = 'WinNT://WORKGROUP/PC1/Administratoren'; Sid = 'S-1-5-32-544' }
            }

            (Get-LaaLocalAdmin -ComputerName $script:Pc1).Status | Should -Be 'Success'

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -Times 1 -Exactly -ParameterFilter { $GroupName -eq 'Administratoren' }
        }
    }

    Context 'orphaned SIDs' {
        It 'flags members that only resolve to a SID' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 445 }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -MockWith {
                [pscustomobject] @{ Name = 'S-1-5-21-1-2-3-1105'; Path = 'WinNT://S-1-5-21-1-2-3-1105'; ClassName = 'User'; Sid = $null }
            }

            $member = (Get-LaaLocalAdmin -ComputerName $script:Pc1).Members[0]

            $member.IsOrphanedSid | Should -BeTrue
            $member.MemberSid | Should -Be 'S-1-5-21-1-2-3-1105'
            $member.MemberName | Should -Be 'S-1-5-21-1-2-3-1105'
            $member.MemberDomain | Should -BeNullOrEmpty
            $member.MemberType | Should -Be 'Unknown'
            $member.IsLocal | Should -BeFalse
            $member.Method | Should -Be 'Adsi'
        }

        It 'treats a local account on a workgroup computer as local' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 445 }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -MockWith {
                [pscustomobject] @{ Name = 'Administrators'; Path = 'WinNT://PC1/Administrators'; Sid = 'S-1-5-32-544' }
            }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -MockWith {
                [pscustomobject] @{ Name = 'helpdesk'; Path = 'WinNT://PC1/helpdesk'; ClassName = 'User'; Sid = 'S-1-5-21-9-9-9-1002' }
            }

            $member = (Get-LaaLocalAdmin -ComputerName $script:WorkgroupIp).Members[0]

            $member.MemberDomain | Should -Be 'PC1'
            $member.IsLocal | Should -BeTrue
            $member.IsOrphanedSid | Should -BeFalse
        }

        It 'treats a local account as local when the computer is addressed by FQDN' {
            Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 445 }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -MockWith {
                [pscustomobject] @{ Name = 'Administrators'; Path = 'WinNT://CONTOSO/pc1.contoso.com/Administrators'; Sid = 'S-1-5-32-544' }
            }
            Mock -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -MockWith {
                [pscustomobject] @{ Name = 'Administrator'; Path = 'WinNT://CONTOSO/PC1/Administrator'; ClassName = 'User'; Sid = 'S-1-5-21-9-9-9-500' }
                [pscustomobject] @{ Name = 'jdoe'; Path = 'WinNT://CONTOSO/jdoe'; ClassName = 'User'; Sid = 'S-1-5-21-1-2-3-1104' }
            }

            $members = (Get-LaaLocalAdmin -ComputerName $script:Pc1Fqdn).Members

            $members.MemberDomain | Should -Be @('PC1', 'CONTOSO')
            $members.IsLocal | Should -Be @($true, $false)
        }

        It 'reports unknown CIM classes as Unknown' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
                New-CimAccount -ClassName 'Win32_SystemAccount' -Name 'INTERACTIVE' -Domain 'NT AUTHORITY' -Sid 'S-1-5-4'
            } -ParameterFilter { $Query -like 'ASSOCIATORS OF*' }

            $member = (Get-LaaLocalAdmin -ComputerName $script:Pc1).Members[0]

            $member.MemberType | Should -Be 'Unknown'
            $member.IsLocal | Should -BeFalse
        }
    }

    Context 'input, credentials and parallel options' {
        It 'accepts Get-LaaTarget objects and strings from the pipeline, skipping blanks and duplicates' {
            $targets = @(Get-LaaTarget -ComputerName 'pc1', 'pc2')

            $result = @(@($targets) + @('PC1', ' ', 'pc3') | Get-LaaLocalAdmin)

            $result.ComputerName | Should -Be @('pc1', 'pc2', 'pc3')
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaParallel -Times 1 -Exactly
        }

        It 'passes throttle, timeout and module path to the parallel runner' {
            Get-LaaLocalAdmin -ComputerName $script:Pc1 -ThrottleLimit 8 -TimeoutSeconds 20 -ProbeTimeoutMilliseconds 1500 | Out-Null

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaParallel -Times 1 -Exactly -ParameterFilter {
                $ThrottleLimit -eq 8 -and
                $TimeoutSeconds -eq 27 -and
                $Arguments.TimeoutSeconds -eq 20 -and
                $Arguments.ProbeTimeoutMilliseconds -eq 1500 -and
                $ModulePath[0] -like '*LocalAdminAudit.psd1' -and
                -not $Arguments.ContainsKey('Credential')
            }
        }

        It 'defaults to 32 parallel hosts' {
            Get-LaaLocalAdmin -ComputerName $script:Pc1 | Out-Null

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaParallel -Times 1 -Exactly -ParameterFilter { $ThrottleLimit -eq 32 }
        }

        It 'passes -Credential to every method wrapper' {
            $credential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList 'CONTOSO\auditor', (New-Object -TypeName System.Security.SecureString)
            Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { throw 'no' }

            Get-LaaLocalAdmin -ComputerName $script:Pc1 -Credential $credential | Out-Null

            Should -Invoke -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -Times 2 -Exactly -ParameterFilter { $Credential.UserName -eq 'CONTOSO\auditor' }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiLocalGroup -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CONTOSO\auditor' }
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Get-LaaAdsiGroupMember -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CONTOSO\auditor' }
        }

        It 'turns a timed-out or failed worker into an Error record' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaParallel -MockWith {
                [pscustomobject] @{ InputObject = 'slow-pc'; Output = @(); ErrorMessage = 'Timed out after 65 seconds.'; TimedOut = $true }
                [pscustomobject] @{ InputObject = 'odd-pc'; Output = @(); ErrorMessage = $null; TimedOut = $false }
            }

            $result = @(Get-LaaLocalAdmin -ComputerName $script:SlowAndOdd)

            $result.Status | Should -Be @('Error', 'Error')
            $result[0].Message | Should -Be 'Timed out after 65 seconds.'
            $result[1].Message | Should -Be 'No result returned.'
        }
    }
}

Describe 'Get-LaaErrorKind' {
    It 'classifies <Name>' -ForEach @(
        @{ Name = 'UnauthorizedAccessException'; Exception = (New-Object -TypeName System.UnauthorizedAccessException -ArgumentList 'denied'); Expected = 'AccessDenied' }
        @{ Name = 'HRESULT 0x80070005'; Exception = (New-Object -TypeName System.Runtime.InteropServices.COMException -ArgumentList 'x', -2147024891); Expected = 'AccessDenied' }
        @{ Name = 'a wrapped access denied'; Exception = (New-Object -TypeName System.Exception -ArgumentList 'outer', (New-Object -TypeName System.UnauthorizedAccessException -ArgumentList 'inner')); Expected = 'AccessDenied' }
        @{ Name = 'any other error'; Exception = (New-Object -TypeName System.InvalidOperationException -ArgumentList 'RPC server unavailable'); Expected = 'Error' }
    ) {
        InModuleScope -ModuleName LocalAdminAudit -Parameters @{ Exception = $Exception; Expected = $Expected } {
            param($Exception, $Expected)
            $record = New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList $Exception, 'Test', ([System.Management.Automation.ErrorCategory]::NotSpecified), $null
            Get-LaaErrorKind -ErrorRecord $record | Should -Be $Expected
        }
    }
}

Describe 'Test-LaaTcpPort' {
    It 'returns only the ports that accept a connection' {
        $listener = New-Object -TypeName System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Loopback), 0
        $listener.Start()
        $closedListener = New-Object -TypeName System.Net.Sockets.TcpListener -ArgumentList ([System.Net.IPAddress]::Loopback), 0
        $closedListener.Start()
        $closedPort = $closedListener.LocalEndpoint.Port
        $closedListener.Stop()
        try {
            $openPort = $listener.LocalEndpoint.Port
            $result = InModuleScope -ModuleName LocalAdminAudit -Parameters @{ Ports = @($openPort, $closedPort); Target = $script:Loopback } {
                param($Ports, $Target)
                @(Test-LaaTcpPort -ComputerName $Target -Port $Ports -TimeoutMilliseconds 2000)
            }
            @($result) | Should -Be @($openPort)
        }
        finally {
            $listener.Stop()
        }
    }

    It 'returns nothing for a name that does not resolve' {
        $result = InModuleScope -ModuleName LocalAdminAudit -Parameters @{ Target = $script:InvalidHost } {
            param($Target)
            @(Test-LaaTcpPort -ComputerName $Target -Port 5985, 135, 445 -TimeoutMilliseconds 1000)
        }
        @($result).Count | Should -Be 0
    }
}

Describe 'Invoke-LaaParallel' {
    It 'runs the script block once per item with the arguments' {
        $result = InModuleScope -ModuleName LocalAdminAudit {
            @(Invoke-LaaParallel -InputObject @(1, 2, 3) -ScriptBlock { param($Item, $Arguments) $Item * $Arguments.Factor } -Arguments @{ Factor = 10 } -ThrottleLimit 2)
        }

        $result.Count | Should -Be 3
        @($result | Sort-Object -Property InputObject | ForEach-Object { $_.Output[0] }) | Should -Be @(10, 20, 30)
        $result.TimedOut | Should -Not -Contain $true
    }

    It 'returns nothing for no input' {
        $result = @(InModuleScope -ModuleName LocalAdminAudit {
                Invoke-LaaParallel -InputObject @() -ScriptBlock { 'never' }
            })
        $result.Count | Should -Be 0
    }

    It 'runs items concurrently' {
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        InModuleScope -ModuleName LocalAdminAudit {
            Invoke-LaaParallel -InputObject @(1, 2, 3, 4) -ScriptBlock { Start-Sleep -Seconds 2 } -ThrottleLimit 4 | Out-Null
        }
        $clock.Elapsed.TotalSeconds | Should -BeLessThan 6
    }

    It 'runs no more items at once than the throttle limit' {
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        InModuleScope -ModuleName LocalAdminAudit {
            Invoke-LaaParallel -InputObject @(1, 2, 3) -ScriptBlock { Start-Sleep -Seconds 1 } -ThrottleLimit 1 | Out-Null
        }
        $clock.Elapsed.TotalSeconds | Should -BeGreaterOrEqual 2.9
    }

    It 'stops items that exceed the timeout without waiting for them' {
        $clock = [System.Diagnostics.Stopwatch]::StartNew()
        $result = InModuleScope -ModuleName LocalAdminAudit {
            @(Invoke-LaaParallel -InputObject @('slow', 'fast') -ScriptBlock { param($Item) if ($Item -eq 'slow') { Start-Sleep -Seconds 60 }; $Item } -ThrottleLimit 1 -TimeoutSeconds 1)
        }
        $clock.Elapsed.TotalSeconds | Should -BeLessThan 20

        $slow = $result | Where-Object { $_.InputObject -eq 'slow' }
        $slow.TimedOut | Should -BeTrue
        $slow.ErrorMessage | Should -Be 'Timed out after 1 seconds.'
        ($result | Where-Object { $_.InputObject -eq 'fast' }).Output | Should -Be @('fast')
    }

    It 'reports a worker exception as ErrorMessage' {
        $result = InModuleScope -ModuleName LocalAdminAudit {
            Invoke-LaaParallel -InputObject @('x') -ScriptBlock { throw 'worker failed' }
        }
        $result.ErrorMessage | Should -Be 'worker failed'
        $result.TimedOut | Should -BeFalse
    }
}

Describe 'Get-LaaLocalAdmin without mocks' {
    It 'reaches the private per-host function from worker runspaces and reports unreachable hosts quickly' {
        $clock = [System.Diagnostics.Stopwatch]::StartNew()

        $result = @('laa-a.invalid', 'laa-b.invalid' | Get-LaaLocalAdmin -ProbeTimeoutMilliseconds 1000)

        $clock.Elapsed.TotalSeconds | Should -BeLessThan 30
        $result.Count | Should -Be 2
        $result.Status | Should -Be @('Unreachable', 'Unreachable')
        $result.Online | Should -Be @($false, $false)
    }

    It 'exports Get-LaaLocalAdmin but not its helpers' {
        $exported = @((Get-Command -Module LocalAdminAudit).Name)
        $exported | Should -Contain 'Get-LaaLocalAdmin'
        foreach ($helper in @('Get-LaaComputerAdmin', 'Invoke-LaaParallel', 'Test-LaaTcpPort', 'Open-LaaCimSession', 'Invoke-LaaCimQuery', 'Get-LaaAdsiGroupMember')) {
            $exported | Should -Not -Contain $helper
        }
    }
}
