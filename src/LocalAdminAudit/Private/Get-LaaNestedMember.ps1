function Get-LaaNestedMember {
    <#
    .SYNOPSIS
        Resolves all members of a domain group through nested groups, with loop protection.
    .DESCRIPTION
        Walks the group breadth-first over LDAP (Get-LaaDirectoryGroupMember). Each
        distinguished name is visited once, so membership loops (A in B in A) and
        diamonds end; broad groups such as Domain Users are listed but not expanded.
        Returns objects with Account (directory account) and Via (the group path, e.g.
        'CONTOSO\IT Admins > Helpdesk'). Results are cached per group in State.Groups.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [object] $Group,

        [Parameter(Mandatory)]
        [string] $GroupLabel,

        [Parameter(Mandatory)]
        [hashtable] $State
    )

    $key = $Group.DistinguishedName
    if ([string]::IsNullOrWhiteSpace($key)) {
        return
    }
    if (-not $State.Groups.ContainsKey($key)) {
        $found = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $visited = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
        [void] $visited.Add($key)
        $queue = New-Object -TypeName 'System.Collections.Generic.Queue[object]'
        $queue.Enqueue([pscustomobject] @{ DistinguishedName = $key; Via = $GroupLabel })

        while ($queue.Count -gt 0) {
            $node = $queue.Dequeue()
            foreach ($account in @(Invoke-LaaDirectoryLookup -State $State -Command 'Get-LaaDirectoryGroupMember' -Parameters @{ DistinguishedName = $node.DistinguishedName })) {
                if ([string]::IsNullOrWhiteSpace($account.DistinguishedName) -or -not $visited.Add($account.DistinguishedName)) {
                    Write-Verbose -Message "Already visited '$($account.DistinguishedName)' (nested loop or repeated member); skipping."
                    continue
                }
                $found.Add([pscustomobject] @{ Account = $account; Via = $node.Via })
                $isBroad = @(Get-LaaRiskFlag -Sid $account.Sid -Name $account.Name) -contains 'BroadGroup'
                if ($account.Kind -eq 'Group' -and -not $isBroad) {
                    $queue.Enqueue([pscustomobject] @{ DistinguishedName = $account.DistinguishedName; Via = $node.Via + ' > ' + $account.Name })
                }
            }
        }
        $State.Groups[$key] = $found.ToArray()
    }
    foreach ($item in $State.Groups[$key]) {
        $item
    }
}
