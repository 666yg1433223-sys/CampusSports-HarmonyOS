[CmdletBinding()]
param(
  [ValidateRange(1024, 65535)][int]$Port = 8787,
  [string]$Device = '127.0.0.1:5555',
  [string]$NodePath = '',
  [string]$HdcPath = 'D:\software\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe',
  [switch]$OpenApp
)

$ErrorActionPreference = 'Stop'
$serverDirectory = Split-Path -Parent $PSScriptRoot
$entryPath = Join-Path $serverDirectory 'src\server.cjs'
$localDirectory = Join-Path $serverDirectory '.local'
$statePath = Join-Path $localDirectory 'backend-process.json'
$healthUrl = "http://127.0.0.1:$Port/api/health"

function Test-BackendHealth {
  try {
    $response = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 2
    return ($response.data.status -eq 'ok' -and $response.data.database -eq 'mysql')
  } catch { return $false }
}

function Get-RecordedBackend {
  if (-not (Test-Path -LiteralPath $statePath)) { return $null }
  $state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
  $recordedProcess = Get-CimInstance Win32_Process -Filter "ProcessId=$($state.processId)" -ErrorAction SilentlyContinue
  if ($null -eq $recordedProcess) { return $null }
  if ($recordedProcess.Name -ne 'node.exe' -or
      $recordedProcess.CommandLine.IndexOf($entryPath, [StringComparison]::OrdinalIgnoreCase) -lt 0 -or
      $recordedProcess.CreationDate.ToUniversalTime().Ticks.ToString() -ne $state.creationTicks) {
    throw 'The saved process no longer matches this project. No existing process has been changed.'
  }
  return $recordedProcess
}

if (-not (Test-Path -LiteralPath $entryPath)) { throw "Backend entry was not found: $entryPath" }
if (-not (Test-Path -LiteralPath (Join-Path $serverDirectory 'node_modules\mysql2\package.json'))) {
  throw 'Backend dependencies are missing. Run npm ci in the server directory once.'
}
if ($NodePath -eq '') {
  $nodeCommand = Get-Command node.exe -ErrorAction SilentlyContinue
  if ($null -ne $nodeCommand) { $NodePath = $nodeCommand.Source }
  else { $NodePath = Join-Path $env:USERPROFILE '.cache\codex-runtimes\codex-primary-runtime\dependencies\node\bin\node.exe' }
}
if (-not (Test-Path -LiteralPath $NodePath)) { throw 'Node.js was not found. Pass -NodePath with the node.exe location.' }

& (Join-Path $PSScriptRoot 'start-mysql.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Project MySQL failed to start.' }
$backend = Get-RecordedBackend
$listener = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
if ($listener -and ($null -eq $backend -or $listener.OwningProcess -notcontains $backend.ProcessId)) {
  throw "Port $Port is occupied by an untracked process. It has not been changed."
}
if ($null -eq $backend) {
  $previousPort = $env:CAMPUS_API_PORT
  try {
    $env:CAMPUS_API_PORT = $Port.ToString()
    $process = Start-Process -FilePath $NodePath -ArgumentList @("`"$entryPath`"") -WorkingDirectory $serverDirectory `
      -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $localDirectory 'backend-stdout.log') `
      -RedirectStandardError (Join-Path $localDirectory 'backend-stderr.log')
  } finally { $env:CAMPUS_API_PORT = $previousPort }
  $backend = Get-CimInstance Win32_Process -Filter "ProcessId=$($process.Id)"
  if ($null -eq $backend) { throw 'Backend exited during startup. See server/.local/backend-stderr.log.' }
  $state = [ordered]@{ processId = $process.Id; creationTicks = $backend.CreationDate.ToUniversalTime().Ticks.ToString(); entryPath = $entryPath; port = $Port }
  [IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
}

$ready = $false
for ($attempt = 0; $attempt -lt 30; $attempt++) {
  if (Test-BackendHealth) { $ready = $true; break }
  if (-not (Get-Process -Id $backend.ProcessId -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 500
}
if (-not $ready) { throw 'Backend health check failed. See server/.local/backend-stderr.log.' }
Write-Output "Local backend is ready: http://127.0.0.1:$Port"

if (-not (Test-Path -LiteralPath $HdcPath)) {
  Write-Warning 'Device connector was not found. The backend is ready; pass -HdcPath to connect an existing emulator.'
  exit 0
}
$targets = & $HdcPath list targets
if (@($targets | ForEach-Object { $_.Trim() }) -notcontains $Device) {
  Write-Output "Device $Device is not connected. Open your emulator, then run this script again."
  exit 0
}
$mappingPattern = [regex]::Escape($Device) + '\s+tcp:' + $Port + '\s+tcp:' + $Port + '\s+\[Reverse\]'
$mappings = & $HdcPath -t $Device fport ls
if (-not ($mappings -match $mappingPattern)) {
  $null = & $HdcPath -t $Device rport "tcp:$Port" "tcp:$Port"
  $mappings = & $HdcPath -t $Device fport ls
  if (-not ($mappings -match $mappingPattern)) { throw 'The backend is ready but the emulator connection could not be established.' }
}
Write-Output "Emulator $Device is connected to the local backend."
if ($OpenApp) {
  & $HdcPath -t $Device shell aa start -a EntryAbility -b com.campus.sports
  if ($LASTEXITCODE -ne 0) { throw 'The service is ready, but the installed app could not be opened.' }
}
