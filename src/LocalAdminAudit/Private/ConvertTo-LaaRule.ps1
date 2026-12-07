function ConvertTo-LaaRule {
    <#
    .SYNOPSIS
        Turns one expected-member entry from the config into a matching rule.
    .DESCRIPTION
        An entry is a string ('S-1-...' is a SID pattern, anything else a name pattern)
        or a table with Name or Sid and an optional Reason. Patterns use -like wildcards.
        Names are matched against 'DOMAIN\Name' for domain accounts and '.\Name' for
        local accounts, so a name pattern must contain a backslash.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object] $Entry,

        [Parameter(Mandatory)]
        [string] $Context,

        # Reason used when the entry has none; {0} is replaced with the pattern.
        [string] $DefaultReason = "Listed in the config as '{0}'"
    )

    $name = $null
    $sid = $null
    $reason = $null
    if ($Entry -is [string]) {
        if ($Entry -match '^S-1-') {
            $sid = $Entry
        }
        else {
            $name = $Entry
        }
    }
    else {
        foreach ($key in @(Get-LaaPropertyName -InputObject $Entry)) {
            if (@('Name', 'Sid', 'Reason') -notcontains $key) {
                throw "$Context has an unknown key '$key'. Use Name or Sid, and optionally Reason."
            }
        }
        $name = [string] (Get-LaaPropertyValue -InputObject $Entry -Name 'Name')
        $sid = [string] (Get-LaaPropertyValue -InputObject $Entry -Name 'Sid')
        $reason = [string] (Get-LaaPropertyValue -InputObject $Entry -Name 'Reason')
    }

    $hasName = -not [string]::IsNullOrWhiteSpace($name)
    $hasSid = -not [string]::IsNullOrWhiteSpace($sid)
    if ($hasName -eq $hasSid) {
        throw "$Context needs exactly one of Name or Sid."
    }
    if ($hasName -and -not $name.Contains('\')) {
        throw "$Context name '$name' needs a domain part: use 'DOMAIN\Name', '*\Name' (any domain) or '.\Name' (local account)."
    }

    $kind = 'Sid'
    $pattern = $sid
    if ($hasName) {
        $kind = 'Name'
        $pattern = $name
    }
    $pattern = $pattern.Trim()
    if ([string]::IsNullOrWhiteSpace($reason)) {
        $reason = $DefaultReason -f $pattern
    }

    [pscustomobject] @{
        PSTypeName = 'LocalAdminAudit.Rule'
        Kind       = $kind
        Pattern    = $pattern
        LocalOnly  = $false
        Reason     = $reason
    }
}
