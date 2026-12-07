function ConvertTo-LaaLdapFilterValue {
    <#
    .SYNOPSIS
        Escapes a value for use inside an LDAP filter (RFC 4515).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Value
    )

    $builder = New-Object -TypeName System.Text.StringBuilder
    foreach ($char in $Value.ToCharArray()) {
        switch ($char) {
            '\' { [void] $builder.Append('\5c') }
            '*' { [void] $builder.Append('\2a') }
            '(' { [void] $builder.Append('\28') }
            ')' { [void] $builder.Append('\29') }
            ([char] 0) { [void] $builder.Append('\00') }
            default { [void] $builder.Append($char) }
        }
    }
    $builder.ToString()
}
