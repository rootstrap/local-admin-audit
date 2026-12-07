# local-admin-audit

Created using [Rootshift](https://rootshift.ai), by [Rootstrap](https://www.rootstrap.com).

Free, open source, read-only audit of who has local administrator rights on every computer in a Windows domain. Point it at Active Directory (or a list of host names), run one PowerShell command, and get a CSV and a self-contained HTML report of every member of the local Administrators group, with unexpected accounts flagged and changes since the last run listed.

## What it does

`LocalAdminAudit` is a PowerShell module (Windows PowerShell 5.1 and PowerShell 7+, no RSAT, no agent, no server, no database). One command, `Invoke-LocalAdminAudit`:

1. **Finds the computers**: all enabled computers in Active Directory over LDAP, one OU, an LDAP filter, a `.txt`/`.csv` file, or names you pass in.
2. **Reads local Administrators** on each of them, 32 at a time, over WinRM, DCOM or ADSI (whichever answers first). The group is found by its well-known SID, so localized names such as "Administradores" work. Offline computers are skipped after a one-second port probe.
3. **Flags what is unexpected**: anything not in your expected-admins list, plus risk flags for broad groups (Everyone, Domain Users...), domain users added directly, orphaned SIDs of deleted accounts and extra local accounts. Optionally expands nested domain groups.
4. **Compares with last time** when you pass the previous run's JSON: added and removed admins, new and lost computers.
5. **Writes four files**: memberships CSV, a CSV of the computers that could not be read, a JSON of the whole run (the next baseline) and a single-file HTML report.

## Sample report

![Sample HTML report](docs/sample-report.png)

This report comes from a fictional `CONTOSO` network with every network call mocked ([`tests/SampleReport.Tests.ps1`](tests/SampleReport.Tests.ps1)). Download [`docs/sample-report/sample-report.html`](docs/sample-report/sample-report.html) and open it in a browser to try the sorting and filtering; the matching [memberships CSV](docs/sample-report/sample-report-memberships.csv), [status CSV](docs/sample-report/sample-report-status.csv) and [JSON](docs/sample-report/sample-report.json) are next to it.

## Quickstart

Run it from a domain-joined Windows computer, as an account that is a local administrator on the computers you audit (see [Requirements](#requirements-and-permissions)).

**From the release zip** (recommended):

1. Download `LocalAdminAudit-<version>.zip` from the [latest release](https://github.com/rootstrap/local-admin-audit/releases/latest).
2. Unblock and extract it into a module folder:

   ```powershell
   Unblock-File .\LocalAdminAudit-0.1.0.zip
   Expand-Archive .\LocalAdminAudit-0.1.0.zip -DestinationPath "$HOME\Documents\WindowsPowerShell\Modules"   # PowerShell 7: ...\Documents\PowerShell\Modules
   ```

**Or from source**:

```powershell
git clone https://github.com/rootstrap/local-admin-audit.git
Import-Module .\local-admin-audit\src\LocalAdminAudit\LocalAdminAudit.psd1
```

Then run the audit:

```powershell
Import-Module LocalAdminAudit
Invoke-LocalAdminAudit -OutputPath .\reports
```

Open `reports\LocalAdminAudit-<date>.html`. The module is not on the PowerShell Gallery yet; the manifest is ready for it, so `Install-Module LocalAdminAudit` will work once it is published.

## Requirements and permissions

- **Where it runs**: Windows PowerShell 5.1 or PowerShell 7+ on a domain-joined Windows computer (an admin workstation or management server). No RSAT and nothing installed on the targets. The commands that take `-ComputerName` or `-Path` also run on non-domain computers.
- **Account**: reading another computer's local Administrators group needs an account that is a **member of local Administrators on that computer**, typically a domain account in a group that is admin on the workstations (Domain Admins works, but a dedicated audit group is better). On Windows 10 1607+ and Server 2016+, remote SAM enumeration is limited to administrators by default. Use a domain account: remote UAC filters the token of local accounts other than the built-in Administrator. Pass `-Credential` to use another account for one run; it is used for the connections and never stored.
- **Active Directory**: any domain user can read computer objects over LDAP (389), which is all target discovery needs. Use `-Server` to pick a domain controller.
- **Network**: each target must answer on at least one of:
  - **WinRM** (CIM over WS-Management): TCP 5985. Enabled by default on Windows Server, not on Windows client; turn it on with `Enable-PSRemoting` or Group Policy.
  - **DCOM** (CIM/WMI over RPC): TCP 135 plus the dynamic RPC range (49152-65535), and the "Windows Management Instrumentation (WMI-In)" firewall rule.
  - **ADSI** (`WinNT://`, SAM over RPC/SMB): TCP 445, the "File and Printer Sharing (SMB-In)" firewall rule.

  The Windows Firewall blocks these from other subnets by default on client editions; allow them from your audit host only (Group Policy: *Computer Configuration > Windows Settings > Security Settings > Windows Defender Firewall*). Computers that answer on none of them are reported as `Unreachable`, not dropped.

## Examples

```powershell
# One OU only, workstations, computers seen in the last 30 days
Invoke-LocalAdminAudit -SearchBase 'OU=Workstations,DC=contoso,DC=com' -ExcludeServers -ActiveWithinDays 30 -OutputPath .\reports

# From a file: one host per line (.txt), or a .csv with a DNSHostName, ComputerName or Name column
Invoke-LocalAdminAudit -Path .\examples\computers.txt -OutputPath .\reports
'pc01', 'pc02' | Invoke-LocalAdminAudit -OutputPath .\reports

# With an expected-admins config (copy and adapt examples/laa.config.psd1)
Invoke-LocalAdminAudit -ConfigPath .\laa.config.psd1 -OutputPath .\reports -ReportName 2026-12

# Baseline diff: compare with last month's JSON report
Invoke-LocalAdminAudit -ConfigPath .\laa.config.psd1 -BaselinePath .\reports\2026-11.json -OutputPath .\reports -ReportName 2026-12

# Use another account for this run (never stored), and expand nested domain groups
Invoke-LocalAdminAudit -Credential (Get-Credential) -ExpandGroups -OutputPath .\reports

# Work with the objects instead of the files
$run = Invoke-LocalAdminAudit -OutputPath .\reports
$run.Findings | Where-Object Status -eq 'Unexpected' | Format-Table ComputerName, Account, Flags, Reason
$run.Findings | Get-LaaSummary | Sort-Object UnexpectedComputerCount -Descending | Select-Object -First 10
```

The [expected-admins config](examples/laa.config.psd1) lists who should be an admin everywhere, plus exceptions per host name pattern or OU:

```powershell
@{
    LapsAccountName = 'LapsAdmin'
    ExpectedMembers = @(@{ Name = 'CONTOSO\Workstation Admins'; Reason = 'Desktop support team' })
    Exceptions      = @(@{ ComputerName = 'SQL-*'; Members = @('CONTOSO\SQL Admins') })
}
```

### Scheduled task

With a fixed `-ReportName`, each run compares itself with the previous one, and `-FailOnUnexpected` makes the task's result 1 when any unexpected admin is found. Task action (program `powershell.exe` or `pwsh.exe`):

```text
-NoProfile -Command "Import-Module C:\Tools\LocalAdminAudit; Invoke-LocalAdminAudit -OutputPath D:\Reports -ReportName latest -BaselinePath D:\Reports\latest.json -ConfigPath C:\Tools\laa.config.psd1 -FailOnUnexpected; exit $LASTEXITCODE"
```

[`examples/Register-LaaScheduledTask.ps1`](examples/Register-LaaScheduledTask.ps1) registers that as a weekly task running under a group Managed Service Account (no stored password) and keeps a dated copy of each HTML report. Try it with `-WhatIf` first.

Every command, parameter and output column is documented in the [command reference](docs/usage.md) and in `Get-Help <command> -Full`.

## Security notes

- **Read-only.** It only reads group membership (CIM queries, `WinNT://` reads, LDAP searches). It never adds or removes members, never changes settings on the targets and installs nothing.
- **No credential storage.** It uses the account you run it as, or a `-Credential` you pass for one run, which goes straight to the connection calls. Nothing is written to disk except the reports. The scheduled-task example uses a gMSA, so there is no password to store.
- **No password guessing.** An access-denied answer stops the other methods for that computer, so a wrong account causes one failed logon per computer, not three.
- **Reports are sensitive.** They map who is admin where. Keep them in a folder only admins can read.
- **Safe report output.** The HTML file loads nothing from the network (inline CSS and JavaScript, Content-Security-Policy), and every value is HTML-encoded. CSV values that a spreadsheet would run as a formula get a leading `'`.
- Report security issues privately through [GitHub security advisories](https://github.com/rootstrap/local-admin-audit/security/advisories/new) rather than public issues.

## Compared with doing it by hand

| | By hand | LocalAdminAudit |
| --- | --- | --- |
| Getting the list | `Computer Management` or `net localgroup administrators` on each PC, or an ad-hoc `Invoke-Command` loop | One command over every computer in AD, an OU or a file |
| Offline or unreachable PCs | Silently missing from the script output | Listed with the reason (`Unreachable`, `AccessDenied`, `Error`) |
| Localized Windows ("Administradores") | Scripts using the name break | Group found by SID `S-1-5-32-544` |
| Deciding what is wrong | Read every line | Expected-admins list, exceptions per host/OU, risk flags |
| Nested groups | Look them up one by one | `-ExpandGroups` resolves them over LDAP |
| What changed since last month | Diff spreadsheets | Baseline comparison in the report |
| Speed on 1,000 PCs | Hours, sequential | Parallel (32 at a time), per-computer timeout |
| Cost | Free, but your time | Free and open source (MIT) |

Paid tools (vulnerability scanners, identity platforms, RMM suites) do this and much more. This is for the "the cheaper the better" case: a small, auditable module you can read in an afternoon.

## Why it exists

It was built for [this r/sysadmin question](https://www.reddit.com/r/sysadmin/comments/1ycpjot/) (2026-12-04): *"Is there a tool that scans all of the network joined PCs to list what accounts have local admin rights? ... the cheaper the better."*

## Known limitations

- Only the local **Administrators** group (`S-1-5-32-544`). Other privileged groups (Remote Desktop Users, Backup Operators...) and user rights assignments are not read.
- It reports what is in the group **now**. Group Policy (Restricted Groups, Local Users and Groups preferences) or Intune may change it at the next refresh, and the tool does not read those policies.
- The CIM methods (WinRM, DCOM) may leave out orphaned SIDs; the ADSI method lists them. Use `-Method Adsi` if orphaned SIDs matter most.
- `-ExpandGroups` only expands **domain** groups, and Active Directory does not list members whose *primary group* is the expanded group. Members from trusted forests are shown as SIDs. Broad groups are never expanded.
- `-ActiveWithinDays` uses `lastLogonTimestamp`, which replicates with a delay of up to about 14 days.
- Azure AD (Entra ID)-only joined devices are not found in Active Directory and are usually not reachable with domain credentials. Pass them with `-Path` or `-ComputerName` if you can reach them.
- Computers that are offline during the run are reported, not retried. Run it during working hours, or schedule it.
- Windows only for the targets. The module runs on PowerShell 7 on Linux or macOS for the offline parts (analysis, baseline diff, reports), but collection needs Windows.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md). In short:

```powershell
./build.ps1 -Task Lint      # PSScriptAnalyzer, fails on any finding
./build.ps1 -Task Test      # Pester 5 tests (no domain needed: every network and AD call is mocked)
./build.ps1 -Task Package   # out/LocalAdminAudit-<version>.zip
./build.ps1 -Task Sample    # refresh docs/sample-report
```

Layout: `src/LocalAdminAudit/` is the module (`Public/` holds exported functions, one per file; `Private/` holds internal helpers), `tests/` the Pester tests, `examples/` a sample config, host list and scheduled task script, and `docs/` the command reference and sample report. Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE)
