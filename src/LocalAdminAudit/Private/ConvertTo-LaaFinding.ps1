function ConvertTo-LaaFinding {
    <#
    .SYNOPSIS
        Builds one finding record (a membership with its verdict and flags).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $MemberName,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $MemberDomain,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $MemberSid,

        [string] $MemberType = 'Unknown',

        [bool] $IsLocal = $false,

        [bool] $IsOrphanedSid = $false,

        [Nullable[bool]] $Enabled,

        [AllowNull()]
        [string] $Via,

        [Parameter(Mandatory)]
        [ValidateSet('Expected', 'Unexpected')]
        [string] $Status,

        [Parameter(Mandatory)]
        [string] $Reason,

        [AllowEmptyCollection()]
        [string[]] $Flag = @()
    )

    # Typed [string] parameters turn $null into '', so blank values are mapped back to $null here.
    $text = @{ MemberName = $MemberName; MemberDomain = $MemberDomain; MemberSid = $MemberSid; Via = $Via }
    foreach ($name in @($text.Keys)) {
        if ([string]::IsNullOrWhiteSpace($text[$name])) {
            $text[$name] = $null
        }
    }

    [pscustomobject] @{
        PSTypeName     = 'LocalAdminAudit.Finding'
        ComputerName   = $ComputerName
        Account        = Get-LaaAccountName -Name $MemberName -Domain $MemberDomain -Sid $MemberSid -IsLocal $IsLocal
        MemberName     = $text.MemberName
        MemberDomain   = $text.MemberDomain
        MemberSid      = $text.MemberSid
        MemberType     = $MemberType
        IsLocal        = $IsLocal
        IsOrphanedSid  = $IsOrphanedSid
        AccountEnabled = $Enabled
        Via            = $text.Via
        Status         = $Status
        Reason         = $Reason
        Flags          = @($Flag)
    }
}
