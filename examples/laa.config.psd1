# Expected local administrators for Test-LaaFinding.
# Copy this file to laa.config.psd1 and adapt it:
#   $results | Test-LaaFinding -ConfigPath .\laa.config.psd1
#
# Name patterns are matched against 'DOMAIN\Name' (domain accounts) or '.\Name'
# (local accounts) and must contain a backslash; '*\Name' matches any domain.
# SID patterns start with 'S-1-'. Both use -like wildcards (* and ?).
@{
    # $true (default): the computer's own Administrator (RID 500) and Domain Admins (RID 512) are expected.
    UseDefaultExpected = $true

    # Name of a LAPS-managed local account, if you use one besides the built-in Administrator.
    LapsAccountName    = 'LapsAdmin'

    # Expected on every computer. A plain string, or a table with Name or Sid and an optional Reason.
    ExpectedMembers    = @(
        @{ Name = 'CONTOSO\Workstation Admins'; Reason = 'Desktop support team' }
        'S-1-5-21-1111111111-2222222222-3333333333-1105'
    )

    # Extra expected members for some computers, by host name pattern and/or OU (the OU and below).
    Exceptions         = @(
        @{
            ComputerName = 'SQL-*'
            Members      = @(@{ Name = 'CONTOSO\SQL Admins'; Reason = 'DBA team on SQL servers' })
        }
        @{
            OU      = 'OU=Lab,OU=Workstations,DC=contoso,DC=com'
            Members = @('CONTOSO\Lab Admins')
        }
    )
}
