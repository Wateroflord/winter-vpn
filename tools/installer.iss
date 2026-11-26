; Установщик Winter VPN для Windows (Inno Setup 6).
; Приложение ставится в профиль пользователя (как остальные приложения Winter — так их видит хаб).
; Движок (служба WinterVPN) ставится в Program Files одним запросом Windows «Разрешить вносить изменения?»
; — только при первой установке и когда в обновлении новый движок.
#define BuildNo GetEnv("BUILD_NO")
#if BuildNo == ""
  #define BuildNo "0"
#endif

[Setup]
AppId={{2D7E6830-68F9-413B-9D5B-DE1B041F7366}
AppName=Winter VPN
AppVersion=1.0.{#BuildNo}
AppPublisher=Winter Hub
UninstallDisplayName=Winter VPN
DefaultDirName={localappdata}\Programs\Winter VPN
DisableDirPage=yes
DefaultGroupName=Winter VPN
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\dist
OutputBaseFilename=Winter-VPN-Setup
Compression=lzma2
SolidCompression=yes
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\winter_vpn.exe
CloseApplications=force
RestartApplications=no
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "Значок на рабочем столе"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "vpn-setup.cmd"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\Winter VPN"; Filename: "{app}\winter_vpn.exe"
Name: "{group}\Удалить Winter VPN"; Filename: "{uninstallexe}"
Name: "{userdesktop}\Winter VPN"; Filename: "{app}\winter_vpn.exe"; Tasks: desktopicon

[Registry]
; Ссылки wintervpn://join?key=... (приглашение) и wintervpn://open открывают Winter VPN.
Root: HKCU; Subkey: "Software\Classes\wintervpn"; ValueType: string; ValueName: ""; ValueData: "URL:Winter VPN"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\wintervpn"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\wintervpn\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: """{app}\winter_vpn.exe"",0"
Root: HKCU; Subkey: "Software\Classes\wintervpn\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\winter_vpn.exe"" ""%1"""

[Run]
Filename: "{app}\winter_vpn.exe"; Description: "Открыть Winter VPN"; Flags: nowait postinstall skipifsilent

[Code]
const
  RegKey = 'Software\Winter VPN';

function EngineVersion(): String;
var
  S: AnsiString;
begin
  Result := '';
  if LoadStringFromFile(ExpandConstant('{app}\engine\VERSION.txt'), S) then
    Result := Trim(String(S));
end;

function ServiceInstalled(): Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\sc.exe'), 'query WinterVPN', '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Ver, Done: String;
  Code: Integer;
begin
  if CurStep <> ssPostInstall then
    Exit;
  Ver := EngineVersion();
  // Движок не менялся и служба на месте — второй раз права администратора не спрашиваем.
  if ServiceInstalled() and RegQueryStringValue(HKCU, RegKey, 'EngineDone', Done) and (Done = Ver) then
    Exit;
  if ShellExec('runas', ExpandConstant('{app}\vpn-setup.cmd'), 'install', ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0) then
    RegWriteStringValue(HKCU, RegKey, 'EngineDone', Ver)
  else if not WizardSilent then
    MsgBox('Не получилось установить службу Winter VPN (код ' + IntToStr(Code) + ').' + #13#10 +
      'Открой Winter VPN и нажми «Починить» — Windows спросит разрешение ещё раз.', mbError, MB_OK);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Code: Integer;
begin
  if CurUninstallStep = usUninstall then
  begin
    if ServiceInstalled() then
      ShellExec('runas', ExpandConstant('{app}\vpn-setup.cmd'), 'remove', ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, Code);
    RegDeleteKeyIncludingSubkeys(HKCU, RegKey);
  end;
end;
