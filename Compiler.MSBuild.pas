unit Compiler.MSBuild;

interface

uses
  Compiler.Types;

type
  TMSBuildRunner = class
  public
    /// Execute MSBuild for the given project
    /// Returns True if MSBuild was executed (even if compilation failed)
    /// Returns False only if MSBuild couldn't be started
    class function Execute(const Args: TCompilerArgs;
      out Output: string; out ExitCode: Integer): Boolean;

  private
    class function GetRSVarsPath: string;
    class function GetProductVersion(const RsVarsPath: string): string;
    class function BuildWorkspaceSearchPath(const Root: string): string;
    class function BuildCommandLine(const Args: TCompilerArgs): string;
    class function RunProcess(const CommandLine: string;
      out Output: string; out ExitCode: Integer; TimeoutMs: Cardinal): Boolean;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, System.Classes, System.RegularExpressions,
  Winapi.Windows, Winapi.ShellAPI,
  Compiler.Config;

class function TMSBuildRunner.GetRSVarsPath: string;
begin
  Result := Config.RsVarsPath;
  if Result = '' then
    raise Exception.Create('rsvars.bat path not configured. Set RSVARS_PATH in delphi-compiler.env');
  if not FileExists(Result) then
    raise Exception.Create('rsvars.bat not found at: ' + Result);
end;

/// The IDE passes ProductVersion to MSBuild as a GLOBAL property; the command line does not,
/// and CodeGear.Common.Targets - which defines it - is imported at the BOTTOM of a .dproj.
/// MSBuild expands a property where it is written, in document order, so a .dproj that uses
/// $(ProductVersion) higher up (Delphi's own default DCU output path is
/// .\$(ProductVersion)_$(Platform)_$(Config)) sees an EMPTY value and writes its output to
/// _Win32_Debug instead of 37.0_Win32_Debug. Reading the number from the installation that is
/// about to be used keeps this correct when Delphi is upgraded.
class function TMSBuildRunner.GetProductVersion(const RsVarsPath: string): string;
var
  TargetsFile: string;
  Match: TMatch;
begin
  Result := '';

  TargetsFile := IncludeTrailingPathDelimiter(ExtractFilePath(RsVarsPath)) + 'CodeGear.Common.Targets';
  if FileExists(TargetsFile) then
  begin
    try
      Match := TRegEx.Match(TFile.ReadAllText(TargetsFile), '<ProductVersion>([\d.]+)</ProductVersion>', [roIgnoreCase]);
      if Match.Success then
        Exit(Match.Groups[1].Value);
    except
      // Unreadable targets file: fall through to the path-based guess below
    end;
  end;

  // Fallback for a standard install: ...\studio\37.0\bin\rsvars.bat
  Match := TRegEx.Match(RsVarsPath, '(\d+\.\d+)\\bin\\rsvars\.bat$', [roIgnoreCase]);
  if Match.Success then
    Result := Match.Groups[1].Value;
end;

class function TMSBuildRunner.BuildWorkspaceSearchPath(const Root: string): string;
var
  SR: TSearchRec;
  Attrs: DWORD;
  Name: string;
begin
  // out\DCP\290 first (intra-workspace DCP cascade), then the slot's PRIVATE
  // baseline DCP/DCU (pinned mirror of the canonical: isolates the build from
  // concurrent canonical mutation; must precede the registry Library Path,
  // which cites live W:\DCP\290), then every REAL directory at ROOT level
  // (worktrees of the edit-set; junctions are reparse points and resolve from
  // the canonical registry Library Path anyway).
  Result := Root + '\out\DCP\290';
  if DirectoryExists(Root + '\baseline\DCP\290') then
    Result := Result + ';' + Root + '\baseline\DCP\290';
  if DirectoryExists(Root + '\baseline\DCU\290') then
    Result := Result + ';' + Root + '\baseline\DCU\290';
  if FindFirst(Root + '\*', faDirectory, SR) = 0 then
  begin
    try
      repeat
        Name := SR.Name;
        // baseline/run/bin are slot infrastructure, not source worktrees
        if (Name = '.') or (Name = '..') or (Name = 'out') or Name.StartsWith('.') or
           SameText(Name, 'Packages290') or SameText(Name, 'baseline') or
           SameText(Name, 'run') or SameText(Name, 'bin') then
          Continue;
        if (SR.Attr and faDirectory) = 0 then
          Continue;
        Attrs := GetFileAttributes(PChar(Root + '\' + Name));
        if (Attrs <> INVALID_FILE_ATTRIBUTES) and ((Attrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0) then
          Continue; // junction => canonical baseline, not worktree source
        Result := Result + ';' + Root + '\' + Name;
      until FindNext(SR) <> 0;
    finally
      System.SysUtils.FindClose(SR);
    end;
  end;
end;

class function TMSBuildRunner.BuildCommandLine(const Args: TCompilerArgs): string;
var
  RSVars: string;
  ExtraProps: string;
  EnvProps: string;
  Target: string;
  ScratchDir: string;
  OutRoot: string;
  UserProp: string;
  ProdVerProp: string;
begin
  RSVars := GetRSVarsPath;
  ExtraProps := '';

  // Emitted BEFORE ExtraProps, so an explicit --property=ProductVersion=X still wins.
  ProdVerProp := GetProductVersion(RSVars);
  if ProdVerProp <> '' then
    ProdVerProp := '/p:ProductVersion=' + ProdVerProp + ' ';

  // LOCAL FORK DIVERGENCE - the only behavioural one. Upstream v1.7 made /t:build
  // the default because /t:rebuild's Clean step deleted their SHARED canonical
  // package artifacts (W:\DCP\290\*.dcp). We have no shared DCP tree, so that
  // failure cannot happen here, and incremental builds carry a worse risk for us:
  // this fork adds --define, and dcc does NOT reliably recompile a DCU when only
  // the conditional-define set changed. An incremental build could therefore link
  // DCUs compiled WITHOUT the define and report a clean pass - a silently wrong
  // success, which is the exact failure class build_failed below exists to kill.
  // A Clean that deletes something needed fails loudly instead; we prefer loud.
  // --rebuild-canonical is still accepted (it now simply matches the default) so
  // command lines written against upstream keep working.
  Target := 'rebuild';

  // If test mode, redirect output to a per-process temp folder (PID suffix:
  // two concurrent --test runs must not clean each other's scratch).
  if Args.TestMode then
  begin
    DeleteOldTestScratchDirs;
    ScratchDir := TestScratchDir;
    if DirectoryExists(ScratchDir) then
    begin
      try
        TDirectory.Delete(ScratchDir, True);
      except
        // Ignore deletion errors
      end;
    end;
    ForceDirectories(ScratchDir);

    // DCC_DcuOutput is the property the Delphi targets read. Until v1.15 this
    // passed DCC_UnitOutputDirectory, which they ignore, so --test wrote DCUs
    // into the project's real DCU folder (W:\DCU\290 for Packages290; T-8DCR).
    // Obj/Hpp as in workspace mode: nothing of a --test build leaves the scratch.
    ExtraProps := Format(
      '/p:DCC_ExeOutput="%s" /p:DCC_DcuOutput="%s" ' +
      '/p:DCC_BplOutput="%s" /p:DCC_DcpOutput="%s" ' +
      '/p:DCC_ObjOutput="%s" /p:DCC_HppOutput="%s"',
      [ScratchDir, ScratchDir, ScratchDir, ScratchDir, ScratchDir, ScratchDir]);
  end;

  // Workspace mode (cmx-workspace slot): ALL outputs under ROOT\out — the
  // explicit /p: globals are what isolates the .dproj that do not import the
  // shared optset. DCC_UnitSearchPath is seeded as an ENVIRONMENT variable
  // (never /p:, which would REPLACE the project's own relative search path);
  // --depends leaves ROOT\out\DCP\290\<Proj>.d for provenance asserts.
  if Args.WorkspaceRoot <> '' then
  begin
    OutRoot := Args.WorkspaceRoot + '\out';
    ForceDirectories(OutRoot + '\BPL\290');
    ForceDirectories(OutRoot + '\DCP\290');
    ForceDirectories(OutRoot + '\DCU\290');
    ForceDirectories(OutRoot + '\OBJ\290');
    ForceDirectories(OutRoot + '\HPP\290');
    ForceDirectories(OutRoot + '\EXE');
    ExtraProps := Format(
      '/p:DCC_BplOutput="%s\BPL\290" /p:DCC_DcpOutput="%s\DCP\290" ' +
      '/p:DCC_DcuOutput="%s\DCU\290" /p:DCC_ObjOutput="%s\OBJ\290" ' +
      '/p:DCC_HppOutput="%s\HPP\290" /p:DCC_ExeOutput="%s\EXE" ' +
      '/p:DCC_AdditionalSwitches=--depends',
      [OutRoot, OutRoot, OutRoot, OutRoot, OutRoot, OutRoot]);
    if GetEnvironmentVariable('DCC_UnitSearchPath') = '' then
      SetEnvironmentVariable('DCC_UnitSearchPath',
        PChar(BuildWorkspaceSearchPath(Args.WorkspaceRoot)));
  end;

  // Pass environment.proj variables not already in the Windows environment.
  // MSBuild doesn't import environment.proj when invoked from the command line;
  // only the IDE does. This ensures custom variables (BPLCMX, DCPCMX, etc.)
  // are available for optset resolution.
  EnvProps := GetMSBuildEnvProperties;
  if EnvProps <> '' then
  begin
    if ExtraProps <> '' then
      ExtraProps := ExtraProps + ' ' + EnvProps
    else
      ExtraProps := EnvProps;
  end;

  // User-supplied MSBuild properties (--property=Name=Value / --define=SYMBOL).
  // Quote the whole Name=Value token so values containing ';' (e.g. a search-path
  // list or 'FOO;$(DCC_Define)') are kept inside ONE property instead of MSBuild
  // splitting on ';' into several. '$(...)' still evaluates inside the quotes.
  // Appended LAST so that e.g. --property=Config=PreRelease overrides the /p:Config=
  // emitted below: with repeated /p: for the same property, MSBuild's last one wins.
  for UserProp in Args.MSBuildProps do
    if UserProp <> '' then
      ExtraProps := ExtraProps + ' /p:"' + UserProp + '"';

  // Build the command line
  // We use cmd /c to run rsvars.bat first, then MSBuild
  Result := Format(
    'cmd.exe /c "call "%s" && MSBuild.exe "%s" /t:%s /p:Config=%s /p:Platform=%s %s/p:PreBuildEvent= /p:PostBuildEvent= /v:normal %s"',
    [RSVars, Args.ProjectPathWin, Target, Args.ConfigStr, Args.PlatformStr, ProdVerProp, ExtraProps]);
end;

class function TMSBuildRunner.RunProcess(const CommandLine: string;
  out Output: string; out ExitCode: Integer; TimeoutMs: Cardinal): Boolean;
var
  SA: TSecurityAttributes;
  SI: TStartupInfo;
  PI: TProcessInformation;
  hReadPipe, hWritePipe: THandle;
  hJob: THandle;
  TotalOutput: TStringBuilder;
  StartTick: UInt64;
  GotData, Finished, TimedOut: Boolean;

  /// Reads one chunk if the pipe holds data. Never blocks: ReadFile alone would wait for ever on a hung build.
  function ReadChunk: Boolean;
  var
    Buffer: array[0..16383] of Byte;
    WideBuffer: string;
    WideLen: Integer;
    BytesAvail, BytesRead: DWORD;
  begin
    BytesAvail := 0;
    BytesRead := 0;
    Result := PeekNamedPipe(hReadPipe, nil, 0, nil, @BytesAvail, nil) and (BytesAvail > 0)
      and ReadFile(hReadPipe, Buffer, SizeOf(Buffer), BytesRead, nil) and (BytesRead > 0);
    if not Result then
      Exit;
    // Use explicit OEM codepage conversion to avoid codepage mismatch
    // when running under WSL (MSBuild outputs OEM-encoded text via pipe)
    WideLen := MultiByteToWideChar(CP_OEMCP, 0, @Buffer[0], BytesRead, nil, 0);
    SetLength(WideBuffer, WideLen);
    MultiByteToWideChar(CP_OEMCP, 0, @Buffer[0], BytesRead, PChar(WideBuffer), WideLen);
    TotalOutput.Append(WideBuffer);
  end;

begin
  Result := False;
  Output := '';
  ExitCode := -1;

  // Set up security attributes for pipe inheritance
  FillChar(SA, SizeOf(SA), 0);
  SA.nLength := SizeOf(SA);
  SA.bInheritHandle := True;
  SA.lpSecurityDescriptor := nil;

  // Create pipe for stdout/stderr (1 MB, so MSBuild rarely waits for us to read)
  if not CreatePipe(hReadPipe, hWritePipe, @SA, 1024 * 1024) then
    Exit;

  // The job lets a timeout kill the whole tree: the process started below is only cmd.exe,
  // and TerminateProcess on it would leave MSBuild.exe and the compiler running.
  hJob := CreateJobObject(PSecurityAttributes(nil), nil);
  try
    // Ensure the read handle is not inherited
    SetHandleInformation(hReadPipe, HANDLE_FLAG_INHERIT, 0);

    // Set up startup info
    FillChar(SI, SizeOf(SI), 0);
    SI.cb := SizeOf(SI);
    SI.dwFlags := STARTF_USESHOWWINDOW or STARTF_USESTDHANDLES;
    SI.wShowWindow := SW_HIDE;
    SI.hStdOutput := hWritePipe;
    SI.hStdError := hWritePipe;
    SI.hStdInput := 0;

    FillChar(PI, SizeOf(PI), 0);

    // Create the process suspended, so it joins the job before it can start a child
    if not CreateProcess(
      nil,
      PChar(CommandLine),
      nil,
      nil,
      True,
      CREATE_NO_WINDOW or CREATE_SUSPENDED,
      nil,
      nil,
      SI,
      PI) then
      Exit;

    try
      // Close our copy of the write handle
      CloseHandle(hWritePipe);
      hWritePipe := 0;

      if (hJob <> 0) and not AssignProcessToJobObject(hJob, PI.hProcess) then
      begin
        CloseHandle(hJob);
        hJob := 0;
      end;
      ResumeThread(PI.hThread);

      TotalOutput := TStringBuilder.Create;
      try
        // Read and watch the clock in the same loop: the limit counts from the start of the process
        StartTick := GetTickCount64;
        repeat
          GotData := ReadChunk;
          Finished := not GotData and (WaitForSingleObject(PI.hProcess, 10) = WAIT_OBJECT_0);
          TimedOut := not Finished and (GetTickCount64 - StartTick >= TimeoutMs);
        until Finished or TimedOut;

        if TimedOut then
        begin
          if hJob <> 0 then
            TerminateJobObject(hJob, 1)
          else
            TerminateProcess(PI.hProcess, 1);
          WaitForSingleObject(PI.hProcess, 5000);
        end;

        // What was written between the last read and the end of the process
        while ReadChunk do;

        Output := TotalOutput.ToString;
      finally
        TotalOutput.Free;
      end;

      if TimedOut then
      begin
        Output := Output + #13#10 + '[TIMEOUT: Process killed after ' + IntToStr(TimeoutMs div 1000) + ' seconds]';
        ExitCode := -2;
      end
      else
        GetExitCodeProcess(PI.hProcess, DWORD(ExitCode));

      Result := True;
    finally
      CloseHandle(PI.hProcess);
      CloseHandle(PI.hThread);
    end;
  finally
    if hJob <> 0 then CloseHandle(hJob);
    if hReadPipe <> 0 then CloseHandle(hReadPipe);
    if hWritePipe <> 0 then CloseHandle(hWritePipe);
  end;
end;

class function TMSBuildRunner.Execute(const Args: TCompilerArgs;
  out Output: string; out ExitCode: Integer): Boolean;
var
  CommandLine: string;
begin
  CommandLine := BuildCommandLine(Args);
  Result := RunProcess(CommandLine, Output, ExitCode, Cardinal(Config.TimeoutSeconds) * 1000);
end;

end.
