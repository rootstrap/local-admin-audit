function ConvertTo-LaaMember {
    <#
    .SYNOPSIS
        Normalizes one raw group member (from CIM or ADSI) into a member record.
    .DESCRIPTION
        IsLocal is true when the member's domain is the computer's own account domain
        (MachineName). A member whose name is a bare SID string is an orphaned SID: its
        account no longer resolves, so type, domain and locality are unknown.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $Method,

        [AllowEmptyString()]
        [string] $MachineName,

        [AllowEmptyString()]
        [string] $Name,

        [AllowEmptyString()]
        [string] $Domain,

        [AllowEmptyString()]
        [string] $Sid,

        [AllowEmptyString()]
        [string] $ClassName
    )

    $sidPattern = '^S-1-\d+(-\d+)+$'
    $isOrphaned = $Name -match $sidPattern
    if ([string]::IsNullOrWhiteSpace($Sid)) {
        $Sid = $null
        if ($isOrphaned) {
            $Sid = $Name
        }
    }
    if ([string]::IsNullOrWhiteSpace($Domain) -or $isOrphaned) {
        $Domain = $null
    }

    $memberType = 'Unknown'
    if (-not $isOrphaned) {
        switch ($ClassName) {
            { $_ -in @('user', 'Win32_UserAccount') } { $memberType = 'User' }
            { $_ -in @('group', 'Win32_Group') } { $memberType = 'Group' }
        }
    }

    $isLocal = $false
    if ($null -ne $Domain -and -not [string]::IsNullOrWhiteSpace($MachineName)) {
        $isLocal = [string]::Equals($Domain, $MachineName, [System.StringComparison]::OrdinalIgnoreCase)
    }

    [pscustomobject] @{
        PSTypeName    = 'LocalAdminAudit.Member'
        ComputerName  = $ComputerName
        MemberName    = $Name
        MemberDomain  = $Domain
        MemberSid     = $Sid
        MemberType    = $memberType
        IsLocal       = $isLocal
        IsOrphanedSid = $isOrphaned
        Method        = $Method
    }
}
