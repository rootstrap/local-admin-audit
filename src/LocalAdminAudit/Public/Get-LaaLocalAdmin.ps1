function Get-LaaLocalAdmin {
    <#
    .SYNOPSIS
        Reads the members of the local Administrators group on each computer, in parallel.
    .DESCRIPTION
        Strictly read-only. For each computer a quick TCP probe (WinRM 5985, DCOM 135,
        SMB 445) runs first so unreachable hosts cost about one probe timeout. Then the
        methods are tried in order until one works:

          WinRM  CIM over WS-Management (Win32_Group + ASSOCIATORS OF via Win32_GroupUser)
          Dcom   the same CIM queries over DCOM
          Adsi   ADSI WinNT:// (also lists orphaned SIDs)

        The group is found by its well-known SID S-1-5-32-544, so it works whatever its
        localized name is. Access denied stops the fallback for that computer, so a
        wrong account does not cause repeated failed logons.

        Returns one LocalAdminAudit.ComputerResult per computer with ComputerName, Status
        (Success, Unreachable, AccessDenied or Error), Online, Method, Message,
        MemberCount and Members. Each member is a LocalAdminAudit.Member with
        ComputerName, MemberName, MemberDomain, MemberSid, MemberType (User, Group or
        Unknown), IsLocal, IsOrphanedSid and Method. Results arrive as computers finish.
    .PARAMETER ComputerName
        Computers to audit. Accepts strings or Get-LaaTarget output from the pipeline.
        Blank and duplicate names (case-insensitive) are skipped.
    .PARAMETER Method
        Methods to try, in this order. Defaults to WinRM, Dcom, Adsi.
    .PARAMETER Credential
        Account used to connect. It is passed to the CIM/ADSI APIs and never stored.
    .PARAMETER ThrottleLimit
        Maximum number of computers queried at the same time. Default 32.
    .PARAMETER TimeoutSeconds
        Maximum time per computer, including all methods. Default 60.
    .PARAMETER ProbeTimeoutMilliseconds
        How long the TCP reachability probe waits. Default 1000.
    .EXAMPLE
        Get-LaaTarget -SearchBase 'OU=Workstations,DC=contoso,DC=com' | Get-LaaLocalAdmin
    .EXAMPLE
        $results = 'pc01', 'pc02' | Get-LaaLocalAdmin -Method Adsi
        $results.Members | Export-Csv -Path .\local-admins.csv -NoTypeInformation
        $results | Where-Object Status -ne 'Success' | Select-Object ComputerName, Status, Message
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [AllowEmptyString()]
        [string[]] $ComputerName,

        [ValidateSet('WinRM', 'Dcom', 'Adsi')]
        [string[]] $Method = @('WinRM', 'Dcom', 'Adsi'),

        [pscredential]
        [System.Management.Automation.Credential()]
        $Credential = [pscredential]::Empty,

        [ValidateRange(1, 1024)]
        [int] $ThrottleLimit = 32,

        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 60,

        [ValidateRange(1, 60000)]
        [int] $ProbeTimeoutMilliseconds = 1000
    )

    begin {
        $seen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
        $names = New-Object -TypeName 'System.Collections.Generic.List[string]'
    }

    process {
        foreach ($name in $ComputerName) {
            if ([string]::IsNullOrWhiteSpace($name)) {
                continue
            }
            $name = $name.Trim()
            if ($seen.Add($name)) {
                $names.Add($name)
            }
        }
    }

    end {
        $query = @{
            Method                   = @($Method | Select-Object -Unique)
            TimeoutSeconds           = $TimeoutSeconds
            ProbeTimeoutMilliseconds = $ProbeTimeoutMilliseconds
        }
        if ($Credential -ne [pscredential]::Empty) {
            $query.Credential = $Credential
        }

        # Runs in a pool runspace with the module imported; calls the private per-host function.
        $worker = {
            param($Item, $Arguments)
            & (Get-Module -Name 'LocalAdminAudit') { param($Name, $Splat) Get-LaaComputerAdmin -ComputerName $Name @Splat } $Item $Arguments
        }
        $parallel = @{
            InputObject    = $names.ToArray()
            ScriptBlock    = $worker
            Arguments      = $query
            ModulePath     = @(Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'LocalAdminAudit.psd1')
            ThrottleLimit  = $ThrottleLimit
            # The per-host budget plus a margin for runspace start-up and the probe.
            TimeoutSeconds = $TimeoutSeconds + [int] [math]::Ceiling($ProbeTimeoutMilliseconds / 1000) + 5
            Activity       = 'Reading local Administrators members'
        }

        # ForEach-Object (not foreach) so each record is written as soon as its computer finishes.
        Invoke-LaaParallel @parallel | ForEach-Object {
            $job = $_
            $result = @($job.Output | Where-Object { $null -ne $_ -and $_.PSObject.TypeNames -contains 'LocalAdminAudit.ComputerResult' })
            if ($result.Count -gt 0) {
                $result[0]
            }
            else {
                $message = $job.ErrorMessage
                if ([string]::IsNullOrWhiteSpace($message)) {
                    $message = 'No result returned.'
                }
                ConvertTo-LaaComputerResult -ComputerName ([string] $job.InputObject) -Status 'Error' -Message $message
            }
        }
    }
}
