# Changelog

All notable changes to LocalAdminAudit are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-07

First public release.

### Added

- `Get-LaaTarget`: target computers from Active Directory over LDAP (no RSAT needed; OU, LDAP filter, servers excluded, recently active only), from a `.txt` or `.csv` file, or from names.
- `Get-LaaLocalAdmin`: reads the local Administrators group (found by SID `S-1-5-32-544`, so localized names work) in parallel over WinRM, DCOM or ADSI, with a quick port probe, per-computer timeout and no retry after access denied.
- `Test-LaaFinding`: expected-admins config (`.psd1` or `.json`) with per-host and per-OU exceptions, risk flags (`BroadGroup`, `DomainUser`, `OrphanedSid`, `LocalAccount`) and optional nested group expansion.
- `Get-LaaSummary`: per-account and per-computer summaries.
- `Compare-LaaBaseline`: changes since a previous run (added, removed, new and lost computers), ignoring computers that could not be read.
- `Invoke-LocalAdminAudit`: one command that writes memberships CSV, status CSV, JSON and a self-contained HTML report, with `-FailOnUnexpected` for scheduled tasks.
- Sample report generated from mocked data in `docs/sample-report/`.
- Release workflow: tests, then a zip of the module attached to the GitHub release for each `v*` tag.

[Unreleased]: https://github.com/rootstrap/local-admin-audit/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/rootstrap/local-admin-audit/releases/tag/v0.1.0
