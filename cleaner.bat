@echo off
setlocal
set "SELF=%~f0"
title WinSweep - by iTHiTech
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

echo ========================================
echo   WINSWEEP - by iTHiTech
echo ========================================
echo.
echo This will delete temporary files and browser cache.
choice /c YN /m "Start cleaning"
if errorlevel 2 exit /b
echo.
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "(Get-PSDrive $env:SystemDrive[0]).Free"`) do set "BEFORE=%%A"

echo [1/8] User temp files...
call :clean "%LOCALAPPDATA%\Temp"

echo [2/8] Windows temp files...
call :clean "%SystemRoot%\Temp"

echo [3/8] Browser cache (Chrome, Edge, Brave, Firefox)...
for /d %%P in ("%LOCALAPPDATA%\Google\Chrome\User Data\*") do call :chromium "%%P"
for /d %%P in ("%LOCALAPPDATA%\Microsoft\Edge\User Data\*") do call :chromium "%%P"
for /d %%P in ("%LOCALAPPDATA%\BraveSoftware\Brave-Browser\User Data\*") do call :chromium "%%P"
for /d %%P in ("%LOCALAPPDATA%\Mozilla\Firefox\Profiles\*") do call :clean "%%P\cache2"
call :clean "%LOCALAPPDATA%\Microsoft\Windows\INetCache"

echo [4/8] Windows Update downloads...
reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired" >nul 2>&1
if not errorlevel 1 (
    echo       Skipped: restart your PC to finish updates first.
    goto reports
)
net stop wuauserv >nul 2>&1
net stop bits >nul 2>&1
call :clean "%SystemRoot%\SoftwareDistribution\Download"
net start bits >nul 2>&1
net start wuauserv >nul 2>&1
powershell -NoProfile -Command "Delete-DeliveryOptimizationCache -Force" >nul 2>&1

:reports
echo [5/8] Error reports and crash dumps...
call :clean "%ProgramData%\Microsoft\Windows\WER\ReportArchive"
call :clean "%ProgramData%\Microsoft\Windows\WER\ReportQueue"
call :clean "%LOCALAPPDATA%\CrashDumps"
call :clean "%SystemRoot%\Minidump"

echo [6/8] Recycle Bin...
choice /c YN /m "Empty Recycle Bin? Files cannot be restored"
if errorlevel 2 goto deep
powershell -NoProfile -Command "Clear-RecycleBin -Force -ErrorAction SilentlyContinue"

:deep
echo [7/8] Old Windows update components...
choice /c YN /m "Run deep cleanup? It can take a long time"
if errorlevel 2 goto startup
Dism /Online /Cleanup-Image /StartComponentCleanup

:startup
echo [8/8] Startup programs...
powershell -NoProfile -Command "iex ((Get-Content -Raw $env:SELF) -split ('#PS'+'_START#'))[1]"

:done
echo.
echo ========================================
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "[math]::Round(((Get-PSDrive $env:SystemDrive[0]).Free - [double]$env:BEFORE) / 1MB)"`) do echo Done! Free space gained: %%A MB
echo Thanks for using iTHiTech Cleaner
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