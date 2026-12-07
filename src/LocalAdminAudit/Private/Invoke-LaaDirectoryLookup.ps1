function Invoke-LaaDirectoryLookup {
    <#
    .SYNOPSIS
        Runs one directory lookup for Test-LaaFinding, tolerating a missing directory.
    .DESCRIPTION
        The first failure (no domain, DC unreachable, access denied) writes one warning
        and sets State.DirectoryFailed, so later lookups are skipped instead of each
        waiting for a timeout. The analysis then continues with what it knows.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [hashtable] $State,

        [Parameter(Mandatory)]
        [ValidateSet('Get-LaaDirectoryAccount', 'Get-LaaDirectoryGroupMember', 'Get-LaaDirectoryComputer')]
        [string] $Command,

        [Parameter(Mandatory)]
        [hashtable] $Parameters
    )

    if ($State.DirectoryFailed) {
        return
    }
    $splat = $Parameters.Clone()
    foreach ($key in $State.Directory.Keys) {
        $splat[$key] = $State.Directory[$key]
    }
    try {
        & $Command @splat
    }
    catch {
        $State.DirectoryFailed = $true
        Write-Warning -Message "Active Directory lookup failed, continuing without it (account state, OU exceptions and group expansion are skipped): $($_.Exception.Message)"
    }
}
