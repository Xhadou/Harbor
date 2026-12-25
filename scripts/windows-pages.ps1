# windows-pages.ps1 -Exe <harbor.exe> -Out <folder>
#
# Photographs Harbor's real pages on Windows. The program must be a demo build
# (VITE_HARBOR_DEMO=1 while the page is built, see src/lib/demo): it goes through its pages by
# itself and says in the window's title when one stands still. It fails if a page never does, if
# one was missed, or if a picture shows nothing.
param(
  [Parameter(Mandatory)] [string] $Exe,
  [Parameter(Mandatory)] [string] $Out,
  [int] $StartSeconds = 120,
  # Longer than a page is given to settle (LIMIT_MS in src/lib/demo/settle.ts), some take two.
  [int] $PageSeconds = 200
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class Pages {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(
    IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern int GetWindowText(IntPtr window, StringBuilder text, int size);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern int GetClassName(IntPtr window, StringBuilder text, int size);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
  delegate bool Visit(IntPtr window, IntPtr extra);
  [DllImport("user32.dll")] static extern bool EnumWindows(Visit visit, IntPtr extra);
  public static string Class(IntPtr window) {
    var text = new StringBuilder(256);
    GetClassName(window, text, text.Capacity);
    return text.ToString();
  }
  public static uint Owner(IntPtr window) {
    uint process;
    GetWindowThreadProcessId(window, out process);
    return process;
  }
  public static IntPtr[] Visible() {
    var found = new List<IntPtr>();
    EnumWindows((window, extra) => {
      if (IsWindowVisible(window)) found.Add(window);
      return true;
    }, IntPtr.Zero);
    return found.ToArray();
  }
  public static string Title(IntPtr window) {
    var text = new StringBuilder(256);
    GetWindowText(window, text, text.Capacity);
    return text.ToString();
  }
}
'@
[void][Pages]::SetProcessDPIAware()

# Harbor's own window: the largest one it shows. A debug build can have a console as well, which
# Windows counts as the program's.
function Find-Window([int] $Process) {
  $best = [IntPtr]::Zero
  $most = 100 * 100
  foreach ($window in [Pages]::Visible()) {
    if ([Pages]::Owner($window) -ne $Process -or [Pages]::Class($window) -like '*Console*') { continue }
    $rect = New-Object Pages+Rect
    [void][Pages]::GetWindowRect($window, [ref] $rect)
    $area = ($rect.Right - $rect.Left) * ($rect.Bottom - $rect.Top)
    if ($area -gt $most) { $best = $window; $most = $area }
  }
  return $best
}

# What there is to see when nothing happens: every window, and the whole screen.
function Save-Scene {
  foreach ($window in [Pages]::Visible()) {
    $rect = New-Object Pages+Rect
    [void][Pages]::GetWindowRect($window, [ref] $rect)
    $place = "$($rect.Left),$($rect.Top) to $($rect.Right),$($rect.Bottom)"
    Write-Host "window of $([Pages]::Owner($window)), $([Pages]::Class($window)), $place, '$([Pages]::Title($window))'"
  }
  $bounds = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $screen = New-Object Drawing.Bitmap $bounds.Width, $bounds.Height
  $canvas = [Drawing.Graphics]::FromImage($screen)
  try {
    $canvas.CopyFromScreen($bounds.Location, [Drawing.Point]::Empty, $bounds.Size)
    $screen.Save((Join-Path $Out 'stuck.png'), [Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $canvas.Dispose()
    $screen.Dispose()
  }
}

# The window as it stands on the screen, so also what Windows itself puts together.
function Get-Picture([IntPtr] $Window) {
  $rect = New-Object Pages+Rect
  [void][Pages]::GetWindowRect($Window, [ref] $rect)
  $size = New-Object Drawing.Size ($rect.Right - $rect.Left), ($rect.Bottom - $rect.Top)
  if ($size.Width -lt 100 -or $size.Height -lt 100) { throw "the window is $size" }
  $picture = New-Object Drawing.Bitmap $size.Width, $size.Height
  $canvas = [Drawing.Graphics]::FromImage($picture)
  # CopyFromScreen leaves out whatever is exactly this colour, so it has to be there already.
  $canvas.Clear([Drawing.Color]::FromArgb(13, 11, 12))
  try { $canvas.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $size) } finally { $canvas.Dispose() }
  return $picture
}

# How far apart the darkest and the lightest of some points are, 0 to 255. The outer tenth is
# left out: a window whose page is missing still has a frame.
function Get-Spread([Drawing.Bitmap] $Picture) {
  $low = 255
  $high = 0
  foreach ($row in 0..39) {
    foreach ($column in 0..63) {
      $x = [int]($Picture.Width * (0.1 + 0.8 * $column / 63))
      $y = [int]($Picture.Height * (0.1 + 0.8 * $row / 39))
      $point = $Picture.GetPixel($x, $y)
      $light = ($point.R + $point.G + $point.B) / 3
      if ($light -lt $low) { $low = $light }
      if ($light -gt $high) { $high = $light }
    }
  }
  return $high - $low
}

$problems = @()
$taken = @()
$harbor = Start-Process $Exe -PassThru -NoNewWindow -RedirectStandardError (Join-Path $Out 'harbor.log')
try {
  $window = [IntPtr]::Zero
  $last = ''
  $patience = $StartSeconds
  $since = Get-Date
  while ($true) {
    Start-Sleep -Milliseconds 100
    $harbor.Refresh()
    if ($harbor.HasExited) { throw "Harbor ended by itself with code $($harbor.ExitCode)" }
    if (((Get-Date) - $since).TotalSeconds -gt $patience) {
      Write-Host "Harbor is $($harbor.Id), its window '$([Pages]::Title($window))'"
      try { Save-Scene } catch { Write-Host "no picture of the screen: $_" }
      throw "nothing new for $patience s after '$last'"
    }
    if ($window -eq [IntPtr]::Zero) {
      $window = Find-Window $harbor.Id
      if ($window -eq [IntPtr]::Zero) { continue }
      # In front of everything, or the picture shows what covers it.
      [void][Pages]::SetWindowPos($window, [IntPtr](-1), 0, 0, 0, 0, 0x0003)
      [void][Pages]::SetForegroundWindow($window)
    }

    $title = [Pages]::Title($window)
    if ($title -eq $last -or $title -notlike 'harbor-demo:*') { continue }
    $last = $title
    $since = Get-Date
    $patience = $PageSeconds
    $null, $name, $state = $title -split ':'

    if ($name -eq 'done') {
      if ($taken.Count -ne [int] $state) {
        $problems += "$($taken.Count) pictures of $state pages: $($taken -join ', ')"
      }
      break
    }
    if ($state -eq 'left') {
      if ($name -notin $taken) { $problems += "${name}: went by without a picture" }
      continue
    }

    $picture = Get-Picture $window
    try {
      if ([Pages]::Title($window) -ne $title) { $problems += "${name}: left while it was taken" }
      $picture.Save((Join-Path $Out "$name.png"), [Drawing.Imaging.ImageFormat]::Png)
      $taken += $name
      $spread = [int](Get-Spread $picture)
      Write-Host "$name $state, $($picture.Width)x$($picture.Height), spread $spread"
      if ($spread -lt 12) { $problems += "${name}: the picture is one flat colour" }
    } finally {
      $picture.Dispose()
    }
    if ($state -ne 'ready') { $problems += "${name}: never settled" }
  }
} finally {
  if (-not $harbor.HasExited) {
    [void]$harbor.CloseMainWindow()
    if (-not $harbor.WaitForExit(10000)) { $harbor.Kill() }
  }
}
if ($problems) { throw "the pages are not right:`n$($problems -join "`n")" }
Write-Host "$($taken.Count) pages photographed"
