<#
.SYNOPSIS
    Build entry points for LocalAdminAudit.
.DESCRIPTION
    Test runs the Pester 5 suite. Lint runs PSScriptAnalyzer and fails on any
    error, warning or information finding.
.EXAMPLE
    ./build.ps1 -Task Lint
.EXAMPLE
    ./build.ps1 -Task Test
#>
[CmdletBinding()]
param(
    [ValidateSet('Test', 'Lint', 'All')]
    [string[]] $Task = @('All')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-Lint {
    [CmdletBinding()]
    param()

    Import-Module -Name PSScriptAnalyzer -ErrorAction Stop
    $settings = Join-Path -Path $PSScriptRoot -ChildPath 'PSScriptAnalyzerSettings.psd1'
    $results = @(Invoke-ScriptAnalyzer -Path $PSScriptRoot -Recurse -Settings $settings)
    if ($results.Count -gt 0) {
        $results | Format-Table -AutoSize -Property Severity, RuleName, ScriptName, Line, Message | Out-String -Width 200 | Out-Host
        throw "PSScriptAnalyzer reported $($results.Count) finding(s)."
    }
    'PSScriptAnalyzer: no findings.' | Out-Host
}

function Invoke-Test {
    [CmdletBinding()]
    param()

    Import-Module -Name Pester -MinimumVersion 5.0.0 -ErrorAction Stop
    $pester = Get-Module -Name Pester
    "PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition)); Pester $($pester.Version)" | Out-Host

    $configPath = Join-Path -Path $PSScriptRoot -ChildPath 'tests'
    $configPath = Join-Path -Path $configPath -ChildPath 'PesterConfiguration.psd1'
    $config = New-PesterConfiguration -Hashtable (Import-PowerShellDataFile -Path $configPath)
    $config.Run.Path = @(Join-Path -Path $PSScriptRoot -ChildPath 'tests')
    $config.TestResult.OutputPath = Join-Path -Path $PSScriptRoot -ChildPath 'TestResults.xml'

    $result = Invoke-Pester -Configuration $config
    if ($result.Result -ne 'Passed' -or $result.TotalCount -eq 0) {
        throw "Pester result: $($result.Result) ($($result.FailedCount) failed, $($result.TotalCount) total)."
    }
}

if ($Task -contains 'All') {
    $Task = @('Lint', 'Test')
}

$failures = @()
foreach ($name in $Task) {
    try {
        switch ($name) {
            'Lint' { Invoke-Lint }
            'Test' { Invoke-Test }
        }
    }
    catch {
        $failures += "${name}: $($_.Exception.Message)"
    }
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { "FAILED $_" } | Out-Host
    exit 1
}
exit 0
