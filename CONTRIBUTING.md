# Contributing

Thanks for helping. Bug reports, ideas and pull requests are welcome through
[GitHub issues](https://github.com/rootstrap/local-admin-audit/issues).

## Ground rules

- The module is **read-only**. It must never change group membership, never store
  credentials and never try passwords. Pull requests that add any of that will not be merged.
- It must keep working on **Windows PowerShell 5.1** and **PowerShell 7+**. Avoid
  PowerShell 7-only syntax (`??`, `?.`, ternaries, `ForEach-Object -Parallel`, `&&`).
- Every network and Active Directory call goes through a small private wrapper
  (`Invoke-LaaCimQuery`, `Open-LaaCimSession`, `Get-LaaAdsiGroupMember`, `Invoke-LaaLdapSearch`,
  `Test-LaaTcpPort`, ...) so the tests can mock it. CI has no domain.
- One function per file. Public functions live in `src/LocalAdminAudit/Public/` and are listed
  in `FunctionsToExport` in the manifest; helpers live in `Private/` and use the `Laa` prefix.
- Keep functions small, parameters typed, and comment-based help up to date.

## Local checks

Install the tools once:

```powershell
Install-Module Pester -MinimumVersion 5.0.0 -MaximumVersion 5.99.99 -Scope CurrentUser -SkipPublisherCheck
Install-Module PSScriptAnalyzer -Scope CurrentUser
```

Then, before you push:

```powershell
./build.ps1 -Task Lint     # PSScriptAnalyzer with PSScriptAnalyzerSettings.psd1; any finding fails
./build.ps1 -Task Test     # Pester tests in tests/
./build.ps1 -Task Package  # optional: out/LocalAdminAudit-<version>.zip
./build.ps1 -Task Sample   # refresh docs/sample-report after changing the report output
```

CI runs lint and tests on Ubuntu (PowerShell 7) and the tests on Windows with both
PowerShell 7 and Windows PowerShell 5.1. Lint rules are not disabled to get a green build;
fix the code instead.

## Pull requests

- One topic per pull request, with tests for the behavior you add or change.
- Update `README.md` when usage changes and add a line under `[Unreleased]` in `CHANGELOG.md`.
- Never put real host names, user names or SIDs from your network in issues, tests or sample data.

## Releasing (maintainers)

1. Move the `[Unreleased]` notes in `CHANGELOG.md` under a new version heading.
2. Set `ModuleVersion` in `src/LocalAdminAudit/LocalAdminAudit.psd1` to the same version.
3. Merge to `main`, then tag it: `git tag v0.1.0 && git push origin v0.1.0`.

The [release workflow](.github/workflows/release.yml) runs lint and tests, checks that the tag
matches the manifest version, and attaches `LocalAdminAudit-<version>.zip` to the GitHub release.
Publishing to the PowerShell Gallery is a manual step for now:
`Publish-Module -Path <extracted>/LocalAdminAudit -NuGetApiKey <key>`.
