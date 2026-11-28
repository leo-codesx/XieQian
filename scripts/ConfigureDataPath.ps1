# 撷签 · 机房防还原数据目录配置器
# 用法：直接双击（推荐由“启动撷签.bat”/桌面“撷签（防还原启动）”自动调用）。
# 只写当前用户注册表 HKCU，无需管理员权限。
#
# 说明：Windows PowerShell 5.1 默认 STA 线程，FolderBrowserDialog 可正常弹出；
# 若用 PowerShell 7 手动运行，请加 -STA 参数。

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$AppName = '撷签'
$RegPath = 'HKCU:\Software\XieQian'
$DefaultPath = 'D:\XieQianData'
$FallbackPath = Join-Path $env:USERPROFILE 'XieQianData'

function Show-Message([string]$Text, [string]$Title = $AppName, [int]$Icon = 64) {
    [System.Windows.Forms.MessageBox]::Show($Text, $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]$Icon) | Out-Null
}

function Test-WritableDirectory([string]$Path) {
    try {
        if (-not (Test-Path -LiteralPath $Path)) {
            New-Item -ItemType Directory -Path $Path -Force -ErrorAction Stop | Out-Null
        }
        $probe = Join-Path $Path ('.xieqian_probe_' + [Guid]::NewGuid().ToString('N') + '.tmp')
        Set-Content -LiteralPath $probe -Value 'xieqian-write-probe' -Encoding ASCII -ErrorAction Stop
        Remove-Item -LiteralPath $probe -Force -ErrorAction Stop
        return $true
    } catch {
        return $false
    }
}

# 默认推荐 D:\XieQianData；没有 D 盘时退回用户目录，避免在只有 C 盘的机器上直接报错
$initialPath = if ([System.IO.Directory]::Exists('D:\')) { $DefaultPath } else { $FallbackPath }
if (-not (Test-Path -LiteralPath $initialPath)) {
    New-Item -ItemType Directory -Path $initialPath -Force -ErrorAction SilentlyContinue | Out-Null
}

$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
$dialog.Description = '请选择撷签的数据存储目录（建议 D 盘或 E 盘等非系统盘，例如 D:\XieQianData）'
$dialog.ShowNewFolderButton = $true
$dialog.SelectedPath = $initialPath

while ($true) {
    if ($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        Show-Message '已取消配置。下次启动撷签时仍会再次提示选择数据目录。' $AppName 48
        exit 1
    }

    $selected = $dialog.SelectedPath
    if ([string]::IsNullOrWhiteSpace($selected)) {
        continue
    }

    # 必须真实写一个临时文件再删掉，避免还原卡/只读目录“看起来能选、实际不可写”
    if (-not (Test-WritableDirectory $selected)) {
        Show-Message ("目录不可写：{0}`n`n请换一个位置，或检查该目录是否被还原卡/权限保护。" -f $selected) $AppName 16
        continue
    }

    try {
        if (-not (Test-Path -LiteralPath $RegPath)) {
            New-Item -Path $RegPath -Force -ErrorAction Stop | Out-Null
        }
        # 与 C++ 端 QSettings 读取的是同一个键：HKCU\Software\XieQian\DataPath
        New-ItemProperty -Path $RegPath -Name 'DataPath' -Value $selected `
            -PropertyType String -Force -ErrorAction Stop | Out-Null
    } catch {
        Show-Message ("写入注册表失败：{0}`n`n请确认当前用户有注册表写入权限。" -f $_.Exception.Message) $AppName 16
        continue
    }

    Show-Message ("配置成功！现在可以启动撷签了。`n`n数据目录：{0}`n`n以后请从桌面“撷签（防还原启动）”进入。" -f $selected) $AppName 64
    exit 0
}
