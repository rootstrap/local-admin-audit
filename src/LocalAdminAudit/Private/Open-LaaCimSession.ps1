function Open-LaaCimSession {
    <#
    .SYNOPSIS
        Opens a CIM session to a computer over WinRM (WS-Management) or DCOM.
    .DESCRIPTION
        Thin wrapper around New-CimSession so tests can mock it. The credential is
        handed to the CIM API and not stored.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [ValidateSet('WinRM', 'Dcom')]
        [string] $Protocol,

        [pscredential] $Credential,

        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 60
    )

    $cimProtocol = 'Wsman'
    if ($Protocol -eq 'Dcom') {
        $cimProtocol = 'Dcom'
    }
    $session = @{
        ComputerName        = $ComputerName
        SessionOption       = New-CimSessionOption -Protocol $cimProtocol
        OperationTimeoutSec = $TimeoutSeconds
        ErrorAction         = 'Stop'
    }
    if ($Credential) {
        $session.Credential = $Credential
    }
    New-CimSession @session
}
