[CmdletBinding()]
param(
  [string]$MySqlHome = 'D:\software\MySQL\Server',
  [ValidateRange(1024, 65535)][int]$Port = 3307
)

$ErrorActionPreference = 'Stop'
$serverDirectory = Split-Path -Parent $PSScriptRoot
$localDirectory = Join-Path $serverDirectory '.local'
$mysqlDirectory = Join-Path $localDirectory 'mysql'
$dataDirectory = Join-Path $mysqlDirectory 'data'
$credentialsPath = Join-Path $localDirectory 'mysql-credentials.json'
$configPath = Join-Path $mysqlDirectory 'my.ini'
$adminConfigPath = Join-Path $mysqlDirectory 'admin.cnf'
$appConfigPath = Join-Path $mysqlDirectory 'app.cnf'
$initSqlPath = Join-Path $mysqlDirectory 'initialize-account.sql'
$mysqlExe = Join-Path $MySqlHome 'bin\mysql.exe'
$mysqldExe = Join-Path $MySqlHome 'bin\mysqld.exe'

if (-not (Test-Path -LiteralPath $mysqldExe)) {
  throw "MySQL was not found at $MySqlHome. Pass -MySqlHome with an existing MySQL installation."
}

function New-LocalPassword {
  $bytes = New-Object byte[] 32
  $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
  return ([System.BitConverter]::ToString($bytes)).Replace('-', '').ToLowerInvariant()
}

function Write-Utf8File([string]$Path, [string]$Value) {
  [System.IO.File]::WriteAllText($Path, $Value, (New-Object System.Text.UTF8Encoding $false))
}

function Test-AppConnection {
  $oldErrorAction = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $result = & $mysqlExe "--defaults-file=$appConfigPath" --connect-timeout=2 --batch --raw --skip-column-names '--execute=SELECT 1' 2>$null
    return ($LASTEXITCODE -eq 0 -and $result -eq '1')
  } finally { $ErrorActionPreference = $oldErrorAction }
}

$listener = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
if ($listener -and -not (Test-Path -LiteralPath $credentialsPath)) {
  throw "Port $Port is already in use. No existing database has been changed."
}

[System.IO.Directory]::CreateDirectory($mysqlDirectory) | Out-Null
if (Test-Path -LiteralPath $credentialsPath) {
  $credentials = Get-Content -Raw -LiteralPath $credentialsPath | ConvertFrom-Json
  if ($credentials.port -ne $Port -or $credentials.host -ne '127.0.0.1') {
    throw 'The stored local database endpoint differs from the requested endpoint.'
  }
} else {
  if (Test-Path -LiteralPath (Join-Path $dataDirectory 'mysql')) {
    throw 'An existing data directory has no credentials file. It has not been modified.'
  }
  $credentials = [ordered]@{
    host = '127.0.0.1'
    port = $Port
    database = 'campus_sports'
    user = 'campus_app'
    password = New-LocalPassword
    adminUser = 'root'
    adminPassword = New-LocalPassword
    mysqlHome = $MySqlHome
  }
  Write-Utf8File $credentialsPath ($credentials | ConvertTo-Json)
}

$basePath = $MySqlHome.Replace('\', '/')
$dataPath = $dataDirectory.Replace('\', '/')
$errorLogPath = (Join-Path $mysqlDirectory 'mysql-error.log').Replace('\', '/')
$pidPath = (Join-Path $mysqlDirectory 'mysqld.pid').Replace('\', '/')
Write-Utf8File $configPath @"
[mysqld]
basedir="$basePath"
datadir="$dataPath"
port=$Port
bind-address=127.0.0.1
mysqlx=0
skip-name-resolve
character-set-server=utf8mb4
collation-server=utf8mb4_0900_ai_ci
max-allowed-packet=64M
innodb-buffer-pool-size=128M
log-error="$errorLogPath"
pid-file="$pidPath"
"@
Write-Utf8File $adminConfigPath @"
[client]
host=127.0.0.1
port=$Port
protocol=TCP
user=root
password=$($credentials.adminPassword)
"@
Write-Utf8File $appConfigPath @"
[client]
host=127.0.0.1
port=$Port
protocol=TCP
user=campus_app
password=$($credentials.password)
database=campus_sports
default-character-set=utf8mb4
"@

if ($listener) {
  if (-not (Test-AppConnection)) {
    throw "Port $Port belongs to another or unhealthy instance. No process has been stopped."
  }
  $actualDataDirectory = & $mysqlExe "--defaults-file=$adminConfigPath" --batch --raw --skip-column-names '--execute=SELECT @@datadir'
  if ($LASTEXITCODE -ne 0 -or $actualDataDirectory.TrimEnd('\', '/').Replace('\', '/') -ne $dataPath) {
    throw "The listener on port $Port is not this project's database."
  }
  Write-Output "Project MySQL is already ready at 127.0.0.1:$Port (campus_sports)."
  exit 0
}

$requiresInitialization = -not (Test-Path -LiteralPath (Join-Path $dataDirectory 'mysql'))
if ($requiresInitialization) {
  [System.IO.Directory]::CreateDirectory($dataDirectory) | Out-Null
  & $mysqldExe "--defaults-file=$configPath" --initialize-insecure
  if ($LASTEXITCODE -ne 0) {
    throw "MySQL initialization failed. See $errorLogPath. Existing databases were not touched."
  }
  # The initial server applies these credentials before accepting normal connections.
  Write-Utf8File $initSqlPath @"
ALTER USER 'root'@'localhost' IDENTIFIED BY '$($credentials.adminPassword)';
CREATE USER IF NOT EXISTS 'root'@'127.0.0.1' IDENTIFIED BY '$($credentials.adminPassword)';
GRANT ALL PRIVILEGES ON *.* TO 'root'@'127.0.0.1' WITH GRANT OPTION;
CREATE DATABASE IF NOT EXISTS campus_sports CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER IF NOT EXISTS 'campus_app'@'127.0.0.1' IDENTIFIED BY '$($credentials.password)';
GRANT ALL PRIVILEGES ON campus_sports.* TO 'campus_app'@'127.0.0.1';
"@
}

$arguments = @("--defaults-file=`"$configPath`"")
if (Test-Path -LiteralPath $initSqlPath) {
  $arguments += "--init-file=`"$initSqlPath`""
}
$process = Start-Process -FilePath $mysqldExe -ArgumentList $arguments -WindowStyle Hidden -PassThru `
  -RedirectStandardOutput (Join-Path $mysqlDirectory 'stdout.log') `
  -RedirectStandardError (Join-Path $mysqlDirectory 'stderr.log')
$ready = $false
for ($attempt = 0; $attempt -lt 40; $attempt++) {
  if (Test-AppConnection) { $ready = $true; break }
  $process.Refresh()
  if ($process.HasExited) { break }
  Start-Sleep -Milliseconds 500
}
if (-not $ready) {
  throw "Project MySQL did not become ready. See $errorLogPath. Credentials remain in the ignored .local directory."
}
if (Test-Path -LiteralPath $initSqlPath) {
  Remove-Item -LiteralPath $initSqlPath
}
Write-Output "Project MySQL is ready at 127.0.0.1:$Port (campus_sports)."
Write-Output "Credentials: $credentialsPath"
