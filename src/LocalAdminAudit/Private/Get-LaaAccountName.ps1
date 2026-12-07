function Get-LaaAccountName {
    <#
    .SYNOPSIS
        Builds the display name of an account: .\Name (local), DOMAIN\Name, Name or SID.
    .DESCRIPTION
        Local accounts use '.\' instead of the computer name so the same local account
        name reads (and groups) the same on every computer. Config name patterns are
        matched against this string.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string] $Name,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Domain,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Sid,

        [bool] $IsLocal = $false
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $Sid
    }
    if ($IsLocal) {
        return '.\' + $Name
    }
    if (-not [string]::IsNullOrWhiteSpace($Domain)) {
        return $Domain + '\' + $Name
    }
    $Name
}
