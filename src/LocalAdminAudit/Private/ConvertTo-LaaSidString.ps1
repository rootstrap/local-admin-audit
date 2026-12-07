function ConvertTo-LaaSidString {
    <#
    .SYNOPSIS
        Converts a binary SID (objectSid from LDAP) into its S-1-... string form.
    .DESCRIPTION
        Done by hand instead of with SecurityIdentifier, which is Windows-only on
        PowerShell 7. Strings are returned as they are; anything else gives $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [object] $Value
    )

    if ($Value -is [string]) {
        return $Value
    }
    if ($Value -isnot [byte[]] -or $Value.Length -lt 8) {
        return $null
    }
    $count = [int] $Value[1]
    if ($Value.Length -lt 8 + 4 * $count) {
        return $null
    }
    [long] $authority = 0
    for ($i = 2; $i -le 7; $i++) {
        $authority = $authority * 256 + $Value[$i]
    }
    $parts = @('S', [string] $Value[0], [string] $authority)
    for ($i = 0; $i -lt $count; $i++) {
        $parts += [string] [System.BitConverter]::ToUInt32($Value, 8 + 4 * $i)
    }
    $parts -join '-'
}
