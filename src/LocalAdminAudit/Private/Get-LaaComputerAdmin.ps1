function Get-LaaComputerAdmin {
    <#
    .SYNOPSIS
        Audits one computer: TCP probe, then each method in order until one works.
    .DESCRIPTION
        Runs synchronously (Get-LaaLocalAdmin runs it in parallel runspaces). A quick
        TCP probe on the ports of the selected methods (WinRM 5985, DCOM 135, ADSI 445)
        decides whether the host is reachable; methods whose port is closed are skipped.
        Access denied stops the fallback: the other methods would use the same account
        and only add failed logons. Always returns one LocalAdminAudit.ComputerResult.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [ValidateSet('WinRM', 'Dcom', 'Adsi')]
        [string[]] $Method = @('WinRM', 'Dcom', 'Adsi'),

        [pscredential] $Credential,

        [ValidateRange(1, 3600)]
        [int] $TimeoutSeconds = 60,

        [ValidateRange(1, 60000)]
        [int] $ProbeTimeoutMilliseconds = 1000
    )

    $portOf = @{ WinRM = 5985; Dcom = 135; Adsi = 445 }
    $ports = @($Method | ForEach-Object { $portOf[$_] } | Select-Object -Unique)

    $openPorts = @(Test-LaaTcpPort -ComputerName $ComputerName -Port $ports -TimeoutMilliseconds $ProbeTimeoutMilliseconds)
    if ($openPorts.Count -eq 0) {
        $message = 'No response on TCP ' + ($ports -join ', ') + " within $ProbeTimeoutMilliseconds ms."
        return ConvertTo-LaaComputerResult -ComputerName $ComputerName -Status 'Unreachable' -Online $false -Message $message
    }

    $failures = @()
    foreach ($name in $Method) {
        $port = $portOf[$name]
        if ($openPorts -notcontains $port) {
            $failures += "${name}: TCP $port closed"
            continue
        }
        try {
            if ($name -eq 'Adsi') {
                $members = @(Get-LaaAdsiAdminMember -ComputerName $ComputerName -Credential $Credential)
            }
            else {
                $members = @(Get-LaaCimAdminMember -ComputerName $ComputerName -Protocol $name -Credential $Credential -TimeoutSeconds $TimeoutSeconds)
            }
            return ConvertTo-LaaComputerResult -ComputerName $ComputerName -Status 'Success' -Method $name -Members $members
        }
        catch {
            $failures += "${name}: $($_.Exception.Message)"
            if ((Get-LaaErrorKind -ErrorRecord $_) -eq 'AccessDenied') {
                return ConvertTo-LaaComputerResult -ComputerName $ComputerName -Status 'AccessDenied' -Method $name -Message ($failures -join ' | ')
            }
        }
    }
    ConvertTo-LaaComputerResult -ComputerName $ComputerName -Status 'Error' -Message ($failures -join ' | ')
}
