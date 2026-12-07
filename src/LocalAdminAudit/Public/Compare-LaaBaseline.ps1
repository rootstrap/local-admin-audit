function Compare-LaaBaseline {
    <#
    .SYNOPSIS
        Compares an audit run with a previous one and reports what changed.
    .DESCRIPTION
        Read-only. Both runs can be Get-LaaLocalAdmin results (computer records with
        Members), member records, or Test-LaaFinding output, either as objects or as a
        JSON export (e.g. ConvertTo-Json -Depth 5). Memberships are matched per computer
        (case-insensitive) by SID, or by DOMAIN\Name when there is no SID. Only direct
        memberships are compared (expanded group members are ignored).

        Returns one LocalAdminAudit.BaselineChange per change with ChangeType,
        ComputerName, Account, MemberSid and MemberType:

          Added         membership in the current run, not in the baseline
          Removed       membership in the baseline, not in the current run
          NewComputer   computer only in the current run (its admins are not listed as Added)
          LostComputer  computer only in the baseline

        A computer that could not be read in either run (Status other than Success) is
        not compared, so an offline laptop does not show up as removed memberships.
    .PARAMETER BaselinePath
        JSON export of the previous run.
    .PARAMETER Baseline
        The previous run as objects.
    .PARAMETER InputObject
        The current run as objects (pipeline).
    .PARAMETER Path
        JSON export of the current run.
    .EXAMPLE
        $results | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 .\baseline.json
        # ... a month later:
        Get-LaaTarget | Get-LaaLocalAdmin | Compare-LaaBaseline -BaselinePath .\baseline.json
    .EXAMPLE
        Compare-LaaBaseline -BaselinePath .\2026-11.json -Path .\2026-12.json | Where-Object ChangeType -eq 'Added'
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string] $BaselinePath,

        [AllowEmptyCollection()]
        [object[]] $Baseline,

        [Parameter(ValueFromPipeline)]
        [AllowNull()]
        [object[]] $InputObject,

        [string] $Path
    )

    begin {
        $hasBaselinePath = -not [string]::IsNullOrWhiteSpace($BaselinePath)
        if ($hasBaselinePath -eq $PSBoundParameters.ContainsKey('Baseline')) {
            throw 'Use exactly one of -BaselinePath or -Baseline.'
        }
        $current = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $hasInput = $false
    }

    process {
        if ($PSBoundParameters.ContainsKey('InputObject')) {
            $hasInput = $true
        }
        foreach ($item in $InputObject) {
            if ($null -ne $item) {
                $current.Add($item)
            }
        }
    }

    end {
        $hasPath = -not [string]::IsNullOrWhiteSpace($Path)
        if ($hasPath -eq $hasInput) {
            throw 'Give the current run with exactly one of -Path or -InputObject (pipeline).'
        }
        if ($hasBaselinePath) {
            $Baseline = @(Read-LaaJsonFile -Path $BaselinePath)
        }
        if ($hasPath) {
            $current.AddRange([object[]] @(Read-LaaJsonFile -Path $Path))
        }

        $old = Get-LaaSnapshot -InputObject @($Baseline)
        $new = Get-LaaSnapshot -InputObject $current.ToArray()

        $changes = @()
        foreach ($computer in $new.Computers.Keys) {
            if (-not $old.Computers.ContainsKey($computer)) {
                $changes += ConvertTo-LaaBaselineChange -ChangeType 'NewComputer' -ComputerName $computer
            }
        }
        foreach ($computer in $old.Computers.Keys) {
            if (-not $new.Computers.ContainsKey($computer)) {
                $changes += ConvertTo-LaaBaselineChange -ChangeType 'LostComputer' -ComputerName $computer
            }
        }

        # Memberships are only compared for computers read successfully in both runs.
        foreach ($key in $new.Memberships.Keys) {
            $row = $new.Memberships[$key]
            if ($old.Computers.ContainsKey($row.ComputerName) -and $old.Computers[$row.ComputerName] -and -not $old.Memberships.ContainsKey($key)) {
                $changes += ConvertTo-LaaBaselineChange -ChangeType 'Added' -Membership $row
            }
        }
        foreach ($key in $old.Memberships.Keys) {
            $row = $old.Memberships[$key]
            if ($new.Computers.ContainsKey($row.ComputerName) -and $new.Computers[$row.ComputerName] -and -not $new.Memberships.ContainsKey($key)) {
                $changes += ConvertTo-LaaBaselineChange -ChangeType 'Removed' -Membership $row
            }
        }

        $changes | Sort-Object -Property ComputerName, ChangeType, Account
    }
}
