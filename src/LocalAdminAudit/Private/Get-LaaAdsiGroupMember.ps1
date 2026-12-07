function Get-LaaAdsiGroupMember {
    <#
    .SYNOPSIS
        Lists the direct members of a local group over ADSI WinNT:// (read-only).
    .DESCRIPTION
        Thin wrapper around System.DirectoryServices so tests can mock it. Returns Name,
        Path (ADsPath), ClassName and Sid (or $null) for each member. Members are read
        through IADs properties so orphaned SIDs (deleted accounts) are still listed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [string] $GroupName,

        [pscredential] $Credential
    )

    $path = 'WinNT://' + $ComputerName + '/' + $GroupName + ',group'
    $group = $null
    try {
        if ($Credential) {
            $network = $Credential.GetNetworkCredential()
            $user = $network.UserName
            if ($network.Domain) {
                $user = $network.Domain + '\' + $network.UserName
            }
            $group = New-Object -TypeName System.DirectoryServices.DirectoryEntry -ArgumentList $path, $user, $network.Password
        }
        else {
            $group = New-Object -TypeName System.DirectoryServices.DirectoryEntry -ArgumentList $path
        }

        foreach ($member in @($group.Invoke('Members'))) {
            $type = $member.GetType()
            $read = {
                param([string] $Name)
                try {
                    $type.InvokeMember($Name, [System.Reflection.BindingFlags]::GetProperty, $null, $member, $null)
                }
                catch {
                    Write-Verbose -Message "ADSI property '$Name' unavailable: $($_.Exception.Message)"
                    $null
                }
            }

            $sid = $null
            $sidBytes = & $read 'objectSid'
            if ($sidBytes -is [byte[]]) {
                $sid = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $sidBytes, 0).Value
            }
            [pscustomobject] @{
                Name      = [string] (& $read 'Name')
                Path      = [string] (& $read 'ADsPath')
                ClassName = [string] (& $read 'Class')
                Sid       = $sid
            }
        }
    }
    finally {
        if ($group) { $group.Dispose() }
    }
}
