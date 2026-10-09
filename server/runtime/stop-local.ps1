[CmdletBinding()]
param([switch]$KeepMySql)

$ErrorActionPreference = 'Stop'
$serverDirectory = Split-Path -Parent $PSScriptRoot
$entryPath = Join-Path $serverDirectory 'src\server.cjs'
$statePath = Join-Path $serverDirectory '.local\backend-process.json'
if (Test-Path -LiteralPath $statePath) {
  $state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
  $backend = Get-CimInstance Win32_Process -Filter "ProcessId=$($state.processId)" -ErrorAction SilentlyContinue
  if ($null -ne $backend) {
    if ($backend.Name -ne 'node.exe' -or
        $backend.CommandLine.IndexOf($entryPath, [StringComparison]::OrdinalIgnoreCase) -lt 0 -or
        $backend.CreationDate.ToUniversalTime().Ticks.ToString() -ne $state.creationTicks) {
      throw 'The saved process no longer matches this project. Nothing has been stopped.'
    }
    Stop-Process -Id $backend.ProcessId
    Wait-Process -Id $backend.ProcessId -Timeout 10 -ErrorAction SilentlyContinue
    Write-Output 'Project backend stopped.'
  } else { Write-Output 'Project backend is already stopped.' }
  Remove-Item -LiteralPath $statePath
} else {
  Write-Output 'No backend process was recorded by the startup script.'
}
if (-not $KeepMySql) { & (Join-Path $PSScriptRoot 'stop-mysql.ps1') }
