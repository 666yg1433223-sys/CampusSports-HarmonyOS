[CmdletBinding()]
param([switch]$OpenApp)

& (Join-Path $PSScriptRoot 'server\runtime\start-local.ps1') -OpenApp:$OpenApp
