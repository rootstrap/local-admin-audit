function Get-LaaDirectoryComputer {
    <#
    .SYNOPSIS
        Finds the distinguished name of a computer object over LDAP (read-only).
    .DESCRIPTION
        A name with a dot is matched on dNSHostName, a short name on sAMAccountName
        (name + '$'). Returns the DN string, or nothing when it is not found.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [string] $Server,

        [pscredential] $Credential
    )

    $name = ConvertTo-LaaLdapFilterValue -Value $ComputerName.Trim()
    if ($name.Contains('.')) {
        $clause = '(dNSHostName=' + $name + ')'
    }
    else {
        $clause = '(sAMAccountName=' + $name + '$)'
    }
    $search = @{
        LdapPath   = Get-LaaLdapPath -Server $Server
        LdapFilter = '(&(objectCategory=computer)' + $clause + ')'
        Property   = @('distinguishedName')
    }
    if ($Credential) {
        $search.Credential = $Credential
    }
    foreach ($entry in @(Invoke-LaaLdapSearch @search | Select-Object -First 1)) {
        [string] $entry.distinguishedName
    }
}
