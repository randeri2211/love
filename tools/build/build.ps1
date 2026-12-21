# Builds the game for testers: a Windows folder with the game exe and LOVE's dlls, zipped into builds/
# Run from anywhere: powershell -ExecutionPolicy Bypass -File tools\build\build.ps1
# The build has a release.lua, so every development tool is off in it(see RELEASE in constants.lua)
param(
    [string]$LoveFolder = "C:\Program Files\LOVE",     # Where LOVE 11.5 is installed, its love.exe and dlls go in the build
    [string]$Name = "Magiam fac"                        # The exe name, keep it the same as GAME_NAME in constants.lua
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$work = Join-Path $env:TEMP "magiam-build"
$stage = Join-Path $work "game"         # The game files that go in the .love
$out = Join-Path $work $Name            # The folder testers get
$date = Get-Date -Format "yyyy-MM-dd"
$builds = Join-Path $root "builds"
$zipPath = Join-Path $builds (($Name -replace " ", "-") + "-" + $date + ".zip")

# Folders and files the game does not need to run: tools, tests, docs, your saves and map previews
$skipFolders = @(".git", ".claude", "tools", "tests", "docs", "previews", "saves", "builds", "mods")    # Mods go in the save folder
$skipFiles = @("README.md", "benchmark.lua", ".gitignore", ".gitmodules", ".git", "*.ase", "*.aseprite")

# Zips a folder with forward slashes in the entry names, LOVE cant read the backslashes Compress-Archive writes
function Write-Zip($folder, $zipFile, $prefix) {
    if (Test-Path $zipFile) { Remove-Item $zipFile }
    $zip = [System.IO.Compression.ZipFile]::Open($zipFile, "Create")
    try {
        Get-ChildItem $folder -Recurse -File | ForEach-Object {
            $entry = $prefix + $_.FullName.Substring($folder.Length + 1).Replace("\", "/")
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $entry)
        }
    } finally {
        $zip.Dispose()
    }
}

# Puts an .ico into an exe as its icon, with Windows' own resource functions(no extra tool needed)
# An .ico is a list of images; in an exe each image is an ICON resource and a GROUP_ICON lists them by number.
# love.exe has GROUP_ICON 1 and ICON 1 to 6, they are replaced(ICONs past the new ones are removed)
Add-Type -TypeDefinition @"
using System; using System.IO; using System.Runtime.InteropServices;
public static class ExeIcon {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr BeginUpdateResource(string file, bool deleteExisting);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool UpdateResource(IntPtr h, IntPtr type, IntPtr name, ushort lang, byte[] data, uint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool EndUpdateResource(IntPtr h, bool discard);
    const ushort LANG = 1033;
    public static void Set(string exe, string ico, int oldIcons) {
        byte[] f = File.ReadAllBytes(ico);
        int count = BitConverter.ToUInt16(f, 4);
        IntPtr h = BeginUpdateResource(exe, false);
        if (h == IntPtr.Zero) throw new Exception("Cant open " + exe + " for resources: " + Marshal.GetLastWin32Error());
        // The group: the .ico's 6 byte header, then 14 bytes an image(the .ico's 16 with its file offset swapped for an id)
        byte[] group = new byte[6 + 14 * count];
        Array.Copy(f, 0, group, 0, 6);
        for (int i = 0; i < count; i++) {
            int e = 6 + 16 * i;
            Array.Copy(f, e, group, 6 + 14 * i, 12);
            BitConverter.GetBytes((ushort)(i + 1)).CopyTo(group, 6 + 14 * i + 12);
            int size = BitConverter.ToInt32(f, e + 8), offset = BitConverter.ToInt32(f, e + 12);
            byte[] image = new byte[size];
            Array.Copy(f, offset, image, 0, size);
            UpdateResource(h, (IntPtr)3, (IntPtr)(i + 1), LANG, image, (uint)size);
        }
        for (int i = count + 1; i <= oldIcons; i++) UpdateResource(h, (IntPtr)3, (IntPtr)i, LANG, null, 0);
        UpdateResource(h, (IntPtr)14, (IntPtr)1, LANG, group, (uint)group.Length);
        if (!EndUpdateResource(h, false)) throw new Exception("Cant write the icon into " + exe + ": " + Marshal.GetLastWin32Error());
    }
}
"@
function Set-ExeIcon($exeFile, $icoFile) {
    if (-not (Test-Path $icoFile)) { Write-Warning "No $icoFile, the exe keeps LOVE's icon"; return }
    [ExeIcon]::Set($exeFile, $icoFile, 6)
}

if (-not (Test-Path (Join-Path $LoveFolder "love.exe"))) { throw "No love.exe in $LoveFolder, pass -LoveFolder" }

# 1. Copy the game files
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $stage | Out-Null
# robocopy: /E with subfolders, /XD and /XF skip, the /N* flags keep it quiet; exit codes below 8 are success
robocopy $root $stage /E /XD @($skipFolders | ForEach-Object { Join-Path $root $_ }) /XF $skipFiles /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copying the game files failed (robocopy $LASTEXITCODE)" }
# Submodules keep a .git file in their own folder
Get-ChildItem $stage -Recurse -Force -Filter ".git*" | Remove-Item -Recurse -Force
# The version: the day and commit, "+changes" when tracked files had uncommitted changes(new untracked files dont count)
$commit = (git -C $root rev-parse --short HEAD).Trim()
if (git -C $root status --porcelain --untracked-files=no) { $commit += "+changes" }
$version = "$date $commit"
[System.IO.File]::WriteAllText((Join-Path $stage "release.lua"), "-- Marks a build for testers, constants.lua turns the development tools off when this file is there`nreturn {version = `"$version`"}`n")

# 2. Zip them into a .love and join it onto love.exe, which makes an exe that runs the game
$loveFile = Join-Path $work "game.love"
Write-Zip $stage $loveFile ""
New-Item -ItemType Directory $out | Out-Null
# A copy of love.exe with the game's icon(tools/build/icon.ico, made by makeIcon.py) in place of LOVE's
$iconExe = Join-Path $work "love.exe"
Copy-Item (Join-Path $LoveFolder "love.exe") $iconExe
Set-ExeIcon $iconExe (Join-Path $PSScriptRoot "icon.ico")
$exe = Join-Path $out "$Name.exe"
$stream = [System.IO.File]::Create($exe)
try {
    foreach ($part in @($iconExe, $loveFile)) {
        $bytes = [System.IO.File]::ReadAllBytes($part)
        $stream.Write($bytes, 0, $bytes.Length)
    }
} finally {
    $stream.Dispose()
}

# 3. LOVE's dlls and license and the README go next to the exe
Copy-Item (Join-Path $LoveFolder "*.dll") $out
Copy-Item (Join-Path $LoveFolder "license.txt") $out
# The note for testers(how to start, controls, where saves and crash logs are), with Windows line endings for Notepad
$readme = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot "README.txt")) -replace "`r?`n", "`r`n"
[System.IO.File]::WriteAllText((Join-Path $out "README.txt"), $readme)
# Starts the same exe as a dedicated server(see network/server): a world for friends with no game window
$serverBat = "@echo off`r`ncd /d `"%~dp0`"`r`nstart `"`" `"$Name.exe`" --server %*`r`n"
[System.IO.File]::WriteAllText((Join-Path $out "$Name Server.bat"), $serverBat)

# 4. Zip the folder for sending, the folder itself is inside the zip so unzipping makes one folder
New-Item -ItemType Directory $builds -Force | Out-Null
Write-Zip $out $zipPath ($Name + "/")

$size = [math]::Round((Get-Item $zipPath).Length / 1MB, 1)
Write-Host "Built $zipPath ($size MB), version $version"
Write-Host "Unzipped folder to try it: $out"
