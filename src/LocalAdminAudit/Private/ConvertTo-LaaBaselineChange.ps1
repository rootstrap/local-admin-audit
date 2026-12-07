function ConvertTo-LaaBaselineChange {
    <#
    .SYNOPSIS
        Builds one Compare-LaaBaseline change record.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Added', 'Removed', 'NewComputer', 'LostComputer')]
        [string] $ChangeType,

        [string] $ComputerName,

        [object] $Membership
    )

    $account = $null
    $sid = $null
    $type = $null
    if ($null -ne $Membership) {
        $ComputerName = $Membership.ComputerName
        $account = $Membership.Account
        $sid = $Membership.MemberSid
        $type = $Membership.MemberType
        if ([string]::IsNullOrWhiteSpace($type)) {
            $type = $null
        }
    }

    [pscustomobject] @{
        PSTypeName   = 'LocalAdminAudit.BaselineChange'
        ChangeType   = $ChangeType
        ComputerName = $ComputerName
        Account      = $account
        MemberSid    = $sid
        MemberType   = $type
    }
}
