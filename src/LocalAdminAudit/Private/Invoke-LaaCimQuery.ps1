function Invoke-LaaCimQuery {
    <#
    .SYNOPSIS
        Runs a read-only WQL query on a CIM session and returns Win32_Account-like records.
    .DESCRIPTION
        Thin wrapper around Get-CimInstance so tests can mock it. Each result has
        ClassName, Name, Domain and SID (the properties shared by Win32_Group,
        Win32_UserAccount and Win32_SystemAccount).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object] $Session,

        [Parameter(Mandatory)]
        [string] $Query,

        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 60
    )

    $instances = Get-CimInstance -CimSession $Session -Query $Query -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop
    foreach ($instance in $instances) {
        [pscustomobject] @{
            ClassName = [string] $instance.CimClass.CimClassName
            Name      = [string] $instance.Name
            Domain    = [string] $instance.Domain
            SID       = [string] $instance.SID
        }
    }
}
