function Get-LaaUnexpectedReason {
    <#
    .SYNOPSIS
        Describes why a membership is unexpected, including its risk flags.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowEmptyCollection()]
        [string[]] $Flag = @(),

        # Only the flag descriptions, without the leading 'Not in the expected-admins list'.
        [switch] $FlagsOnly
    )

    $text = @{
        BroadGroup   = 'broad group: all of its members are local admins'
        DomainUser   = 'domain user added directly instead of through a group'
        OrphanedSid  = 'orphaned SID of a deleted account'
        LocalAccount = 'non-built-in local account'
    }
    $parts = @()
    if (-not $FlagsOnly) {
        $parts += 'Not in the expected-admins list'
    }
    foreach ($name in $Flag) {
        if ($text.ContainsKey($name)) {
            $parts += $text[$name]
        }
    }
    $parts -join '; '
}
