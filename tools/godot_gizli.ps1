# Runs Godot WITH real rendering on a separate, invisible Windows desktop:
# no window on the user's screen, no focus stealing, no sound. For screenshot / visual tests.
# Logic-only tests do not need this: use Godot.exe --headless.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools/godot_gizli.ps1 -GodotArgs '--path . --script "C:/x/test.gd" -- arg'
param(
  [Parameter(Mandatory=$true)][string]$GodotArgs,
  [int]$TimeoutSec = 180,
  [string]$Log = (Join-Path $env:TEMP ("godot_gizli_{0}.log" -f $PID)),
  [string]$Godot = "$env:USERPROFILE\Downloads\Godot\Godot.exe"
)
Add-Type -TypeDefinition @"
using System; using System.Text; using System.Runtime.InteropServices;
public static class HiddenDesk {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct SI { public int cb; public string r1; public string desktop; public string title;
    public int x,y,xs,ys,xc,yc,fill,flags; public short show; public short cb2; public IntPtr r2,hin,hout,herr; }
  [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr hp, ht; public int pid, tid; }
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr CreateDesktopW(string n, IntPtr a, IntPtr b, int f, uint acc, IntPtr sa);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcessW(string app, StringBuilder cmd, IntPtr a, IntPtr b, bool inh, uint fl, IntPtr env, string cwd, ref SI si, out PI pi);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out int c);
  public static int Pid;
  static IntPtr hproc;
  public static void Start(string cmd, string cwd) {
    if (CreateDesktopW("GodotGizli", IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero) == IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
    SI si = new SI(); si.cb = Marshal.SizeOf(typeof(SI)); si.desktop = "WinSta0\\GodotGizli"; PI pi;
    if (!CreateProcessW(null, new StringBuilder(cmd), IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero, cwd, ref si, out pi)) throw new System.ComponentModel.Win32Exception();
    Pid = pi.pid; hproc = pi.hp; }
  public static bool Wait(int ms) { return WaitForSingleObject(hproc, (uint)ms) == 0; }
  public static int Code() { int c; GetExitCodeProcess(hproc, out c); return c; }
}
"@
if (-not (Test-Path $Godot)) { throw "Godot not found: $Godot" }
$cmd = 'cmd.exe /s /c ""{0}" --audio-driver Dummy {1} > "{2}" 2>&1"' -f $Godot, $GodotArgs, $Log
[HiddenDesk]::Start($cmd, (Get-Location).ProviderPath)
$done = [HiddenDesk]::Wait($TimeoutSec * 1000)
if (-not $done) { & taskkill.exe /T /F /PID ([HiddenDesk]::Pid) | Out-Null; [void][HiddenDesk]::Wait(5000) }
Get-Content -LiteralPath $Log -Encoding UTF8
if (-not $done) { "TIMEOUT ($TimeoutSec s) - process stopped"; exit 124 }
exit ([HiddenDesk]::Code())
