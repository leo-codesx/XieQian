@echo off
rem ============================================================
rem  撷签 · 防还原启动器（外层壳）
rem  1) 先检查 HKCU\Software\XieQian\DataPath 是否存在且可写；
rem  2) 无效则调用 ConfigureDataPath.ps1 让用户选择非系统盘目录；
rem  3) 配置脚本结束后，静默启动 XieQian.exe。
rem  所有判断/配置/启动都在 -WindowStyle Hidden 的 PowerShell 中进行，
rem  因此不会常驻黑框；安装包创建的快捷方式还会以最小化方式拉起本文件。
rem ============================================================
setlocal
chcp 65001 >nul 2>&1

set "ROOT=%~dp0"
rem 安装包把本文件放在 {app}\scripts，主程序在上一级；兼容直接放在一起的绿色版
set "APP=%ROOT%XieQian.exe"
if not exist "%APP%" set "APP=%ROOT%..\XieQian.exe"
set "CONFIG=%ROOT%ConfigureDataPath.ps1"

if not exist "%APP%" (
    powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show('找不到 XieQian.exe，请重新安装撷签。','撷签',0,16) | Out-Null"
    exit /b 1
)

if not exist "%CONFIG%" (
    rem 配置脚本缺失时不要挡住主程序启动
    start "" "%APP%"
    exit /b 0
)

rem 1) 隐藏 PowerShell 校验：注册表存在 + 目录存在 + 实写探针成功 => exit 0，否则 exit 1
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$reg='HKCU:\Software\XieQian'; $ok=$false; try { $p=(Get-ItemProperty -LiteralPath $reg -Name DataPath -ErrorAction Stop).DataPath; if ($p -and (Test-Path -LiteralPath $p -PathType Container)) { $probe=Join-Path $p ('.xq_probe_'+[Guid]::NewGuid().ToString('N')+'.tmp'); try { Set-Content -LiteralPath $probe -Value 'ok' -ErrorAction Stop; Remove-Item -LiteralPath $probe -Force -ErrorAction Stop; $ok=$true } catch { } } } catch { }; if ($ok) { exit 0 } else { exit 1 }"

if errorlevel 1 (
    rem 2) 无效：唤起图形化配置脚本，等待用户完成后再继续启动
    powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%CONFIG%"
)

rem 3) 静默启动主程序（隐藏壳不做任何等待，避免占用控制台）
start "" "%APP%"

endlocal
exit /b 0
