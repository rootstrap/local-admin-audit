function Get-LaaLdapPath {
    <#
    .SYNOPSIS
        Builds an ADsPath such as LDAP://dc01/OU=PCs,DC=contoso,DC=com.
    .DESCRIPTION
        With neither Server nor SearchBase the result is 'LDAP://', which binds to the
        default naming context of the current domain.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string] $Server,
        [string] $SearchBase
    )

    $parts = @()
    if (-not [string]::IsNullOrWhiteSpace($Server)) {
        $parts += $Server.Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($SearchBase)) {
        $parts += $SearchBase.Trim()
    }
    'LDAP://' + ($parts -join '/')
}
