function Get-LaaDirectoryGroupMember {
    <#
    .SYNOPSIS
        Lists the direct members of a domain group over LDAP (read-only).
    .DESCRIPTION
        Searches (memberOf=<group DN>) so each member comes back as its own entry.
        Members through the primary group (e.g. Domain Users) are not listed by AD this
        way; those broad groups are flagged and not expanded anyway.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $DistinguishedName,

        [string] $Server,

        [pscredential] $Credential
    )

    $search = @{
        LdapPath   = Get-LaaLdapPath -Server $Server
        LdapFilter = '(memberOf=' + (ConvertTo-LaaLdapFilterValue -Value $DistinguishedName) + ')'
        Property   = @('distinguishedName', 'sAMAccountName', 'sAMAccountType', 'userAccountControl', 'objectSid')
    }
    if ($Credential) {
        $search.Credential = $Credential
    }
    foreach ($entry in @(Invoke-LaaLdapSearch @search)) {
        ConvertTo-LaaDirectoryAccount -Entry $entry
    }
}
