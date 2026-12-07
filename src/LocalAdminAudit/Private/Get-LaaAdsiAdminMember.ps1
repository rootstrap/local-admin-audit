function Get-LaaAdsiAdminMember {
    <#
    .SYNOPSIS
        Reads the local Administrators members of one computer over ADSI WinNT://.
    .DESCRIPTION
        Finds the group among the computer's own local groups by SID S-1-5-32-544, so
        the localized name on the target is used. Member domains come from each ADsPath:
        WinNT://DOMAIN/PC1/name is local to PC1, WinNT://DOMAIN/name is a domain account
        and WinNT://S-1-5-... is an orphaned SID. Read-only.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [pscredential] $Credential
    )

    $connection = @{ ComputerName = $ComputerName }
    if ($Credential) {
        $connection.Credential = $Credential
    }

    $group = @(Get-LaaAdsiLocalGroup @connection | Where-Object { $_.Sid -eq 'S-1-5-32-544' }) | Select-Object -First 1
    if ($null -eq $group) {
        throw "Administrators group (S-1-5-32-544) not found on '$ComputerName'."
    }

    # The group's ADsPath ends in .../<machine>/<group>; the machine segment is the local account domain.
    $groupSegments = @(([string] $group.Path) -replace '^WinNT://', '' -split '/')
    $machineName = $null
    if ($groupSegments.Count -ge 2) {
        $machineName = $groupSegments[$groupSegments.Count - 2]
    }

    foreach ($member in @(Get-LaaAdsiGroupMember @connection -GroupName $group.Name)) {
        $segments = @(([string] $member.Path) -replace '^WinNT://', '' -split '/' | Where-Object { $_ })
        $domain = $null
        $name = $member.Name
        $memberMachine = $machineName
        if ($segments.Count -ge 3) {
            # WinNT://DOMAIN/<machine>/name: an account of the computer itself, whatever name it was addressed by.
            $memberMachine = $segments[$segments.Count - 2]
        }
        if ($segments.Count -ge 2) {
            $domain = $segments[$segments.Count - 2]
            $name = $segments[$segments.Count - 1]
        }
        elseif ($segments.Count -eq 1 -and [string]::IsNullOrWhiteSpace($name)) {
            $name = $segments[0]
        }
        ConvertTo-LaaMember -ComputerName $ComputerName -Method 'Adsi' -MachineName $memberMachine -Name $name -Domain $domain -Sid $member.Sid -ClassName $member.ClassName
    }
}
