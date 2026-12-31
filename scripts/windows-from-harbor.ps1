# windows-from-harbor.ps1 -Old <the last setup.exe called Harbor> -New <setup.exe>
#
# Up to 1.3.2 the app was "Harbor for Windows". Updates it the way the app itself does and checks
# that one app is left, in its old folder, and that everything a person sees says Loaf.
param(
  [Parameter(Mandatory)] [string] $Old,
  [Parameter(Mandatory)] [string] $New
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-harbor.ps1')

$startMenu = [Environment]::GetFolderPath('Programs')
$desktop = [Environment]::GetFolderPath('Desktop')
$HarborFolder = Join-Path $env:LOCALAPPDATA 'Harbor for Windows'
$HarborExe = Join-Path $HarborFolder 'harbor-windows.exe'
$before = @(
  Join-Path $startMenu 'Harbor for Windows\Harbor.lnk'
  Join-Path $desktop 'Harbor for Windows.lnk'
)
$after = @(
  Join-Path $startMenu 'Loaf.lnk'
  Join-Path $desktop 'Loaf.lnk'
)

Write-Host '== the last version called Harbor'
Clear-HarborFolder
Install-Harbor $Old
foreach ($path in $before) { Assert (Test-Path $path) "the old installer left no $path" }

Write-Host '== the update'
$setup = Start-Process $New -ArgumentList '/P', '/UPDATE' -Wait -PassThru
Assert ($setup.ExitCode -eq 0) "the update ended with code $($setup.ExitCode)"
$entry = Get-ItemProperty $HarborEntry
Assert ($entry.DisplayName -eq 'Loaf') "the uninstall entry says $($entry.DisplayName)"
Assert ($entry.InstallLocation.Trim('"') -eq $HarborFolder) "it went to $($entry.InstallLocation)"
Assert (-not (Test-Path (Join-Path $env:LOCALAPPDATA 'Loaf'))) 'there is a second folder'
Assert (-not (Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Loaf')) `
  'there is a second uninstall entry'
Assert ((Get-Item $HarborExe).VersionInfo.FileDescription -eq 'Loaf') 'the program is not called Loaf'
foreach ($path in $before) { Assert (-not (Test-Path $path)) "$path is still there" }
foreach ($path in $after) { Assert (Test-Path $path) "there is no $path" }
Assert (-not (Test-Path (Split-Path $before[0]))) 'the old folder in the Start menu is still there'

Write-Host '== uninstall'
Uninstall-Harbor
foreach ($path in @($after; $HarborFolder; $HarborEntry)) {
  Assert (-not (Test-Path $path)) "uninstalling left $path"
}
Clear-HarborFolder
Write-Host 'one app before, one app after'
