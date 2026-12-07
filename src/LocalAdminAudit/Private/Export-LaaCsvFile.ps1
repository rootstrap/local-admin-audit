function Export-LaaCsvFile {
    <#
    .SYNOPSIS
        Writes objects to a UTF-8 CSV file with a fixed column list.
    .DESCRIPTION
        Path must be a file-system path (not a PowerShell drive path). The header is always written, even when there are no rows, so a clean run still
        produces a file with the expected columns. Values go through ConvertTo-LaaCsvField.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [string] $Path,

        [Parameter(Mandatory)]
        [string[]] $Column,

        [AllowEmptyCollection()]
        [object[]] $InputObject = @()
    )

    $rows = @(foreach ($item in $InputObject) {
            if ($null -eq $item) {
                continue
            }
            $row = [ordered] @{}
            foreach ($name in $Column) {
                $row[$name] = ConvertTo-LaaCsvField -Value (Get-LaaPropertyValue -InputObject $item -Name $name)
            }
            [pscustomobject] $row
        })

    if ($rows.Count -eq 0) {
        $lines = @('"' + ($Column -join '","') + '"')
    }
    else {
        # Windows PowerShell 5.1 adds a #TYPE line by default; PowerShell 7.4+ warns that the switch is obsolete.
        $csvArgs = @{}
        if ($PSVersionTable.PSVersion.Major -lt 6) {
            $csvArgs.NoTypeInformation = $true
        }
        $lines = @($rows | ConvertTo-Csv @csvArgs)
    }
    # UTF-8 with a BOM on every edition, so Excel shows non-ASCII account names correctly.
    [System.IO.File]::WriteAllLines($Path, [string[]] $lines, (New-Object -TypeName 'System.Text.UTF8Encoding' -ArgumentList $true))
}
