function Get-LaaPropertyValue {
    <#
    .SYNOPSIS
        Reads a property or key from a hashtable or an object, or $null when it is absent.
    .DESCRIPTION
        Config files (psd1 hashtables or JSON objects) and exported results (live objects
        or JSON) do not always carry every property. Under StrictMode a missing property
        throws, so all optional reads go through here. Names are case-insensitive.
    #>
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [AllowNull()]
        [object] $InputObject,

        [Parameter(Mandatory)]
        [string] $Name
    )

    if ($null -eq $InputObject) {
        return $null
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            if ([string]::Equals([string] $key, $Name, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $InputObject[$key]
            }
        }
        return $null
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $null
    }
    $property.Value
}
