function Get-LaaDirectoryAccount {
    <#
    .SYNOPSIS
        Looks up one domain account by SID over LDAP (read-only), or returns nothing.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^S-1-\d+(-\d+)+$')]
        [string] $Sid,

        [string] $Server,

        [pscredential] $Credential
    )

    $search = @{
        LdapPath   = Get-LaaLdapPath -Server $Server
        LdapFilter = '(objectSid=' + $Sid + ')'
        Property   = @('distinguishedName', 'sAMAccountName', 'sAMAccountType', 'userAccountControl', 'objectSid')
    }
    if ($Credential) {
        $search.Credential = $Credential
    }
    foreach ($entry in @(Invoke-LaaLdapSearch @search | Select-Object -First 1)) {
        ConvertTo-LaaDirectoryAccount -Entry $entry
    }
}
