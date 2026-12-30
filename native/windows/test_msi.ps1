[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$MsiPath,
    [Parameter(Mandatory=$true)][string]$AppDir,
    [ValidateSet('0','1')][string]$DesktopShortcut = '1'
)

$ErrorActionPreference = 'Stop'
$InstallDir = Join-Path ${env:ProgramFiles} 'ESMAIRO-V'
$Exe = Join-Path $InstallDir 'esmairo_v.exe'
$Helper = Join-Path $InstallDir 'esmairo-vpn-helper.exe'
$Wintun = Join-Path $InstallDir 'wintun.dll'
$StartLink = Join-Path ([Environment]::GetFolderPath('CommonPrograms')) 'ESMAIRO-V\ESMAIRO-V.lnk'
# This package is per-machine, so Windows Installer maps DesktopFolder to the
# Public Desktop (all users), just as it maps ProgramMenuFolder to CommonPrograms.
$DesktopLink = Join-Path ([Environment]::GetFolderPath('CommonDesktop')) 'ESMAIRO-V.lnk'
$MsiPath = [System.IO.Path]::GetFullPath($MsiPath)
$AppDir = [System.IO.Path]::GetFullPath($AppDir).TrimEnd([System.IO.Path]::DirectorySeparatorChar)

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Invoke-Msi {
    param(
        [string]$Operation,
        [string]$LogName,
        [string]$ShortcutValue
    )
    $log = Join-Path $env:TEMP $LogName
    $arguments = @(
        $Operation,
        ('"{0}"' -f $MsiPath),
        '/qn', '/norestart',
        '/log', ('"{0}"' -f $log)
    )
    if ($null -ne $ShortcutValue) {
        $arguments += "DESKTOP_SHORTCUT=$ShortcutValue"
    }
    $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        $details = @()
        if (Test-Path -LiteralPath $log) {
            $details = Get-Content -LiteralPath $log -Tail 40 -ErrorAction SilentlyContinue
        }
        throw "msiexec $Operation failed with exit code $($process.ExitCode). $($details -join [Environment]::NewLine)"
    }
}

function Assert-InstalledFiles {
    $sourceFiles = @(Get-ChildItem -LiteralPath $AppDir -Recurse -File)
    Assert-True ($sourceFiles.Count -gt 0) "No source files found under $AppDir"
    foreach ($file in $sourceFiles) {
        $relative = $file.FullName.Substring($AppDir.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar)
        $installed = Join-Path $InstallDir $relative
        Assert-True (Test-Path -LiteralPath $installed -PathType Leaf) "Installed file is missing: $installed"
        $sourceHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        $installedHash = (Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash
        Assert-True ($sourceHash -ieq $installedHash) "Installed file differs from release output: $relative"
    }
    Write-Output "Verified $($sourceFiles.Count) installed files byte-for-byte against $AppDir"
}

function Assert-Shortcut {
    param([string]$Path, [string]$ExpectedTarget)
    Assert-True (Test-Path -LiteralPath $Path -PathType Leaf) "Shortcut is missing: $Path"
    $shell = New-Object -ComObject WScript.Shell
    $link = $null
    try {
        $link = $shell.CreateShortcut($Path)
        $target = [string]$link.TargetPath
        $working = [string]$link.WorkingDirectory
        $icon = [string]$link.IconLocation
        Write-Output "Shortcut $Path -> $target; working=$working; icon=$icon"
        Assert-True ($target -ieq $ExpectedTarget) "Shortcut target is incorrect: $Path -> $target"
        $expectedWorking = $InstallDir.TrimEnd([System.IO.Path]::DirectorySeparatorChar)
        $actualWorking = $working.TrimEnd([System.IO.Path]::DirectorySeparatorChar)
        Assert-True ($actualWorking -ieq $expectedWorking) "Shortcut working directory is incorrect: $Path -> $working"
        Assert-True (-not [string]::IsNullOrWhiteSpace($icon)) "Shortcut has no icon: $Path"
    } finally {
        if ($null -ne $link) {
            [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($link)
        }
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
}

function Assert-NativeChecks {
    $source = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class EsmairoNativeChecks {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern IntPtr LoadLibraryEx(string fileName, IntPtr hFile, uint flags);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern IntPtr FindResource(IntPtr module, IntPtr name, IntPtr type);
    [DllImport("kernel32.dll")]
    private static extern bool FreeLibrary(IntPtr module);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern IntPtr LoadLibrary(string fileName);
    private delegate bool EnumResNameProc(IntPtr module, IntPtr type, IntPtr name, IntPtr param);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    private static extern bool EnumResourceNames(IntPtr module, IntPtr type, EnumResNameProc callback, IntPtr param);

    public static string ResourceDiagnostics(string path, int resourceId) {
        IntPtr module = LoadLibraryEx(path, IntPtr.Zero, 0x00000002);
        if (module == IntPtr.Zero) {
            return "LoadLibraryEx failed; Win32 error=" + Marshal.GetLastWin32Error();
        }
        try {
            IntPtr resource = FindResource(module, new IntPtr(resourceId), new IntPtr(14));
            int error = Marshal.GetLastWin32Error();
            List<string> names = new List<string>();
            EnumResNameProc callback = delegate(IntPtr m, IntPtr t, IntPtr name, IntPtr p) {
                names.Add(name.ToInt64().ToString());
                return true;
            };
            EnumResourceNames(module, new IntPtr(14), callback, IntPtr.Zero);
            return string.Format("module=0x{0:X}; resource=0x{1:X}; Win32 error={2}; group-icon names={3}",
                module.ToInt64(), resource.ToInt64(), error, string.Join(",", names.ToArray()));
        } finally {
            FreeLibrary(module);
        }
    }

    public static bool HasIconResource(string path, int resourceId) {
        // LOAD_LIBRARY_AS_DATAFILE; RT_GROUP_ICON is resource type 14 (RT_ICON is 3).
        IntPtr module = LoadLibraryEx(path, IntPtr.Zero, 0x00000002);
        if (module == IntPtr.Zero) return false;
        try {
            return FindResource(module, new IntPtr(resourceId), new IntPtr(14)) != IntPtr.Zero;
        } finally {
            FreeLibrary(module);
        }
    }

    public static bool CanLoadLibrary(string path) {
        IntPtr module = LoadLibrary(path);
        if (module == IntPtr.Zero) return false;
        FreeLibrary(module);
        return true;
    }
}
'@
    if ($null -eq ('EsmairoNativeChecks' -as [type])) {
        Add-Type -TypeDefinition $source -Language CSharp
    }
    $iconDiagnostics = [EsmairoNativeChecks]::ResourceDiagnostics($Exe, 101)
    Assert-True ([EsmairoNativeChecks]::HasIconResource($Exe, 101)) "esmairo_v.exe has no IDI_APP_ICON resource; $iconDiagnostics"
    Assert-True ([EsmairoNativeChecks]::CanLoadLibrary($Wintun)) "Installed wintun.dll cannot be loaded: $Wintun"
    Write-Output 'Verified executable icon resource and native wintun.dll load'
}

function Assert-Helper {
    $command = '{"id":1,"op":"getDnsStatus"}'
    $output = ($command | & $Helper 2>&1)
    $exitCode = $LASTEXITCODE
    $text = ($output -join [Environment]::NewLine)
    Write-Output $text
    Assert-True ($exitCode -eq 0) "Installed VPN helper exited with code $exitCode"
    Assert-True ($text -match '"ok":true') "Installed VPN helper did not return a successful response"
}

function Assert-Launch {
    $app = $null
    try {
        $app = Start-Process -FilePath $Exe -WorkingDirectory $InstallDir -PassThru
        Start-Sleep -Seconds 10
        $app.Refresh()
        Assert-True (-not $app.HasExited) 'Installed application exited during launch smoke test'
        Write-Output "Installed application launch succeeded (PID $($app.Id))"
    } finally {
        if ($null -ne $app) {
            $app.Refresh()
            if (-not $app.HasExited) {
                $app.Kill()
                $app.WaitForExit()
            }
            $app.Dispose()
        }
    }
}

function Assert-Removed {
    foreach ($path in @($Exe, $Helper, $Wintun, $StartLink, $DesktopLink)) {
        Assert-True (-not (Test-Path -LiteralPath $path)) "File or shortcut remains after uninstall: $path"
    }
    Write-Output 'Verified managed files and shortcuts were removed by uninstall'
}

try {
    Assert-True (Test-Path -LiteralPath $MsiPath -PathType Leaf) "MSI not found: $MsiPath"
    Assert-True (Test-Path -LiteralPath $AppDir -PathType Container) "Release directory not found: $AppDir"

    # Install and verify. The uninstall property is deliberately opposite to the
    # install property to exercise cleanup even when DESKTOP_SHORTCUT changes.
    Invoke-Msi '/i' 'esmairo-install.log' $DesktopShortcut
    $uninstallValue = if ($DesktopShortcut -eq '1') { '0' } else { '1' }
    try {
        Assert-True (Test-Path -LiteralPath $Exe -PathType Leaf) "Installed executable not found: $Exe"
        Assert-InstalledFiles
        Assert-Shortcut $StartLink $Exe
        if ($DesktopShortcut -eq '1') {
            Assert-Shortcut $DesktopLink $Exe
        } else {
            Assert-True (-not (Test-Path -LiteralPath $DesktopLink)) "Desktop shortcut was created despite DESKTOP_SHORTCUT=0"
        }
        Assert-NativeChecks
        Assert-Helper
        Assert-Launch
    } finally {
        Invoke-Msi '/x' 'esmairo-uninstall.log' $uninstallValue
    }
    Assert-Removed
    Write-Output "MSI scenario passed with DESKTOP_SHORTCUT=$DesktopShortcut"
} catch {
    $message = $_.Exception.Message -replace '[\r\n]+', ' '
    Write-Output "::error::MSI scenario DESKTOP_SHORTCUT=$DesktopShortcut failed: $message"
    throw
}
