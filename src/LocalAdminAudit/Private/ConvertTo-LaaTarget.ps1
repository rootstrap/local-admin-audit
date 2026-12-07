function ConvertTo-LaaTarget {
    <#
    .SYNOPSIS
        Builds a normalized target object, or nothing when the name is blank.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $Source,

        [string] $OperatingSystem,

        [Nullable[datetime]] $LastLogon
    )

    if ([string]::IsNullOrWhiteSpace($ComputerName)) {
        return
    }
    if ([string]::IsNullOrWhiteSpace($OperatingSystem)) {
        $OperatingSystem = $null
    }

    [pscustomobject] @{
        PSTypeName      = 'LocalAdminAudit.Target'
        ComputerName    = $ComputerName.Trim()
        Source          = $Source
        OperatingSystem = $OperatingSystem
        LastLogon       = $LastLogon
    }
}
