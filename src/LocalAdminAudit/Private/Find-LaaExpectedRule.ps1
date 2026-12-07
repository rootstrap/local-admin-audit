function Find-LaaExpectedRule {
    <#
    .SYNOPSIS
        Returns the first rule that matches an account, or nothing.
    .DESCRIPTION
        Sid rules match the SID with -like; Name rules match the display name
        ('DOMAIN\Name' or '.\Name') with -like. LocalOnly rules only match local accounts,
        and name patterns that do not start with '.\' only match domain accounts, so
        '*\Name' cannot be satisfied by a local account of the same name.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]] $Rule = @(),

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Account,

        [AllowNull()]
        [AllowEmptyString()]
        [string] $Sid,

        [bool] $IsLocal = $false
    )

    foreach ($candidate in $Rule) {
        if ($candidate.LocalOnly -and -not $IsLocal) {
            continue
        }
        $value = $Sid
        if ($candidate.Kind -eq 'Name') {
            $value = $Account
            if ($IsLocal -and -not $candidate.Pattern.StartsWith('.\')) {
                continue
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($value) -and $value -like $candidate.Pattern) {
            return $candidate
        }
    }
}
