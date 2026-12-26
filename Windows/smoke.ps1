# Launch this from a dedicated PowerShell process for desktop testing.
# Uses SendInput on a temporary target. Leave the mouse idle during this test.
param([string]$ExePath="$PSScriptRoot/build/windows/Doxie/doxie.exe")
$ErrorActionPreference='Stop'
$exe=(Resolve-Path $ExePath).Path
if ($PSVersionTable.PSEdition -eq 'Core') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -ExePath $exe
    if ($LASTEXITCODE) { throw 'Desktop test failed' }
    return
}
Add-Type -Path "$PSScriptRoot/ClickTarget.cs" -ReferencedAssemblies System.Drawing,System.Windows.Forms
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
$probe=[ClickTarget]::new()
try {
    $probe.StartProbe()
    $old=$env:APPDATA
    $trace=$env:DOXIE_TRACE
    $null=New-Item -ItemType Directory -Force -Path (Join-Path $PSScriptRoot 'target')
    $log=Join-Path $PSScriptRoot 'target/smoke.log'
    try {
        $env:DOXIE_TRACE='1'
        $env:APPDATA=Join-Path $PSScriptRoot "target/smoke-$PID"
        $pet=Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -ArgumentList '--public-system-only' -WindowStyle Hidden -PassThru -RedirectStandardError $log
    } finally { $env:APPDATA=$old; $env:DOXIE_TRACE=$trace }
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
        $probe.Verify($pet.Id)
        $probe.FinishProbe()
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
    $output=Get-Content -Raw $log
    if ($output -match 'Layered fallback' -or $output -notmatch 'RAWINPUT tap left=true' -or
        $output -notmatch 'RAWINPUT tap left=false' -or $output -notmatch 'Presented Tap[LR]') {
        throw "Expected DirectComposition and RAWINPUT taps. See $log"
    }
    'DirectComposition and RAWINPUT taps passed'
} finally { if (!$probe.IsDisposed) { $probe.FinishProbe() } }
