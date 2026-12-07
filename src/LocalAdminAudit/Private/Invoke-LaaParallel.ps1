function Invoke-LaaParallel {
    <#
    .SYNOPSIS
        Runs a script block once per input item in a runspace pool (PowerShell 5.1 and 7).
    .DESCRIPTION
        At most ThrottleLimit items run at once. The timeout of an item starts when it is
        started, not when it is queued. Results are written as items finish, one object
        per item: InputObject, Output (array), ErrorMessage and TimedOut. A timed-out
        item is stopped asynchronously and its runspace slot is replaced so a hung
        native call cannot stall the run. Progress is reported from this thread only.

        The script block receives the item and the Arguments hashtable as its two
        positional parameters. It runs in a separate runspace, so it sees only the
        modules listed in ModulePath, not variables of the caller.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $InputObject,

        [Parameter(Mandatory)]
        [scriptblock] $ScriptBlock,

        [hashtable] $Arguments = @{},

        [string[]] $ModulePath = @(),

        [ValidateRange(1, 1024)]
        [int] $ThrottleLimit = 32,

        [ValidateRange(1, 86400)]
        [int] $TimeoutSeconds = 60,

        [string] $Activity = 'Running'
    )

    $total = $InputObject.Count
    if ($total -eq 0) {
        return
    }

    $sessionState = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    if ($ModulePath.Count -gt 0) {
        [void] $sessionState.ImportPSModule($ModulePath)
    }
    $pool = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool($sessionState)
    [void] $pool.SetMinRunspaces(1)
    [void] $pool.SetMaxRunspaces($ThrottleLimit)
    $pool.Open()

    $script = $ScriptBlock.ToString()
    $timeout = [timespan]::FromSeconds($TimeoutSeconds)
    $queue = New-Object -TypeName 'System.Collections.Generic.Queue[object]' -ArgumentList (, $InputObject)
    $running = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $finished = 0
    $timedOut = 0

    try {
        while ($queue.Count -gt 0 -or $running.Count -gt 0) {
            while ($queue.Count -gt 0 -and $running.Count -lt $ThrottleLimit) {
                $item = $queue.Dequeue()
                $shell = [System.Management.Automation.PowerShell]::Create()
                $shell.RunspacePool = $pool
                [void] $shell.AddScript($script).AddArgument($item).AddArgument($Arguments)
                $running.Add([pscustomobject] @{
                        InputObject = $item
                        Shell       = $shell
                        Handle      = $shell.BeginInvoke()
                        Clock       = [System.Diagnostics.Stopwatch]::StartNew()
                    })
            }

            $changed = $false
            foreach ($job in $running.ToArray()) {
                if ($job.Handle.IsCompleted) {
                    $output = @()
                    $errorMessage = $null
                    try {
                        $output = @($job.Shell.EndInvoke($job.Handle))
                        if ($output.Count -eq 0 -and $job.Shell.Streams.Error.Count -gt 0) {
                            $errorMessage = $job.Shell.Streams.Error[0].Exception.Message
                        }
                    }
                    catch {
                        $exception = $_.Exception
                        while ($null -ne $exception.InnerException) {
                            $exception = $exception.InnerException
                        }
                        $errorMessage = $exception.Message
                    }
                    $job.Shell.Dispose()
                    [void] $running.Remove($job)
                    $finished++
                    $changed = $true
                    [pscustomobject] @{
                        InputObject  = $job.InputObject
                        Output       = $output
                        ErrorMessage = $errorMessage
                        TimedOut     = $false
                    }
                }
                elseif ($job.Clock.Elapsed -gt $timeout) {
                    # BeginStop does not wait for a stuck call; give the pool a fresh slot instead.
                    [void] $job.Shell.BeginStop($null, $null)
                    [void] $running.Remove($job)
                    $timedOut++
                    [void] $pool.SetMaxRunspaces($ThrottleLimit + $timedOut)
                    $finished++
                    $changed = $true
                    [pscustomobject] @{
                        InputObject  = $job.InputObject
                        Output       = @()
                        ErrorMessage = "Timed out after $TimeoutSeconds seconds."
                        TimedOut     = $true
                    }
                }
            }

            if ($changed) {
                Write-Progress -Activity $Activity -Status "$finished of $total done" -PercentComplete ([int] (100 * $finished / $total))
            }
            else {
                Start-Sleep -Milliseconds 25
            }
        }
    }
    finally {
        foreach ($job in $running) {
            [void] $job.Shell.BeginStop($null, $null)
        }
        Write-Progress -Activity $Activity -Completed
        if ($timedOut -eq 0 -and $running.Count -eq 0) {
            $pool.Close()
            $pool.Dispose()
        }
        else {
            [void] $pool.BeginClose($null, $null)
        }
    }
}
