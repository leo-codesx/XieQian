#define MyAppName "撷签"
#define MyAppFullName "撷签 XieQian"
#define MyAppVersion "1.2.7"
#define MyAppPublisher "XieQian"
#define MyAppExeName "XieQian.exe"

[Setup]
AppId={{16AD439B-0142-4C04-85FC-28C98CC55920}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppFullName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\XieQian
DefaultGroupName={#MyAppName}
DisableWelcomePage=yes
DisableDirPage=no
DisableProgramGroupPage=yes
DisableReadyPage=yes
OutputDir=installer-output
OutputBaseFilename=XieQian-Setup-{#MyAppVersion}
SetupIconFile=assets\app.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppFullName} {#MyAppVersion}
Compression=lzma2
SolidCompression=yes
; 标准现代向导：不进 Setup 目录之外的定制皮肤，也不接管任何 Win32 窗口消息。
; 纯白背景由 [Code] 里的 WizardForm 颜色设置完成，按钮与布局全部用 Inno 默认实现。
WizardStyle=modern
WizardImageBackColor=clWhite
WizardSmallImageBackColor=clWhite
; 默认仍以管理员安装到 Program Files；受限账户可在向导里改成“仅为我安装”，
; 避免机房 / 无管理员权限的电脑上安装直接失败。
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; 覆盖升级时先请求关闭正在运行的撷签，避免 exe 被占用导致替换失败
CloseApplications=yes
RestartApplications=no
UsePreviousAppDir=yes
SetupLogging=yes

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加任务："

[Files]
Source: "deploy\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "*.pdb,*.ilk,*.exp,*.lib"
; 机房防还原启动体系：配置脚本 + 隐藏壳启动器，随安装包一起部署到 {app}\scripts
Source: "scripts\ConfigureDataPath.ps1"; DestDir: "{app}\scripts"; Flags: ignoreversion
Source: "scripts\启动撷签.bat"; DestDir: "{app}\scripts"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"
Name: "{group}\卸载 {#MyAppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\{#MyAppExeName}"; Tasks: desktopicon
; 防还原启动：快捷方式以最小化方式拉起 BAT，BAT 内部再用隐藏 PowerShell 完成
; 注册表校验 / 目录配置 / 启动，因此不会在桌面上驻留黑框。
Name: "{group}\撷签（防还原启动）"; Filename: "{app}\scripts\启动撷签.bat"; WorkingDir: "{app}"; IconFilename: "{app}\{#MyAppExeName}"; Flags: runminimized
Name: "{autodesktop}\撷签（防还原启动）"; Filename: "{app}\scripts\启动撷签.bat"; WorkingDir: "{app}"; IconFilename: "{app}\{#MyAppExeName}"; Flags: runminimized

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "运行 {#MyAppName}"; Flags: nowait postinstall skipifsilent

[Code]
var
  DataDirPage: TInputDirWizardPage;

procedure InitializeWizard;
begin
  // 在“选择目标位置”页之后，新增“选择数据存储位置”页
  DataDirPage := CreateInputDirPage(wpSelectDir,
    '选择数据存储位置', '您希望将名单和历史记录保存在哪里？',
    '若在带有还原卡的机房使用，请务必选择 D 盘或 E 盘等非系统盘，否则重启后名单将丢失。',
    False, '');
  DataDirPage.Add('数据存储目录:');
  DataDirPage.Values[0] := ExpandConstant('{localappdata}\XieQian');

  // 纯白背景，其余保持 Inno Setup 默认的现代向导布局与按钮。
  // 这里只改颜色属性，不做任何窗口样式改写、子类化或消息钩子，
  // 因此不会和 DPI 缩放、系统主题或后续 Inno 版本打架。
  WizardForm.Color := clWhite;
  WizardForm.WelcomePage.Color := clWhite;
  WizardForm.InnerPage.Color := clWhite;
  WizardForm.SelectDirPage.Color := clWhite;
  WizardForm.SelectTasksPage.Color := clWhite;
  WizardForm.InstallingPage.Color := clWhite;
  WizardForm.FinishedPage.Color := clWhite;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
  begin
    if DataDirPage.Values[0] <> '' then
      RegWriteStringValue(HKCU, 'Software\XieQian', 'DataPath', DataDirPage.Values[0]);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    // 卸载时清理注册表，但不删除用户的数据文件（保护数据）
    RegDeleteKeyIfEmpty(HKCU, 'Software\XieQian');
  end;
end;
