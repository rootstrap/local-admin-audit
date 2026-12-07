function Export-LaaReport {
    <#
    .SYNOPSIS
        Writes the four report files of one audit run and returns their paths.
    .DESCRIPTION
        <Name>-memberships.csv  one row per membership (Test-LaaFinding output)
        <Name>-status.csv       one row per computer: Status, Online, Method, MemberCount, Message
        <Name>.json             the whole run; pass it as -BaselinePath next time
        <Name>.html             single-file report (ConvertTo-LaaHtmlReport)
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $Directory,

        [Parameter(Mandatory)]
        [string] $Name,

        [AllowEmptyCollection()]
        [object[]] $Result = @(),

        [AllowEmptyCollection()]
        [object[]] $Finding = @(),

        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $Change,

        [string] $BaselinePath,

        [datetime] $GeneratedAt = (Get-Date)
    )

    $paths = [pscustomobject] @{
        MembershipCsvPath = Join-Path -Path $Directory -ChildPath ($Name + '-memberships.csv')
        StatusCsvPath     = Join-Path -Path $Directory -ChildPath ($Name + '-status.csv')
        JsonPath          = Join-Path -Path $Directory -ChildPath ($Name + '.json')
        HtmlPath          = Join-Path -Path $Directory -ChildPath ($Name + '.html')
    }

    $membershipColumns = @('ComputerName', 'Account', 'MemberName', 'MemberDomain', 'MemberSid', 'MemberType', 'IsLocal', 'IsOrphanedSid', 'AccountEnabled', 'Via', 'Status', 'Reason', 'Flags')
    Export-LaaCsvFile -Path $paths.MembershipCsvPath -Column $membershipColumns -InputObject $Finding

    $statusColumns = @('ComputerName', 'Status', 'Online', 'Method', 'MemberCount', 'Message')
    $sortedResults = @($Result | Where-Object { $null -ne $_ } | Sort-Object -Property @{ Expression = { $_.Status -eq 'Success' } }, ComputerName)
    Export-LaaCsvFile -Path $paths.StatusCsvPath -Column $statusColumns -InputObject $sortedResults

    # Computers keeps the Get-LaaLocalAdmin records (with Status) so Compare-LaaBaseline
    # can tell an offline computer from one whose admins were removed.
    $document = [pscustomobject] @{
        Tool        = 'LocalAdminAudit'
        GeneratedAt = $GeneratedAt.ToUniversalTime().ToString('o')
        Computers   = @($Result | Where-Object { $null -ne $_ })
        Findings    = @($Finding | Where-Object { $null -ne $_ })
        Changes     = $Change
    }
    $json = ConvertTo-Json -InputObject $document -Depth 8
    Set-Content -LiteralPath $paths.JsonPath -Value $json -Encoding UTF8

    $html = ConvertTo-LaaHtmlReport -Result $Result -Finding $Finding -Change $Change -BaselinePath $BaselinePath -GeneratedAt $GeneratedAt
    Set-Content -LiteralPath $paths.HtmlPath -Value $html -Encoding UTF8

    $paths
}
