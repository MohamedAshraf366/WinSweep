@echo off
setlocal
set "SELF=%~f0"
set "VERSION=1.1"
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
powershell -NoProfile -Command "iex (((Get-Content -Raw $env:SELF) -split ('#PS'+'_PREVIEW#'))[1] -split ('#PS'+'_START#'))[0]"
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
