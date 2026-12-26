# Launch this from a dedicated PowerShell process for desktop testing.
$ErrorActionPreference='Stop'
$exe=Join-Path $PSScriptRoot 'build/windows/Doxie/doxie.exe'
$info=[Diagnostics.ProcessStartInfo]::new($exe,"--cursor-guard $PID --handshake")
$info.UseShellExecute=$false
$info.CreateNoWindow=$true
$info.RedirectStandardInput=$true
$info.RedirectStandardOutput=$true
$guard=[Diagnostics.Process]::Start($info)
try {
    $line=$guard.StandardOutput.ReadLineAsync()
    if (!$line.Wait(8000) -or $line.Result -ne "ready") { throw 'Guard handshake failed' }
} finally {
    $guard.StandardInput.Write("disarm")
    $guard.StandardInput.Flush()
}
if (!$guard.WaitForExit(3000) -or $guard.ExitCode) { throw 'Guard disarm failed' }
'Watchdog handshake and disarm passed'

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DoxieTest {
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls,string name);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr hwnd,uint msg,IntPtr w,IntPtr l);
    [DllImport("user32.dll")] public static extern int GetWindowLongW(IntPtr hwnd,int i);
}
"@
if ([DoxieTest]::FindWindowW('DoxieHost','Doxie') -ne [IntPtr]::Zero) { throw 'Existing instance' }
$old=$env:APPDATA
try {
    $env:APPDATA=Join-Path $PSScriptRoot 'target/smoke'
    $pet=Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -ArgumentList '--public-system-only' -WindowStyle Hidden -PassThru -RedirectStandardError (Join-Path $PSScriptRoot 'target/smoke.log')
} finally { $env:APPDATA=$old }
$owner=[uint32]0
try {
    for ($i=0;$i -lt 100;$i++) {
        Start-Sleep -Milliseconds 200
        if ($pet.HasExited) { throw "Overlay exited $($pet.ExitCode)" }
        $glass=[DoxieTest]::FindWindowW('DoxieGlass','Doxie')
        if ($glass -ne [IntPtr]::Zero -and [DoxieTest]::IsWindowVisible($glass)) { break }
    }
    $null=[DoxieTest]::GetWindowThreadProcessId($glass,[ref]$owner)
    if ($glass -eq [IntPtr]::Zero -or $owner -ne $pet.Id -or ![DoxieTest]::IsWindowVisible($glass)) { throw 'No active overlay' }
    $style=[DoxieTest]::GetWindowLongW($glass,-20)
    'Overlay extended style 0x{0:X}' -f $style
    if (($style -band 0x080000A8) -ne 0x080000A8) { throw 'Window style mismatch' }
    Start-Sleep -Seconds 5
    $pet.Refresh()
    $before=$pet.TotalProcessorTime
    $clock=[Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Seconds 6
    $pet.Refresh()
    'Observed CPU {0:N3}% of machine, {1:N3}% of one logical processor' -f (($pet.TotalProcessorTime-$before).TotalSeconds/$clock.Elapsed.TotalSeconds*100/[Environment]::ProcessorCount),(($pet.TotalProcessorTime-$before).TotalSeconds/$clock.Elapsed.TotalSeconds*100)
} finally {
    $hostWindow=[DoxieTest]::FindWindowW('DoxieHost','Doxie')
    $null=[DoxieTest]::GetWindowThreadProcessId($hostWindow,[ref]$owner)
    if ($owner -eq $pet.Id) { $null=[DoxieTest]::PostMessageW($hostWindow,16,[IntPtr]::Zero,[IntPtr]::Zero) }
    if (!$pet.WaitForExit(5000)) { $pet.Kill(); throw 'Overlay shutdown timeout' }
}
if ($pet.ExitCode) { throw 'Overlay shutdown failed' }
'Overlay shutdown passed'