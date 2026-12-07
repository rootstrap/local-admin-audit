function Get-LaaSummary {
    <#
    .SYNOPSIS
        Summarizes findings per account (on how many computers it is admin) or per computer.
    .DESCRIPTION
        Takes Test-LaaFinding output. An account counts once per computer even if it is
        listed both directly and through a group; it is Unexpected on a computer when any
        of its findings there is Unexpected.

        -By Account (default): Account, MemberSid, MemberType, ComputerCount,
        UnexpectedComputerCount, Flags and Computers, most widespread first. Domain
        accounts are grouped by SID; local accounts by name ('.\Name'), because each
        computer gives its local accounts a different SID.

        -By Computer: ComputerName, AdminCount, ExpectedCount, UnexpectedCount,
        UnexpectedAdmins and Flags, most unexpected admins first. Computers that could
        not be read have no findings and are not listed.
    .PARAMETER InputObject
        Findings from Test-LaaFinding.
    .PARAMETER By
        Account or Computer.
    .EXAMPLE
        $findings | Get-LaaSummary | Select-Object -First 10 Account, ComputerCount, UnexpectedComputerCount
    .EXAMPLE
        $findings | Get-LaaSummary -By Computer | Where-Object UnexpectedCount -gt 0
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]] $InputObject,

        [ValidateSet('Account', 'Computer')]
        [string] $By = 'Account'
    )

    begin {
        $comparer = [System.StringComparer]::OrdinalIgnoreCase
        # One entry per (computer, account): the account's details, whether it is unexpected there, and its flags.
        $pairs = New-Object -TypeName 'System.Collections.Generic.Dictionary[string,object]' -ArgumentList $comparer
    }

    process {
        foreach ($finding in $InputObject) {
            if ($null -eq $finding) {
                continue
            }
            $sid = [string] (Get-LaaPropertyValue -InputObject $finding -Name 'MemberSid')
            $isLocal = [bool] (Get-LaaPropertyValue -InputObject $finding -Name 'IsLocal')
            $account = [string] $finding.Account
            $accountKey = $account
            if (-not $isLocal -and -not [string]::IsNullOrWhiteSpace($sid)) {
                $accountKey = $sid
            }
            $computer = [string] $finding.ComputerName
            $pairKey = $computer + '|' + $accountKey
            if (-not $pairs.ContainsKey($pairKey)) {
                if ($isLocal) {
                    $sid = $null
                }
                $pairs[$pairKey] = [pscustomobject] @{
                    ComputerName = $computer
                    AccountKey   = $accountKey
                    Account      = $account
                    MemberSid    = $sid
                    MemberType   = [string] (Get-LaaPropertyValue -InputObject $finding -Name 'MemberType')
                    Unexpected   = $false
                    Flags        = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList $comparer
                }
            }
            $pair = $pairs[$pairKey]
            if ($finding.Status -eq 'Unexpected') {
                $pair.Unexpected = $true
            }
            foreach ($flag in @(Get-LaaPropertyValue -InputObject $finding -Name 'Flags')) {
                if (-not [string]::IsNullOrWhiteSpace($flag)) {
                    [void] $pair.Flags.Add([string] $flag)
                }
            }
        }
    }

    end {
        $groupKey = 'AccountKey'
        if ($By -eq 'Computer') {
            $groupKey = 'ComputerName'
        }
        $rows = foreach ($group in @($pairs.Values | Group-Object -Property $groupKey)) {
            $items = @($group.Group)
            $unexpected = @($items | Where-Object { $_.Unexpected })
            $flags = @($items | ForEach-Object { $_.Flags } | Sort-Object -Unique)
            if ($By -eq 'Account') {
                [pscustomobject] @{
                    PSTypeName              = 'LocalAdminAudit.AccountSummary'
                    Account                 = $items[0].Account
                    MemberSid               = $items[0].MemberSid
                    MemberType              = $items[0].MemberType
                    ComputerCount           = $items.Count
                    UnexpectedComputerCount = $unexpected.Count
                    Flags                   = $flags
                    Computers               = @($items | ForEach-Object { $_.ComputerName } | Sort-Object)
                }
            }
            else {
                [pscustomobject] @{
                    PSTypeName       = 'LocalAdminAudit.ComputerSummary'
                    ComputerName     = $items[0].ComputerName
                    AdminCount       = $items.Count
                    ExpectedCount    = $items.Count - $unexpected.Count
                    UnexpectedCount  = $unexpected.Count
                    UnexpectedAdmins = @($unexpected | ForEach-Object { $_.Account } | Sort-Object)
                    Flags            = $flags
                }
            }
        }
        if ($By -eq 'Account') {
            $rows | Sort-Object -Property @{ Expression = 'ComputerCount'; Descending = $true }, @{ Expression = 'Account'; Descending = $false }
        }
        else {
            $rows | Sort-Object -Property @{ Expression = 'UnexpectedCount'; Descending = $true }, @{ Expression = 'ComputerName'; Descending = $false }
        }
    }
}
