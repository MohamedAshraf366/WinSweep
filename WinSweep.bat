@echo off
setlocal
set "SELF=%~f0"
set "VERSION=1.7"
title WinSweep v%VERSION%
color 0a

rem === Do not run from inside Temp (the script would delete itself) ===
echo "%~dp0" | find /i "\AppData\Local\Temp\" >nul
if not errorlevel 1 (
    echo Please extract or copy this file to your Desktop, then run it.
    pause
    exit /b 1
)

cd /d "%SystemRoot%\System32"

rem === Ask for administrator rights ===
fltmc >nul 2>&1
if errorlevel 1 (
    if "%~1"=="elevated" (
        echo Could not get administrator rights.
        pause
        exit /b 1
    )
    powershell -NoProfile -Command "$q=[char]34; Start-Process cmd.exe -Verb RunAs -ArgumentList ('/c '+$q+$q+$env:SELF+$q+' elevated'+$q)"
    if errorlevel 1 pause
    exit /b
)

rem === Safety: never delete if these paths are empty ===
if not defined LOCALAPPDATA exit /b 1
if not defined SystemRoot exit /b 1
if not defined ProgramData exit /b 1

set "LOG=%USERPROFILE%\WinSweep.log"
call :log "=== WinSweep v%VERSION% started ==="

echo ========================================
echo   WINSWEEP v%VERSION%
echo ========================================
echo.
echo Scanning what can be cleaned...
echo.
powershell -NoProfile -Command "iex (((Get-Content -Raw -Encoding UTF8 $env:SELF) -split ('#PS'+'_PREVIEW#'))[1] -split ('#PS'+'_DEEP#'))[0]"
echo.
choice /c YN /m "Run deep scan first (you choose what to clean after)"
if not errorlevel 2 (
    echo Deep scanning unused and duplicate files, this can take a few minutes...
    powershell -NoProfile -Command "iex (((Get-Content -Raw -Encoding UTF8 $env:SELF) -split ('#PS'+'_DEEP#'))[1] -split ('#PS'+'_START#'))[0]"
    call :log "Deep scan report done."
)
echo.
echo This will delete temporary files and browser cache.
choice /c YN /m "Start cleaning"
if errorlevel 2 (
    call :log "User cancelled before cleaning."
    exit /b
)
echo.
choice /c YN /m "Create a restore point first"
if not errorlevel 2 (
    echo Creating restore point, this can take a minute...
    powershell -NoProfile -Command "try { Checkpoint-Computer -Description 'WinSweep' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop; Write-Host 'Restore point created.' } catch { Write-Host 'Could not create a restore point (System Restore may be off, or one was made in the last 24 hours). Continuing anyway.' }"
    call :log "Restore point step done."
)
echo.
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "(Get-PSDrive $env:SystemDrive[0]).Free"`) do set "BEFORE=%%A"

echo [1/9] User temp files...
call :clean "%LOCALAPPDATA%\Temp"
call :log "Cleaned user temp."

echo [2/9] Windows temp files...
call :clean "%SystemRoot%\Temp"
call :log "Cleaned Windows temp."

echo [3/9] Browser cache (Chrome, Edge, Brave, Firefox)...
for /d %%P in ("%LOCALAPPDATA%\Google\Chrome\User Data\*") do call :chromium "%%P"
for /d %%P in ("%LOCALAPPDATA%\Microsoft\Edge\User Data\*") do call :chromium "%%P"
for /d %%P in ("%LOCALAPPDATA%\BraveSoftware\Brave-Browser\User Data\*") do call :chromium "%%P"
for /d %%P in ("%LOCALAPPDATA%\Mozilla\Firefox\Profiles\*") do call :clean "%%P\cache2"
call :clean "%LOCALAPPDATA%\Microsoft\Windows\INetCache"
call :log "Cleaned browser cache."

echo [4/9] Windows Update downloads...
reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired" >nul 2>&1
if not errorlevel 1 (
    echo       Skipped: restart your PC to finish updates first.
    call :log "Skipped Windows Update cleanup: restart pending."
    goto reports
)
set "WU_WAS="
set "BITS_WAS="
sc query wuauserv | find "RUNNING" >nul && set "WU_WAS=1"
sc query bits | find "RUNNING" >nul && set "BITS_WAS=1"
net stop wuauserv >nul 2>&1
net stop bits >nul 2>&1
call :clean "%SystemRoot%\SoftwareDistribution\Download"
if defined BITS_WAS net start bits >nul 2>&1
if defined WU_WAS net start wuauserv >nul 2>&1
powershell -NoProfile -Command "Delete-DeliveryOptimizationCache -Force" >nul 2>&1
call :log "Cleaned Windows Update downloads."

:reports
echo [5/9] Error reports and crash dumps...
call :clean "%ProgramData%\Microsoft\Windows\WER\ReportArchive"
call :clean "%ProgramData%\Microsoft\Windows\WER\ReportQueue"
call :clean "%LOCALAPPDATA%\CrashDumps"
call :clean "%SystemRoot%\Minidump"
call :log "Cleaned error reports and crash dumps."

echo [6/9] Thumbnail and shader cache...
del /f /q /a "%LOCALAPPDATA%\Microsoft\Windows\Explorer\thumbcache_*.db" >nul 2>&1
del /f /q /a "%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db" >nul 2>&1
call :clean "%LOCALAPPDATA%\D3DSCache"
call :log "Cleaned thumbnail and shader cache."

echo [7/9] Recycle Bin...
choice /c YN /m "Empty Recycle Bin? Files cannot be restored"
if errorlevel 2 (
    call :log "Recycle Bin skipped by user."
    goto deep
)
powershell -NoProfile -Command "Clear-RecycleBin -Force -ErrorAction SilentlyContinue"
call :log "Emptied Recycle Bin."

:deep
echo [8/9] Old Windows update components...
choice /c YN /m "Run deep cleanup? It can take a long time"
if errorlevel 2 (
    call :log "Deep cleanup skipped by user."
    goto startup
)
Dism /Online /Cleanup-Image /StartComponentCleanup
call :log "Deep cleanup done."

:startup
echo [9/9] Startup programs...
powershell -NoProfile -Command "iex ((Get-Content -Raw -Encoding UTF8 $env:SELF) -split ('#PS'+'_START#'))[1]"
call :log "Startup step done."

:done
echo.
echo ========================================
if defined BEFORE (
    for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "$gain=[math]::Max(0,(Get-PSDrive $env:SystemDrive[0]).Free-[double]$env:BEFORE); if($gain -ge 1GB){'{0:N2} GB' -f ($gain/1GB)}else{'{0:N0} MB' -f ($gain/1MB)}"`) do (
        echo Done! Free space gained: %%A
        call :log "Done. Free space gained: %%A"
    )
) else (
    echo Done!
    call :log "Done. Free space gained: unknown."
)
echo Log saved to %LOG%
echo Thanks for using WinSweep
echo ========================================
pause
exit /b

:chromium
call :clean "%~1\Cache"
call :clean "%~1\Code Cache"
call :clean "%~1\GPUCache"
exit /b

rem === Delete the contents of a folder, keep the folder itself ===
:clean
if "%~1"=="" exit /b
if not exist "%~1\" exit /b
del /f /q /a "%~1\*" >nul 2>&1
for /f "delims=" %%D in ('dir /b /a:d "%~1" 2^>nul') do rd /s /q "%~1\%%D" >nul 2>&1
exit /b

:log
echo [%date% %time%] %~1 >> "%LOG%"
exit /b

#PS_PREVIEW#
function Get-FolderSize($paths) {
  $total = 0
  foreach ($p in @($paths)) {
    if ($p -and (Test-Path -LiteralPath $p)) {
      $sum = (Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum
      if ($sum) { $total += $sum }
    }
  }
  return $total
}

$browserPaths = @()
foreach ($root in @(
  "$env:LOCALAPPDATA\Google\Chrome\User Data",
  "$env:LOCALAPPDATA\Microsoft\Edge\User Data",
  "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data")) {
  if (Test-Path -LiteralPath $root) {
    Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | ForEach-Object {
      foreach ($sub in @('Cache', 'Code Cache', 'GPUCache')) {
        $browserPaths += (Join-Path $_.FullName $sub)
      }
    }
  }
}
$firefoxRoot = "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles"
if (Test-Path -LiteralPath $firefoxRoot) {
  Get-ChildItem -LiteralPath $firefoxRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $browserPaths += (Join-Path $_.FullName 'cache2')
  }
}
$browserPaths += "$env:LOCALAPPDATA\Microsoft\Windows\INetCache"

$thumbFiles = @(Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\thumbcache_*.db" -Force -ErrorAction SilentlyContinue) +
              @(Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\iconcache_*.db" -Force -ErrorAction SilentlyContinue)
$thumbSize = ($thumbFiles | Measure-Object Length -Sum).Sum
if (-not $thumbSize) { $thumbSize = 0 }

$items = [ordered]@{
  'User temp files'        = Get-FolderSize "$env:LOCALAPPDATA\Temp"
  'Windows temp files'     = Get-FolderSize "$env:SystemRoot\Temp"
  'Browser cache'          = Get-FolderSize $browserPaths
  'Windows Update downloads' = Get-FolderSize "$env:SystemRoot\SoftwareDistribution\Download"
  'Error reports and dumps' = Get-FolderSize @(
      "$env:ProgramData\Microsoft\Windows\WER\ReportArchive",
      "$env:ProgramData\Microsoft\Windows\WER\ReportQueue",
      "$env:LOCALAPPDATA\CrashDumps",
      "$env:SystemRoot\Minidump")
  'Thumbnail and shader cache' = $thumbSize + (Get-FolderSize "$env:LOCALAPPDATA\D3DSCache")
}

$total = 0
foreach ($name in $items.Keys) {
  $size = $items[$name]
  $total += $size
  '  {0,-28} {1,10:N1} MB' -f $name, ($size / 1MB)
}
'  {0,-28} {1,10:N1} MB' -f 'TOTAL (before Recycle Bin/deep)', ($total / 1MB)
Write-Host '  Recycle Bin and deep cleanup are asked about separately.'

#PS_DEEP#
# Deep scan: report first, then the user chooses green/yellow. Red is never deleted.
$ErrorActionPreference = 'SilentlyContinue'
function Fmt($b) { if (-not $b) { $b = 0 }; if ($b -ge 1GB) { '{0:N2} GB' -f ($b/1GB) } elseif ($b -ge 1MB) { '{0:N1} MB' -f ($b/1MB) } else { '{0:N0} KB' -f ($b/1KB) } }
function Esc($t) { [System.Net.WebUtility]::HtmlEncode([string]$t) }
function DirSize($paths) {
  $t = 0
  foreach ($p in @($paths)) { if ($p -and (Test-Path -LiteralPath $p)) {
    $sum = (Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if ($sum) { $t += $sum } } }
  return $t
}

# GREEN: known junk locations (cache/temp/logs/dumps). Safe to clean.
$green = [ordered]@{
  'App caches (Teams/Slack/Discord/VS Code)' = DirSize @(
    "$env:APPDATA\Microsoft\Teams\Cache", "$env:APPDATA\Slack\Cache",
    "$env:APPDATA\discord\Cache", "$env:APPDATA\Code\Cache", "$env:APPDATA\Code\CachedData")
  'Developer caches (npm/pip/NuGet/Gradle)' = DirSize @(
    "$env:LOCALAPPDATA\npm-cache", "$env:LOCALAPPDATA\pip\cache",
    "$env:USERPROFILE\.nuget\packages", "$env:USERPROFILE\.gradle\caches")
  'Windows logs (CBS/DISM/Panther)' = DirSize @(
    "$env:SystemRoot\Logs\CBS", "$env:SystemRoot\Logs\DISM", "$env:SystemRoot\Panther")
  'Delivery Optimization cache' = DirSize "$env:SystemRoot\SoftwareDistribution\DeliveryOptimization"
}

# RED: report only, never delete from here.
$red = [ordered]@{}
foreach ($f in @('hiberfil.sys','pagefile.sys','swapfile.sys')) {
  $item = Get-Item "$env:SystemDrive\$f" -Force -ErrorAction SilentlyContinue
  if ($item) { $red["$f (system file)"] = $item.Length }
}
$red['Windows.old (previous Windows)'] = DirSize "$env:SystemDrive\Windows.old"
$red['Driver Store (installed drivers)'] = DirSize "$env:SystemRoot\System32\DriverStore\FileRepository"
$redClean = [ordered]@{}; foreach ($k in @($red.Keys)) { if ($red[$k] -gt 0) { $redClean[$k] = $red[$k] } }; $red = $redClean

# YELLOW: user files only. Desktop and installed programs are excluded.
$roots = @('Downloads','Documents','Pictures','Videos','Music') |
  ForEach-Object { Join-Path $env:USERPROFILE $_ } | Where-Object { Test-Path -LiteralPath $_ }
$files = @()
foreach ($r in $roots) {
  $files += Get-ChildItem -LiteralPath $r -Recurse -Force -File -ErrorAction SilentlyContinue |
    Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }
}
$oldCutoff = (Get-Date).AddDays(-90)
$bigFiles = @($files | Where-Object { $_.Length -ge 10MB })
$largeOld = @($bigFiles | Where-Object { $_.Length -ge 50MB -and $_.LastWriteTime -lt $oldCutoff } |
  Sort-Object Length -Descending | Select-Object -First 50)
$installers = @($bigFiles | Where-Object { $_.Extension -in '.exe','.msi','.iso','.zip','.rar','.7z' -and $_.LastWriteTime -lt $oldCutoff } |
  Sort-Object Length -Descending | Select-Object -First 50)

# Duplicates: same size first, then SHA-256 hash, so identical content only.
$dupGroups = @()
$bigFiles | Group-Object Length | Where-Object { $_.Count -gt 1 } | ForEach-Object {
  $_.Group | ForEach-Object {
    $h = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash
    if ($h) { [pscustomobject]@{ Hash=$h; Size=$_.Length; Path=$_.FullName } }
  }
} | Group-Object Hash | Where-Object { $_.Count -gt 1 } | ForEach-Object {
  $size = $_.Group[0].Size
  $dupGroups += [pscustomobject]@{ Size=$size; Count=$_.Count; Wasted=$size*($_.Count-1); Paths=@($_.Group.Path) }
}
$dupGroups = @($dupGroups | Sort-Object Wasted -Descending | Select-Object -First 30)
$dupWasted = ($dupGroups | Measure-Object Wasted -Sum).Sum; if (-not $dupWasted) { $dupWasted = 0 }

$folders = @($files | Group-Object DirectoryName | ForEach-Object {
  [pscustomobject]@{ Folder=$_.Name; Size=($_.Group | Measure-Object Length -Sum).Sum; Count=$_.Count }
} | Where-Object { $_.Size -ge 100MB } | Sort-Object Size -Descending | Select-Object -First 15)

Write-Host ''
Write-Host '--- Deep scan summary ---'
foreach ($k in $green.Keys) { '  [safe]  {0,-42} {1,10}' -f $k, (Fmt $green[$k]) }
foreach ($k in $red.Keys)   { '  [never] {0,-42} {1,10}' -f $k, (Fmt $red[$k]) }
'  [check] {0,-42} {1,10}' -f "Large old user files (top $($largeOld.Count))", (Fmt (($largeOld | Measure-Object Length -Sum).Sum))
'  [check] {0,-42} {1,10}' -f "Old installers/archives (top $($installers.Count))", (Fmt (($installers | Measure-Object Length -Sum).Sum))
'  [check] {0,-42} {1,10}' -f "Duplicate files wasted space", (Fmt $dupWasted)

$report = Join-Path $env:USERPROFILE 'WinSweep-report.html'
$greenTotal = ($green.Values | Measure-Object -Sum).Sum; if (-not $greenTotal) { $greenTotal = 0 }
$yellowTotal = (($largeOld | Measure-Object Length -Sum).Sum); if (-not $yellowTotal) { $yellowTotal = 0 }
$redTotal = ($red.Values | Measure-Object -Sum).Sum; if (-not $redTotal) { $redTotal = 0 }
$maxBar = [math]::Max($greenTotal, [math]::Max($yellowTotal, [math]::Max($dupWasted, 1)))
function Bar($v, $color) { $w = [math]::Max(2, [math]::Round(100 * $v / $maxBar)); "<div class='bar'><div style='width:$w%;background:$color'></div></div>" }
$rows = { param($items) ($items | ForEach-Object { "<tr><td>$(Esc $_.Name)</td><td class='path'>$(Esc $_.DirectoryName)</td><td class='num'>$(Fmt $_.Length)</td><td>$($_.LastWriteTime.ToString('yyyy-MM-dd'))</td></tr>" }) -join "`n" }
$empty = "<tr><td colspan='4' class='empty'>Nothing found here. Nice and clean.</td></tr>"
$html = @"
<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>WinSweep Deep Scan Report</title>
<style>
*{box-sizing:border-box}
body{font-family:'Segoe UI',system-ui,Arial,sans-serif;margin:0;background:#0b1526;color:#e8eef7;line-height:1.55;-webkit-font-smoothing:antialiased}
.wrap{max-width:980px;margin:0 auto;padding:40px 22px 56px}
h1{margin:0 0 8px;font-size:34px;line-height:1.2;letter-spacing:-.01em}
.sub{color:#9db4d4;margin:0 0 30px;font-size:15px}
.cards{display:grid;grid-template-columns:repeat(4,1fr);gap:14px;margin-bottom:22px}
.card{background:#13223c;border:1px solid #24365a;border-radius:14px;padding:18px}
.card .label{font-size:12px;font-weight:600;letter-spacing:.09em;text-transform:uppercase;color:#9db4d4;white-space:nowrap}
.card .value{font-size:30px;font-weight:700;line-height:1.25;margin:8px 0 12px;font-variant-numeric:tabular-nums;white-space:nowrap}
.bar{height:8px;background:#24365a;border-radius:99px;overflow:hidden}.bar div{height:100%;border-radius:99px}
section{background:#101e36;border:1px solid #24365a;border-radius:14px;padding:22px;margin-bottom:16px}
h2{margin:0 0 6px;font-size:19px;line-height:1.35;display:flex;align-items:center;gap:10px}
.hint{color:#9db4d4;margin:0 0 16px;font-size:14px}
table{border-collapse:collapse;width:100%;table-layout:fixed}
th,td{padding:9px 10px;text-align:left;font-size:14px;border-bottom:1px solid #24365a;vertical-align:middle;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
th{color:#9db4d4;font-weight:600;font-size:12px;letter-spacing:.07em;text-transform:uppercase}
tbody tr:last-child td{border-bottom:none}
.num{text-align:right;font-weight:600;font-variant-numeric:tabular-nums}
.path{color:#9db4d4;font-family:Consolas,'Courier New',monospace;font-size:13px}
.empty{color:#9db4d4;text-align:center;padding:20px}
.dot{flex:0 0 auto;width:11px;height:11px;border-radius:50%}
.g{background:#34d399}.y{background:#fbbf24}.r{background:#f87171}.b{background:#60a5fa}
footer{margin-top:34px;padding-top:22px;border-top:1px solid #24365a;display:flex;align-items:center;justify-content:space-between;gap:16px;flex-wrap:wrap;font-size:14px;color:#c7d4e8}
footer .name{color:#f59e0b;font-weight:600}
footer .links{display:flex;gap:10px;flex-wrap:wrap}
footer a{display:inline-flex;align-items:center;gap:7px;color:#e8eef7;text-decoration:none;border:1px solid #33496f;border-radius:99px;padding:7px 16px;font-size:14px;background:#13223c}
footer a:hover{border-color:#f59e0b;color:#f59e0b}
footer svg{width:16px;height:16px;flex:0 0 auto}
@media(max-width:760px){.cards{grid-template-columns:repeat(2,1fr)}.path{display:none}h1{font-size:28px}}
</style></head><body><div class="wrap">
<h1>WinSweep Deep Scan</h1>
<p class="sub">Generated $(Get-Date -Format 'yyyy-MM-dd HH:mm') &middot; Desktop and installed programs excluded &middot; Red items are never deleted</p>
<div class="cards">
<div class="card"><div class="label"><span class="dot g"></span> Safe to clean</div><div class="value">$(Fmt $greenTotal)</div>$(Bar $greenTotal '#34d399')</div>
<div class="card"><div class="label"><span class="dot y"></span> Check first</div><div class="value">$(Fmt $yellowTotal)</div>$(Bar $yellowTotal '#fbbf24')</div>
<div class="card"><div class="label"><span class="dot b"></span> Duplicate waste</div><div class="value">$(Fmt $dupWasted)</div>$(Bar $dupWasted '#60a5fa')</div>
<div class="card"><div class="label"><span class="dot r"></span> Never delete</div><div class="value">$(Fmt $redTotal)</div>$(Bar $redTotal '#f87171')</div>
</div>
<section><h2><span class="dot g"></span>Safe to clean</h2><p class="hint">Cache and logs. They rebuild themselves when needed.</p>
<table><colgroup><col style='width:75%'><col style='width:25%'></colgroup><tr><th>Category</th><th class="num">Size</th></tr>
$(($green.Keys | ForEach-Object { "<tr><td>$(Esc $_)</td><td class='num'>$(Fmt $green[$_])</td></tr>" }) -join "`n")</table></section>
<section><h2><span class="dot b"></span>Largest folders</h2><p class="hint">Your biggest folders (100 MB and up), so you can see where the space actually lives.</p>
<table><colgroup><col style='width:64%'><col style='width:14%'><col style='width:22%'></colgroup><tr><th>Folder</th><th class="num">Files</th><th class="num">Size</th></tr>
$(if ($folders.Count) { ($folders | ForEach-Object { "<tr><td class='path'>$(Esc $_.Folder)</td><td class='num'>$($_.Count)</td><td class='num'>$(Fmt $_.Size)</td></tr>" }) -join "`n" } else { $empty })</table></section>
<section><h2><span class="dot y"></span>Check first: large old files</h2><p class="hint">50 MB and up, untouched for 90+ days. Your files, your call.</p>
<table><colgroup><col style='width:34%'><col style='width:34%'><col style='width:14%'><col style='width:18%'></colgroup><tr><th>File</th><th>Folder</th><th class="num">Size</th><th>Last modified</th></tr>
$(if ($largeOld.Count) { & $rows $largeOld } else { $empty })</table></section>
<section><h2><span class="dot y"></span>Check first: old installers and archives</h2><p class="hint">Setup files and archives untouched for 90+ days.</p>
<table><colgroup><col style='width:34%'><col style='width:34%'><col style='width:14%'><col style='width:18%'></colgroup><tr><th>File</th><th>Folder</th><th class="num">Size</th><th>Last modified</th></tr>
$(if ($installers.Count) { & $rows $installers } else { $empty })</table></section>
<section><h2><span class="dot b"></span>Duplicate files</h2><p class="hint">Identical content by SHA-256 hash. Wasted space: <b>$(Fmt $dupWasted)</b></p>
$(if ($dupGroups.Count) { ($dupGroups | ForEach-Object { "<p><b>$(Fmt $_.Size) &times; $($_.Count)</b> (wasted $(Fmt $_.Wasted))<br><span class='path'>" + (($_.Paths | ForEach-Object { Esc $_ }) -join '<br>') + '</span></p>' }) -join "`n" } else { "<p class='empty'>No duplicates found. Nice and clean.</p>" })</section>
<section><h2><span class="dot r"></span>Never delete from here</h2><p class="hint">System files and drivers. Shown so you know where the space is, never touched.</p>
<table><colgroup><col style='width:75%'><col style='width:25%'></colgroup><tr><th>Item</th><th class="num">Size</th></tr>
$(($red.Keys | ForEach-Object { "<tr><td>$(Esc $_)</td><td class='num'>$(Fmt $red[$_])</td></tr>" }) -join "`n")</table></section>
<footer><div>Built by <span class="name">Mohamed Ashraf</span></div>
<div class="links">
<a href="https://portfolio-updated-tcsz.vercel.app/" target="_blank" rel="noopener"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><path d="M2 12h20M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>Portfolio</a>
<a href="https://github.com/MohamedAshraf366/WinSweep" target="_blank" rel="noopener"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 .5C5.73.5.5 5.73.5 12a11.5 11.5 0 0 0 7.86 10.94c.58.1.79-.25.79-.56v-2c-3.2.7-3.88-1.36-3.88-1.36-.53-1.36-1.3-1.72-1.3-1.72-1.06-.72.08-.7.08-.7 1.17.08 1.78 1.2 1.78 1.2 1.04 1.78 2.74 1.27 3.4.97.11-.76.41-1.27.74-1.56-2.55-.29-5.24-1.28-5.24-5.7 0-1.26.45-2.29 1.19-3.1-.12-.29-.52-1.46.11-3.05 0 0 .97-.31 3.18 1.18a11.05 11.05 0 0 1 5.8 0c2.2-1.49 3.17-1.18 3.17-1.18.63 1.59.23 2.76.11 3.05.74.81 1.19 1.84 1.19 3.1 0 4.43-2.7 5.4-5.26 5.69.42.36.79 1.08.79 2.18v3.23c0 .31.21.67.8.56A11.5 11.5 0 0 0 23.5 12C23.5 5.73 18.27.5 12 .5Z"/></svg>GitHub</a>
<a href="https://www.linkedin.com/in/mohamed-ashraf-497a13170" target="_blank" rel="noopener"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M20.45 20.45h-3.55v-5.57c0-1.33-.02-3.04-1.85-3.04-1.85 0-2.13 1.45-2.13 2.94v5.67H9.36V9h3.41v1.56h.05c.47-.9 1.63-1.85 3.36-1.85 3.6 0 4.27 2.37 4.27 5.45v6.29ZM5.34 7.43a2.06 2.06 0 1 1 0-4.12 2.06 2.06 0 0 1 0 4.12ZM7.12 20.45H3.56V9h3.56v11.45ZM22.22 0H1.77C.79 0 0 .77 0 1.72v20.56C0 23.23.79 24 1.77 24h20.45c.98 0 1.78-.77 1.78-1.72V1.72C24 .77 23.2 0 22.22 0Z"/></svg>LinkedIn</a>
</div></footer>
</div></body></html>
"@
Set-Content -LiteralPath $report -Value $html -Encoding UTF8
Write-Host "  Full report: $report"
$a = Read-Host 'Open the report now? (Y/N)'
if ($a -eq 'Y') { Start-Process $report }

# GREEN choice
$greenPaths = @(
  "$env:APPDATA\Microsoft\Teams\Cache", "$env:APPDATA\Slack\Cache",
  "$env:APPDATA\discord\Cache", "$env:APPDATA\Code\Cache", "$env:APPDATA\Code\CachedData",
  "$env:LOCALAPPDATA\npm-cache", "$env:LOCALAPPDATA\pip\cache",
  "$env:USERPROFILE\.nuget\packages", "$env:USERPROFILE\.gradle\caches",
  "$env:SystemRoot\Logs\CBS", "$env:SystemRoot\Logs\DISM", "$env:SystemRoot\Panther")
$greenTotal = ($green.Values | Measure-Object -Sum).Sum
$a = Read-Host "Clean GREEN safe cache/logs ($(Fmt $greenTotal))? (Y/N)"
if ($a -eq 'Y') {
  foreach ($p in $greenPaths) {
    if (Test-Path -LiteralPath $p) {
      Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue
  Write-Host 'GREEN cleaned. Locked/in-use files were skipped.'
} else { Write-Host 'GREEN skipped.' }

# YELLOW choice: numbered list, user picks
$yellow = @(@($largeOld) + @($installers) | Sort-Object FullName -Unique | Sort-Object Length -Descending)
if ($yellow.Count -gt 0) {
  Write-Host ''
  Write-Host 'YELLOW files (your files - only deleted if you pick them):'
  for ($n = 0; $n -lt $yellow.Count; $n++) {
    Write-Host (" {0}. {1,10}  {2}" -f ($n + 1), (Fmt $yellow[$n].Length), $yellow[$n].FullName)
  }
  $a = Read-Host 'Numbers to delete (example: 1,3), A = all, Enter = skip'
  if ($a -eq 'A') { $pick = $yellow }
  elseif ($a) {
    $nums = $a -split '[, ]+'
    $pick = @(for ($n = 0; $n -lt $yellow.Count; $n++) { if ($nums -contains "$($n + 1)") { $yellow[$n] } })
  } else { $pick = @() }
  foreach ($f in $pick) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
  if ($pick.Count -gt 0) { Write-Host "Deleted $($pick.Count) YELLOW file(s)." } else { Write-Host 'YELLOW skipped.' }
}

# Duplicates choice: keep the newest copy in each group
if ($dupGroups.Count -gt 0) {
  $a = Read-Host "Delete duplicate copies, keeping the newest of each ($(Fmt $dupWasted) wasted)? (Y/N)"
  if ($a -eq 'Y') {
    $removed = 0
    foreach ($g in $dupGroups) {
      $copies = @($g.Paths | ForEach-Object { Get-Item -LiteralPath $_ -ErrorAction SilentlyContinue } |
        Sort-Object LastWriteTime -Descending)
      foreach ($c in ($copies | Select-Object -Skip 1)) {
        Remove-Item -LiteralPath $c.FullName -Force -ErrorAction SilentlyContinue; $removed++
      }
    }
    Write-Host "Deleted $removed duplicate copie(s), newest kept."
  } else { Write-Host 'Duplicates skipped.' }
}

Write-Host 'RED items were not touched (system files/drivers).'

#PS_START#
$running = (Get-Process).ProcessName
$shell = New-Object -ComObject WScript.Shell
$cv = 'Software\Microsoft\Windows\CurrentVersion'
$ok = "$cv\Explorer\StartupApproved"
$items = @()

foreach ($s in @(
  @("HKCU:\$cv\Run", "HKCU:\$ok\Run"),
  @("HKLM:\$cv\Run", "HKLM:\$ok\Run"),
  @("HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run", "HKLM:\$ok\Run32"))) {
  $key = Get-Item $s[0] -ErrorAction SilentlyContinue
  if ($key) { foreach ($n in $key.GetValueNames()) {
    if ($n) { $items += @{ Name = $n; Cmd = [string]$key.GetValue($n); Flag = $s[1] } } } }
}

foreach ($f in @(@('Startup', 'HKCU:'), @('CommonStartup', 'HKLM:'))) {
  Get-ChildItem ([Environment]::GetFolderPath($f[0])) -Filter *.lnk -ErrorAction SilentlyContinue | ForEach-Object {
    $l = $shell.CreateShortcut($_.FullName)
    $items += @{ Name = $_.Name; Cmd = '"' + $l.TargetPath + '" ' + $l.Arguments; Flag = "$($f[1])\$ok\StartupFolder" } }
}

$off = @()
foreach ($i in $items) {
  $cmd = [Environment]::ExpandEnvironmentVariables($i.Cmd)
  if ($cmd -notmatch '\.exe') { continue }
  # keep Windows components and anything that is running now
  if ($cmd -like "*$env:SystemRoot\*" -or $cmd -like '*Windows Defender*') { continue }
  if ($running | Where-Object { $cmd -match ('(^|[\\/" =])' + [regex]::Escape($_) + '\.exe') }) { continue }
  $state = (Get-ItemProperty $i.Flag -ErrorAction SilentlyContinue).($i.Name)
  if ($state -and ($state[0] % 2)) { continue }
  $off += $i
}

if (-not $off) { Write-Host 'Nothing to disable.'; return }
Write-Host 'These startup programs are not running now:'
for ($n = 0; $n -lt $off.Count; $n++) { Write-Host " $($n + 1). $($off[$n].Name)" }
$a = Read-Host 'Numbers to disable (example: 1,3), A = all, Enter = skip'
if ($a -ne 'A') {
  $pick = $a -split '[, ]+'
  $off = @(for ($n = 0; $n -lt $off.Count; $n++) { if ($pick -contains "$($n + 1)") { $off[$n] } })
}
if (-not $off) { return }
foreach ($i in $off) {
  if (-not (Test-Path $i.Flag)) { New-Item $i.Flag -Force | Out-Null }
  $bytes = [byte[]](@(3,0,0,0) + [BitConverter]::GetBytes((Get-Date).ToFileTime()))
  New-ItemProperty $i.Flag -Name $i.Name -PropertyType Binary -Value $bytes -Force | Out-Null
}
Write-Host 'Disabled. You can enable them again from Task Manager > Startup.'
