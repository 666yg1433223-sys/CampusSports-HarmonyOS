[CmdletBinding()]
param()

& (Join-Path $PSScriptRoot 'server\runtime\stop-local.ps1')
