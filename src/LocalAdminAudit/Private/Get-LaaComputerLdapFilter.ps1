function Get-LaaComputerLdapFilter {
    <#
    .SYNOPSIS
        Builds the LDAP filter used to discover computer objects.
    .DESCRIPTION
        The base clause (enabled computer objects) can be replaced with -Filter. The
        server exclusion and the lastLogonTimestamp cutoff are always ANDed on top.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string] $Filter,

        [switch] $ExcludeServers,

        # Minimum lastLogonTimestamp as a Windows FILETIME (UTC); 0 means no cutoff.
        [long] $LastLogonCutoff = 0
    )

    $enabledComputers = '(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))'

    $clauses = @()
    if ([string]::IsNullOrWhiteSpace($Filter)) {
        $clauses += $enabledComputers
    }
    else {
        $custom = $Filter.Trim()
        if (-not $custom.StartsWith('(')) {
            $custom = '(' + $custom + ')'
        }
        $clauses += $custom
    }
    if ($ExcludeServers) {
        $clauses += '(!(operatingSystem=*Server*))'
    }
    if ($LastLogonCutoff -gt 0) {
        $clauses += '(lastLogonTimestamp>=' + $LastLogonCutoff + ')'
    }

    if ($clauses.Count -eq 1) {
        return $clauses[0]
    }
    '(&' + ($clauses -join '') + ')'
}
