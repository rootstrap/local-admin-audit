function Import-LaaConfig {
    <#
    .SYNOPSIS
        Loads and validates the expected-admins config (psd1, JSON, or an in-memory table).
    .DESCRIPTION
        Keys (all optional):

          UseDefaultExpected  $true (default) adds the built-in rules: the computer's own
                              Administrator account (RID 500) and Domain Admins (RID 512).
          LapsAccountName     Name of a LAPS-managed local account; expected and not flagged.
          ExpectedMembers     Entries expected on every computer (see ConvertTo-LaaRule).
          Exceptions          Extra expected entries for some computers: each has
                              ComputerName (wildcard, matched on the full and short name)
                              and/or OU (distinguished name; the computer must be in it
                              or below it), plus Members.

        Returns one object with Expected (rules), Exceptions and LapsAccountName.
        Unknown keys are rejected so typos do not silently weaken the audit.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string] $Path,

        [object] $Config
    )

    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            throw "Config file '$Path' not found."
        }
        switch ([System.IO.Path]::GetExtension($Path).ToLowerInvariant()) {
            '.psd1' { $Config = Import-PowerShellDataFile -LiteralPath $Path }
            '.json' { $Config = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json }
            default { throw "Config file '$Path' must be .psd1 or .json." }
        }
    }
    if ($null -eq $Config) {
        $Config = @{}
    }

    foreach ($key in @(Get-LaaPropertyName -InputObject $Config)) {
        if (@('UseDefaultExpected', 'LapsAccountName', 'ExpectedMembers', 'Exceptions') -notcontains $key) {
            throw "Unknown config key '$key'. Valid keys: UseDefaultExpected, LapsAccountName, ExpectedMembers, Exceptions."
        }
    }

    $rules = @()
    $useDefaults = Get-LaaPropertyValue -InputObject $Config -Name 'UseDefaultExpected'
    if ($null -eq $useDefaults -or [bool] $useDefaults) {
        $rules += [pscustomobject] @{ PSTypeName = 'LocalAdminAudit.Rule'; Kind = 'Sid'; Pattern = 'S-1-5-21-*-500'; LocalOnly = $true; Reason = 'Built-in Administrator account (RID 500)' }
        $rules += [pscustomobject] @{ PSTypeName = 'LocalAdminAudit.Rule'; Kind = 'Sid'; Pattern = 'S-1-5-21-*-512'; LocalOnly = $false; Reason = 'Domain Admins (RID 512)' }
    }

    $laps = [string] (Get-LaaPropertyValue -InputObject $Config -Name 'LapsAccountName')
    if ([string]::IsNullOrWhiteSpace($laps)) {
        $laps = $null
    }
    else {
        $laps = $laps.Trim()
        $rules += [pscustomobject] @{ PSTypeName = 'LocalAdminAudit.Rule'; Kind = 'Name'; Pattern = '.\' + $laps; LocalOnly = $true; Reason = 'LAPS-managed local account' }
    }

    $index = 0
    foreach ($entry in @(Get-LaaPropertyValue -InputObject $Config -Name 'ExpectedMembers')) {
        $index++
        if ($null -ne $entry) {
            $rules += ConvertTo-LaaRule -Entry $entry -Context "ExpectedMembers entry $index"
        }
    }

    $exceptions = @()
    $index = 0
    foreach ($entry in @(Get-LaaPropertyValue -InputObject $Config -Name 'Exceptions')) {
        $index++
        if ($null -eq $entry) {
            continue
        }
        $context = "Exceptions entry $index"
        foreach ($key in @(Get-LaaPropertyName -InputObject $entry)) {
            if (@('ComputerName', 'OU', 'Members') -notcontains $key) {
                throw "$context has an unknown key '$key'. Use ComputerName and/or OU, plus Members."
            }
        }
        $computerPatterns = @(Get-LaaPropertyValue -InputObject $entry -Name 'ComputerName' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string] $_).Trim() })
        $ous = @(Get-LaaPropertyValue -InputObject $entry -Name 'OU' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string] $_).Trim() })
        if ($computerPatterns.Count -eq 0 -and $ous.Count -eq 0) {
            throw "$context needs ComputerName or OU."
        }
        $members = @(Get-LaaPropertyValue -InputObject $entry -Name 'Members' | Where-Object { $null -ne $_ })
        if ($members.Count -eq 0) {
            throw "$context needs at least one entry in Members."
        }
        $scope = @($computerPatterns | ForEach-Object { "computers like '$_'" }) + @($ous | ForEach-Object { "OU '$_'" })
        # Escape braces so the scope text survives the -f format in ConvertTo-LaaRule.
        $defaultReason = ('Exception for ' + ($scope -join ' or ')).Replace('{', '{{').Replace('}', '}}') + ": '{0}'"
        $exceptionRules = @()
        $memberIndex = 0
        foreach ($member in $members) {
            $memberIndex++
            $exceptionRules += ConvertTo-LaaRule -Entry $member -Context "$context member $memberIndex" -DefaultReason $defaultReason
        }
        $exceptions += [pscustomobject] @{
            ComputerName = $computerPatterns
            OU           = $ous
            Rules        = $exceptionRules
        }
    }

    [pscustomobject] @{
        PSTypeName      = 'LocalAdminAudit.Config'
        Expected        = $rules
        Exceptions      = $exceptions
        LapsAccountName = $laps
    }
}
