unit Compiler.Context;

interface

uses
  System.SysUtils,
  Compiler.Types;

type
  TContextEnricher = class
  public
    /// Add source code context to each issue
    /// ContextLines specifies how many lines before and after the error line.
    /// ProjectDir resolves issue paths that dcc reports relative to the
    /// project (typically the main .dpr), which are dead against this
    /// process' cwd.
    class procedure AddSourceContext(var Issues: TArray<TCompileIssue>;
      ContextLines: Integer; const ProjectDir: string = '');

  private
    class function ReadSourceLines(const FilePath: string;
      CenterLine, ContextLines: Integer): TArray<string>;
  end;

implementation

uses
  System.Classes, System.Generics.Collections,
  Compiler.PathUtils, Compiler.TextCoding;

class procedure TContextEnricher.AddSourceContext(var Issues: TArray<TCompileIssue>;
  ContextLines: Integer; const ProjectDir: string);
var
  I: Integer;
  WinPath, ResolvedPath: string;
begin
  for I := 0 to High(Issues) do
  begin
    // An MSBuild error's origin is a .targets file, not source: its context
    // is the continuation lines the parser already collected (v1.14).
    if (Issues[I].FilePath <> '') and not IsMSBuildCode(Issues[I].Code) then
    begin
      // Convert to Windows path for file reading
      WinPath := TPathUtils.NormalizeToWindows(Issues[I].FilePath);

      // dcc reports the main source (and occasionally units) relative to the
      // project dir, not to this process' cwd. Resolve there and upgrade the
      // issue's file field to the absolute path when it resolves.
      // No TPath here: it raises on '?', which dcc writes for a character it cannot show.
      if (ProjectDir <> '') and IsRelativePath(WinPath) then
        ResolvedPath := IncludeTrailingPathDelimiter(TPathUtils.NormalizeToWindows(ProjectDir)) + WinPath
      else
        ResolvedPath := WinPath;
      if not FileExists(ResolvedPath) then
        ResolvedPath := TTextCoding.FindLossyPath(ResolvedPath);
      if (ResolvedPath <> '') and (ResolvedPath <> WinPath) then
      begin
        WinPath := ResolvedPath;
        Issues[I].FilePath := TPathUtils.NormalizeForOutput(ResolvedPath);
      end;

      if FileExists(WinPath) then
      try
        Issues[I].Context := ReadSourceLines(WinPath, Issues[I].Line, ContextLines);
      except
        // The context is optional: without it the issue is still reported
      end;
    end;
  end;
end;

class function TContextEnricher.ReadSourceLines(const FilePath: string;
  CenterLine, ContextLines: Integer): TArray<string>;
var
  Lines: TStringList;
  StartLine, EndLine: Integer;
  I: Integer;
  ResultList: TList<string>;
  LineNum: Integer;
  LineText: string;
  Marker: string;
begin
  SetLength(Result, 0);
  ResultList := TList<string>.Create;
  Lines := TStringList.Create;
  try
    Lines.Text := TTextCoding.ReadSourceFile(FilePath);

    // Calculate range (1-indexed in source, 0-indexed in TStringList)
    StartLine := CenterLine - ContextLines;
    EndLine := CenterLine + ContextLines;

    if StartLine < 1 then StartLine := 1;
    if EndLine > Lines.Count then EndLine := Lines.Count;

    // Extract lines with line numbers
    for I := StartLine to EndLine do
    begin
      LineNum := I;
      LineText := Lines[I - 1]; // TStringList is 0-indexed

      // Mark the error line
      if I = CenterLine then
        Marker := '  // <-- HERE'
      else
        Marker := '';

      // Format: "  45:     if ModoDesarrollo then  // <-- HERE"
      ResultList.Add(Format('%4d: %s%s', [LineNum, LineText, Marker]));
    end;

    Result := ResultList.ToArray;
  finally
    Lines.Free;
    ResultList.Free;
  end;
end;

end.
