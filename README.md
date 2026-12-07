# local-admin-audit

Created using [Rootshift](https://rootshift.ai), by [Rootstrap](https://www.rootstrap.com).

Free, open source, read-only audit of who has local administrator rights on every computer in a Windows domain. Point it at Active Directory (or a list of hostnames), run one PowerShell command, and get a CSV and a self-contained HTML report of every member of the local Administrators group, with unexpected accounts flagged.

Status: early development. The MVP is being built in the open through the issues in this repo.

## Usage

### One command: `Invoke-LocalAdminAudit`

```powershell
Import-Module ./src/LocalAdminAudit/LocalAdminAudit.psd1

# All enabled computers in Active Directory; reports go to .\reports
Invoke-LocalAdminAudit -OutputPath .\reports

# Workstations only, with your expected-admins list, compared with last month's run
Invoke-LocalAdminAudit -SearchBase 'OU=Workstations,DC=contoso,DC=com' -ExcludeServers `
    -ConfigPath .\laa.config.psd1 -BaselinePath .\reports\2026-11.json -OutputPath .\reports -ReportName 2026-12

# A list of hosts instead of AD
Invoke-LocalAdminAudit -Path .\computers.txt -OutputPath .\reports
'pc01', 'pc02' | Invoke-LocalAdminAudit -OutputPath .\reports
```

It runs the steps below in order (targets, collection, analysis, optional baseline diff) and writes four files named after `-ReportName` (default `LocalAdminAudit-<yyyyMMdd-HHmmss>`):

- `<name>-memberships.csv`: one row per membership with `ComputerName`, `Account`, `MemberName`, `MemberDomain`, `MemberSid`, `MemberType`, `IsLocal`, `IsOrphanedSid`, `AccountEnabled`, `Via`, `Status`, `Reason` and `Flags` (joined with `; `).
- `<name>-status.csv`: the computers that could not be read (unreachable, access denied, error) with `ComputerName`, `Status`, `Online`, `Method`, `MemberCount` and `Message`. Every computer's status is in the JSON.
- `<name>.json`: the whole run (computers with their members and status, findings, changes). Pass it as `-BaselinePath` next time.
- `<name>.html`: a single file with summary cards, the top unexpected accounts, a sortable and filterable membership table, the computers that could not be read and, with `-BaselinePath`, the changes. CSS and JavaScript are inline, nothing is loaded from the network, and every value is HTML-encoded.

CSV values that a spreadsheet would run as a formula (starting with `=`, `+`, `-` or `@`) get a leading `'`. If the `-BaselinePath` file does not exist yet (first scheduled run), you get a warning and no comparison. The command also accepts `-Filter`, `-ActiveWithinDays`, `-Server`, `-Credential` (used for LDAP and for reading the computers, never stored), `-Method`, `-ThrottleLimit`, `-TimeoutSeconds` and `-ExpandGroups`, with the same meaning as in the commands below.

It returns one result with `ComputerCount`, `SuccessCount`, `UnreachableCount`, `AccessDeniedCount`, `ErrorCount`, `MembershipCount`, `UnexpectedCount`, `UnexpectedComputerCount`, `ChangeCount`, `ExitCode`, the four file paths, and the `Results`, `Findings` and `Changes` objects.

For a scheduled task, `-FailOnUnexpected` sets `ExitCode` and `$LASTEXITCODE` to 1 when any unexpected membership is found (0 otherwise). The function never calls `exit` itself, so end the task command with `exit $LASTEXITCODE`:

```text
# Task Scheduler action: Program pwsh.exe (or powershell.exe), arguments:
-NoProfile -Command "Import-Module C:\Tools\LocalAdminAudit; Invoke-LocalAdminAudit -OutputPath D:\Reports -ReportName latest -BaselinePath D:\Reports\latest.json -ConfigPath C:\Tools\laa.config.psd1 -FailOnUnexpected; exit $LASTEXITCODE"
```

With a fixed `-ReportName`, the baseline is read before the new files replace it, so each run is compared with the previous one.

### Choosing targets: `Get-LaaTarget`

```powershell
Import-Module ./src/LocalAdminAudit/LocalAdminAudit.psd1

# Enabled computers from Active Directory (LDAP, no RSAT needed)
Get-LaaTarget
Get-LaaTarget -SearchBase 'OU=Workstations,DC=contoso,DC=com' -ExcludeServers -ActiveWithinDays 30
Get-LaaTarget -Server dc01.contoso.com -Credential (Get-Credential)
Get-LaaTarget -Filter '(name=LAB-*)'          # replaces the default enabled-computer clause

# From a file: .txt with one host per line, or .csv with a DNSHostName, ComputerName or Name column
Get-LaaTarget -Path .\computers.csv

# From names
'pc01', 'pc02' | Get-LaaTarget
```

Each result has `ComputerName`, `Source` (`ActiveDirectory`, `File` or `ComputerName`), `OperatingSystem` and `LastLogon` (UTC). Names are trimmed, the DNS host name is preferred, and duplicates are removed case-insensitively. Servers are included by default; `-ExcludeServers` drops computers whose `operatingSystem` contains "Server". `-ActiveWithinDays` uses `lastLogonTimestamp`, which can lag by about 14 days, so use 14 or more.

### Reading local Administrators: `Get-LaaLocalAdmin`

```powershell
# Every target, 32 at a time (default), at most 60 s per computer (default)
$results = Get-LaaTarget -ExcludeServers | Get-LaaLocalAdmin

# Specific hosts, only ADSI, with another account (used for the connection, never stored)
'pc01', 'pc02' | Get-LaaLocalAdmin -Method Adsi -Credential (Get-Credential)

# One row per membership, and the hosts that could not be read
$results.Members | Export-Csv .\local-admins.csv -NoTypeInformation
$results | Where-Object Status -ne 'Success' | Select-Object ComputerName, Status, Message
```

It is strictly read-only: it never changes group membership and never tries passwords. The group is found by its well-known SID `S-1-5-32-544`, so it works with localized names such as "Administradores". Each computer first gets a quick TCP probe (5985, 135, 445; `-ProbeTimeoutMilliseconds`, default 1000), so offline hosts do not slow the run. Then the methods are tried in order until one works: `WinRM` (CIM over WS-Management), `Dcom` (CIM over DCOM), `Adsi` (WinNT://). Use `-Method` to pick and order them. Methods whose port is closed are skipped, and an access-denied answer stops the fallback for that host so a wrong account does not cause repeated failed logons.

You get one result per computer: `ComputerName`, `Status` (`Success`, `Unreachable`, `AccessDenied` or `Error`), `Online`, `Method`, `Message`, `MemberCount` and `Members`. Each member has `ComputerName`, `MemberName`, `MemberDomain`, `MemberSid`, `MemberType` (`User`, `Group` or `Unknown`), `IsLocal` (an account of the computer itself), `IsOrphanedSid` (a deleted account that only shows as a SID) and `Method`. Orphaned SIDs are listed by the ADSI method; the CIM methods may leave them out.

### Flagging unexpected admins: `Test-LaaFinding`

```powershell
$findings = $results | Test-LaaFinding -ConfigPath .\laa.config.psd1
$findings | Where-Object Status -eq 'Unexpected' | Select-Object ComputerName, Account, Flags, Reason

# Also list who is inside the domain groups (nested groups resolved over LDAP)
$findings = $results | Test-LaaFinding -ExpandGroups
```

Every membership gets a `Status` (`Expected` or `Unexpected`), a `Reason` and `Flags`. With no config, the computer's own built-in Administrator (RID 500) and Domain Admins (RID 512) are expected. Flags are set whatever the status:

- `BroadGroup`: Everyone, Authenticated Users, Domain Users, BUILTIN\Users and similar groups (matched by SID, so localized names work).
- `DomainUser`: an enabled domain user added directly instead of through a group. Users are looked up by SID over LDAP; if Active Directory cannot be reached you get one warning and they are flagged anyway.
- `OrphanedSid`: a deleted account that only shows as a SID.
- `LocalAccount`: a local user other than the built-in Administrator and the LAPS account.

The config is a `.psd1` or `.json` file (see [`examples/laa.config.psd1`](examples/laa.config.psd1)) with `UseDefaultExpected`, `LapsAccountName`, `ExpectedMembers` and per-host or per-OU `Exceptions`. Entries are a name pattern (`'CONTOSO\Workstation Admins'`, `'*\SCCM-*'` for any domain, `'.\LapsAdmin'` for a local account) or a SID pattern (`'S-1-5-21-*-1105'`), with an optional `Reason`. OU exceptions look the computer up in AD. Unknown keys are rejected so a typo cannot quietly hide findings.

`-ExpandGroups` adds one finding per nested member, with `Via` showing the group path (`CONTOSO\IT Admins > Helpdesk`). Each group is read once, so membership loops end. Broad groups are not expanded, and AD does not list members whose primary group is the group. Members of an expected group are expected unless their own rule says otherwise, except broad groups, which stay unexpected. Findings have `ComputerName`, `Account` (`DOMAIN\Name`, `.\Name` for local accounts, or the SID), `MemberName`, `MemberDomain`, `MemberSid`, `MemberType`, `IsLocal`, `IsOrphanedSid`, `AccountEnabled`, `Via`, `Status`, `Reason` and `Flags`. Computers that could not be read produce no findings.

### Summaries: `Get-LaaSummary`

```powershell
$findings | Get-LaaSummary                  # per account: on how many computers it is admin
$findings | Get-LaaSummary -By Computer     # per computer: how many unexpected admins
```

Per account you get `Account`, `MemberSid`, `MemberType`, `ComputerCount`, `UnexpectedComputerCount`, `Flags` and `Computers`. Local accounts are grouped by name, because each computer gives them a different SID. Per computer you get `ComputerName`, `AdminCount`, `ExpectedCount`, `UnexpectedCount`, `UnexpectedAdmins` and `Flags`.

### What changed since last time: `Compare-LaaBaseline`

```powershell
$results | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 .\baseline.json
# ... next month
Get-LaaTarget | Get-LaaLocalAdmin | Compare-LaaBaseline -BaselinePath .\baseline.json
Compare-LaaBaseline -BaselinePath .\2026-11.json -Path .\2026-12.json
```

`-BaselinePath` and `-Path` also accept the JSON report of `Invoke-LocalAdminAudit`. Each change has `ChangeType` (`Added`, `Removed`, `NewComputer` or `LostComputer`), `ComputerName`, `Account`, `MemberSid` and `MemberType`. Memberships are matched by SID, or by `DOMAIN\Name` when there is no SID, so a renamed group is not a change. Only direct memberships are compared. If a computer could not be read in either run, its memberships are not compared, so an offline laptop does not show up as removed admins.

## Development

Requirements: PowerShell 7+ or Windows PowerShell 5.1, plus the [Pester 5](https://pester.dev) and [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) modules:

```powershell
Install-Module Pester -MinimumVersion 5.0.0 -MaximumVersion 5.99.99 -Scope CurrentUser -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser
```

Run the checks:

```powershell
./build.ps1 -Task Lint   # PSScriptAnalyzer, fails on any finding
./build.ps1 -Task Test   # Pester tests
./build.ps1              # both
```

Layout:

- `src/LocalAdminAudit/` - the module (`Public/` holds exported functions, one per file, listed in `FunctionsToExport`; `Private/` holds internal helpers).
- `tests/` - Pester tests and configuration.
- `examples/` - sample `laa.config.psd1`.

## License

MIT
