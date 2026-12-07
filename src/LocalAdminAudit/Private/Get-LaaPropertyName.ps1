function Get-LaaPropertyName {
    <#
    .SYNOPSIS
        Lists the keys of a hashtable or the property names of an object.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [object] $InputObject
    )

    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            [string] $key
        }
        return
    }
    foreach ($property in $InputObject.PSObject.Properties) {
        $property.Name
    }
}
