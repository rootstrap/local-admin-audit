function ConvertTo-LaaHtmlText {
    <#
    .SYNOPSIS
        HTML-encodes a value for the report: $null becomes '', lists are joined with ', '.
    .DESCRIPTION
        Every value shown in the HTML report goes through here, so names such as
        '<script>' or '" onmouseover=' are shown as text and never run.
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
        $Value = (@($Value | Where-Object { $null -ne $_ } | ForEach-Object { [string] $_ })) -join ', '
    }
    [System.Net.WebUtility]::HtmlEncode([string] $Value)
}
