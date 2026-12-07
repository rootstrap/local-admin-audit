function ConvertTo-LaaComputerResult {
    <#
    .SYNOPSIS
        Builds the per-computer status record returned by Get-LaaLocalAdmin.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [ValidateSet('Success', 'Unreachable', 'AccessDenied', 'Error')]
        [string] $Status,

        [bool] $Online = $true,

        [string] $Method,

        [string] $Message,

        [object[]] $Members = @()
    )

    if ([string]::IsNullOrEmpty($Method)) {
        $Method = $null
    }
    if ([string]::IsNullOrEmpty($Message)) {
        $Message = $null
    }

    [pscustomobject] @{
        PSTypeName   = 'LocalAdminAudit.ComputerResult'
        ComputerName = $ComputerName
        Status       = $Status
        Online       = $Online
        Method       = $Method
        Message      = $Message
        MemberCount  = @($Members).Count
        Members      = @($Members)
    }
}
