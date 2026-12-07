function ConvertTo-LaaCsvField {
    <#
    .SYNOPSIS
        Turns one value into a CSV-safe string.
    .DESCRIPTION
        $null becomes '', lists are joined with '; ', and text that a spreadsheet would
        run as a formula (starting with =, +, -, @, tab or carriage return) gets a
        leading apostrophe, so an account name cannot inject a formula.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object] $Value
    )

    if ($null -eq $Value) {
        return ''
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
        $text = (@($Value | Where-Object { $null -ne $_ } | ForEach-Object { [string] $_ })) -join '; '
    }
    else {
        $text = [string] $Value
    }
    if ($text -match '^[=+\-@\t\r]') {
        $text = "'" + $text
    }
    $text
}
