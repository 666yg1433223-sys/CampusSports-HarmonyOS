[CmdletBinding()]
param([ValidateRange(10, 180)][int]$WaitSeconds = 90)

$ErrorActionPreference = 'Stop'
$dockerInstall = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop'
$desktopExe = Join-Path $dockerInstall 'Docker Desktop.exe'
$dockerExe = Join-Path $dockerInstall 'resources\bin\docker.exe'
if (-not (Test-Path -LiteralPath $desktopExe)) { throw 'Docker Desktop installation was not found.' }

function Test-DockerReady {
  if (-not (Test-Path -LiteralPath '\\.\pipe\dockerDesktopLinuxEngine')) { return $false }
  $probe = New-Object System.Diagnostics.Process
  $probe.StartInfo.FileName = $dockerExe
  $probe.StartInfo.Arguments = '--context desktop-linux version --format {{.Server.Version}}'
  $probe.StartInfo.UseShellExecute = $false
  $probe.StartInfo.CreateNoWindow = $true
  $probe.StartInfo.RedirectStandardOutput = $true
  $probe.StartInfo.RedirectStandardError = $true
  try {
    [void]$probe.Start()
    if (-not $probe.WaitForExit(5000)) {
      $probe.Kill()
      [void]$probe.WaitForExit(2000)
      return $false
    }
    return ($probe.ExitCode -eq 0 -and $probe.StandardOutput.ReadToEnd().Trim().Length -gt 0)
  } finally { $probe.Dispose() }
}

function Get-DockerProcesses {
  @(Get-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build', 'com.docker.proxy' -ErrorAction SilentlyContinue)
}

function Wait-DockerReady {
  $deadline = [DateTime]::UtcNow.AddSeconds($WaitSeconds)
  do {
    if (Test-DockerReady) { return $true }
    Start-Sleep -Seconds 2
  } while ([DateTime]::UtcNow -lt $deadline)
  return $false
}

$startupLock = New-Object System.Threading.Mutex($false, 'Local\CampusSportsDockerCompatStartup')
$ownsLock = $false
try {
  try { $ownsLock = $startupLock.WaitOne(0) }
  catch [System.Threading.AbandonedMutexException] { $ownsLock = $true }
  if (-not $ownsLock) { throw 'The Docker startup helper is already running.' }
  if (Test-DockerReady) {
    Start-Process -FilePath $desktopExe -WindowStyle Normal
    Write-Host 'Docker is already ready. The Desktop window is open.'
    return
  }
  if ((Get-DockerProcesses).Count -gt 0) {
    Write-Host 'Docker is running or starting. Waiting without changing its runtime files...'
    if (Wait-DockerReady) {
      Start-Process -FilePath $desktopExe -WindowStyle Normal
      Write-Host 'Docker is ready.'
      return
    }
    throw 'Docker has not become ready. Quit Docker Desktop from its tray menu, then run this helper again. No runtime files were changed.'
  }

  # Only these two verified runtime directories are eligible. Business data and
  # settings are never moved. Each previous directory remains as a backup.
  $localRoot = [IO.Path]::GetFullPath($env:LOCALAPPDATA).TrimEnd('\')
  $runtimeFolders = @(
    @{ Relative = 'Docker\run'; Names = @('dockerEthernetVfkit', 'dockerInference', 'sailor-ingest.sock', 'userAnalyticsOtlpHttp.sock') },
    @{ Relative = 'docker-secrets-engine'; Names = @('engine.sock') }
  )
  foreach ($folder in $runtimeFolders) {
    $target = [IO.Path]::GetFullPath((Join-Path $localRoot $folder.Relative))
    if (-not $target.StartsWith($localRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Runtime path is outside the expected location.' }
    if (-not (Test-Path -LiteralPath $target)) { continue }
    $parentInfo = Get-Item -LiteralPath $target -Force
    if (-not $parentInfo.PSIsContainer -or ($parentInfo.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unexpected runtime directory: $target" }
    $children = @(Get-ChildItem -LiteralPath $target -Force)
    if ($children.Count -eq 0) { continue }
    $allowed = @($folder.Names) + @($folder.Names | ForEach-Object { $_ + '.stale' })
    foreach ($child in $children) {
      if ($child.PSIsContainer -or $child.Name -notin $allowed -or $child.Length -ne 0 -or -not ($child.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Unexpected content in $target; left unchanged."
      }
    }
    if ((Get-DockerProcesses).Count -gt 0 -or (Test-DockerReady)) { throw 'Docker started during the check. No further files will be moved.' }
    $backup = [IO.Path]::GetFullPath($target + '-socket-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    if ((Split-Path -Parent $backup) -ne (Split-Path -Parent $target)) { throw 'Backup path is outside the runtime parent.' }
    Move-Item -LiteralPath $target -Destination $backup
    Write-Host "Preserved old communication files: $backup"
  }
  Start-Process -FilePath $desktopExe -WindowStyle Normal
  Write-Host 'Opening Docker Desktop...'
  if (-not (Wait-DockerReady)) { throw 'Docker did not become ready within the startup wait. Check the visible Docker window; no data was reset.' }
  Write-Host 'Docker Desktop and the Linux engine are ready.'
} finally {
  if ($ownsLock) { $startupLock.ReleaseMutex() }
  $startupLock.Dispose()
}
