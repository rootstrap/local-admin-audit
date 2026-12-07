function Invoke-LaaLdapSearch {
    <#
    .SYNOPSIS
        Thin wrapper around System.DirectoryServices.DirectorySearcher (read-only).
    .DESCRIPTION
        Runs a paged, subtree LDAP search and returns one PSCustomObject per entry with
        the requested properties (first value, or $null when the attribute is absent).
        Kept deliberately small so tests can mock it; no AD logic lives here.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $LdapPath,

        [Parameter(Mandatory)]
        [string] $LdapFilter,

        [Parameter(Mandatory)]
        [string[]] $Property,

        [pscredential] $Credential
    )

    $entry = $null
    $searcher = $null
    $results = $null
    try {
        if ($Credential) {
            $network = $Credential.GetNetworkCredential()
            $user = $network.UserName
            if ($network.Domain) {
                $user = $network.Domain + '\' + $network.UserName
            }
            $entry = New-Object -TypeName System.DirectoryServices.DirectoryEntry -ArgumentList $LdapPath, $user, $network.Password
        }
        else {
            $entry = New-Object -TypeName System.DirectoryServices.DirectoryEntry -ArgumentList $LdapPath
        }

        $searcher = New-Object -TypeName System.DirectoryServices.DirectorySearcher -ArgumentList $entry
        $searcher.Filter = $LdapFilter
        $searcher.SearchScope = 'Subtree'
        $searcher.PageSize = 1000
        foreach ($name in $Property) {
            [void] $searcher.PropertiesToLoad.Add($name)
        }

        $results = $searcher.FindAll()
        foreach ($result in $results) {
            $record = [ordered]@{}
            foreach ($name in $Property) {
                $values = $result.Properties[$name.ToLowerInvariant()]
                if ($null -ne $values -and $values.Count -gt 0) {
                    $record[$name] = $values[0]
                }
                else {
                    $record[$name] = $null
                }
            }
            [pscustomobject] $record
        }
    }
    finally {
        if ($results) { $results.Dispose() }
        if ($searcher) { $searcher.Dispose() }
        if ($entry) { $entry.Dispose() }
    }
}
