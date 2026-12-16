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
$skipFolders = @(".git", ".claude", "tools", "tests", "docs", "previews", "saves", "builds")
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

if (-not (Test-Path (Join-Path $LoveFolder "love.exe"))) { throw "No love.exe in $LoveFolder, pass -LoveFolder" }
if (-not (Test-Path (Join-Path $root "assets\art32_selected"))) {
    Write-Warning "No assets\art32_selected here, the build uses the committed art32"
}

# 1. Copy the game files
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory $stage | Out-Null
# robocopy: /E with subfolders, /XD and /XF skip, the /N* flags keep it quiet; exit codes below 8 are success
robocopy $root $stage /E /XD @($skipFolders | ForEach-Object { Join-Path $root $_ }) /XF $skipFiles /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "Copying the game files failed (robocopy $LASTEXITCODE)" }
# Submodules keep a .git file in their own folder
Get-ChildItem $stage -Recurse -Force -Filter ".git*" | Remove-Item -Recurse -Force
# The version: the day and commit, "+changes" when there were uncommitted changes(builds/ is ignored so it never counts)
$commit = (git -C $root rev-parse --short HEAD).Trim()
if (git -C $root status --porcelain) { $commit += "+changes" }
$version = "$date $commit"
[System.IO.File]::WriteAllText((Join-Path $stage "release.lua"), "-- Marks a build for testers, constants.lua turns the development tools off when this file is there`nreturn {version = `"$version`"}`n")

# 2. Zip them into a .love and join it onto love.exe, which makes an exe that runs the game
$loveFile = Join-Path $work "game.love"
Write-Zip $stage $loveFile ""
New-Item -ItemType Directory $out | Out-Null
$exe = Join-Path $out "$Name.exe"
$stream = [System.IO.File]::Create($exe)
try {
    foreach ($part in @((Join-Path $LoveFolder "love.exe"), $loveFile)) {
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

# 4. Zip the folder for sending, the folder itself is inside the zip so unzipping makes one folder
New-Item -ItemType Directory $builds -Force | Out-Null
Write-Zip $out $zipPath ($Name + "/")

$size = [math]::Round((Get-Item $zipPath).Length / 1MB, 1)
Write-Host "Built $zipPath ($size MB), version $version"
Write-Host "Unzipped folder to try it: $out"
