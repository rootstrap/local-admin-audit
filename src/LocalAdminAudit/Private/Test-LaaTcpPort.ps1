function Test-LaaTcpPort {
    <#
    .SYNOPSIS
        Returns the TCP ports that accept a connection within the timeout.
    .DESCRIPTION
        All ports are probed at the same time, so an unreachable host costs one timeout,
        not one per port. Name resolution failures count as closed. Thin network wrapper
        kept small so tests can mock it.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [string] $ComputerName,

        [Parameter(Mandatory)]
        [int[]] $Port,

        [ValidateRange(1, 60000)]
        [int] $TimeoutMilliseconds = 1000
    )

    $probes = @()
    try {
        foreach ($number in $Port) {
            $client = New-Object -TypeName System.Net.Sockets.TcpClient
            $probes += [pscustomobject] @{
                Port   = $number
                Client = $client
                Task   = $client.ConnectAsync($ComputerName, $number)
            }
        }

        $tasks = [System.Threading.Tasks.Task[]] @($probes | ForEach-Object { $_.Task })
        try {
            [void] [System.Threading.Tasks.Task]::WaitAll($tasks, $TimeoutMilliseconds)
        }
        catch {
            # A failed connection (refused, DNS error) faults its task: that port is closed.
            Write-Verbose -Message "TCP probe of '$ComputerName': $($_.Exception.Message)"
        }

        foreach ($probe in $probes) {
            if ($probe.Task.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion -and $probe.Client.Connected) {
                $probe.Port
            }
        }
    }
    finally {
        foreach ($probe in $probes) {
            $probe.Client.Dispose()
        }
    }
}
