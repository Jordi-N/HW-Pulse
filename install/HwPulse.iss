; Instalador de HW Pulse (Inno Setup 6). Lo compila el workflow de releases:
;
;   dotnet publish src\HwPulse.App\HwPulse.App.csproj -c Release -o publish
;   ISCC /DVersion=1.2.3 install\HwPulse.iss
;
; Espera PawnIO_setup.exe en esta carpeta: el driver va dentro del instalador porque Windows Server
; no trae winget. El resultado sale en dist\.

#ifndef Version
  #define Version "0.0.0"
#endif
#define PublishDir "..\publish"
#define TaskName "HW Pulse"
#define PanelTaskName "HW Pulse Panel"
#define AppDirectory "{commonpf64}\HW Pulse"

[Setup]
AppId={{E692A479-B614-4B3A-974D-B2FF62D43317}
AppName=HW Pulse
AppVersion={#Version}
AppPublisher=Jordi-N
AppCopyright=Copyright (c) 2026 Jordi-N. MIT License.
VersionInfoProductName=HW Pulse
VersionInfoVersion={#Version}
LicenseFile=..\LICENSE
AppPublisherURL=https://github.com/Jordi-N/HW-Pulse
DefaultDirName={#AppDirectory}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=HwPulse-Setup-{#Version}
SetupIconFile=..\src\HwPulse.App\Assets\HwPulse.ico
UninstallDisplayIcon={app}\HwPulse.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "background"; Description: "Arrancar en segundo plano, solo en la bandeja"; Flags: unchecked
Name: "telemetry"; Description: "Guardar telemetría local"; Flags: unchecked

[Files]
Source: "CheckTaskPath.ps1"; Flags: dontcopy
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
Source: "PawnIO_setup.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall; Check: not PawnIoInstalled

; El acceso lanza la tarea y no el .exe: la tarea ya tiene los privilegios, así que no salta UAC.
; Si el panel ya está en marcha, la nueva ejecución solo lo muestra.
[Icons]
Name: "{autoprograms}\HW Pulse"; Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN ""{#PanelTaskName}"""; IconFilename: "{app}\HwPulse.exe"; Flags: runminimized

[Run]
Filename: "{tmp}\PawnIO_setup.exe"; Parameters: "-install -silent"; StatusMsg: "Instalando el driver PawnIO..."; Flags: waituntilterminated; Check: not PawnIoInstalled
Filename: "{sys}\schtasks.exe"; Parameters: "/Run /TN ""{#TaskName}"""; BeforeInstall: RegisterPulseTasks; StatusMsg: "Registrando las tareas de HW Pulse..."; Flags: runhidden waituntilterminated

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/End /TN ""{#TaskName}"""; Flags: runhidden; RunOnceId: "EndTask"
Filename: "{sys}\schtasks.exe"; Parameters: "/End /TN ""{#PanelTaskName}"""; Flags: runhidden; RunOnceId: "EndPanelTask"
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM HwPulse.exe"; Flags: runhidden; RunOnceId: "StopApp"
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""{#TaskName}"" /F"; Flags: runhidden; RunOnceId: "DeleteTask"
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""{#PanelTaskName}"" /F"; Flags: runhidden; RunOnceId: "DeletePanelTask"

[Code]
const
  TaskCreateOrUpdate = $06;
  TaskDontAddPrincipalAce = $10;
  TaskLogonInteractiveToken = 3;
  TaskRunLevelHighest = 1;
  TaskInstancesParallel = 0;
  TaskInstancesIgnoreNew = 2;
  TaskTriggerLogon = 9;
  TaskActionExec = 0;

// La clave que deja el propio instalador de PawnIO: si está, no se vuelve a instalar.
function PawnIoInstalled: Boolean;
begin
  Result := RegKeyExists(HKLM64, 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\PawnIO');
end;

// El panel en marcha bloquea sus ficheros: se para antes de copiar la versión nueva.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
  Schtasks: String;
begin
  Schtasks := ExpandConstant('{sys}\schtasks.exe');
  Exec(Schtasks, '/End /TN "{#TaskName}"', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(Schtasks, '/End /TN "{#PanelTaskName}"', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM HwPulse.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;

function SetupUserSid: String;
var
  ResultCode, SidStart: Integer;
  Output: TExecOutput;
  Line: String;
begin
  if ExecAndCaptureOutput(ExpandConstant('{sys}\whoami.exe'), '/user /fo csv /nh', '',
    SW_HIDE, ewWaitUntilTerminated, ResultCode, Output) and (ResultCode = 0) and
    (not Output.Error) and (GetArrayLength(Output.StdOut) = 1) then
  begin
    Line := Output.StdOut[0];
    SidStart := Pos('","S-1-', Line) + 3;
    if SidStart > 3 then
    begin
      Result := Copy(Line, SidStart, Length(Line) - SidStart);
      Exit;
    end;
  end;
  RaiseException('No se pudo identificar la cuenta que ejecuta el instalador.');
end;

function CanGrantTaskExecution(const App: String): Boolean;
var
  ResultCode: Integer;
  PowerShell, Parameters: String;
  Output: TExecOutput;
begin
  Result := False;
  if CompareText(App, ExpandConstant('{#AppDirectory}')) <> 0 then Exit;
  if Length(ExtractFileDrive(App)) <> 2 then Exit;

  try
    ExtractTemporaryFile('CheckTaskPath.ps1');
    PowerShell := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
    Parameters := '-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "' +
      ExpandConstant('{tmp}\CheckTaskPath.ps1') + '" -InstallDirectory "' + App + '"';
    Result := ExecAndCaptureOutput(PowerShell, Parameters, '', SW_HIDE, ewWaitUntilTerminated,
      ResultCode, Output) and (ResultCode = 0) and (not Output.Error);
  except
    Log(GetExceptionMessage);
  end;
  if not Result then
  begin
    Log('No se pudo verificar la protección de la ruta para conceder ejecución de la tarea.');
    if GetArrayLength(Output.StdErr) > 0 then Log(Output.StdErr[0]);
  end;
end;

procedure RegisterPulseTask(Scheduler, Folder: Variant;
  const Name, UserSid, App, Arguments, Descriptor: String; AtLogon, Background: Boolean);
var
  Definition, Trigger, Action, RegisteredTask: Variant;
begin
  Definition := Scheduler.NewTask(0);
  Definition.Principal.UserId := UserSid;
  Definition.Principal.LogonType := TaskLogonInteractiveToken;
  Definition.Principal.RunLevel := TaskRunLevelHighest;
  if AtLogon then
  begin
    Trigger := Definition.Triggers.Create(TaskTriggerLogon);
    Trigger.UserId := UserSid;
  end;
  Definition.Settings.MultipleInstances := TaskInstancesParallel;
  if Background then Definition.Settings.MultipleInstances := TaskInstancesIgnoreNew;
  Definition.Settings.DisallowStartIfOnBatteries := False;
  Definition.Settings.StopIfGoingOnBatteries := False;
  Definition.Settings.ExecutionTimeLimit := 'PT0S';
  Action := Definition.Actions.Create(TaskActionExec);
  Action.Path := AddBackslash(App) + 'HwPulse.exe';
  Action.Arguments := Arguments;
  Action.WorkingDirectory := App;

  try
    RegisteredTask := Folder.RegisterTaskDefinition(Name, Definition,
      TaskCreateOrUpdate or TaskDontAddPrincipalAce, UserSid, Unassigned,
      TaskLogonInteractiveToken, Descriptor);
  except
    Log(GetExceptionMessage);
    RaiseException('No se pudo registrar la tarea "' + Name + '".');
  end;
  if VarIsClear(RegisteredTask) then
    RaiseException('No se pudo registrar la tarea "' + Name + '".');
end;

procedure RegisterPulseTasks;
var
  Scheduler, Folder: Variant;
  UserSid, App, PanelArguments, StartupArguments, UserAccess, Descriptor: String;
  Background: Boolean;
begin
  UserSid := SetupUserSid;
  App := ExpandConstant('{app}');
  Background := WizardIsTaskSelected('background');
  PanelArguments := '';
  if WizardIsTaskSelected('telemetry') then PanelArguments := '--telemetry';
  StartupArguments := PanelArguments;
  if Background then StartupArguments := Trim('--background ' + StartupArguments);

  // La DACL se sustituye también al actualizar una instalación en otra ruta.
  UserAccess := '0x00120089'; // FILE_GENERIC_READ
  if CanGrantTaskExecution(App) then
    UserAccess := '0x001200a9'; // FILE_GENERIC_READ | FILE_GENERIC_EXECUTE
  Descriptor := 'O:BAD:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;' + UserAccess + ';;;' + UserSid + ')';

  Scheduler := CreateOleObject('Schedule.Service');
  Scheduler.Connect();
  Folder := Scheduler.GetFolder('\');
  RegisterPulseTask(Scheduler, Folder, '{#TaskName}', UserSid, App, StartupArguments, Descriptor, True, Background);
  RegisterPulseTask(Scheduler, Folder, '{#PanelTaskName}', UserSid, App, PanelArguments, Descriptor, False, False);
end;

[UninstallDelete]
Type: files; Name: "{app}\telemetry.jsonl"
Type: files; Name: "{app}\telemetry.previous.jsonl"
Type: files; Name: "{app}\processes.jsonl"
Type: files; Name: "{app}\processes.previous.jsonl"
