function Get-LaaRiskFlag {
    <#
    .SYNOPSIS
        Returns the risk flags for one membership.
    .DESCRIPTION
        Flags are independent of the Expected/Unexpected verdict:

          BroadGroup    Everyone, Authenticated Users, Domain Users and similar groups
                        (matched by SID, so localized names work).
          DomainUser    A domain user added directly (not through a group) that is
                        enabled, or whose state could not be read.
          OrphanedSid   The SID no longer resolves (deleted account).
          LocalAccount  A local user other than the built-in Administrator (RID 500)
                        and the configured LAPS account.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Name,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Sid,

        [string] $MemberType = 'Unknown',

        [bool] $IsLocal = $false,

        [bool] $IsOrphanedSid = $false,

        [bool] $Direct = $true,

        [Nullable[bool]] $Enabled,

        [string] $LapsAccountName
    )

    $broadSids = @('S-1-1-0', 'S-1-5-2', 'S-1-5-4', 'S-1-5-7', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-32-546')
    $broadNames = @('Everyone', 'Authenticated Users', 'Domain Users', 'Domain Computers', 'Domain Guests', 'INTERACTIVE', 'NETWORK', 'ANONYMOUS LOGON')
    $isBroad = $false
    if (-not [string]::IsNullOrWhiteSpace($Sid)) {
        $isBroad = $broadSids -contains $Sid -or $Sid -match '^S-1-5-21-\d+-\d+-\d+-51[345]$'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Name)) {
        $isBroad = $broadNames -contains $Name
    }
    if ($isBroad) {
        'BroadGroup'
    }

    if ($IsOrphanedSid) {
        'OrphanedSid'
    }
    elseif ($IsLocal) {
        $isBuiltIn = -not [string]::IsNullOrWhiteSpace($Sid) -and $Sid -match '-500$'
        $isLaps = -not [string]::IsNullOrWhiteSpace($LapsAccountName) -and [string]::Equals($Name, $LapsAccountName, [System.StringComparison]::OrdinalIgnoreCase)
        if ($MemberType -eq 'User' -and -not $isBuiltIn -and -not $isLaps) {
            'LocalAccount'
        }
    }
    elseif ($Direct -and $MemberType -eq 'User' -and $Enabled -ne $false) {
        'DomainUser'
    }
}
