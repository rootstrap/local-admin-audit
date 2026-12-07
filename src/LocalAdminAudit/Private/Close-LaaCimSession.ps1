function Close-LaaCimSession {
    <#
    .SYNOPSIS
        Closes a CIM session opened by Open-LaaCimSession (thin wrapper for mocking).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object] $Session
    )

    Remove-CimSession -CimSession $Session -ErrorAction SilentlyContinue
}
