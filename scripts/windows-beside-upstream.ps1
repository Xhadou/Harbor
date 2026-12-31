# windows-beside-upstream.ps1 -Installer <setup.exe> -Out <folder>
#
# Puts a stand-in for the other Harbor in place, as its own installer leaves it, then installs,
# starts and uninstalls ours, and compares every file and registry value of the other one.
# For a machine without a real Harbor: it stops if it finds one.
param(
  [Parameter(Mandatory)] [string] $Installer,
  [Parameter(Mandatory)] [string] $Out
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-harbor.ps1')
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

$startMenu = [Environment]::GetFolderPath('Programs')
$desktop = [Environment]::GetFolderPath('Desktop')
$theirFolder = Join-Path $env:LOCALAPPDATA 'Harbor'
$theirExe = Join-Path $theirFolder 'harbor.exe'
$theirFiles = @(
  $theirFolder
  Join-Path $env:APPDATA 'app.harbor'
  Join-Path $env:LOCALAPPDATA 'app.harbor'
  Join-Path $startMenu 'Harbor.lnk'
  Join-Path $desktop 'Harbor.lnk'
  Join-Path $env:TEMP 'harbor-trailers'
  Join-Path $env:TEMP 'harbor-hls-1'
  Join-Path $env:TEMP 'Harbor-1.0.0-updater-a'
  Join-Path $env:TEMP 'Harbor-1.0.1-updater-b'
)
$theirKeys = @(
  'HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Harbor'
  'HKCU\Software\harbor'
  'HKCU\Software\Classes\harbor'
  'HKCU\Software\Classes\stremio'
  'HKCU\Software\Classes\HarborVideo'
  'HKCU\Software\Classes\.mkv'
)
$choices = 'HKCU:\Software\Harbor for Windows\Links'

function Add-Text([string] $Path, [string] $Text) {
  New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
  Set-Content -Path $Path -Value $Text
}

function Set-Values([string] $Key, [hashtable] $Values) {
  New-Item -Force "Registry::$Key" | Out-Null
  foreach ($name in $Values.Keys) {
    # An empty name is the key's default value.
    $target = if ($name) { $name } else { '(default)' }
    Set-ItemProperty "Registry::$Key" -Name $target -Value $Values[$name]
  }
}

function Add-Shortcut([string] $Path, [string] $Target) {
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut($Path)
  $link.TargetPath = $Target
  $link.Save()
}

function Add-Link([string] $Scheme, [string] $Label, [string] $Exe) {
  $key = "HKEY_CURRENT_USER\Software\Classes\$Scheme"
  Set-Values $key @{ '' = $Label; 'URL Protocol' = '' }
  Set-Values "$key\DefaultIcon" @{ '' = "$Exe,0" }
  Set-Values "$key\shell\open\command" @{ '' = "`"$Exe`" `"%1`"" }
}

function Get-Theirs {
  foreach ($path in $theirFiles) {
    if (-not (Test-Path $path)) { continue }
    $found = @(Get-Item $path)
    # Asked about a file, -Recurse would look for its name in every folder beside it.
    if ($found[0].PSIsContainer) { $found += Get-ChildItem $path -Recurse -Force }
    foreach ($file in $found) {
      if ($file.PSIsContainer) { "folder $($file.FullName)" }
      else { "file $($file.FullName) $((Get-FileHash $file.FullName).Hash) $($file.LastWriteTimeUtc.Ticks)" }
    }
  }
  foreach ($key in $theirKeys) {
    $at = $key
    foreach ($line in (reg.exe query $key /s 2>$null)) {
      if ($line -match '^HKEY_') { $at = $line; "key $line" }
      elseif ($line.Trim()) { "value $at :: $($line.Trim())" }
    }
  }
}

# Nothing of theirs may be missing or changed. While ours is installed it may stand beside them
# under "Open with"; afterwards nothing of it may be left there either.
function Compare-Theirs([string] $When, [switch] $OursInstalled) {
  $now = @(Get-Theirs)
  $now | Set-Content (Join-Path $Out "$($When -replace '\W+', '-').txt")
  $differences = @(Compare-Object $before $now | Where-Object {
      -not ($OursInstalled -and $_.SideIndicator -eq '=>' -and $_.InputObject -match 'OpenWithProgids')
    } | ForEach-Object { "$($_.SideIndicator -replace '<=', 'gone:' -replace '=>', 'new:') $($_.InputObject)" })
  Assert ($differences.Count -eq 0) "the other Harbor was touched $When`n$($differences -join "`n")"
  $standIn.Refresh()
  Assert (-not $standIn.HasExited) "the other Harbor was running and was stopped $When"
  Write-Host "  the other Harbor is untouched $When"
}

function Assert-OursGone {
  foreach ($path in @(
      $HarborFolder
      $HarborEntry
      Join-Path $startMenu 'Loaf.lnk'
      Join-Path $desktop 'Loaf.lnk'
      Join-Path $env:TEMP 'Harbor for Windows'
      'HKCU:\Software\Classes\harbor-mac'
      'HKCU:\Software\Classes\loaf'
      'HKCU:\Software\Classes\HarborForWindows.Video'
    )) {
    Assert (-not (Test-Path $path)) "uninstalling left $path"
  }
}

foreach ($path in $theirFolder, 'HKCU:\Software\Classes\harbor') {
  Assert (-not (Test-Path $path)) "$path is there already: this test is not for a PC with a real Harbor"
}

Write-Host '== a stand-in for the other Harbor'
New-Item -ItemType Directory -Force $theirFolder | Out-Null
# Any program will do that keeps running under that name.
Copy-Item (Get-Command node.exe).Source $theirExe
Add-Text (Join-Path $theirFolder 'uninstall.exe') 'their uninstaller'
Add-Text (Join-Path $theirFolder 'harbor-install.json') '{"version":"1.0.1"}'
Add-Text (Join-Path $env:APPDATA 'app.harbor\settings.json') '{"theirs":true}'
Add-Text (Join-Path $env:LOCALAPPDATA 'app.harbor\EBWebView\Default\Preferences') '{}'
Add-Text (Join-Path $env:TEMP 'harbor-trailers\one.mp4') 'trailer'
foreach ($name in 'harbor-hls-1', 'Harbor-1.0.0-updater-a', 'Harbor-1.0.1-updater-b') {
  Add-Text (Join-Path $env:TEMP "$name\file") $name
  # Old enough for a Harbor to sweep up.
  (Get-Item (Join-Path $env:TEMP $name)).LastWriteTime = (Get-Date).AddDays(-5)
}
Add-Shortcut (Join-Path $startMenu 'Harbor.lnk') $theirExe
Add-Shortcut (Join-Path $desktop 'Harbor.lnk') $theirExe
Set-Values 'HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Uninstall\Harbor' @{
  DisplayName = 'Harbor'; DisplayVersion = '1.0.1'; Publisher = 'Harbor'
  InstallLocation = $theirFolder; UninstallString = "`"$theirFolder\uninstall.exe`" --uninstall"
}
Set-Values 'HKEY_CURRENT_USER\Software\harbor\Harbor' @{ '' = $theirFolder }
Set-Values 'HKEY_CURRENT_USER\Software\Classes\HarborVideo\shell\open\command' @{ '' = "$theirExe %1" }
Set-Values 'HKEY_CURRENT_USER\Software\Classes\.mkv' @{ '' = 'HarborVideo' }
Add-Link 'harbor' 'URL:app.harbor protocol' $theirExe
# Stremio's program has to exist, or its links would count as free.
Add-Link 'stremio' 'URL:Stremio' (Join-Path $env:SystemRoot 'System32\notepad.exe')
$standIn = Start-Process $theirExe -ArgumentList '-e', 'setInterval(Boolean,1000)' -PassThru -WindowStyle Hidden
$before = @(Get-Theirs)
$before | Set-Content (Join-Path $Out 'before.txt')
Assert ($before.Count -gt 30) "only $($before.Count) things of the other Harbor were found to compare"

try {
  Write-Host '== install, start, uninstall'
  Install-Harbor $Installer
  Compare-Theirs 'after installing' -OursInstalled
  Assert ((Get-ItemPropertyValue $HarborEntry DisplayName) -eq 'Loaf') 'no uninstall entry of our own'
  Assert (Test-Path (Join-Path $startMenu 'Loaf.lnk')) 'no "Loaf" in the Start menu'
  Assert ((Get-LinkCommand 'loaf') -eq "`"$HarborExe`" `"%1`"") "loaf:// opens $(Get-LinkCommand 'loaf')"
  Assert ((Get-LinkCommand 'harbor-mac') -eq "`"$HarborExe`" `"%1`"") "harbor-mac:// opens $(Get-LinkCommand 'harbor-mac')"
  $offered = (Get-Item 'HKCU:\Software\Classes\.mkv\OpenWithProgids').GetValueNames()
  Assert ($offered -contains 'HarborForWindows.Video') 'not offered under "Open with" for .mkv'
  Use-Harbor (Join-Path $Out 'first.log')
  Compare-Theirs 'after starting and closing' -OursInstalled
  Uninstall-Harbor
  Compare-Theirs 'after uninstalling'
  Assert-OursGone
  Assert (Test-Path (Join-Path $env:APPDATA 'app.harbor.windows')) 'uninstalling took our own data along'

  Write-Host '== harbor:// taken over by choice, and back again on uninstalling'
  Install-Harbor $Installer
  New-Item -Force $choices | Out-Null
  Set-ItemProperty $choices -Name harbor -Value on
  Use-Harbor (Join-Path $Out 'taken.log')
  Assert ((Get-LinkCommand 'harbor') -eq "`"$HarborExe`" `"%1`"") "harbor:// was to be ours and opens $(Get-LinkCommand 'harbor')"
  Uninstall-Harbor
  Compare-Theirs 'after taking its links and uninstalling'
  Assert-OursGone

  Write-Host '== the other Harbor removed later'
  Remove-Item -Recurse $choices
  $standIn.Kill()
  $standIn.WaitForExit()
  # Its own uninstaller leaves the entry for harbor:// behind.
  Remove-Item -Recurse -Force $theirFolder
  Install-Harbor $Installer
  Use-Harbor (Join-Path $Out 'alone.log')
  Assert ((Get-LinkCommand 'harbor') -eq "`"$HarborExe`" `"%1`"") "harbor:// was free and opens $(Get-LinkCommand 'harbor')"
  Uninstall-Harbor
  Assert-OursGone
  Assert ((Get-LinkCommand 'harbor') -ne "`"$HarborExe`" `"%1`"") 'uninstalling left harbor:// pointing at us'
} finally {
  $standIn.Refresh()
  if (-not $standIn.HasExited) { $standIn.Kill() }
}
Write-Host 'the two live side by side'
