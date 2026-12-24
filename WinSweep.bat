@echo off
setlocal
set "SELF=%~f0"
set "VERSION=1.3"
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
powershell -NoProfile -Command "iex (((Get-Content -Raw $env:SELF) -split ('#PS'+'_PREVIEW#'))[1] -split ('#PS'+'_DEEP#'))[0]"
echo.
choice /c YN /m "Run deep scan first (you choose what to clean after)"
if not errorlevel 2 (
    echo Deep scanning unused and duplicate files, this can take a few minutes...
    powershell -NoProfile -Command "iex (((Get-Content -Raw $env:SELF) -split ('#PS'+'_DEEP#'))[1] -split ('#PS'+'_START#'))[0]"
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
powershell -NoProfile -Command "iex ((Get-Content -Raw $env:SELF) -split ('#PS'+'_START#'))[1]"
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
    Where-Object { $_.Length -ge 10MB -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) }
}
$oldCutoff = (Get-Date).AddDays(-90)
$largeOld = @($files | Where-Object { $_.Length -ge 50MB -and $_.LastWriteTime -lt $oldCutoff } |
  Sort-Object Length -Descending | Select-Object -First 50)
$installers = @($files | Where-Object { $_.Extension -in '.exe','.msi','.iso','.zip','.rar','.7z' -and $_.LastWriteTime -lt $oldCutoff } |
  Sort-Object Length -Descending | Select-Object -First 50)

# Duplicates: same size first, then SHA-256 hash, so identical content only.
$dupGroups = @()
$files | Group-Object Length | Where-Object { $_.Count -gt 1 } | ForEach-Object {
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

Write-Host ''
Write-Host '--- Deep scan summary ---'
foreach ($k in $green.Keys) { '  [safe]  {0,-42} {1,10}' -f $k, (Fmt $green[$k]) }
foreach ($k in $red.Keys)   { '  [never] {0,-42} {1,10}' -f $k, (Fmt $red[$k]) }
'  [check] {0,-42} {1,10}' -f "Large old user files (top $($largeOld.Count))", (Fmt (($largeOld | Measure-Object Length -Sum).Sum))
'  [check] {0,-42} {1,10}' -f "Old installers/archives (top $($installers.Count))", (Fmt (($installers | Measure-Object Length -Sum).Sum))
'  [check] {0,-42} {1,10}' -f "Duplicate files wasted space", (Fmt $dupWasted)

$report = Join-Path $env:USERPROFILE 'WinSweep-report.html'
$rows = { param($items) ($items | ForEach-Object { "<tr><td>$(Esc $_.FullName)</td><td>$(Fmt $_.Length)</td><td>$($_.LastWriteTime.ToString('yyyy-MM-dd'))</td></tr>" }) -join "`n" }
$html = @"
<!DOCTYPE html><html><head><meta charset="utf-8"><title>WinSweep Deep Scan</title>
<style>body{font-family:Segoe UI,Arial;margin:32px;color:#16233a}table{border-collapse:collapse;width:100%;margin:12px 0 28px}td,th{border:1px solid #ccd6e4;padding:6px 10px;text-align:left;font-size:14px}th{background:#eef3fb}.safe{color:#0a7d4f}.check{color:#b26a00}.never{color:#b00020}</style></head><body>
<h1>WinSweep Deep Scan</h1><p>Desktop and installed programs were excluded. Red items are never deleted.</p>
<h2 class="safe">Safe to clean</h2><table><tr><th>Category</th><th>Size</th></tr>
$(($green.Keys | ForEach-Object { "<tr><td>$(Esc $_)</td><td>$(Fmt $green[$_])</td></tr>" }) -join "`n")</table>
<h2 class="check">Check first: large old user files</h2><table><tr><th>File</th><th>Size</th><th>Last modified</th></tr>
$(& $rows $largeOld)</table>
<h2 class="check">Check first: old installers and archives</h2><table><tr><th>File</th><th>Size</th><th>Last modified</th></tr>
$(& $rows $installers)</table>
<h2 class="check">Duplicate files (wasted: $(Fmt $dupWasted))</h2>
$(($dupGroups | ForEach-Object { "<p><b>$(Fmt $_.Size) x $($_.Count)</b> (wasted $(Fmt $_.Wasted))<br>" + (($_.Paths | ForEach-Object { Esc $_ }) -join '<br>') + '</p>' }) -join "`n")
<h2 class="never">Never delete from here</h2><table><tr><th>Item</th><th>Size</th></tr>
$(($red.Keys | ForEach-Object { "<tr><td>$(Esc $_)</td><td>$(Fmt $red[$_])</td></tr>" }) -join "`n")</table>
</body></html>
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
