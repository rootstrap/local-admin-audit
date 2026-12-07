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

    It 'is version 0.0.1' {
        $script:Module.Version.ToString() | Should -Be '0.0.1'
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
