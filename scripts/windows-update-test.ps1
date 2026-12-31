# windows-update-test.ps1 -Out <folder>
#
# A real update: builds version A and version B with a key made here, installs A, offers it B
# from this machine, and checks that B is installed and running with A's data. Before that, an
# update signed with another key must be refused. Needs `pnpm run setup` and
# `pnpm run build:desktop` first. Debug builds with the `smoke` feature, whose --smoke-update
# presses the button; they accept a feed without https, as a release never does.
param(
  [Parameter(Mandatory)] [string] $Out,
  [int] $Port = 8437
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-harbor.ps1')
$root = Split-Path $PSScriptRoot
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$feed = Join-Path $Out 'feed'
New-Item -ItemType Directory -Force $feed | Out-Null
$A = '1.0.9001'
$B = '1.0.9002'
$address = "http://127.0.0.1:$Port"
$password = 'throwaway'

function Invoke-Node([string[]] $Arguments) {
  Push-Location $root
  try {
    & node @Arguments
    if ($LASTEXITCODE -ne 0) { throw "node $($Arguments -join ' ') ended with code $LASTEXITCODE" }
  } finally { Pop-Location }
}

function New-Key([string] $Name) {
  $path = Join-Path $Out $Name
  Invoke-Node @('scripts/tauri.mjs', 'signer', 'generate', '--ci', '-p', $password, '-w', $path) | Out-Null
  return $path
}

function Build-Harbor([string] $Version, [string] $PublicKey) {
  $config = Join-Path $Out "$Version.json"
  @{
    version = $Version
    build   = @{ beforeBuildCommand = $null }
    plugins = @{ updater = @{
        endpoints = @("$address/latest.json"); pubkey = $PublicKey
        dangerousInsecureTransportProtocol = $true
      }
    }
  } | ConvertTo-Json -Depth 6 | Set-Content $config
  Invoke-Node @('scripts/tauri.mjs', 'build', '--debug', '--config', $config, '--', '--features', 'smoke') | Out-Host
  $setup = Join-Path $root "src-tauri/target/debug/bundle/nsis/Loaf_${Version}_x64-setup.exe"
  Assert (Test-Path $setup) "the build left no $setup"
  return $setup
}

function Publish-Update([string] $Installer, [string] $Key) {
  $file = Join-Path $feed 'update.exe'
  Copy-Item -Force $Installer $file
  Invoke-Node @('scripts/tauri.mjs', 'signer', 'sign', '-f', $Key, '-p', $password, $file) | Out-Null
  $public = (Get-Content "$Key.pub" -Raw).Trim()
  Invoke-Node @(
    'scripts/windows-update-manifest.mjs', 'write', $file, "$file.sig", $public,
    "$address/update.exe", (Join-Path $feed 'latest.json')
  ) | Out-Host
}

function Get-InstalledVersion { (Get-Item $HarborExe).VersionInfo.ProductVersion }

function Start-Update([string] $Log) {
  # The second argument must not reach the updated Loaf, which would act on it again.
  $harbor = Start-Process $HarborExe -ArgumentList '--smoke-update', '--harbor-action=search' `
    -PassThru -RedirectStandardError $Log
  [void]$harbor.Handle
  if (-not $harbor.WaitForExit(180000)) {
    $harbor.Kill()
    throw "Loaf neither updated nor gave up within 180 s, see $Log"
  }
  Get-Content $Log | Write-Host
  return $harbor.ExitCode
}

Write-Host '== two versions'
$key = New-Key 'update.key'
$otherKey = New-Key 'other.key'
$public = (Get-Content "$key.pub" -Raw).Trim()
$setupA = Build-Harbor $A $public
$setupB = Build-Harbor $B $public

$server = Start-Process python -PassThru -WindowStyle Hidden -ArgumentList @(
  '-m', 'http.server', $Port, '--bind', '127.0.0.1', '--directory', "`"$feed`"")
try {
  Write-Host "== version $A and its data"
  Install-Harbor $setupA
  Assert ((Get-InstalledVersion) -eq $A) "installed $(Get-InstalledVersion), not $A"
  Use-Harbor (Join-Path $Out 'a.log')
  $data = Join-Path $env:APPDATA 'app.harbor.windows'
  $local = Join-Path $env:LOCALAPPDATA 'app.harbor.windows'
  foreach ($folder in $data, $local) {
    New-Item -ItemType Directory -Force $folder | Out-Null
    Set-Content (Join-Path $folder 'kept.txt') 'written before the update'
  }
  $files = @(Get-ChildItem $data -File | ForEach-Object Name)

  Write-Host '== an update signed with another key'
  Publish-Update $setupB $otherKey
  $serving = Wait-Until 20 {
    try { (Invoke-WebRequest "$address/latest.json" -UseBasicParsing).StatusCode -eq 200 } catch { $false }
  }
  Assert $serving "nothing answers at $address"
  $code = Start-Update (Join-Path $Out 'refused.log')
  Assert ($code -eq 3) "ended with code $code, not 3 for a refused update"
  Assert ((Get-InstalledVersion) -eq $A) 'an update signed with another key was installed'

  Write-Host "== version $B"
  Publish-Update $setupB $key
  $code = Start-Update (Join-Path $Out 'update.log')
  Assert ($code -eq 0) "the update was not installed (code $code)"
  $installed = Wait-Until 120 { (Test-Path $HarborExe) -and (Get-InstalledVersion) -eq $B }
  Assert $installed "still version $(Get-InstalledVersion) 120 s after the update"
  $running = $null
  $started = Wait-Until 60 {
    $script:running = Get-CimInstance Win32_Process -Filter "Name = 'harbor-windows.exe'" |
      Where-Object ExecutablePath -eq $HarborExe | Select-Object -First 1
    $null -ne $script:running
  }
  Assert $started "version $B was installed but did not start by itself"
  Write-Host "  running: $($running.CommandLine)"
  Assert ($running.CommandLine -notmatch '--smoke-update|--harbor-action') `
    "the updated Loaf was started with the old arguments: $($running.CommandLine)"
  Assert ((Get-ItemPropertyValue $HarborEntry DisplayVersion) -eq $B) 'the uninstall entry names another version'
  $harbor = Get-Process -Id $running.ProcessId
  $shown = Wait-Until 60 { $harbor.Refresh(); -not $harbor.HasExited -and $harbor.MainWindowHandle -ne 0 }
  Assert $shown "version $B showed no window within 60 s"
  Start-Sleep -Seconds 10
  $harbor.Refresh()
  Assert (-not $harbor.HasExited) "version $B ended by itself"

  Write-Host '== the data of before'
  foreach ($folder in $data, $local) {
    $kept = Join-Path $folder 'kept.txt'
    Assert ((Test-Path $kept) -and (Get-Content $kept) -eq 'written before the update') "$kept is gone or changed"
  }
  $missing = @($files | Where-Object { -not (Test-Path (Join-Path $data $_)) })
  Assert ($missing.Count -eq 0) "gone from ${data}: $($missing -join ', ')"
  $entries = @(Get-ChildItem ([Environment]::GetFolderPath('Programs')) -Recurse -Filter '*.lnk' |
    Where-Object Name -match 'Loaf|Harbor' | ForEach-Object FullName)
  Assert ($entries.Count -eq 1) "not one Start menu entry after the update but: $($entries -join ', ')"

  [void]$harbor.CloseMainWindow()
  Assert (Wait-Until 20 { $harbor.HasExited }) "version $B did not close"
  Uninstall-Harbor
} finally {
  if (-not $server.HasExited) { $server.Kill() }
  Get-Process harbor-windows -ErrorAction SilentlyContinue | Stop-Process -Force
}
Write-Host "updated from $A to $B with its data"
