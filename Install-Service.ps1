# GeOrGe Adel MC - installer
#   Install / update :  .\Install-Service.ps1
#   Uninstall        :  .\Install-Service.ps1 -Uninstall
# Creates a Windows service called "GeOrGe Adel MC" (LocalSystem, Automatic start,
# auto-restart on failure) that trims process working sets in the background.
param([switch]$Uninstall)

Add-Type -AssemblyName System.Windows.Forms

$ServiceName  = 'GeOrGe Adel MC'
$InstallDir   = Join-Path $env:ProgramFiles 'GeOrGe Adel MC'
$DataDir      = Join-Path $env:ProgramData  'GeOrGe Adel MC'
$ServiceExe   = Join-Path $InstallDir 'GAMCService.exe'
$AppExeName   = 'GAMemoryCleaner.exe'
$StartMenuLnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\GeOrGe Adel MC.lnk'

# folder that holds this script (or the compiled setup exe)
if ($PSScriptRoot) { $here = $PSScriptRoot }
else { $here = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) }

function Show-Result($text, $icon) {
    Write-Host $text
    [void][System.Windows.Forms.MessageBox]::Show($text, $ServiceName, 'OK', $icon)
}

# ---- need Administrator ----
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if ($PSCommandPath) {
        $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        if ($Uninstall) { $argList += " -Uninstall" }
        Start-Process powershell -Verb RunAs -ArgumentList $argList
    } else {
        Show-Result "Please run this setup as Administrator." 'Warning'
    }
    exit
}

# ---- the service itself (C#, compiled on this PC with the .NET Framework compiler) ----
$serviceSource = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Threading;

public class GAMCService : ServiceBase
{
    public const string SvcName = "GeOrGe Adel MC";
    private static readonly string DataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "GeOrGe Adel MC");
    private static readonly string CfgFile = Path.Combine(DataDir, "config.ini");
    private static readonly string LogFile = Path.Combine(DataDir, "service.log");
    private static readonly object LogLock = new object();
    private static readonly string[] Protected = new string[] {
        "idle", "system", "registry", "secure system", "memory compression",
        "csrss", "smss", "wininit", "winlogon", "services", "lsass" };

    [StructLayout(LayoutKind.Sequential)]
    private struct MEMORYSTATUSEX {
        public uint dwLength; public uint dwMemoryLoad;
        public ulong ullTotalPhys; public ulong ullAvailPhys;
        public ulong ullTotalPageFile; public ulong ullAvailPageFile;
        public ulong ullTotalVirtual; public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }
    [DllImport("kernel32.dll")] private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX s);
    [DllImport("psapi.dll")] private static extern bool EmptyWorkingSet(IntPtr h);
    [DllImport("kernel32.dll")] private static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(IntPtr h);

    private class Config {
        public bool Enabled = true;
        public int IntervalMinutes = 10;
        public int MinLoad = 0;
        public HashSet<string> Exclude = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    }

    private Timer timer;
    private volatile bool stopping;

    public GAMCService() {
        ServiceName = SvcName;
        CanStop = true;
        CanPauseAndContinue = false;
        AutoLog = false;
    }

    private static void Log(string msg) {
        try {
            lock (LogLock) {
                Directory.CreateDirectory(DataDir);
                FileInfo fi = new FileInfo(LogFile);
                if (fi.Exists && fi.Length > 1048576) {
                    string old = LogFile + ".old";
                    if (File.Exists(old)) File.Delete(old);
                    File.Move(LogFile, old);
                }
                File.AppendAllText(LogFile, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + msg + Environment.NewLine);
            }
        } catch (Exception) { }
    }

    private static void EnsureConfig() {
        try {
            Directory.CreateDirectory(DataDir);
            if (File.Exists(CfgFile)) return;
            string[] lines = new string[] {
                "# GeOrGe Adel MC - settings (saved changes are picked up automatically, no restart needed)",
                "# Enabled: true / false",
                "Enabled=true",
                "# How often to clean, in minutes (1 - 1440)",
                "IntervalMinutes=10",
                "# Only clean when RAM usage is at or above this percent (0 = always clean)",
                "MinMemoryLoadPercent=0",
                "# Process names that must never be touched, comma separated (example: Exclude=chrome,Code,game)",
                "Exclude="
            };
            File.WriteAllLines(CfgFile, lines);
        } catch (Exception) { }
    }

    private static Config LoadConfig() {
        Config c = new Config();
        try {
            if (!File.Exists(CfgFile)) return c;
            foreach (string raw in File.ReadAllLines(CfgFile)) {
                string line = raw.Trim();
                if (line.Length == 0 || line.StartsWith("#") || line.StartsWith(";")) continue;
                int eq = line.IndexOf('=');
                if (eq <= 0) continue;
                string k = line.Substring(0, eq).Trim().ToLowerInvariant();
                string v = line.Substring(eq + 1).Trim();
                int n;
                switch (k) {
                    case "enabled":
                        c.Enabled = !(v.Equals("false", StringComparison.OrdinalIgnoreCase) || v == "0" || v.Equals("no", StringComparison.OrdinalIgnoreCase));
                        break;
                    case "intervalminutes":
                        if (int.TryParse(v, out n)) c.IntervalMinutes = Math.Max(1, Math.Min(1440, n));
                        break;
                    case "minmemoryloadpercent":
                        if (int.TryParse(v, out n)) c.MinLoad = Math.Max(0, Math.Min(100, n));
                        break;
                    case "exclude":
                        foreach (string part in v.Split(',')) {
                            string name = part.Trim();
                            if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) name = name.Substring(0, name.Length - 4);
                            if (name.Length > 0) c.Exclude.Add(name);
                        }
                        break;
                }
            }
        } catch (Exception ex) { Log("Config error: " + ex.Message); }
        return c;
    }

    private static void GetMem(out ulong avail, out uint load) {
        MEMORYSTATUSEX s = new MEMORYSTATUSEX();
        s.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        GlobalMemoryStatusEx(ref s);
        avail = s.ullAvailPhys;
        load = s.dwMemoryLoad;
    }

    private static void CleanOnce(Config c) {
        ulong availBefore; uint loadBefore;
        GetMem(out availBefore, out loadBefore);
        if (loadBefore < (uint)c.MinLoad) {
            Log("Skipped: memory load " + loadBefore + "% is below " + c.MinLoad + "%");
            return;
        }
        int self = Process.GetCurrentProcess().Id;
        int trimmed = 0;
        foreach (Process p in Process.GetProcesses()) {
            try {
                string n = p.ProcessName;
                if (p.Id == self) continue;
                if (Array.IndexOf(Protected, n.ToLowerInvariant()) >= 0) continue;
                if (c.Exclude.Contains(n)) continue;
                IntPtr h = OpenProcess(0x0400 | 0x0100, false, p.Id); // QUERY_INFORMATION | SET_QUOTA
                if (h == IntPtr.Zero) continue;
                try { if (EmptyWorkingSet(h)) trimmed++; } finally { CloseHandle(h); }
            } catch (Exception) {
            } finally {
                p.Dispose();
            }
        }
        Thread.Sleep(1000);
        ulong availAfter; uint loadAfter;
        GetMem(out availAfter, out loadAfter);
        long freedMB = availAfter > availBefore ? (long)((availAfter - availBefore) / 1048576UL) : 0L;
        Log("Cleaned " + trimmed + " processes, freed about " + freedMB + " MB (memory load " + loadBefore + "% -> " + loadAfter + "%)");
    }

    private void Tick(object state) {
        int next = 10 * 60000;
        try {
            Config c = LoadConfig();
            next = c.IntervalMinutes * 60000;
            if (c.Enabled && !stopping) CleanOnce(c);
        } catch (Exception ex) {
            Log("Error: " + ex.Message);
        } finally {
            try { if (!stopping && timer != null) timer.Change(next, Timeout.Infinite); } catch (Exception) { }
        }
    }

    protected override void OnStart(string[] args) {
        EnsureConfig();
        Log("Service started");
        timer = new Timer(new TimerCallback(Tick), null, 30000, Timeout.Infinite);   // first clean 30 s after start
    }

    protected override void OnStop() {
        stopping = true;
        if (timer != null) { timer.Dispose(); timer = null; }
        Log("Service stopped");
    }

    public static void Main(string[] args) {
        if (args.Length > 0 && args[0] == "--once") {      // manual test: GAMCService.exe --once
            EnsureConfig();
            CleanOnce(LoadConfig());
            Console.WriteLine("Done. See " + LogFile);
            return;
        }
        ServiceBase.Run(new GAMCService());
    }
}
'@

function Remove-OldService {
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc) {
        Write-Host "Stopping and removing the existing service..."
        if ($svc.Status -ne 'Stopped') {
            Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue
            try { $svc.WaitForStatus('Stopped', '00:00:20') } catch {}
        }
        & sc.exe delete $ServiceName | Out-Null
        $t = 0
        while ((Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) -and $t -lt 20) { Start-Sleep -Seconds 1; $t++ }
    }
}

try {
    if ($Uninstall) {
        Remove-OldService
        if (Test-Path $StartMenuLnk) { Remove-Item $StartMenuLnk -Force -ErrorAction SilentlyContinue }
        if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force -ErrorAction SilentlyContinue }
        $left = ""
        if (Test-Path $InstallDir) { $left = "`n`nSome files in $InstallDir could not be deleted (is the app still open?). Close it and delete the folder manually." }
        Show-Result "The service '$ServiceName' was removed.`n`nSettings and log were kept in:`n$DataDir$left" 'Information'
        exit
    }

    # ---- install / update ----
    Remove-OldService

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    # let normal users edit config.ini
    & icacls.exe $DataDir /grant '*S-1-5-32-545:(OI)(CI)M' | Out-Null

    Write-Host "Building the service..."
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path $csc)) { $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe' }
    if (-not (Test-Path $csc)) { throw "The .NET Framework compiler (csc.exe) was not found on this PC." }

    $srcFile = Join-Path $env:TEMP 'GAMCService.cs'
    $tmpExe  = Join-Path $env:TEMP 'GAMCService.exe'
    if (Test-Path $tmpExe) { Remove-Item $tmpExe -Force }
    Set-Content -Path $srcFile -Value $serviceSource -Encoding ASCII
    $compileOut = & $csc /nologo /target:exe /optimize+ "/out:$tmpExe" /reference:System.ServiceProcess.dll $srcFile 2>&1 | Out-String
    if (-not (Test-Path $tmpExe)) { throw "Building the service failed:`n$compileOut" }
    Copy-Item $tmpExe $ServiceExe -Force

    Write-Host "Creating the service..."
    New-Service -Name $ServiceName -BinaryPathName "`"$ServiceExe`"" -DisplayName $ServiceName `
        -Description "GeOrGe Adel MC: frees RAM in the background by trimming idle process memory. Settings: $DataDir\config.ini" `
        -StartupType Automatic | Out-Null
    # restart automatically if it ever crashes
    & sc.exe failure $ServiceName reset= 86400 actions= restart/60000/restart/60000/restart/60000 | Out-Null

    Start-Service -Name $ServiceName
    (Get-Service -Name $ServiceName).WaitForStatus('Running', '00:00:15')

    # optional: install the desktop app too (if the exe is next to this script)
    $appNote = ""
    $appSrc = Join-Path $here $AppExeName
    if (Test-Path $appSrc) {
        try {
            $appDst = Join-Path $InstallDir $AppExeName
            Copy-Item $appSrc $appDst -Force
            $ws = New-Object -ComObject WScript.Shell
            $lnk = $ws.CreateShortcut($StartMenuLnk)
            $lnk.TargetPath = $appDst
            $lnk.WorkingDirectory = $InstallDir
            $lnk.IconLocation = "$appDst,0"
            $lnk.Save()
            $appNote = "`nApp installed, Start Menu shortcut: 'GeOrGe Adel MC'."
        } catch {
            $appNote = "`nThe app could not be copied (is it open?). Close it and run setup again."
        }
    } else {
        $appNote = "`n($AppExeName was not found next to the setup, so only the service was installed.)"
    }

    $state = (Get-Service -Name $ServiceName).Status
    Show-Result ("Service '$ServiceName' is $state and set to start automatically with Windows.`n`n" +
        "Settings : $DataDir\config.ini`nLog      : $DataDir\service.log`n`n" +
        "Default: cleans every 10 minutes (first run 30 seconds after start).$appNote") 'Information'
}
catch {
    Show-Result ("Setup failed:`n`n" + ($_ | Out-String)) 'Error'
}
