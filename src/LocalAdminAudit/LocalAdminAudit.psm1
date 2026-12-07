Set-StrictMode -Version Latest

# Private helpers first so public functions can rely on them.
foreach ($folder in @('Private', 'Public')) {
    $folderPath = Join-Path -Path $PSScriptRoot -ChildPath $folder
    $scripts = @(Get-ChildItem -Path $folderPath -Filter '*.ps1' -File -ErrorAction SilentlyContinue)
    foreach ($script in $scripts) {
        . $script.FullName
    }
}

# Exports are declared explicitly in LocalAdminAudit.psd1 (FunctionsToExport).
