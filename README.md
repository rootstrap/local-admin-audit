# local-admin-audit

Created using [Rootshift](https://rootshift.ai), by [Rootstrap](https://www.rootstrap.com).

Free, open source, read-only audit of who has local administrator rights on every computer in a Windows domain. Point it at Active Directory (or a list of hostnames), run one PowerShell command, and get a CSV and a self-contained HTML report of every member of the local Administrators group, with unexpected accounts flagged.

Status: early development. The MVP is being built in the open through the issues in this repo.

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
