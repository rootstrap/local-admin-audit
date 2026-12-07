function Get-LaaExceptionRule {
    <#
    .SYNOPSIS
        Returns the exception rules that apply to one computer.
    .DESCRIPTION
        ComputerName patterns are matched (-like) against the full name and the short
        name (before the first dot). OU exceptions need the computer's distinguished
        name, which is looked up over LDAP only when such an exception exists. When it
        cannot be found the OU exceptions do not apply, so memberships stay Unexpected.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [AllowEmptyCollection()]
        [object[]] $Exception = @(),

        [Parameter(Mandatory)]
        [hashtable] $State
    )

    $shortName = ($ComputerName -split '\.')[0]
    $distinguishedName = $null
    $dnLooked = $false

    foreach ($entry in $Exception) {
        $applies = $false
        foreach ($pattern in @($entry.ComputerName)) {
            if ($ComputerName -like $pattern -or $shortName -like $pattern) {
                $applies = $true
            }
        }
        if (-not $applies -and @($entry.OU).Count -gt 0) {
            if (-not $dnLooked) {
                $dnLooked = $true
                $distinguishedName = Invoke-LaaDirectoryLookup -State $State -Command 'Get-LaaDirectoryComputer' -Parameters @{ ComputerName = $ComputerName } | Select-Object -First 1
                if ([string]::IsNullOrWhiteSpace($distinguishedName)) {
                    Write-Verbose -Message "No directory entry for '$ComputerName'; OU exceptions do not apply to it."
                }
            }
            foreach ($ou in @($entry.OU)) {
                if (-not [string]::IsNullOrWhiteSpace($distinguishedName) -and $distinguishedName.EndsWith(',' + $ou, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $applies = $true
                }
            }
        }
        if ($applies) {
            $entry.Rules
        }
    }
}
