# Set the display scaling to 100% for the robot run, or restore the user's scaling.
# Why: at 125%/150% scaling the Oracle Forms windows (Invoice Workbench etc.) are wider than the screen and
# UiPath cannot type into off-screen fields. At 100% the forms fit. Takes effect at once, no sign-out.
# Same mechanism as Windows Settings > Display > Scale (DisplayConfig DPI scale, per monitor).
# Usage: powershell -ExecutionPolicy Bypass -File Set_Display_Scale.ps1 -Mode Robot|Restore|Show
param([ValidateSet('Robot', 'Restore', 'Show')][string]$Mode = 'Show')

Add-Type @"
using System; using System.Runtime.InteropServices; using System.Collections.Generic;
public static class DispScale {
  [StructLayout(LayoutKind.Sequential)] public struct LUID { public uint Low; public int High; }
  [StructLayout(LayoutKind.Sequential)] public struct HDR { public int type; public int size; public LUID adapterId; public uint id; }
  [StructLayout(LayoutKind.Sequential)] public struct GETSCALE { public HDR h; public int minRel; public int curRel; public int maxRel; }
  [StructLayout(LayoutKind.Sequential)] public struct SETSCALE { public HDR h; public int scaleRel; }
  [StructLayout(LayoutKind.Sequential)] public struct RATIONAL { public uint n; public uint d; }
  [StructLayout(LayoutKind.Sequential)] public struct PATH_SOURCE { public LUID adapterId; public uint id; public uint modeInfoIdx; public uint statusFlags; }
  [StructLayout(LayoutKind.Sequential)] public struct PATH_TARGET { public LUID adapterId; public uint id; public uint modeInfoIdx; public int outputTechnology; public int rotation; public int scaling; public RATIONAL refreshRate; public int scanLineOrdering; public bool targetAvailable; public uint statusFlags; }
  [StructLayout(LayoutKind.Sequential)] public struct PATH_INFO { public PATH_SOURCE sourceInfo; public PATH_TARGET targetInfo; public uint flags; }
  [StructLayout(LayoutKind.Sequential)] public struct MODE_INFO { public int infoType; public uint id; public LUID adapterId; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 48)] public byte[] data; }
  [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint np, out uint nm);
  [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint np, [Out] PATH_INFO[] p, ref uint nm, [Out] MODE_INFO[] m, IntPtr topo);
  [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref GETSCALE r);
  [DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(ref SETSCALE r);
  static readonly int[] Steps = { 100, 125, 150, 175, 200, 225, 250, 300, 350, 400, 450, 500 };
  public static List<PATH_SOURCE> Sources() {
    uint np, nm; GetDisplayConfigBufferSizes(2, out np, out nm);
    var p = new PATH_INFO[np]; var m = new MODE_INFO[nm];
    QueryDisplayConfig(2, ref np, p, ref nm, m, IntPtr.Zero);
    var o = new List<PATH_SOURCE>(); for (int i = 0; i < np; i++) o.Add(p[i].sourceInfo); return o;
  }
  // {recommendedIndex, currentIndex} of a display; index 0 = 100%
  public static int[] Get(PATH_SOURCE s) {
    var g = new GETSCALE(); g.h.type = -3; g.h.size = Marshal.SizeOf(typeof(GETSCALE)); g.h.adapterId = s.adapterId; g.h.id = s.id;
    if (DisplayConfigGetDeviceInfo(ref g) != 0) return null;
    int rec = Math.Abs(g.minRel); return new int[] { rec, rec + g.curRel };
  }
  public static bool Set(PATH_SOURCE s, int index) {
    var cur = Get(s); if (cur == null) return false;
    var r = new SETSCALE(); r.h.type = -4; r.h.size = Marshal.SizeOf(typeof(SETSCALE)); r.h.adapterId = s.adapterId; r.h.id = s.id;
    r.scaleRel = index - cur[0];
    return DisplayConfigSetDeviceInfo(ref r) == 0;
  }
  public static int Pct(int index) { return index >= 0 && index < Steps.Length ? Steps[index] : -1; }
}
"@
$state = Join-Path $env:LOCALAPPDATA 'AccountsPayableRobot_display_scale.txt'
$srcs = [DispScale]::Sources()
function Show-All { ($srcs | ForEach-Object { $g = [DispScale]::Get($_); if ($g) { "display $($_.id): $([DispScale]::Pct($g[1]))% (recommended $([DispScale]::Pct($g[0]))%)" } }) -join '; ' }

switch ($Mode) {
  'Show' { "$(Show-All) | saved: $(if (Test-Path $state) { (Get-Content $state) -join ' ' } else { 'none' })" }
  'Robot' {
    # remember the user's scale per display once (a crashed run leaves the file -> keep the first value)
    if (-not (Test-Path $state)) {
      ($srcs | ForEach-Object { $g = [DispScale]::Get($_); if ($g) { "$($_.adapterId.Low),$($_.adapterId.High),$($_.id),$($g[1])" } }) | Set-Content -Path $state -Encoding ASCII
    }
    foreach ($s in $srcs) { $g = [DispScale]::Get($s); if ($g -and $g[1] -ne 0) { [void][DispScale]::Set($s, 0) } }
    Start-Sleep -Seconds 2
    "robot scale: $(Show-All)"
  }
  'Restore' {
    if (-not (Test-Path $state)) { "nothing to restore: $(Show-All)"; break }
    foreach ($line in Get-Content $state) {
      $a = $line.Split(','); if ($a.Count -lt 4) { continue }
      $s = $srcs | Where-Object { $_.adapterId.Low -eq [uint32]$a[0] -and $_.adapterId.High -eq [int]$a[1] -and $_.id -eq [uint32]$a[2] } | Select-Object -First 1
      if ($s) { [void][DispScale]::Set($s, [int]$a[3]) }
    }
    Start-Sleep -Seconds 2
    Remove-Item $state -Force
    "restored: $(Show-All)"
  }
}
