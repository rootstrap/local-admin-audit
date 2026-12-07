function Get-LaaTarget {
    <#
    .SYNOPSIS
        Lists the computers to audit, from Active Directory, a file, or a list of names.
    .DESCRIPTION
        Read-only target discovery. With no -Path or -ComputerName it queries Active
        Directory over LDAP (System.DirectoryServices, no RSAT needed) for enabled
        computer objects. Names are trimmed, the DNS host name is preferred over the
        short name, and duplicates are removed case-insensitively (first one wins).

        Each result has ComputerName, Source (ActiveDirectory, File or ComputerName),
        OperatingSystem and LastLogon (UTC). OperatingSystem and LastLogon are only
        populated for Active Directory results.
    .PARAMETER SearchBase
        Distinguished name of the OU (or container) to search, e.g.
        'OU=Workstations,DC=contoso,DC=com'. Defaults to the whole domain.
    .PARAMETER Filter
        LDAP filter that replaces the default enabled-computer clause. -ExcludeServers
        and -ActiveWithinDays are still applied on top of it.
    .PARAMETER ExcludeServers
        Skip computers whose operatingSystem contains 'Server'.
    .PARAMETER IncludeServers
        Include servers (the default). Cannot be combined with -ExcludeServers.
    .PARAMETER ActiveWithinDays
        Only return computers whose lastLogonTimestamp is within this many days.
        lastLogonTimestamp replicates lazily and can lag by up to about 14 days, so
        use a value of at least 14 to avoid dropping active machines.
    .PARAMETER Server
        Domain controller or domain name to query. Defaults to the current domain.
    .PARAMETER Credential
        Credential for the LDAP bind. It is passed to the directory API and not stored.
    .PARAMETER Path
        Text file with one host per line (blank lines and lines starting with '#' are
        ignored), or a .csv file with a DNSHostName, ComputerName or Name column
        (checked in that order per row).
    .PARAMETER ComputerName
        One or more host names. Accepts pipeline input.
    .EXAMPLE
        Get-LaaTarget -SearchBase 'OU=Workstations,DC=contoso,DC=com' -ExcludeServers -ActiveWithinDays 30
    .EXAMPLE
        Get-LaaTarget -Path .\computers.csv
    .EXAMPLE
        'pc01', 'pc02' | Get-LaaTarget
    #>
    [CmdletBinding(DefaultParameterSetName = 'ActiveDirectory')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [string] $SearchBase,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [string] $Filter,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [switch] $ExcludeServers,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [switch] $IncludeServers,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [ValidateRange(1, 36500)]
        [int] $ActiveWithinDays,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [string] $Server,

        [Parameter(ParameterSetName = 'ActiveDirectory')]
        [pscredential]
        [System.Management.Automation.Credential()]
        $Credential = [pscredential]::Empty,

        [Parameter(Mandatory, ParameterSetName = 'Path')]
        [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
        [string] $Path,

        [Parameter(Mandatory, ParameterSetName = 'ComputerName', ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [AllowEmptyString()]
        [string[]] $ComputerName
    )

    begin {
        $seen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
        if ($ExcludeServers -and $IncludeServers) {
            throw 'Use either -ExcludeServers or -IncludeServers, not both.'
        }
    }

    process {
        $targets = @()

        switch ($PSCmdlet.ParameterSetName) {
            'ActiveDirectory' {
                $cutoff = 0
                if ($ActiveWithinDays -gt 0) {
                    $cutoff = (Get-Date).ToUniversalTime().AddDays(-$ActiveWithinDays).ToFileTimeUtc()
                }

                $search = @{
                    LdapPath   = Get-LaaLdapPath -Server $Server -SearchBase $SearchBase
                    LdapFilter = Get-LaaComputerLdapFilter -Filter $Filter -ExcludeServers:$ExcludeServers -LastLogonCutoff $cutoff
                    Property   = @('name', 'dNSHostName', 'operatingSystem', 'lastLogonTimestamp')
                }
                if ($Credential -ne [pscredential]::Empty) {
                    $search.Credential = $Credential
                }

                foreach ($entry in @(Invoke-LaaLdapSearch @search)) {
                    $timestamp = $null
                    if ($null -ne $entry.lastLogonTimestamp) {
                        $timestamp = [long] $entry.lastLogonTimestamp
                    }
                    # Defensive: re-check the cutoff in case the directory ignored it.
                    if ($cutoff -gt 0 -and ($null -eq $timestamp -or $timestamp -lt $cutoff)) {
                        continue
                    }

                    $name = [string] $entry.dNSHostName
                    if ([string]::IsNullOrWhiteSpace($name)) {
                        $name = [string] $entry.name
                    }
                    $lastLogon = $null
                    if ($null -ne $timestamp -and $timestamp -gt 0) {
                        $lastLogon = [datetime]::FromFileTimeUtc($timestamp)
                    }
                    $targets += ConvertTo-LaaTarget -ComputerName $name -Source 'ActiveDirectory' -OperatingSystem ([string] $entry.operatingSystem) -LastLogon $lastLogon
                }
            }

            'Path' {
                if ([System.IO.Path]::GetExtension($Path) -eq '.csv') {
                    $rows = @(Import-Csv -LiteralPath $Path)
                    if ($rows.Count -gt 0) {
                        $columns = @($rows[0].PSObject.Properties.Name)
                        $usable = @('DNSHostName', 'ComputerName', 'Name' | Where-Object { $columns -contains $_ })
                        if ($usable.Count -eq 0) {
                            throw "CSV file '$Path' needs a DNSHostName, ComputerName or Name column."
                        }
                        foreach ($row in $rows) {
                            $name = $null
                            foreach ($column in $usable) {
                                if (-not [string]::IsNullOrWhiteSpace($row.$column)) {
                                    $name = $row.$column
                                    break
                                }
                            }
                            $targets += ConvertTo-LaaTarget -ComputerName $name -Source 'File'
                        }
                    }
                }
                else {
                    foreach ($line in @(Get-Content -LiteralPath $Path)) {
                        if ($line.Trim().StartsWith('#')) {
                            continue
                        }
                        $targets += ConvertTo-LaaTarget -ComputerName $line -Source 'File'
                    }
                }
            }

            'ComputerName' {
                foreach ($name in $ComputerName) {
                    $targets += ConvertTo-LaaTarget -ComputerName $name -Source 'ComputerName'
                }
            }
        }

        foreach ($target in $targets) {
            if ($seen.Add($target.ComputerName)) {
                $target
            }
        }
    }
}
