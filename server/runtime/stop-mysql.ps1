[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$serverDirectory = Split-Path -Parent $PSScriptRoot
$localDirectory = Join-Path $serverDirectory '.local'
$credentialsPath = Join-Path $localDirectory 'mysql-credentials.json'
if (-not (Test-Path -LiteralPath $credentialsPath)) {
  Write-Output 'Project MySQL has not been initialized.'
  exit 0
}
$credentials = Get-Content -Raw -LiteralPath $credentialsPath | ConvertFrom-Json
$listener = Get-NetTCPConnection -State Listen -LocalPort $credentials.port -ErrorAction SilentlyContinue
if (-not $listener) {
  Write-Output 'Project MySQL is already stopped.'
  exit 0
}
$adminConfigPath = Join-Path $localDirectory 'mysql\admin.cnf'
$mysqlExe = Join-Path $credentials.mysqlHome 'bin\mysql.exe'
$mysqladminExe = Join-Path $credentials.mysqlHome 'bin\mysqladmin.exe'
$expectedDataDirectory = (Join-Path $localDirectory 'mysql\data').Replace('\', '/')
$actualDataDirectory = & $mysqlExe "--defaults-file=$adminConfigPath" --batch --raw --skip-column-names '--execute=SELECT @@datadir'
if ($LASTEXITCODE -ne 0 -or $actualDataDirectory.TrimEnd('\', '/').Replace('\', '/') -ne $expectedDataDirectory) {
  throw 'The active database is not the project instance. Nothing has been stopped.'
}
& $mysqladminExe "--defaults-file=$adminConfigPath" shutdown
if ($LASTEXITCODE -ne 0) { throw 'Project MySQL did not shut down cleanly.' }
Write-Output 'Project MySQL stopped cleanly.'
