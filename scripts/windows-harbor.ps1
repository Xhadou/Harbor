# What the Windows installer tests share. Loaded with a dot, not run.
$HarborFolder = Join-Path $env:LOCALAPPDATA 'Harbor for Windows'
$HarborExe = Join-Path $HarborFolder 'harbor-windows.exe'
$HarborEntry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Harbor for Windows'

function Wait-Until([int] $Seconds, [scriptblock] $Condition) {
  $end = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $end) {
    if (& $Condition) { return $true }
    Start-Sleep -Milliseconds 500
  }
  return $false
}

function Assert([bool] $Ok, [string] $Problem) {
  if (-not $Ok) { throw $Problem }
}

function Install-Harbor([string] $Installer) {
  $setup = Start-Process $Installer -ArgumentList '/S' -Wait -PassThru
  Assert ($setup.ExitCode -eq 0) "the installer ended with code $($setup.ExitCode)"
  Assert (Test-Path $HarborExe) "the installer left no $HarborExe"
}

# Starts it, waits for its window and a little longer, and closes it as a person would.
function Use-Harbor([string] $Log) {
  $harbor = Start-Process $HarborExe -PassThru -RedirectStandardError $Log
  $shown = Wait-Until 60 {
    $harbor.Refresh()
    if ($harbor.HasExited) { throw "Harbor ended by itself with code $($harbor.ExitCode), see $Log" }
    $harbor.MainWindowHandle -ne 0
  }
  Assert $shown 'Harbor showed no window within 60 s'
  Start-Sleep -Seconds 10
  $harbor.Refresh()
  [void]$harbor.CloseMainWindow()
  if (-not (Wait-Until 20 { $harbor.HasExited })) {
    $harbor.Kill()
    throw 'Harbor was still running 20 s after its window was closed'
  }
}

function Uninstall-Harbor {
  Start-Process (Join-Path $HarborFolder 'uninstall.exe') -ArgumentList '/S' -Wait
  # The uninstaller goes on as a copy of itself in the temporary folder.
  $done = Wait-Until 90 {
    -not (Test-Path $HarborExe) -and -not (Get-Process 'Un_*', 'Au_*' -ErrorAction SilentlyContinue)
  }
  Assert $done 'the uninstaller had not finished after 90 s'
}

# The command Windows runs for a link, or nothing.
function Get-LinkCommand([string] $Scheme) {
  $key = "HKCU:\Software\Classes\$Scheme\shell\open\command"
  if (Test-Path $key) { return (Get-Item $key).GetValue('') }
}
