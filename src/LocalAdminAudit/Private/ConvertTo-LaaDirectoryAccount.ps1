function ConvertTo-LaaDirectoryAccount {
    <#
    .SYNOPSIS
        Normalizes an LDAP entry (from Invoke-LaaLdapSearch) into a directory account record.
    .DESCRIPTION
        Kind comes from sAMAccountType (User, Computer, Group or Unknown). Enabled is
        $true/$false from the ACCOUNTDISABLE bit of userAccountControl, or $null for
        groups and when the attribute was not readable.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object] $Entry
    )

    $kind = 'Unknown'
    $accountType = Get-LaaPropertyValue -InputObject $Entry -Name 'sAMAccountType'
    if ($null -ne $accountType) {
        switch ([long] $accountType) {
            805306368 { $kind = 'User' }
            805306369 { $kind = 'Computer' }
            { $_ -in @(268435456, 268435457, 536870912, 536870913) } { $kind = 'Group' }
        }
    }

    $enabled = $null
    $control = Get-LaaPropertyValue -InputObject $Entry -Name 'userAccountControl'
    if ($null -ne $control -and $kind -ne 'Group') {
        $enabled = -not ([long] $control -band 2)
    }

    # Read directly: a byte[] returned from a function would be unrolled into object[].
    $sid = $null
    $sidProperty = $Entry.PSObject.Properties['objectSid']
    if ($null -ne $sidProperty) {
        $sid = $sidProperty.Value
    }

    [pscustomobject] @{
        PSTypeName        = 'LocalAdminAudit.DirectoryAccount'
        DistinguishedName = [string] (Get-LaaPropertyValue -InputObject $Entry -Name 'distinguishedName')
        Name              = [string] (Get-LaaPropertyValue -InputObject $Entry -Name 'sAMAccountName')
        Sid               = ConvertTo-LaaSidString -Value $sid
        Kind              = $kind
        Enabled           = $enabled
    }
}
