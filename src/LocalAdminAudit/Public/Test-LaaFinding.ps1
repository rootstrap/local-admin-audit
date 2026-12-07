function Test-LaaFinding {
    <#
    .SYNOPSIS
        Marks each local Administrators membership Expected or Unexpected and flags risky ones.
    .DESCRIPTION
        Read-only analysis of Get-LaaLocalAdmin output. Each membership is compared with
        the expected-admins list (built-in defaults plus an optional config file) and
        gets a Status (Expected or Unexpected), a Reason and Flags:

          BroadGroup    Everyone, Authenticated Users, Domain Users and similar groups.
          DomainUser    An enabled domain user added directly (not through a group).
          OrphanedSid   A SID whose account was deleted.
          LocalAccount  A local user other than the built-in Administrator and the LAPS account.

        Built-in defaults: the computer's own Administrator account (RID 500) and Domain
        Admins (RID 512). Domain users are looked up by SID over LDAP to see whether they
        are enabled; if Active Directory cannot be reached the analysis carries on
        (one warning) and treats their state as unknown, which still flags them.

        Returns one LocalAdminAudit.Finding per membership with ComputerName, Account,
        MemberName, MemberDomain, MemberSid, MemberType, IsLocal, IsOrphanedSid,
        AccountEnabled, Via, Status, Reason and Flags. Computers that could not be read
        produce no findings.
    .PARAMETER InputObject
        Get-LaaLocalAdmin results (computer records with Members) or member records.
    .PARAMETER ConfigPath
        Path to a .psd1 or .json config, e.g. laa.config.psd1. See the README for the format.
    .PARAMETER Config
        The same config as an in-memory hashtable or object.
    .PARAMETER ExpandGroups
        Also list the members of domain groups found in Administrators, resolved through
        nested groups over LDAP. Each nested member is a finding with Via set to the group
        path. Groups already visited are skipped, so membership loops end. Broad groups
        are not expanded, and a broad group nested in an expected group is Unexpected.
    .PARAMETER Server
        Domain controller or domain to query. Defaults to the current domain.
    .PARAMETER Credential
        Credential for the LDAP bind. It is passed to the directory API and not stored.
    .EXAMPLE
        Get-LaaTarget | Get-LaaLocalAdmin | Test-LaaFinding -ConfigPath .\laa.config.psd1
    .EXAMPLE
        $findings = $results | Test-LaaFinding -ExpandGroups
        $findings | Where-Object Status -eq 'Unexpected' | Select-Object ComputerName, Account, Via, Reason
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowNull()]
        [object[]] $InputObject,

        [string] $ConfigPath,

        [object] $Config,

        [switch] $ExpandGroups,

        [string] $Server,

        [pscredential]
        [System.Management.Automation.Credential()]
        $Credential = [pscredential]::Empty
    )

    begin {
        if (-not [string]::IsNullOrWhiteSpace($ConfigPath) -and $null -ne $Config) {
            throw 'Use either -ConfigPath or -Config, not both.'
        }
        $settings = Import-LaaConfig -Path $ConfigPath -Config $Config

        $directory = @{}
        if (-not [string]::IsNullOrWhiteSpace($Server)) {
            $directory.Server = $Server
        }
        if ($Credential -ne [pscredential]::Empty) {
            $directory.Credential = $Credential
        }
        $state = @{
            Directory       = $directory
            DirectoryFailed = $false
            Accounts        = @{}
            Groups          = @{}
            ComputerRules   = @{}
        }
    }

    process {
        foreach ($item in $InputObject) {
            if ($null -eq $item) {
                continue
            }
            if ($null -ne $item.PSObject.Properties['Members']) {
                $status = Get-LaaPropertyValue -InputObject $item -Name 'Status'
                if ($null -ne $status -and $status -ne 'Success') {
                    Write-Verbose -Message "Skipping $($item.ComputerName): $status."
                    continue
                }
                $members = @($item.Members | Where-Object { $null -ne $_ })
            }
            else {
                $members = @($item)
            }

            foreach ($member in $members) {
                $computer = [string] $member.ComputerName
                $sid = [string] (Get-LaaPropertyValue -InputObject $member -Name 'MemberSid')
                $isLocal = [bool] (Get-LaaPropertyValue -InputObject $member -Name 'IsLocal')
                $isOrphaned = [bool] (Get-LaaPropertyValue -InputObject $member -Name 'IsOrphanedSid')
                $memberType = [string] (Get-LaaPropertyValue -InputObject $member -Name 'MemberType')
                if ([string]::IsNullOrWhiteSpace($memberType)) {
                    $memberType = 'Unknown'
                }
                $base = @{
                    ComputerName  = $computer
                    MemberName    = [string] $member.MemberName
                    MemberDomain  = [string] (Get-LaaPropertyValue -InputObject $member -Name 'MemberDomain')
                    MemberSid     = $sid
                    MemberType    = $memberType
                    IsLocal       = $isLocal
                    IsOrphanedSid = $isOrphaned
                }
                $account = Get-LaaAccountName -Name $base.MemberName -Domain $base.MemberDomain -Sid $sid -IsLocal $isLocal

                # Rules for this computer: global ones plus matching exceptions (cached per computer).
                if (-not $state.ComputerRules.ContainsKey($computer)) {
                    $state.ComputerRules[$computer] = @($settings.Expected) + @(Get-LaaExceptionRule -ComputerName $computer -Exception $settings.Exceptions -State $state)
                }
                $rules = $state.ComputerRules[$computer]

                # Directory object for domain accounts (enabled state, DN for expansion), cached per SID.
                $directoryAccount = $null
                $isDomainAccount = -not $isLocal -and -not $isOrphaned -and $sid -match '^S-1-5-21-'
                $needsLookup = ($memberType -eq 'User') -or ($ExpandGroups -and $memberType -eq 'Group')
                if ($isDomainAccount -and $needsLookup) {
                    if (-not $state.Accounts.ContainsKey($sid)) {
                        $state.Accounts[$sid] = Invoke-LaaDirectoryLookup -State $state -Command 'Get-LaaDirectoryAccount' -Parameters @{ Sid = $sid } | Select-Object -First 1
                    }
                    $directoryAccount = $state.Accounts[$sid]
                }
                $enabled = $null
                if ($null -ne $directoryAccount) {
                    $enabled = $directoryAccount.Enabled
                }

                $flags = @(Get-LaaRiskFlag -Name $base.MemberName -Sid $sid -MemberType $memberType -IsLocal $isLocal -IsOrphanedSid $isOrphaned -Direct $true -Enabled $enabled -LapsAccountName $settings.LapsAccountName)
                $rule = Find-LaaExpectedRule -Rule $rules -Account $account -Sid $sid -IsLocal $isLocal
                if ($null -ne $rule) {
                    $verdict = 'Expected'
                    $reason = $rule.Reason
                }
                else {
                    $verdict = 'Unexpected'
                    $reason = Get-LaaUnexpectedReason -Flag $flags
                }
                ConvertTo-LaaFinding @base -Enabled $enabled -Status $verdict -Reason $reason -Flag $flags

                if (-not $ExpandGroups -or $null -eq $directoryAccount -or $directoryAccount.Kind -ne 'Group' -or $flags -contains 'BroadGroup') {
                    continue
                }
                foreach ($nested in @(Get-LaaNestedMember -Group $directoryAccount -GroupLabel $account -State $state)) {
                    $nestedFlags = @(Get-LaaRiskFlag -Name $nested.Account.Name -Sid $nested.Account.Sid -MemberType $nested.Account.Kind -Direct $false -Enabled $nested.Account.Enabled)
                    $nestedAccount = Get-LaaAccountName -Name $nested.Account.Name -Domain $base.MemberDomain -Sid $nested.Account.Sid
                    $nestedRule = Find-LaaExpectedRule -Rule $rules -Account $nestedAccount -Sid $nested.Account.Sid
                    if ($null -ne $nestedRule) {
                        $nestedVerdict = 'Expected'
                        $nestedReason = $nestedRule.Reason
                    }
                    elseif ($verdict -eq 'Expected' -and $nestedFlags -notcontains 'BroadGroup') {
                        $nestedVerdict = 'Expected'
                        $nestedReason = "Member of $($nested.Via): $reason"
                    }
                    else {
                        $nestedVerdict = 'Unexpected'
                        $nestedReason = "Member of $($nested.Via), which is not expected"
                        if ($verdict -eq 'Expected') {
                            # A broad group nested in an expected group makes everyone an admin.
                            $nestedReason = "Member of $($nested.Via)"
                        }
                        if ($nestedFlags.Count -gt 0) {
                            $nestedReason += '; ' + (Get-LaaUnexpectedReason -Flag $nestedFlags -FlagsOnly)
                        }
                    }
                    $nestedRecord = @{
                        ComputerName = $computer
                        MemberName   = $nested.Account.Name
                        MemberDomain = $base.MemberDomain
                        MemberSid    = $nested.Account.Sid
                        MemberType   = $nested.Account.Kind
                        Enabled      = $nested.Account.Enabled
                        Via          = $nested.Via
                        Status       = $nestedVerdict
                        Reason       = $nestedReason
                        Flag         = $nestedFlags
                    }
                    ConvertTo-LaaFinding @nestedRecord
                }
            }
        }
    }
}
