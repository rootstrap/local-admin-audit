function ConvertTo-LaaHtmlTable {
    <#
    .SYNOPSIS
        Renders objects as an HTML table; every header and cell is HTML-encoded.
    .DESCRIPTION
        Column maps header text to property name, in order. The BadgeColumn property
        is shown as a labelled badge whose CSS class is the value (letters only).
        Tables get the 'sortable' class, which the report script uses to sort on click.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $Id,

        [Parameter(Mandatory)]
        [System.Collections.Specialized.OrderedDictionary] $Column,

        [AllowEmptyCollection()]
        [object[]] $InputObject = @(),

        [string] $BadgeColumn
    )

    $html = New-Object -TypeName 'System.Text.StringBuilder'
    [void] $html.Append('<table id="' + (ConvertTo-LaaHtmlText -Value $Id) + '" class="sortable"><thead><tr>')
    foreach ($header in $Column.Keys) {
        [void] $html.Append('<th scope="col" tabindex="0">' + (ConvertTo-LaaHtmlText -Value $header) + '</th>')
    }
    [void] $html.Append('</tr></thead><tbody>')
    foreach ($item in $InputObject) {
        if ($null -eq $item) {
            continue
        }
        [void] $html.Append('<tr>')
        foreach ($property in $Column.Values) {
            $value = Get-LaaPropertyValue -InputObject $item -Name $property
            $text = ConvertTo-LaaHtmlText -Value $value
            if ($property -eq $BadgeColumn -and -not [string]::IsNullOrEmpty($text)) {
                $class = ([string] $value -replace '[^A-Za-z]', '').ToLowerInvariant()
                $text = '<span class="badge ' + $class + '">' + $text + '</span>'
            }
            [void] $html.Append('<td>' + $text + '</td>')
        }
        [void] $html.Append('</tr>')
    }
    [void] $html.Append('</tbody></table>')
    $html.ToString()
}
