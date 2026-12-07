function Get-LaaAdsiLocalGroup {
    <#
    .SYNOPSIS
        Lists the local groups of a computer over ADSI WinNT:// (read-only).
    .DESCRIPTION
        Thin wrapper around System.DirectoryServices so tests can mock it. Returns Name,
        Path (ADsPath, e.g. WinNT://CONTOSO/PC1/Administrators) and Sid for each group.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [pscredential] $Credential
    )

    $path = 'WinNT://' + $ComputerName + ',computer'
    $computer = $null
    try {
        if ($Credential) {
            $network = $Credential.GetNetworkCredential()
            $user = $network.UserName
            if ($network.Domain) {
                $user = $network.Domain + '\' + $network.UserName
            }
            $computer = New-Object -TypeName System.DirectoryServices.DirectoryEntry -ArgumentList $path, $user, $network.Password
        }
        else {
            $computer = New-Object -TypeName System.DirectoryServices.DirectoryEntry -ArgumentList $path
        }
        [void] $computer.Children.SchemaFilter.Add('group')

        foreach ($group in $computer.Children) {
            try {
                $sidBytes = [byte[]] $group.Properties['objectSid'].Value
                [pscustomobject] @{
                    Name = [string] $group.Name
                    Path = [string] $group.Path
                    Sid  = (New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $sidBytes, 0).Value
                }
            }
            finally {
                $group.Dispose()
            }
        }
    }
    finally {
        if ($computer) { $computer.Dispose() }
    }
}
