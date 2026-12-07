<#
.SYNOPSIS
    Registers a weekly Windows scheduled task that runs Invoke-LocalAdminAudit.
.DESCRIPTION
    Example only: review and adapt it before use. Run it once, elevated, on the
    management server that will run the audit.

    Each run writes <OutputPath>\latest.* and compares with the previous latest.json,
    so the HTML report lists what changed since last week. A dated copy of the HTML
    report is kept as well. The task exits with 1 when an unexpected admin is found,
    which shows as "Last Run Result 0x1" in Task Scheduler.

    The task runs as a group Managed Service Account (gMSA, for example CONTOSO\svc-laa$)
    that is in the local Administrators group of the audited computers and may log on to
    this server (Install-ADServiceAccount). A gMSA has no password to store. To use a
    normal account instead, create the task in the Task Scheduler UI with the same action.
.EXAMPLE
    .\Register-LaaScheduledTask.ps1 -ModulePath C:\Tools\LocalAdminAudit -ConfigPath C:\Tools\laa.config.psd1 -OutputPath D:\Reports\LocalAdmins -User 'CONTOSO\svc-laa$' -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    # Folder that contains LocalAdminAudit.psd1.
    [Parameter(Mandatory)]
    [string] $ModulePath,

    [Parameter(Mandatory)]
    [string] $ConfigPath,

    [Parameter(Mandatory)]
    [string] $OutputPath,

    # gMSA the task runs as; the name ends with '$'.
    [Parameter(Mandatory)]
    [ValidatePattern('\$$')]
    [string] $User,

    [string] $SearchBase,

    [string] $TaskName = 'LocalAdminAudit',

    [DayOfWeek] $DayOfWeek = [DayOfWeek]::Monday,

    [string] $At = '06:00'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$audit = "Invoke-LocalAdminAudit -OutputPath '$OutputPath' -ReportName latest -BaselinePath '$OutputPath\latest.json' -ConfigPath '$ConfigPath' -FailOnUnexpected"
if (-not [string]::IsNullOrWhiteSpace($SearchBase)) {
    $audit += " -SearchBase '$SearchBase'"
}
$command = "Import-Module '$ModulePath'; `$r = $audit; Copy-Item -LiteralPath `$r.HtmlPath -Destination ('$OutputPath\LocalAdminAudit-' + (Get-Date -Format yyyy-MM-dd) + '.html'); exit `$LASTEXITCODE"

$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -Command `"$command`""
$trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek $DayOfWeek -At $At
# A gMSA logs on with LogonType Password and no stored password (Windows fetches it from AD).
$principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Password -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours 4) -StartWhenAvailable

if ($PSCmdlet.ShouldProcess($TaskName, "Register weekly local admin audit as $User")) {
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Read-only audit of local Administrators membership (LocalAdminAudit).'
}
