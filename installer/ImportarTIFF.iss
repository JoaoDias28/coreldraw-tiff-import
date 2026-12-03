#define ProductVersion "0.2.0"
#define MaxTargets 48
#define GhostscriptBase "https://github.com/ArtifexSoftware/ghostpdl-downloads/releases/download/gs10080/"
#define Ghostscript64Hash "52a91b8bf09298788d7a57b9206127026c23eacd75405f0a131e26dc381dce50"
#define Ghostscript32Hash "42f9e97ea2580bc24e2604cc03a2213bdba6094869dbe9f8ede50f8dd86b7463"

[Setup]
AppId={{ECC0E817-D765-42AF-A910-3F84254C4C1C}
AppName=Importar como TIFF para CorelDRAW
AppVersion={#ProductVersion}
DefaultDirName={autopf}\ImportarTIFF
DisableDirPage=yes
DisableProgramGroupPage=yes
MinVersion=10.0
PrivilegesRequired=admin
ArchitecturesAllowed=x86compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=ImportarTIFF-Setup
WizardStyle=modern
UninstallDisplayName=Importar como TIFF para CorelDRAW
Compression=lzma2
SolidCompression=yes
SetupLogging=yes
AppMutex=ImportarTIFF-CorelDRAW-Setup-ECC0E817
SetupMutex=ImportarTIFF-CorelDRAW-Install-ECC0E817
InfoAfterFile=..\docs\Utilização.txt
#ifdef ReleaseSign
SignTool=release
SignedUninstaller=yes
#endif

[Languages]
Name: "portuguese"; MessagesFile: "compiler:Languages\Portuguese.isl"

[Files]
Source: "..\artifacts\ImportarTiff.Helper.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\src\Helper\render.conf"; DestDir: "{app}"; Flags: onlyifdoesntexist
Source: "..\docs\Utilização.txt"; DestDir: "{app}"; Flags: ignoreversion

#define TargetIndex
#sub CorelFiles
Source: "..\artifacts\ImportarTIFF.gms"; DestDir: "{code:GmsDir|{#TargetIndex}}"; Check: InstallTarget('{#TargetIndex}'); Flags: ignoreversion
Source: "..\src\Corel\AppUI.xslt"; DestDir: "{code:AddonDir|{#TargetIndex}}"; Check: InstallTarget('{#TargetIndex}'); Flags: ignoreversion
Source: "..\src\Corel\UserUI.xslt"; DestDir: "{code:AddonDir|{#TargetIndex}}"; Check: InstallTarget('{#TargetIndex}'); Flags: ignoreversion
Source: "..\src\Corel\Coreldrw.addon"; DestDir: "{code:AddonDir|{#TargetIndex}}"; Check: InstallTarget('{#TargetIndex}'); Flags: ignoreversion
#endsub
#for {TargetIndex = 0; TargetIndex < MaxTargets; TargetIndex++} CorelFiles

[Registry]
Root: HKLM32; Subkey: "Software\ImportarTIFF\CorelDRAW"; ValueType: string; ValueName: "Helper"; ValueData: "{app}\ImportarTiff.Helper.exe"; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKLM64; Subkey: "Software\ImportarTIFF\CorelDRAW"; ValueType: string; ValueName: "Helper"; ValueData: "{app}\ImportarTiff.Helper.exe"; Flags: uninsdeletevalue uninsdeletekeyifempty; Check: IsWin64

[Icons]
Name: "{commonprograms}\Importar como TIFF - Ajuda"; Filename: "{app}\Utilização.txt"

[Code]
const
  CorelKey = 'SOFTWARE\Corel\CorelDRAW';
  UninstallKey = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall';
  GhostscriptKey = 'SOFTWARE\GPL Ghostscript';
  MaxTargets = {#MaxTargets};

type
  TCorel = record
    Executable: String;
    GmsPath: String;
    AddonsDir: String;
    Description: String;
    VbaDetected: Boolean;
  end;

var
  Targets: array of TCorel;
  ChoicePage: TInputOptionWizardPage;
  CandidateOverflow: Boolean;

function GetBinaryType(FileName: String; var BinaryType: Cardinal): Boolean;
  external 'GetBinaryTypeW@kernel32.dll stdcall';

function HasBundledMacro(const GmsPath: String): Boolean;
var
  Item: TFindRec;
begin
  Result := False;
  if FindFirst(AddBackslash(GmsPath) + '*.gms', Item) then
    try
      repeat
        if ((Item.Attributes and FILE_ATTRIBUTE_DIRECTORY) = 0) and
          (CompareText(Item.Name, 'ImportarTIFF.gms') <> 0) then begin
          Result := True;
          Exit;
        end;
      until not FindNext(Item);
    finally
      FindClose(Item);
    end;
end;

procedure AddCorel(const Filename: String);
var
  Index: Integer;
  MS, LS, Architecture: Cardinal;
  Programs, Draw, Suite, LabelText, VbaBase: String;
  Product: TCorel;
begin
  if not FileExists(Filename) or not GetVersionNumbers(Filename, MS, LS) or
    (MS shr 16 < 21) or not GetBinaryType(Filename, Architecture) then Exit;

  for Index := 0 to GetArrayLength(Targets) - 1 do
    if CompareText(Targets[Index].Executable, Filename) = 0 then Exit;

  Programs := ExtractFileDir(Filename);
  Suite := ExtractFileDir(Programs);
  if CompareText(ExtractFileName(Suite), 'Draw') = 0 then Suite := ExtractFileDir(Suite);
  Draw := AddBackslash(Suite) + 'Draw';
  if not DirExists(Draw) then Exit;
  if (Architecture <> 0) and (Architecture <> 6) then Exit;

  if Architecture = 6 then begin
    LabelText := '64 bits';
    VbaBase := ExpandConstant('{commoncf64}');
  end else begin
    LabelText := '32 bits';
    VbaBase := ExpandConstant('{commoncf32}');
  end;

  Product.Executable := Filename;
  Product.GmsPath := AddBackslash(Draw) + 'GMS';
  if Architecture = 6 then
    Product.AddonsDir := AddBackslash(Suite) + 'Programs64\Addons'
  else
    Product.AddonsDir := AddBackslash(Suite) + 'Programs\Addons';
  Product.Description := ExtractFileName(ExtractFileDir(Suite));
  if Pos('coreldraw', Lowercase(ExtractFileName(Suite))) = 1 then
    Product.Description := ExtractFileName(Suite);
  Product.Description := Product.Description + ' (' + LabelText + ', v' +
    IntToStr(MS shr 16) + '.' + IntToStr(MS and $ffff) + ')';
  Product.VbaDetected := HasBundledMacro(Product.GmsPath) and
    (FileExists(AddBackslash(VbaBase) + 'Microsoft Shared\VBA\VBA7.1\VBE7.dll') or
     FileExists(AddBackslash(VbaBase) + 'Microsoft Shared\VBA\VBA7\VBE7.dll'));
  if not Product.VbaDetected then
    Product.Description := Product.Description + ' — confirmar VBA';

  Index := GetArrayLength(Targets);
  if Index >= MaxTargets then begin
    CandidateOverflow := True;
    Exit;
  end;
  SetArrayLength(Targets, Index + 1);
  Targets[Index] := Product;
  Log('CorelDRAW detetado: ' + Filename + ' | ' + Product.Description);
end;

procedure ScanSuite(const Location: String);
var
  Path: String;
begin
  Path := Trim(Location);
  if (Length(Path) >= 2) and (Path[1] = '"') and (Path[Length(Path)] = '"') then
    Path := Copy(Path, 2, Length(Path) - 2);
  if not DirExists(Path) then Exit;
  Path := AddBackslash(Path);
  AddCorel(Path + 'Draw\Programs64\CorelDRW.exe');
  AddCorel(Path + 'Draw\Programs\CorelDRW.exe');
  AddCorel(Path + 'Programs64\CorelDRW.exe');
  AddCorel(Path + 'Programs\CorelDRW.exe');
end;

procedure ScanProgramFiles(const Root: String);
var
  Item, Version: TFindRec;
  Path, Suite: String;
begin
  Path := AddBackslash(Root) + 'Corel\';
  if FindFirst(Path + '*', Item) then
    try
      repeat
        if ((Item.Attributes and FILE_ATTRIBUTE_DIRECTORY) <> 0) and
           (Pos('coreldraw', Lowercase(Item.Name)) = 1) then begin
          Suite := Path + Item.Name;
          ScanSuite(Suite);
          if FindFirst(AddBackslash(Suite) + '*', Version) then
            try
              repeat
                if ((Version.Attributes and FILE_ATTRIBUTE_DIRECTORY) <> 0) and
                   (StrToIntDef(Version.Name, 0) >= 21) then ScanSuite(AddBackslash(Suite) + Version.Name);
              until not FindNext(Version);
            finally
              FindClose(Version);
            end;
        end;
      until not FindNext(Item);
    finally
      FindClose(Item);
    end;
end;

procedure ScanRegistry(Root: Integer);
var
  Entry, Location, Name: String;
  Children: TArrayOfString;
  Index: Integer;
begin
  if RegQueryStringValue(Root, 'SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\CorelDRW.exe', '', Location) then
    AddCorel(Location);
  if RegGetSubkeyNames(Root, CorelKey, Children) then
    for Index := 0 to GetArrayLength(Children) - 1 do begin
      Entry := CorelKey + '\' + Children[Index];
      if RegQueryStringValue(Root, Entry, 'InstallPath', Location) then ScanSuite(Location);
      if RegQueryStringValue(Root, Entry, 'InstallLocation', Location) then ScanSuite(Location);
      if RegQueryStringValue(Root, Entry + '\Install', 'InstallPath', Location) then ScanSuite(Location);
      if RegQueryStringValue(Root, Entry + '\Setup', 'InstallPath', Location) then ScanSuite(Location);
    end;
  if RegGetSubkeyNames(Root, UninstallKey, Children) then
    for Index := 0 to GetArrayLength(Children) - 1 do begin
      Entry := UninstallKey + '\' + Children[Index];
      if RegQueryStringValue(Root, Entry, 'DisplayName', Name) and
        (Pos('coreldraw', Lowercase(Name)) > 0) and
        RegQueryStringValue(Root, Entry, 'InstallLocation', Location) then ScanSuite(Location);
    end;
end;

function FindGhostscriptIn(Root: Integer): Boolean;
var
  Releases: TArrayOfString;
  Index, Dot, Major, Minor: Integer;
  Key, Version, LibraryPath, ExeName: String;
begin
  Result := False;
  if not RegGetSubkeyNames(Root, GhostscriptKey, Releases) then Exit;
  for Index := 0 to GetArrayLength(Releases) - 1 do begin
    Key := Releases[Index];
    Dot := Pos('.', Key);
    if Dot = 0 then Continue;
    Major := StrToIntDef(Copy(Key, 1, Dot - 1), -1);
    Version := Copy(Key, Dot + 1, Length(Key));
    Dot := Pos('.', Version);
    if Dot > 0 then Version := Copy(Version, 1, Dot - 1);
    Minor := StrToIntDef(Version, -1);
    if (Major < 0) or (Major > 65535) or (Minor < 0) or (Minor > 65535) or
      ((Major < 10) or ((Major = 10) and (Minor < 8))) then Continue;
    if not RegQueryStringValue(Root, GhostscriptKey + '\' + Key, 'GS_DLL', LibraryPath) or
      not FileExists(LibraryPath) then Continue;
    if CompareText(ExtractFileName(LibraryPath), 'gsdll64.dll') = 0 then ExeName := 'gswin64c.exe'
    else if CompareText(ExtractFileName(LibraryPath), 'gsdll32.dll') = 0 then ExeName := 'gswin32c.exe'
    else Continue;
    if FileExists(AddBackslash(ExtractFileDir(LibraryPath)) + ExeName) then begin
      Result := True;
      Exit;
    end;
  end;
end;

function FindGhostscript: Boolean;
begin
  Result := FindGhostscriptIn(HKLM32);
  if not Result and IsWin64 then Result := FindGhostscriptIn(HKLM64);
end;

function CorelClosed: Boolean;
var
  Output: TExecOutput;
  Code, Index: Integer;
begin
  Result := False;
  try
    if not ExecAndCaptureOutput(ExpandConstant('{sys}\tasklist.exe'),
      '/FI "IMAGENAME eq CorelDRW.exe" /FO CSV /NH', '', SW_HIDE, ewWaitUntilTerminated, Code, Output) then Exit;
    if (Code <> 0) or Output.Error then Exit;
    for Index := 0 to GetArrayLength(Output.StdOut) - 1 do
      if Pos('"coreldrw.exe"', Lowercase(Trim(Output.StdOut[Index]))) = 1 then Exit;
    Result := True;
  except
    Log(GetExceptionMessage);
  end;
end;

function InitializeSetup: Boolean;
var
  FrameworkRelease: Cardinal;
begin
  Result := False;
  if not RegQueryDWordValue(HKLM32, 'SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full',
    'Release', FrameworkRelease) or (FrameworkRelease < 528040) then begin
    SuppressibleMsgBox('É necessário o .NET Framework 4.8 incluído nas versões atuais do Windows 10 e 11. Atualize o Windows e volte a executar este instalador.',
      mbError, MB_OK, IDOK);
    Exit;
  end;
  ScanRegistry(HKLM32);
  ScanProgramFiles(ExpandConstant('{pf32}'));
  if IsWin64 then begin
    ScanRegistry(HKLM64);
    ScanProgramFiles(ExpandConstant('{pf64}'));
  end;

  if CandidateOverflow then begin
    SuppressibleMsgBox('Foram encontradas demasiadas instalações do CorelDRAW. Contacte o suporte.',
      mbError, MB_OK, IDOK);
    Exit;
  end;
  if GetArrayLength(Targets) = 0 then begin
    SuppressibleMsgBox('Não foi encontrado o CorelDRAW 2019 ou posterior. Instale o CorelDRAW com o componente VBA e volte a executar este instalador.',
      mbError, MB_OK, IDOK);
    Exit;
  end;

  Result := True;
end;

procedure InitializeWizard;
var
  Index: Integer;
begin
  ChoicePage := CreateInputOptionPage(wpWelcome, 'Versões do CorelDRAW',
    'Escolha as versões onde pretende ativar o comando.',
    'Nas versões marcadas «confirmar VBA», selecione a versão se o editor VBA (Alt+F11) abrir no CorelDRAW. Se o editor estiver em falta, instale o VBA através da opção Modificar do CorelDRAW.',
    False, False);
  for Index := 0 to GetArrayLength(Targets) - 1 do begin
    ChoicePage.Add(Targets[Index].Description);
    ChoicePage.Values[Index] := Targets[Index].VbaDetected;
  end;
end;

function InstallTarget(Arg: String): Boolean;
var
  Index: Integer;
begin
  Result := False;
  if not Assigned(ChoicePage) then Exit;
  Index := StrToInt(Arg);
  if Index >= GetArrayLength(Targets) then Exit;
  Result := ChoicePage.Values[Index];
end;

function GmsDir(Arg: String): String;
begin
  if StrToInt(Arg) < GetArrayLength(Targets) then Result := Targets[StrToInt(Arg)].GmsPath
  else Result := ExpandConstant('{app}');
end;

function AddonDir(Arg: String): String;
begin
  { CorelDRAW records each applied UserUI transform by its installed path. }
  if StrToInt(Arg) < GetArrayLength(Targets) then
    Result := AddBackslash(Targets[StrToInt(Arg)].AddonsDir) + 'ImportarTIFF-ImportMenu'
  else Result := ExpandConstant('{app}');
end;

function SelectionError: String;
var
  Index: Integer;
begin
  for Index := 0 to GetArrayLength(Targets) - 1 do
    if ChoicePage.Values[Index] then begin
      Result := '';
      Exit;
    end;
  Result := 'Selecione pelo menos uma versão do CorelDRAW com o editor VBA disponível.';
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Error: String;
begin
  Result := True;
  if CurPageID <> ChoicePage.ID then Exit;
  Error := SelectionError;
  if Error <> '' then begin
    MsgBox(Error, mbError, MB_OK);
    Result := False;
  end;
end;

function InstallGhostscript: String;
var
  Filename, Checksum: String;
  ExitCode: Integer;
  Download: TDownloadWizardPage;
begin
  Result := '';
  if FindGhostscript then Exit;
  if WizardSilent then begin
    Result := 'É necessário instalar o Ghostscript 10.08.0 ou posterior. Execute este instalador no modo interativo para aceitar a licença do Ghostscript.';
    Exit;
  end;
  if MsgBox('É necessário o Ghostscript. O instalador oficial da Artifex será transferido e aberto para poder ler e aceitar os seus termos. Continuar?',
    mbConfirmation, MB_YESNO) <> IDYES then begin
    Result := 'Instalação cancelada. O Ghostscript é necessário para converter os ficheiros.';
    Exit;
  end;

  if IsX64Compatible then begin
    Filename := 'gs10080w64.exe';
    Checksum := '{#Ghostscript64Hash}';
  end else begin
    Filename := 'gs10080w32.exe';
    Checksum := '{#Ghostscript32Hash}';
  end;
  Download := CreateDownloadPage('A transferir o Ghostscript',
    'A transferir e a verificar o instalador oficial da Artifex.', nil);
  try
    try
      Download.Add('{#GhostscriptBase}' + Filename, Filename, Checksum);
      Download.Show;
      Download.Download;
    finally
      Download.Hide;
    end;
  except
    Result := 'Não foi possível descarregar ou verificar o Ghostscript. Confirme a ligação à Internet e volte a tentar. ' +
      GetExceptionMessage;
    Exit;
  end;

  if not Exec(ExpandConstant('{tmp}\') + Filename, '', ExpandConstant('{tmp}'), SW_SHOWNORMAL,
    ewWaitUntilTerminated, ExitCode) or (ExitCode <> 0) or not FindGhostscript then
    Result := 'A instalação do Ghostscript não foi concluída. Execute novamente o instalador e conclua o assistente oficial da Artifex.';
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := SelectionError;
  if Result <> '' then Exit;
  if not CorelClosed then begin
    Result := 'Feche todas as janelas do CorelDRAW antes de continuar. Se já fechou o CorelDRAW, contacte o suporte para verificar os processos.';
    Exit;
  end;
  Result := InstallGhostscript;
end;

procedure RemoveOldAddonFile(const Filename: String);
begin
  if FileExists(Filename) and not DeleteFile(Filename) then
    Log('Não foi possível remover o ficheiro antigo da extensão: ' + Filename);
end;

procedure RemoveOldAddon(const Folder: String);
begin
  RemoveOldAddonFile(AddBackslash(Folder) + 'Coreldrw.addon');
  RemoveOldAddonFile(AddBackslash(Folder) + 'UserUI.xslt');
  RemoveOldAddonFile(AddBackslash(Folder) + 'AppUI.xslt');
  RemoveDir(Folder);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Index: Integer;
  AddonsRoot: String;
begin
  if CurStep <> ssPostInstall then Exit;
  for Index := 0 to GetArrayLength(Targets) - 1 do
    if InstallTarget(IntToStr(Index)) then begin
      AddonsRoot := AddBackslash(Targets[Index].AddonsDir);
      RemoveOldAddon(AddonsRoot + 'ImportarTIFF');
      RemoveOldAddon(AddonsRoot + 'ImportarTIFF-FileMenu');
    end;
end;

function InitializeUninstall: Boolean;
begin
  Result := CorelClosed;
  if not Result then SuppressibleMsgBox('Feche o CorelDRAW antes de desinstalar a extensão.', mbError, MB_OK, IDOK);
end;
