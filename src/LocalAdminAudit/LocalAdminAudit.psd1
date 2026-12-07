@{
    RootModule           = 'LocalAdminAudit.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = '8ba20c14-fd5a-4080-9ab0-f63527031d6c'
    Author               = 'Rootstrap'
    CompanyName          = 'Rootstrap'
    Copyright            = '(c) 2026 Rootstrap. MIT License.'
    Description          = 'Read-only audit of local Administrators group membership across Windows domain computers.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')

    # Keep this list explicit: one entry per file in Public/.
    FunctionsToExport    = @('Get-LaaTarget', 'Get-LaaLocalAdmin', 'Test-LaaFinding', 'Get-LaaSummary', 'Compare-LaaBaseline', 'Invoke-LocalAdminAudit')
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()

    PrivateData          = @{
        PSData = @{
            Tags         = @('ActiveDirectory', 'Security', 'Audit', 'LocalAdmin', 'LocalAdministrators', 'Administrators', 'Inventory', 'Report', 'Windows', 'PSEdition_Desktop', 'PSEdition_Core')
            LicenseUri   = 'https://github.com/rootstrap/local-admin-audit/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/rootstrap/local-admin-audit'
            ReleaseNotes = 'https://github.com/rootstrap/local-admin-audit/blob/main/CHANGELOG.md'
        }
    }
}
