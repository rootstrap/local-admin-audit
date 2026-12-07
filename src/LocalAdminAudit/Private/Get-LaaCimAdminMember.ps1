function Get-LaaCimAdminMember {
    <#
    .SYNOPSIS
        Reads the local Administrators members of one computer over CIM (WinRM or DCOM).
    .DESCRIPTION
        Finds the group by its well-known SID S-1-5-32-544 (restricted to local accounts),
        so the localized group name returned by the computer is used for the member query.
        Members come from ASSOCIATORS OF the group through Win32_GroupUser. Read-only.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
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

    $open = @{
        ComputerName   = $ComputerName
        Protocol       = $Protocol
        TimeoutSeconds = $TimeoutSeconds
    }
    if ($Credential) {
        $open.Credential = $Credential
    }
    $session = Open-LaaCimSession @open
    try {
        $groupQuery = "SELECT Name, Domain, SID FROM Win32_Group WHERE LocalAccount = TRUE AND SID = 'S-1-5-32-544'"
        $group = @(Invoke-LaaCimQuery -Session $session -Query $groupQuery -TimeoutSeconds $TimeoutSeconds) | Select-Object -First 1
        if ($null -eq $group) {
            throw "Administrators group (S-1-5-32-544) not found on '$ComputerName'."
        }

        $escapedDomain = $group.Domain.Replace('\', '\\').Replace("'", "\'")
        $escapedName = $group.Name.Replace('\', '\\').Replace("'", "\'")
        $memberQuery = "ASSOCIATORS OF {Win32_Group.Domain='$escapedDomain',Name='$escapedName'} WHERE AssocClass = Win32_GroupUser ResultRole = PartComponent"

        foreach ($member in @(Invoke-LaaCimQuery -Session $session -Query $memberQuery -TimeoutSeconds $TimeoutSeconds)) {
            ConvertTo-LaaMember -ComputerName $ComputerName -Method $Protocol -MachineName $group.Domain -Name $member.Name -Domain $member.Domain -Sid $member.SID -ClassName $member.ClassName
        }
    }
    finally {
        Close-LaaCimSession -Session $session
    }
}
