# Compiles MultiGpt.cs into the current PowerShell session once.
if (-not ([System.Management.Automation.PSTypeName]'MultiGpt.Window').Type) {
    $source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'MultiGpt.cs'))
    Add-Type -TypeDefinition $source -ReferencedAssemblies 'System.Drawing'
}
