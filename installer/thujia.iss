; Thujia Windows installer. Compiled by scripts/pack-windows.ps1 (ISCC).
;
; Required /D defines:
;   MyAppVersion   e.g. 1.4.0
;   SrcDir         portable folder (thujia.exe + sidecars)
;   OutDir         directory for the setup exe (usually dist/<ver>/)
#ifndef MyAppVersion
  #error MyAppVersion must be passed via /DMyAppVersion=
#endif
#ifndef MyAppVersionInfo
  #define MyAppVersionInfo MyAppVersion + ".0"
#endif
#ifndef SrcDir
  #error SrcDir must be passed via /DSrcDir=
#endif
#ifndef OutDir
  #error OutDir must be passed via /DOutDir=
#endif

#define MyAppName "Thujia"
#define MyAppPublisher "com.vpnmastery"

[Setup]
AppId={{B8E4D21A-6F3C-4A91-9E47-2C5D8F1A0B36}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppCopyright=Copyright (C) 2026 {#MyAppPublisher}
VersionInfoVersion={#MyAppVersionInfo}
VersionInfoProductName={#MyAppName}
VersionInfoProductVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoCopyright=Copyright (C) 2026 {#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableWelcomePage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
UsePreviousAppDir=yes
AllowNoIcons=yes
OutputDir={#OutDir}
OutputBaseFilename=thujia-{#MyAppVersion}-windows-x64-setup
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\thujia.exe
UninstallDisplayName={#MyAppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=admin
MinVersion=10.0
CloseApplications=yes
CloseApplicationsFilter=*.exe
RestartApplications=no
UsedUserAreasWarning=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
Source: "{#SrcDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
Source: "uninstall-cleanup.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\thujia.exe"

[Run]
Filename: "{app}\thujia.exe"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent runasoriginaluser

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  ResultCode: Integer;
begin
  if CurUninstallStep = usUninstall then
    Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
      '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\uninstall-cleanup.ps1') +
      '" -InstallDir "' + ExpandConstant('{app}') + '"', '', SW_HIDE,
      ewWaitUntilTerminated, ResultCode);
end;
