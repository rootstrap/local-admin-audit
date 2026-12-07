BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path (Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit') -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    Import-Module -Name $script:ManifestPath -Force -ErrorAction Stop

    $script:Hostile = '<script>alert("x")</script>'
    $script:MembershipColumns = @('ComputerName', 'Account', 'MemberName', 'MemberDomain', 'MemberSid', 'MemberType', 'IsLocal', 'IsOrphanedSid', 'AccountEnabled', 'Via', 'Status', 'Reason', 'Flags')
    $script:StatusColumns = @('ComputerName', 'Status', 'Online', 'Method', 'MemberCount', 'Message')

    function script:New-CimAccount {
        param([string] $ClassName, [string] $Name, [string] $Domain, [string] $Sid)
        [pscustomobject] @{ ClassName = $ClassName; Name = $Name; Domain = $Domain; SID = $Sid }
    }

    function script:Get-CsvHeader {
        param([string] $Path)
        @((Get-Content -LiteralPath $Path -Encoding UTF8 -TotalCount 1).Split(',') | ForEach-Object { $_.Trim('"') })
    }

    $script:ExpectedOnly = @(
        New-CimAccount -ClassName 'Win32_UserAccount' -Name 'Administrator' -Domain 'PC1' -Sid 'S-1-5-21-9-9-9-500'
        New-CimAccount -ClassName 'Win32_Group' -Name 'Domain Admins' -Domain 'CONTOSO' -Sid 'S-1-5-21-1-2-3-512'
    )
    $script:WithUnexpected = $script:ExpectedOnly + @(
        New-CimAccount -ClassName 'Win32_UserAccount' -Name $script:Hostile -Domain 'CONTOSO' -Sid 'S-1-5-21-1-2-3-1104'
        New-CimAccount -ClassName 'Win32_Group' -Name '=HYPERLINK("http://x")' -Domain 'CONTOSO' -Sid 'S-1-5-21-1-2-3-1200'
    )
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'Invoke-LocalAdminAudit' {
    BeforeEach {
        $script:Members = $script:WithUnexpected
        $script:Out = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))

        # Targets from AD: two online computers and one offline.
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
            foreach ($name in @('pc1', 'pc2', 'offline')) {
                [pscustomobject] @{ name = $name; dNSHostName = "$name.contoso.com"; operatingSystem = 'Windows 11 Enterprise'; lastLogonTimestamp = $null }
            }
        }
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
        Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { 5985, 135, 445 }
        Mock -ModuleName LocalAdminAudit -CommandName Test-LaaTcpPort -MockWith { } -ParameterFilter { $ComputerName -like 'offline*' }
        Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { [pscustomobject] @{ Protocol = $Protocol } }
        Mock -ModuleName LocalAdminAudit -CommandName Close-LaaCimSession -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith {
            New-CimAccount -ClassName 'Win32_Group' -Name 'Administrators' -Domain 'PC1' -Sid 'S-1-5-32-544'
        } -ParameterFilter { $Query -like '*FROM Win32_Group*' }
        Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaCimQuery -MockWith { $script:Members } -ParameterFilter { $Query -like 'ASSOCIATORS OF*' }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryAccount -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryGroupMember -MockWith { }
        Mock -ModuleName LocalAdminAudit -CommandName Get-LaaDirectoryComputer -MockWith { }
    }

    Context 'end to end with mocked collectors' {
        It 'audits AD computers and returns a result object with counts and file paths' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'run'

            $result.PSObject.TypeNames | Should -Contain 'LocalAdminAudit.AuditResult'
            $result.ComputerCount | Should -Be 3
            $result.SuccessCount | Should -Be 2
            $result.UnreachableCount | Should -Be 1
            $result.MembershipCount | Should -Be 8
            $result.UnexpectedCount | Should -Be 4
            $result.UnexpectedComputerCount | Should -Be 2
            $result.ChangeCount | Should -BeNullOrEmpty
            $result.ExitCode | Should -Be 0
            @($result.Results).Count | Should -Be 3
            @($result.Findings).Count | Should -Be 8
            foreach ($path in @($result.MembershipCsvPath, $result.StatusCsvPath, $result.JsonPath, $result.HtmlPath)) {
                Test-Path -LiteralPath $path -PathType Leaf | Should -BeTrue
                Split-Path -Path $path -Parent | Should -Be (Get-Item -LiteralPath $script:Out).FullName
            }
            Split-Path -Path $result.HtmlPath -Leaf | Should -Be 'run.html'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 1 -Exactly
        }

        It 'uses a timestamped report name and creates the output folder' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out

            Split-Path -Path $result.JsonPath -Leaf | Should -Match '^LocalAdminAudit-\d{8}-\d{6}\.json$'
        }

        It 'takes computer names from the pipeline without querying AD' {
            $result = 'pc1', 'offline-9' | Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'names'

            $result.ComputerCount | Should -Be 2
            @($result.Results | Where-Object Status -eq 'Unreachable').ComputerName | Should -Be 'offline-9'
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 0 -Exactly
        }

        It 'takes computer names from a file without querying AD' {
            $list = Join-Path -Path $TestDrive -ChildPath 'hosts.txt'
            Set-Content -LiteralPath $list -Value @('pc1', 'pc2') -Encoding UTF8

            $result = Invoke-LocalAdminAudit -Path $list -OutputPath $script:Out -ReportName 'file'

            $result.ComputerCount | Should -Be 2
            $result.SuccessCount | Should -Be 2
            Should -Invoke -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -Times 0 -Exactly
        }

        It 'writes reports with no rows when no computers are found' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith { }

            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'empty' -WarningAction SilentlyContinue

            $result.ComputerCount | Should -Be 0
            Get-CsvHeader -Path $result.MembershipCsvPath | Should -Be $script:MembershipColumns
            Get-CsvHeader -Path $result.StatusCsvPath | Should -Be $script:StatusColumns
            Test-Path -LiteralPath $result.HtmlPath | Should -BeTrue
        }
    }

    Context 'CSV exports' {
        It 'writes the memberships CSV with the expected columns, joined flags and formula escaping' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'csv'

            Get-CsvHeader -Path $result.MembershipCsvPath | Should -Be $script:MembershipColumns
            $rows = @(Import-Csv -LiteralPath $result.MembershipCsvPath)
            $rows.Count | Should -Be 8
            $user = @($rows | Where-Object MemberSid -eq 'S-1-5-21-1-2-3-1104')[0]
            $user.MemberName | Should -Be $script:Hostile
            $user.Status | Should -Be 'Unexpected'
            $user.Flags | Should -Be 'DomainUser'
            $formula = @($rows | Where-Object MemberSid -eq 'S-1-5-21-1-2-3-1200')[0]
            $formula.MemberName | Should -Be '''=HYPERLINK("http://x")'
            $formula.Account | Should -Be 'CONTOSO\=HYPERLINK("http://x")'
        }

        It 'writes the status CSV with the computers that could not be read' {
            Mock -ModuleName LocalAdminAudit -CommandName Open-LaaCimSession -MockWith { throw (New-Object -TypeName System.UnauthorizedAccessException -ArgumentList 'Access is denied.') } -ParameterFilter { $ComputerName -like 'pc2*' }

            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'status'

            Get-CsvHeader -Path $result.StatusCsvPath | Should -Be $script:StatusColumns
            $rows = @(Import-Csv -LiteralPath $result.StatusCsvPath)
            $rows.ComputerName | Should -Be @('pc2.contoso.com', 'offline.contoso.com')
            $rows.Status | Should -Be @('AccessDenied', 'Unreachable')
            $rows[1].Online | Should -Be 'False'
            $rows[0].Message | Should -Not -BeNullOrEmpty
            $result.AccessDeniedCount | Should -Be 1
        }

        It 'writes the CSV files as UTF-8 with a byte order mark' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'bom'

            foreach ($path in @($result.MembershipCsvPath, $result.StatusCsvPath)) {
                $bytes = [System.IO.File]::ReadAllBytes($path)
                $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
            }
        }
    }

    Context 'HTML report' {
        It 'is a single file with inline CSS and JavaScript only' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'html'
            $html = Get-Content -LiteralPath $result.HtmlPath -Raw -Encoding UTF8

            $html | Should -Match '<style>'
            $html | Should -Match '<script>'
            $html | Should -Not -Match '<link'
            $html | Should -Not -Match '\ssrc='
            $html | Should -Match 'Content-Security-Policy'
            $html | Should -Match 'id="memberships"'
            $html | Should -Match 'id="filter-text"'
            $html | Should -Match 'Top unexpected accounts'
            $html | Should -Match 'id="not-read"'
            $html | Should -Match 'offline\.contoso\.com'
            $html | Should -Not -Match 'Changes since baseline'
        }

        It 'HTML-encodes account names' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'encode'
            $html = Get-Content -LiteralPath $result.HtmlPath -Raw -Encoding UTF8

            $html | Should -Not -Match ([regex]::Escape($script:Hostile))
            $html | Should -Match ([regex]::Escape('&lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;'))
            # Only the report's own script block.
            ([regex]::Matches($html, '<script')).Count | Should -Be 1
        }

        It 'HTML-encodes computer names and messages of unread hosts' {
            Mock -ModuleName LocalAdminAudit -CommandName Invoke-LaaLdapSearch -MockWith {
                [pscustomobject] @{ name = 'offline'; dNSHostName = 'offline"><img onerror=x>'; operatingSystem = $null; lastLogonTimestamp = $null }
            }

            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'encode2'
            $html = Get-Content -LiteralPath $result.HtmlPath -Raw -Encoding UTF8

            $html | Should -Not -Match '<img'
            $html | Should -Match ([regex]::Escape('offline&quot;&gt;&lt;img onerror=x&gt;'))
        }
    }

    Context 'JSON and baseline' {
        It 'writes a JSON report that Compare-LaaBaseline reads as a baseline' {
            $first = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'first'
            $doc = Get-Content -LiteralPath $first.JsonPath -Raw -Encoding UTF8 | ConvertFrom-Json

            $doc.Tool | Should -Be 'LocalAdminAudit'
            @($doc.Computers).Count | Should -Be 3
            @($doc.Findings).Count | Should -Be 8
            @(@($doc.Computers | Where-Object ComputerName -eq 'pc1.contoso.com')[0].Members).Count | Should -Be 4

            @(Compare-LaaBaseline -BaselinePath $first.JsonPath -Path $first.JsonPath).Count | Should -Be 0
        }

        It 'reports changes against -BaselinePath and shows them in the HTML' {
            $script:Members = $script:ExpectedOnly
            $first = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'base'
            $script:Members = $script:WithUnexpected

            $second = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'next' -BaselinePath $first.JsonPath

            $second.ChangeCount | Should -Be 4
            @($second.Changes | Where-Object ChangeType -eq 'Added').Count | Should -Be 4
            # The offline computer was unreadable both times, so it is not a change.
            @($second.Changes | Where-Object ComputerName -like 'offline*').Count | Should -Be 0
            $html = Get-Content -LiteralPath $second.HtmlPath -Raw -Encoding UTF8
            $html | Should -Match 'Changes since baseline'
            $html | Should -Match 'id="changes"'
        }

        It 'reads the baseline before overwriting a report with the same name' {
            $script:Members = $script:ExpectedOnly
            $first = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'latest'
            $script:Members = $script:WithUnexpected

            $second = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'latest' -BaselinePath $first.JsonPath

            $second.ChangeCount | Should -Be 4
        }

        It 'warns and skips the comparison when the baseline file does not exist yet' {
            $missing = Join-Path -Path $TestDrive -ChildPath 'missing.json'

            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'nobase' -BaselinePath $missing -WarningVariable warnings -WarningAction SilentlyContinue

            @($warnings | Where-Object { [string] $_ -like "Baseline*not found*" }).Count | Should -Be 1
            $result.ChangeCount | Should -BeNullOrEmpty
            $result.Changes | Should -BeNullOrEmpty
        }
    }

    Context 'exit code' {
        AfterEach {
            $global:LASTEXITCODE = 0
        }

        It 'sets a non-zero exit code with -FailOnUnexpected when unexpected admins are found' {
            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'fail' -FailOnUnexpected

            $result.ExitCode | Should -Be 1
            $global:LASTEXITCODE | Should -Be 1
        }

        It 'sets exit code 0 with -FailOnUnexpected when everything is expected' {
            $script:Members = $script:ExpectedOnly
            $global:LASTEXITCODE = 5

            $result = Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'pass' -FailOnUnexpected

            $result.UnexpectedCount | Should -Be 0
            $result.ExitCode | Should -Be 0
            $global:LASTEXITCODE | Should -Be 0
        }

        It 'keeps exit code 0 without -FailOnUnexpected' {
            (Invoke-LocalAdminAudit -OutputPath $script:Out -ReportName 'nofail').ExitCode | Should -Be 0
        }
    }
}
