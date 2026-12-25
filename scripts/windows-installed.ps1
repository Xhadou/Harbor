# windows-installed.ps1 -Installer <setup.exe> -Out <folder>
#
# Installs Harbor the way a person would but silently, starts the installed app, looks at its
# window, closes it and uninstalls it. It also checks that a Windows without anything extra
# has every library Harbor asks for: GitHub's machine has more than that, so starting there
# proves nothing about it.
param(
  [Parameter(Mandatory)] [string] $Installer,
  [Parameter(Mandatory)] [string] $Out
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null
$folder = Join-Path $env:LOCALAPPDATA 'Harbor for Windows'
$exe = Join-Path $folder 'harbor-windows.exe'

Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Screen {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
[void][Screen]::SetProcessDPIAware()

function Wait-Until([int] $Seconds, [scriptblock] $Condition) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    if (& $Condition) { return $true }
    Start-Sleep -Milliseconds 500
  }
  return $false
}

function Save-Window([Diagnostics.Process] $Process, [string] $Name) {
  $rect = New-Object Screen+Rect
  [void][Screen]::GetWindowRect($Process.MainWindowHandle, [ref] $rect)
  $width = $rect.Right - $rect.Left
  $height = $rect.Bottom - $rect.Top
  Write-Host "window ${width}x${height} at $($rect.Left),$($rect.Top)"
  $picture = New-Object Drawing.Bitmap $width, $height
  $canvas = [Drawing.Graphics]::FromImage($picture)
  $canvas.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $picture.Size)
  $picture.Save((Join-Path $Out $Name), [Drawing.Imaging.ImageFormat]::Png)
  $canvas.Dispose()
  $picture.Dispose()
}

# The libraries a program names, also those it loads only when it needs them.
function Get-Libraries([string] $File) {
  & $dumpbin /nologo /dependents $File |
    Select-String '^\s{4}(\S+\.(dll|drv))\s*$' |
    ForEach-Object { $_.Matches[0].Groups[1].Value }
}

function Test-PartOfWindows([string] $Name) {
  if ($Name -match '^(api|ext)-ms-') { return $true }
  $file = Join-Path $env:SystemRoot "System32\$Name"
  if (-not (Test-Path $file)) { return $false }
  # Visual Studio's libraries land in System32 too, but call themselves something else.
  return (Get-Item $file).VersionInfo.ProductName -match 'Windows.*Operating System'
}

Write-Host '== install'
$setup = Start-Process $Installer -ArgumentList '/S' -Wait -PassThru
if ($setup.ExitCode -ne 0) { throw "the installer ended with code $($setup.ExitCode)" }
if (-not (Test-Path $exe)) { throw "no harbor-windows.exe in $folder" }

Write-Host '== libraries'
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$dumpbin = & $vswhere -latest -products '*' -find 'VC\Tools\MSVC\**\Hostx64\x64\dumpbin.exe' |
  Select-Object -Last 1
$missing = @()
foreach ($program in Get-ChildItem $folder -File | Where-Object Extension -in '.exe', '.dll') {
  $names = @(Get-Libraries $program.FullName)
  Write-Host "$($program.Name): $($names.Count) libraries"
  if ($program.Name -in 'harbor-windows.exe', 'libmpv-2.dll' -and $names.Count -lt 5) {
    throw "the libraries of $($program.Name) could not be read"
  }
  foreach ($name in $names) {
    if (Test-Path (Join-Path $folder $name)) { continue }
    if (Test-PartOfWindows $name) { continue }
    $missing += "$($program.Name) needs $name"
  }
}
if ($missing) { throw "not on every Windows:`n$($missing -join "`n")" }

Write-Host '== what the shipped app has in it'
$bytes = [IO.File]::ReadAllBytes($exe)
$text = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
if ($text.Contains('harbor::smoke')) { throw 'the shipped program has the smoke run in it' }
if (-not $text.Contains('harbor::mpv')) { throw 'the search in the program finds nothing at all' }
if (-not $text.Contains('releases/download/win-feed/latest.json')) { throw 'it does not look for Windows updates' }
if ($text.Contains('releases/latest/download/latest.json')) { throw "it looks at the Mac's updates" }
$text = $null
$bytes = $null

# Stremio's own server may be running. It has this name, and Harbor has to leave it alone.
$standIn = Join-Path (New-Item -ItemType Directory -Force (Join-Path $env:TEMP 'stand-in')) 'stremio-server.exe'
Copy-Item (Get-Command node.exe).Source $standIn
$server = Start-Process $standIn -ArgumentList '-e', 'setInterval(Object,1000)' -WindowStyle Hidden -PassThru
Start-Sleep -Seconds 2
if ($server.HasExited) { throw 'the stand-in for a running stremio-server did not start' }

Write-Host '== start'
$log = Join-Path $Out 'installed.log'
$harbor = Start-Process $exe -PassThru -RedirectStandardError $log
$shown = Wait-Until 60 {
  $harbor.Refresh()
  if ($harbor.HasExited) { throw "Harbor ended by itself with code $($harbor.ExitCode)" }
  $harbor.MainWindowHandle -ne 0 -and [Screen]::IsWindowVisible($harbor.MainWindowHandle)
}
if (-not $shown) { throw 'no visible window after 60 s' }
Start-Sleep -Seconds 15
$harbor.Refresh()
if ($harbor.HasExited) { throw "Harbor ended by itself with code $($harbor.ExitCode)" }
if (-not $harbor.Responding) { throw 'Harbor does not respond' }
Save-Window $harbor 'installed.png'

Write-Host '== close'
# Without this, Windows forgets when the process ended.
[void]$harbor.Handle
$asked = Get-Date
[void]$harbor.CloseMainWindow()
$closed = Wait-Until 20 { $harbor.HasExited }
if (-not $closed) { $harbor.Kill() }
Get-Content $log | Write-Host
if (-not $closed) { throw 'Harbor was still running 20 s after its window was closed' }

$took = ($harbor.ExitTime - $asked).TotalSeconds
Write-Host "gone after $([Math]::Round($took, 1)) s"
if ($took -gt 4) { throw 'Harbor took too long to quit' }

Write-Host '== open while it quits'
$name = [IO.Path]::GetFileNameWithoutExtension($exe)
function Get-Shown {
  Get-Process $name -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 -and [Screen]::IsWindowVisible($_.MainWindowHandle) }
}
$first = Start-Process $exe -PassThru
if (-not (Wait-Until 60 { Get-Shown })) { throw 'no window at the second start' }
Start-Sleep -Seconds 5
$first.Refresh()
[void]$first.CloseMainWindow()
Start-Process $exe
$opened = Wait-Until 60 { $first.HasExited -and (Get-Shown | Where-Object Id -ne $first.Id) }
$next = Get-Shown | Select-Object -First 1
if ($next) {
  Start-Sleep -Seconds 3
  $next.Refresh()
  $opened = $opened -and -not $next.HasExited
  [void]$next.CloseMainWindow()
}
$ended = Wait-Until 20 { -not (Get-Process $name -ErrorAction SilentlyContinue) }
if (-not $opened) { throw 'Harbor did not open again after quitting' }
if (-not $ended) { throw 'Harbor was still running 20 s after its last window was closed' }

$survived = -not $server.HasExited
if ($survived) { $server.Kill() }
if (-not $survived) { throw 'Harbor ended a stremio-server it did not start' }
Write-Host 'the other stremio-server was left alone'

Write-Host '== uninstall'
Start-Process (Join-Path $folder 'uninstall.exe') -ArgumentList '/S' -Wait
if (-not (Wait-Until 60 { -not (Test-Path $exe) })) { throw 'harbor-windows.exe is still there' }
Write-Host 'installed, started, closed and uninstalled'
