BeforeAll {
    $script:ModuleRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'src'
    $script:ModuleRoot = Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit'
    $script:ManifestPath = Join-Path -Path $script:ModuleRoot -ChildPath 'LocalAdminAudit.psd1'
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
    $script:Module = Import-Module -Name $script:ManifestPath -Force -PassThru -ErrorAction Stop
}

AfterAll {
    Get-Module -Name 'LocalAdminAudit' | Remove-Module -Force
}

Describe 'LocalAdminAudit module' {
    It 'has a valid manifest' {
        { Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop } | Should -Not -Throw
    }

    It 'imports' {
        $script:Module | Should -Not -BeNullOrEmpty
        $script:Module.Name | Should -Be 'LocalAdminAudit'
    }

    It 'is version 0.1.0' {
        $script:Module.Version.ToString() | Should -Be '0.1.0'
    }

    It 'has the PowerShell Gallery metadata' {
        $psData = (Import-PowerShellDataFile -Path $script:ManifestPath).PrivateData.PSData
        $psData.ProjectUri | Should -Be 'https://github.com/rootstrap/local-admin-audit'
        $psData.LicenseUri | Should -Be 'https://github.com/rootstrap/local-admin-audit/blob/main/LICENSE'
        $psData.ReleaseNotes | Should -Not -BeNullOrEmpty
        @($psData.Tags) | Should -Contain 'LocalAdmin'
        foreach ($tag in $psData.Tags) {
            $tag | Should -Match '^[A-Za-z0-9_]+$' -Because 'Gallery tags cannot contain spaces'
        }
        $script:Module.Description | Should -Not -BeNullOrEmpty
        $script:Module.Author | Should -Not -BeNullOrEmpty
    }

    It 'keeps the attribution line right under the README title' {
        $readme = Join-Path -Path (Split-Path -Path $script:ModuleRoot -Parent | Split-Path -Parent) -ChildPath 'README.md'
        $lines = @(Get-Content -LiteralPath $readme -TotalCount 3 -Encoding UTF8)
        $lines[0] | Should -Be '# local-admin-audit'
        $lines[2] | Should -BeExactly 'Created using [Rootshift](https://rootshift.ai), by [Rootstrap](https://www.rootstrap.com).'
    }

    It 'has a changelog entry for its version' {
        $changelog = Join-Path -Path (Split-Path -Path $script:ModuleRoot -Parent | Split-Path -Parent) -ChildPath 'CHANGELOG.md'
        Get-Content -LiteralPath $changelog -Raw | Should -Match ('## \[' + [regex]::Escape($script:Module.Version.ToString()) + '\]')
    }

    It 'requires PowerShell 5.1 or later' {
        $script:Module.PowerShellVersion.ToString() | Should -Be '5.1'
    }

    It 'supports both Desktop and Core editions' {
        $manifest = Import-PowerShellDataFile -Path $script:ManifestPath
        ($manifest.CompatiblePSEditions | Sort-Object) -join ',' | Should -Be 'Core,Desktop'
    }

    It 'lists exported functions explicitly (no wildcards)' {
        $manifest = Import-PowerShellDataFile -Path $script:ManifestPath
        foreach ($key in @('FunctionsToExport', 'CmdletsToExport', 'VariablesToExport', 'AliasesToExport')) {
            $manifest.ContainsKey($key) | Should -BeTrue -Because "$key must be declared"
            @($manifest[$key]) -join ',' | Should -Not -Match '\*' -Because "$key must not use wildcards"
        }
    }

    It 'exports exactly one function per file in Public/' {
        $publicPath = Join-Path -Path $script:ModuleRoot -ChildPath 'Public'
        $expected = @(Get-ChildItem -Path $publicPath -Filter '*.ps1' -File |
                Select-Object -ExpandProperty BaseName | Sort-Object) -join ','
        $manifest = Import-PowerShellDataFile -Path $script:ManifestPath
        $declared = @($manifest.FunctionsToExport | Sort-Object) -join ','
        $exported = @($script:Module.ExportedFunctions.Keys | Sort-Object) -join ','

        $declared | Should -Be $expected
        $exported | Should -Be $expected
    }
}
