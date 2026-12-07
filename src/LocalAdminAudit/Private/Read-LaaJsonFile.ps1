function Read-LaaJsonFile {
    <#
    .SYNOPSIS
        Reads a JSON file and writes each top-level item (one item for a single object).
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "JSON file '$Path' not found."
    }
    # Assign first: Windows PowerShell 5.1 writes a top-level array as one object.
    $data = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($item in @($data)) {
        if ($null -ne $item) {
            $item
        }
    }
}
