function Invoke-LocalAdminAudit {
    <#
    .SYNOPSIS
        Audits local Administrators end to end and writes CSV, JSON and HTML reports.
    .DESCRIPTION
        Read-only. Runs Get-LaaTarget, Get-LaaLocalAdmin and Test-LaaFinding, compares
        with a previous run when -BaselinePath is given (Compare-LaaBaseline), and writes
        four files to OutputPath:

          <ReportName>-memberships.csv  one row per membership with Status, Reason and Flags
          <ReportName>-status.csv       computers that could not be read (Unreachable, AccessDenied, Error)
          <ReportName>.json             the full run; use it as -BaselinePath next time
          <ReportName>.html             single-file report, no external resources

        With no target parameter, all enabled computers in Active Directory are audited.

        Returns one LocalAdminAudit.AuditResult with the counts, ExitCode, the file
        paths, and the Results, Findings and Changes objects.
    .PARAMETER ComputerName
        Computers to audit instead of Active Directory. Accepts the pipeline.
    .PARAMETER Path
        A .txt or .csv file of computers to audit (see Get-LaaTarget).
    .PARAMETER SearchBase
        Active Directory OU to search (see Get-LaaTarget).
    .PARAMETER Filter
        LDAP filter for the computers (see Get-LaaTarget).
    .PARAMETER ExcludeServers
        Skip computers whose operating system contains "Server".
    .PARAMETER ActiveWithinDays
        Only computers that logged on to the domain within this many days.
    .PARAMETER Server
        Domain controller or domain for the LDAP lookups.
    .PARAMETER Credential
        Account used for LDAP and for reading the computers. Passed through, never stored.
    .PARAMETER Method
        Collection methods, in order (see Get-LaaLocalAdmin). Defaults to WinRM, Dcom, Adsi.
    .PARAMETER ThrottleLimit
        Computers queried at the same time. Default 32.
    .PARAMETER TimeoutSeconds
        Maximum time per computer. Default 60.
    .PARAMETER ConfigPath
        Expected-admins config (.psd1 or .json, see Test-LaaFinding).
    .PARAMETER ExpandGroups
        Also list the members of domain groups (see Test-LaaFinding).
    .PARAMETER BaselinePath
        JSON report of a previous run. Changes are listed in the result and the HTML
        report. If the file does not exist yet (first scheduled run), a warning is
        written and no comparison is made.
    .PARAMETER OutputPath
        Folder for the reports; created if missing. Defaults to the current folder.
    .PARAMETER ReportName
        Base name of the report files. Defaults to LocalAdminAudit-<yyyyMMdd-HHmmss>.
    .PARAMETER FailOnUnexpected
        Set ExitCode and $LASTEXITCODE to 1 when any unexpected membership is found
        (0 otherwise), for scheduled tasks: end the task command with 'exit $LASTEXITCODE'.
    .EXAMPLE
        Invoke-LocalAdminAudit -OutputPath .\reports
    .EXAMPLE
        Invoke-LocalAdminAudit -SearchBase 'OU=Workstations,DC=contoso,DC=com' -ConfigPath .\laa.config.psd1 -BaselinePath .\reports\last.json -OutputPath .\reports -FailOnUnexpected
    .EXAMPLE
        'pc01', 'pc02' | Invoke-LocalAdminAudit -OutputPath .\reports -ReportName pilot
    #>
    [CmdletBinding(DefaultParameterSetName = 'ActiveDirectory')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'ComputerName', ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [AllowEmptyString()]
        [string[]] $ComputerName,

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [string] $Path,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [string] $SearchBase,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [string] $Filter,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [switch] $ExcludeServers,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [ValidateRange(1, 36500)]
        [int] $ActiveWithinDays,

        [string] $Server,

        [pscredential]
        [System.Management.Automation.Credential()]
        $Credential = [pscredential]::Empty,

        [ValidateSet('WinRM', 'Dcom', 'Adsi')]
        [string[]] $Method = @('WinRM', 'Dcom', 'Adsi'),

        [ValidateRange(1, 1024)]
        [int] $ThrottleLimit = 32,

        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 60,

        [string] $ConfigPath,

        [switch] $ExpandGroups,

        [string] $BaselinePath,

        [string] $OutputPath = '.',

        [ValidatePattern('^[^\\/:*?"<>|]+$')]
        [string] $ReportName,

        [switch] $FailOnUnexpected
    )

    begin {
        $startTime = Get-Date
        $names = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if ([string]::IsNullOrWhiteSpace($ReportName)) {
            $ReportName = 'LocalAdminAudit-' + $startTime.ToString('yyyyMMdd-HHmmss')
        }
        $hasCredential = $Credential -ne [pscredential]::Empty
    }

    process {
        foreach ($name in $ComputerName) {
            $names.Add($name)
        }
    }

    end {
        # Read the baseline before anything is written: it may be the file this run replaces.
        $baseline = $null
        if (-not [string]::IsNullOrWhiteSpace($BaselinePath)) {
            if (Test-Path -LiteralPath $BaselinePath -PathType Leaf) {
                $baseline = @(Read-LaaJsonFile -Path $BaselinePath)
            }
            else {
                Write-Warning -Message "Baseline '$BaselinePath' not found; no changes are reported this time."
            }
        }

        if (-not (Test-Path -LiteralPath $OutputPath -PathType Container)) {
            [void] (New-Item -Path $OutputPath -ItemType Directory -Force)
        }
        $directory = (Resolve-Path -LiteralPath $OutputPath).ProviderPath

        $targetArgs = @{}
        switch ($PSCmdlet.ParameterSetName) {
            'ComputerName' { $targetArgs.ComputerName = $names.ToArray() }
            'Path' { $targetArgs.Path = $Path }
            default {
                foreach ($key in @('SearchBase', 'Filter', 'ExcludeServers', 'ActiveWithinDays', 'Server')) {
                    if ($PSBoundParameters.ContainsKey($key)) {
                        $targetArgs[$key] = $PSBoundParameters[$key]
                    }
                }
                if ($hasCredential) {
                    $targetArgs.Credential = $Credential
                }
            }
        }
        Write-Verbose -Message 'Finding target computers.'
        $targets = @()
        if ($PSCmdlet.ParameterSetName -ne 'ComputerName' -or $names.Count -gt 0) {
            $targets = @(Get-LaaTarget @targetArgs)
        }
        if ($targets.Count -eq 0) {
            Write-Warning -Message 'No target computers found.'
        }

        $collectArgs = @{ Method = $Method; ThrottleLimit = $ThrottleLimit; TimeoutSeconds = $TimeoutSeconds }
        if ($hasCredential) {
            $collectArgs.Credential = $Credential
        }
        Write-Verbose -Message "Reading local Administrators on $($targets.Count) computer(s)."
        $results = @()
        if ($targets.Count -gt 0) {
            $results = @($targets | Get-LaaLocalAdmin @collectArgs | Sort-Object -Property ComputerName)
        }

        $analysisArgs = @{ ExpandGroups = $ExpandGroups }
        foreach ($key in @('ConfigPath', 'Server')) {
            if ($PSBoundParameters.ContainsKey($key)) {
                $analysisArgs[$key] = $PSBoundParameters[$key]
            }
        }
        if ($hasCredential) {
            $analysisArgs.Credential = $Credential
        }
        $findings = @()
        if ($results.Count -gt 0) {
            $findings = @($results | Test-LaaFinding @analysisArgs)
        }
        else {
            # Still validate the config so a broken file is reported on an empty run.
            [void] (@() | Test-LaaFinding @analysisArgs)
        }

        $changes = $null
        if ($null -ne $baseline) {
            $changes = @(Compare-LaaBaseline -Baseline $baseline -InputObject $results)
        }

        $files = Export-LaaReport -Directory $directory -Name $ReportName -Result $results -Finding $findings -Change $changes -BaselinePath $BaselinePath -GeneratedAt $startTime

        $unexpected = @($findings | Where-Object { $_.Status -eq 'Unexpected' })
        $exitCode = 0
        if ($FailOnUnexpected -and $unexpected.Count -gt 0) {
            $exitCode = 1
        }
        if ($FailOnUnexpected) {
            # A function must not call exit (it would close the caller's session); scheduled
            # tasks end their command with 'exit $LASTEXITCODE'.
            Set-Variable -Name 'LASTEXITCODE' -Value $exitCode -Scope Global
        }

        $changeCount = $null
        if ($null -ne $changes) {
            $changeCount = $changes.Count
        }

        [pscustomobject] @{
            PSTypeName              = 'LocalAdminAudit.AuditResult'
            StartTime               = $startTime
            EndTime                 = Get-Date
            ComputerCount           = $results.Count
            SuccessCount            = @($results | Where-Object { $_.Status -eq 'Success' }).Count
            UnreachableCount        = @($results | Where-Object { $_.Status -eq 'Unreachable' }).Count
            AccessDeniedCount       = @($results | Where-Object { $_.Status -eq 'AccessDenied' }).Count
            ErrorCount              = @($results | Where-Object { $_.Status -eq 'Error' }).Count
            MembershipCount         = $findings.Count
            UnexpectedCount         = $unexpected.Count
            UnexpectedComputerCount = @($unexpected | ForEach-Object { [string] $_.ComputerName } | Sort-Object -Unique).Count
            ChangeCount             = $changeCount
            ExitCode                = $exitCode
            MembershipCsvPath       = $files.MembershipCsvPath
            StatusCsvPath           = $files.StatusCsvPath
            JsonPath                = $files.JsonPath
            HtmlPath                = $files.HtmlPath
            Results                 = $results
            Findings                = $findings
            Changes                 = $changes
        }
    }
}
