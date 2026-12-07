function Get-LaaSnapshot {
    <#
    .SYNOPSIS
        Indexes one audit run (live objects or parsed JSON) for Compare-LaaBaseline.
    .DESCRIPTION
        Accepts computer records with Members (Get-LaaLocalAdmin output) and flat
        membership rows with ComputerName (member records or Test-LaaFinding output).
        Rows found through group expansion (Via set) are ignored: the diff is about
        direct membership. A computer record whose Status is not Success is known but
        unreadable, so its memberships are not compared.

        A JSON report from Invoke-LocalAdminAudit (one object with a Computers list)
        is unwrapped to its computer records.

        Returns Computers (name -> $true when readable) and Memberships
        (computer|account key -> row), both case-insensitive.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]] $InputObject = @()
    )

    $comparer = [System.StringComparer]::OrdinalIgnoreCase
    $computers = New-Object -TypeName 'System.Collections.Generic.Dictionary[string,bool]' -ArgumentList $comparer
    $memberships = New-Object -TypeName 'System.Collections.Generic.Dictionary[string,object]' -ArgumentList $comparer

    $items = foreach ($item in $InputObject) {
        if ($null -eq $item) {
            continue
        }
        if ($null -eq (Get-LaaPropertyValue -InputObject $item -Name 'ComputerName') -and $null -ne $item.PSObject.Properties['Computers']) {
            @($item.Computers)
        }
        else {
            $item
        }
    }

    foreach ($item in @($items)) {
        if ($null -eq $item) {
            continue
        }
        $computer = [string] (Get-LaaPropertyValue -InputObject $item -Name 'ComputerName')
        if ([string]::IsNullOrWhiteSpace($computer)) {
            continue
        }
        $computer = $computer.Trim()
        $rows = @()
        if ($null -ne $item.PSObject.Properties['Members']) {
            $status = [string] (Get-LaaPropertyValue -InputObject $item -Name 'Status')
            $readable = [string]::IsNullOrWhiteSpace($status) -or $status -eq 'Success'
            if ($computers.ContainsKey($computer)) {
                $readable = $readable -or $computers[$computer]
            }
            $computers[$computer] = $readable
            if ($readable) {
                $rows = @($item.Members | Where-Object { $null -ne $_ })
            }
        }
        else {
            $computers[$computer] = $true
            $rows = @($item)
        }

        foreach ($row in $rows) {
            if (-not [string]::IsNullOrWhiteSpace([string] (Get-LaaPropertyValue -InputObject $row -Name 'Via'))) {
                continue
            }
            $name = [string] (Get-LaaPropertyValue -InputObject $row -Name 'MemberName')
            $sid = [string] (Get-LaaPropertyValue -InputObject $row -Name 'MemberSid')
            $isLocal = [bool] (Get-LaaPropertyValue -InputObject $row -Name 'IsLocal')
            $account = Get-LaaAccountName -Name $name -Domain ([string] (Get-LaaPropertyValue -InputObject $row -Name 'MemberDomain')) -Sid $sid -IsLocal $isLocal
            if ([string]::IsNullOrWhiteSpace($account)) {
                continue
            }
            $accountKey = $account
            if (-not [string]::IsNullOrWhiteSpace($sid)) {
                $accountKey = $sid
            }
            else {
                $sid = $null
            }
            $memberships[$computer + '|' + $accountKey] = [pscustomobject] @{
                ComputerName = $computer
                Account      = $account
                MemberSid    = $sid
                MemberType   = [string] (Get-LaaPropertyValue -InputObject $row -Name 'MemberType')
            }
        }
    }

    [pscustomobject] @{
        Computers   = $computers
        Memberships = $memberships
    }
}
