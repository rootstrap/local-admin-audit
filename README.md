# local-admin-audit

Created using [Rootshift](https://rootshift.ai), by [Rootstrap](https://www.rootstrap.com).

Free, open source, read-only audit of who has local administrator rights on every computer in a Windows domain. Point it at Active Directory (or a list of hostnames), run one PowerShell command, and get a CSV and a self-contained HTML report of every member of the local Administrators group, with unexpected accounts flagged.

Status: early development. The MVP is being built in the open through the issues in this repo.

## Usage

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

## License

MIT
