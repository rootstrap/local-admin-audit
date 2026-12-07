function Get-LaaErrorKind {
    <#
    .SYNOPSIS
        Classifies an error as 'AccessDenied' or 'Error'.
    .DESCRIPTION
        Walks the exception chain looking for UnauthorizedAccessException, the Win32
        E_ACCESSDENIED HRESULT (0x80070005) or a CIM 'AccessDenied' native error code.
        Type names are compared as strings because the CIM types only exist on Windows.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord] $ErrorRecord
    )

    $accessDeniedHResult = -2147024891 # 0x80070005
    $exception = $ErrorRecord.Exception
    while ($null -ne $exception) {
        if ($exception -is [System.UnauthorizedAccessException] -or $exception.HResult -eq $accessDeniedHResult) {
            return 'AccessDenied'
        }
        $native = $exception.PSObject.Properties['NativeErrorCode']
        if ($null -ne $native -and [string] $native.Value -eq 'AccessDenied') {
            return 'AccessDenied'
        }
        $exception = $exception.InnerException
    }
    if ($ErrorRecord.CategoryInfo.Category -eq [System.Management.Automation.ErrorCategory]::PermissionDenied) {
        return 'AccessDenied'
    }
    'Error'
}
