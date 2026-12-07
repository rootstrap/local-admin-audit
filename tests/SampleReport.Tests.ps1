<#
    End-to-end run of Invoke-LocalAdminAudit on a small fictional network (CONTOSO), with
    every network and AD wrapper mocked. It runs with the other tests, and
    './build.ps1 -Task Sample' runs it with LAA_SAMPLE_OUTPUT set to docs/sample-report to
    refresh the sample report linked from the README. No real computer or domain is contacted.
#>

BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path (Join-Path -Path (Join-Path -Path $script:RepoRoot -ChildPath 'src') -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    $script:ConfigPath = Join-Path -Path (Join-Path -Path $script:RepoRoot -ChildPath 'examples') -ChildPath 'laa.config.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    # Where to keep the sample files; a temporary folder unless LAA_SAMPLE_OUTPUT is set.
    $script:SampleDir = $env:LAA_SAMPLE_OUTPUT
    if ([string]::IsNullOrWhiteSpace($script:SampleDir)) {
        $script:SampleDir = Join-Path -Path $TestDrive -ChildPath 'sample-report'
    }
    if (-not (Test-Path -LiteralPath $script:SampleDir -PathType Container)) {
        [void] (New-Item -Path $script:SampleDir -ItemType Directory -Force)
    }

    $domainSid = 'S-1-5-21-1111111111-2222222222-3333333333'
    function script:New-SampleAccount {
        param([string] $Class, [string] $Name, [string] $Domain, [string] $Sid)
        [pscustomobject] @{ ClassName = $Class; Name = $Name; Domain = $Domain; SID = $Sid }
    }
    function script:New-SampleBaseMember {
        param([string] $Computer, [int] $Index)
        $short = $Computer.Split('.')[0]
        New-SampleAccount -Class 'Win32_UserAccount' -Name 'Administrator' -Domain $short -Sid "S-1-5-21-90$Index-91$Index-92$Index-500"
        New-SampleAccount -Class 'Win32_Group' -Name 'Domain Admins' -Domain 'CONTOSO' -Sid "$domainSid-512"
    }

    $workstationAdmins = New-SampleAccount -Class 'Win32_Group' -Name 'Workstation Admins' -Domain 'CONTOSO' -Sid "$domainSid-1105"
    $script:Current = @{
        'WS-0101' = @((New-SampleBaseMember -Computer 'WS-0101' -Index 1) + $workstationAdmins + (New-SampleAccount -Class 'Win32_UserAccount' -Name 'LapsAdmin' -Domain 'WS-0101' -Sid 'S-1-5-21-901-911-921-1001'))
        'WS-0102' = @((New-SampleBaseMember -Computer 'WS-0102' -Index 2) + $workstationAdmins + (New-SampleAccount -Class 'Win32_UserAccount' -Name 'jdoe' -Domain 'CONTOSO' -Sid "$domainSid-1311"))
        'WS-0103' = @((New-SampleBaseMember -Computer 'WS-0103' -Index 3) + $workstationAdmins + (New-SampleAccount -Class 'Win32_Group' -Name 'Domain Users' -Domain 'CONTOSO' -Sid "$domainSid-513"))
        'WS-0104' = @((New-SampleBaseMember -Computer 'WS-0104' -Index 4) + $workstationAdmins +
            (New-SampleAccount -Class '' -Name "$domainSid-1187" -Domain '' -Sid '') +
            (New-SampleAccount -Class 'Win32_UserAccount' -Name 'helpdesk' -Domain 'WS-0104' -Sid 'S-1-5-21-904-914-924-1002'))
        'SQL-01'  = @((New-SampleBaseMember -Computer 'SQL-01' -Index 5) + (New-SampleAccount -Class 'Win32_Group' -Name 'SQL Admins' -Domain 'CONTOSO' -Sid "$domainSid-1402"))
    }
    # Last month: jdoe and Domain Users were not there, a contractor was, and SQL-01 was not audited.
    $script:Previous = @{
        'WS-0101' = $script:Current['WS-0101']
        'WS-0102' = @((New-SampleBaseMember -Computer 'WS-0102' -Index 2) + $workstationAdmins)
        'WS-0103' = @((New-SampleBaseMember -Computer 'WS-0103' -Index 3) + $workstationAdmins)
        'WS-0104' = @($script:Current['WS-0104'] + (New-SampleAccount -Class 'Win32_UserAccount' -Name 'contractor7' -Domain 'CONTOSO' -Sid "$domainSid-1290"))
    }
    $script:Computers = @('WS-0101', 'WS-0102', 'WS-0103', 'WS-0104', 'WS-0105', 'WS-0106', 'SQL-01')
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Sample report (mocked CONTOSO network)' {
    BeforeAll {
        $script:Members = $script:Previous

        # Run the per-host work inline so the wrapper mocks apply (mocks do not cross runspaces).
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
        # WS-0105 is switched off; every other computer answers.
        Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 5985, 135, 445 }
        Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { } -ParameterFilter { $ComputerName -eq 'WS-0105' }
        # WS-0106 refuses the audit account.
        Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith {
            if ($ComputerName -eq 'WS-0106') {
                throw (New-Object -TypeName System.UnauthorizedAccessException -ArgumentList 'Access is denied.')
            }
            [pscustomobject] @{ ComputerName = $ComputerName; Protocol = $Protocol }
        }
        Mock -ModuleName LocalAdminAudit -CommandName Close-LaaCimSession -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
            [pscustomobject] @{ Name = 'Administrators'; Domain = $Session.ComputerName; SID = 'S-1-5-32-544' }
        } -ParameterFilter { $Query -like '*FROM Win32_Group*' }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
            $script:Members[$Session.ComputerName]
        } -ParameterFilter { $Query -like 'ASSOCIATORS OF*' }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith {
            [pscustomobject] @{ DistinguishedName = "CN=$Sid,CN=Users,DC=contoso,DC=com"; Name = 'jdoe'; Sid = $Sid; Kind = 'User'; Enabled = $true }
        }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryComputer -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith { throw 'No directory in the sample.' }

        $common = @{ OutputPath = '.'; ConfigPath = $script:ConfigPath }
        Push-Location -LiteralPath $script:SampleDir
        try {
            $previous = $script:Computers | Where-Object { $_ -ne 'SQL-01' } | Invoke-LocalAdminAudit @common -ReportName 'sample-baseline'
            foreach ($path in @($previous.MembershipCsvPath, $previous.StatusCsvPath, $previous.HtmlPath)) {
                Remove-Item -LiteralPath $path
            }

            $script:Members = $script:Current
            # Relative baseline path so no local folder name ends up in the report.
            $script:Run = $script:Computers | Invoke-LocalAdminAudit @common -ReportName 'sample-report' -BaselinePath 'sample-baseline.json'
        }
        finally {
            Pop-Location
        }
        $script:Html = Get-Content -LiteralPath $script:Run.HtmlPath -Raw -Encoding UTF8
    }

    It 'reads every reachable computer and reports the two that could not be read' {
        $script:Run.ComputerCount | Should -Be 7
        $script:Run.SuccessCount | Should -Be 5
        $script:Run.UnreachableCount | Should -Be 1
        $script:Run.AccessDeniedCount | Should -Be 1
    }

    It 'flags one unexpected membership of each kind' {
        $unexpected = @($script:Run.Findings | Where-Object Status -eq 'Unexpected')
        ($unexpected | ForEach-Object { '{0} {1} {2}' -f $_.ComputerName, $_.Account, ($_.Flags -join '+') } | Sort-Object) | Should -Be @(
            'WS-0102 CONTOSO\jdoe DomainUser'
            'WS-0103 CONTOSO\Domain Users BroadGroup'
            'WS-0104 .\helpdesk LocalAccount'
            "WS-0104 S-1-5-21-1111111111-2222222222-3333333333-1187 OrphanedSid"
        )
    }

    It 'treats the config and default admins as expected, including the SQL-* exception and LAPS account' {
        $expected = @($script:Run.Findings | Where-Object Status -eq 'Expected')
        $expected.Count | Should -Be 16
        @($expected | Where-Object { $_.ComputerName -eq 'SQL-01' -and $_.Account -eq 'CONTOSO\SQL Admins' }).Count | Should -Be 1
        @($expected | Where-Object { $_.Account -eq '.\LapsAdmin' }).Count | Should -Be 1
    }

    It 'lists the changes since the baseline' {
        ($script:Run.Changes | ForEach-Object { '{0} {1} {2}' -f $_.ChangeType, $_.ComputerName, $_.Account } | Sort-Object) | Should -Be @(
            'Added WS-0102 CONTOSO\jdoe'
            'Added WS-0103 CONTOSO\Domain Users'
            'NewComputer SQL-01 '
            'Removed WS-0104 CONTOSO\contractor7'
        )
    }

    It 'writes a self-contained HTML report without local paths' {
        $script:Html | Should -Match 'sample-baseline\.json'
        $script:Html | Should -Not -Match '(?i)[a-z]:\\|/home/|/tmp/|/workspace/|src="http|href="http'
        $script:Html | Should -Match 'WS-0106'
    }
}
