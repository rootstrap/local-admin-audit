<#
.SYNOPSIS
    Build entry points for LocalAdminAudit.
.DESCRIPTION
    Test runs the Pester 5 suite. Lint runs PSScriptAnalyzer and fails on any
    error, warning or information finding. Package writes
    out/LocalAdminAudit-<version>.zip with a top-level LocalAdminAudit folder, ready
    to extract into a PSModulePath folder. Sample refreshes docs/sample-report from
    mocked data (tests/SampleReport.Tests.ps1). All runs Lint and Test.
.EXAMPLE
    ./build.ps1 -Task Lint
.EXAMPLE
    ./build.ps1 -Task Test
.EXAMPLE
    ./build.ps1 -Task Package
#>
[CmdletBinding()]
param(
    [ValidateSet('Test', 'Lint', 'Package', 'Sample', 'All')]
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

function Invoke-Package {
    [CmdletBinding()]
    param()

    $source = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'src') -ChildPath 'LocalAdminAudit'
    $manifest = Test-ModuleManifest -Path (Join-Path -Path $source -ChildPath 'LocalAdminAudit.psd1') -ErrorAction Stop
    $outDir = Join-Path -Path $PSScriptRoot -ChildPath 'out'
    [void] (New-Item -Path $outDir -ItemType Directory -Force)
    $zipPath = Join-Path -Path $outDir -ChildPath ('LocalAdminAudit-' + $manifest.Version + '.zip')
    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }

    # Stage outside the repository so the copy is never linted or tested.
    $stage = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('laa-package-' + [guid]::NewGuid().ToString('N'))
    try {
        $moduleDir = Join-Path -Path $stage -ChildPath 'LocalAdminAudit'
        [void] (New-Item -Path $moduleDir -ItemType Directory -Force)
        Copy-Item -Path (Join-Path -Path $source -ChildPath '*') -Destination $moduleDir -Recurse
        foreach ($file in @('LICENSE', 'README.md', 'CHANGELOG.md')) {
            Copy-Item -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath $file) -Destination $moduleDir
        }
        Compress-Archive -Path $moduleDir -DestinationPath $zipPath
    }
    finally {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    "Package: $zipPath" | Out-Host
}

function Invoke-Sample {
    [CmdletBinding()]
    param()

    Import-Module -Name Pester -MinimumVersion 5.0.0 -ErrorAction Stop
    $outputPath = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'docs') -ChildPath 'sample-report'
    [void] (New-Item -Path $outputPath -ItemType Directory -Force)
    $testPath = Join-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath 'tests') -ChildPath 'SampleReport.Tests.ps1'

    $config = New-PesterConfiguration
    $config.Run.Path = @($testPath)
    $config.Run.PassThru = $true
    $config.Output.Verbosity = 'Normal'
    $env:LAA_SAMPLE_OUTPUT = $outputPath
    try {
        $result = Invoke-Pester -Configuration $config
    }
    finally {
        Remove-Item -Path 'Env:LAA_SAMPLE_OUTPUT' -ErrorAction SilentlyContinue
    }
    if ($result.Result -ne 'Passed') {
        throw "Sample report tests failed ($($result.FailedCount) failed)."
    }
    "Sample report: $outputPath" | Out-Host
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
            'Package' { Invoke-Package }
            'Sample' { Invoke-Sample }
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
