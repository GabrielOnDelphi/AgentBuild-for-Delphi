unit Compiler.TextCoding;

// Text conversion for everything that enters or leaves the program as bytes:
// the output of a console program, a batch file, a source file.

interface

uses
  System.Classes;

type
  TTextCoding = class
  public
    /// Text of all bytes in the stream. Never raises: an invalid byte becomes U+FFFD.
    /// (TEncoding.UTF8 raises "No mapping for the Unicode character exists..." on one invalid byte.)
    class function StreamToText(Stream: TBytesStream; CodePage: Cardinal): string;

    /// The code page for a batch file with this text: the OEM code page when it holds every character, else UTF-8.
    class function BatchCodePage(const Text: string): Cardinal;

    /// Reads a .pas, .dpr or .dpk file: by its BOM, else as UTF-8, else (not valid UTF-8) as ANSI.
    class function ReadSourceFile(const FileName: string): string;

    /// Finds the file that dcc means. dcc writes its messages in the OEM code page, so a character
    /// outside it is lost in the path: 'C:\Știință\A.pas' arrives as 'C:\?tiin?a\A.pas'.
    /// Returns '' when no file, or more than one, fits.
    class function FindLossyPath(const Path: string): string;

  private
    class function toOem(const Text: string; out Lossless: Boolean): string;
    class function findLossyName(const Folder, Name: string): string;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, Winapi.Windows;

class function TTextCoding.StreamToText(Stream: TBytesStream; CodePage: Cardinal): string;
var
  Count, Len: Integer;
begin
  Result := '';
  Count := Integer(Stream.Size);
  if Count = 0 then
    Exit;
  Len := MultiByteToWideChar(CodePage, 0, PAnsiChar(@Stream.Bytes[0]), Count, nil, 0);
  SetLength(Result, Len);
  MultiByteToWideChar(CodePage, 0, PAnsiChar(@Stream.Bytes[0]), Count, PChar(Result), Len);
end;

/// The text after a round trip through the OEM code page, the way dcc writes it ('ă' -> 'a', 'ș' -> '?').
class function TTextCoding.toOem(const Text: string; out Lossless: Boolean): string;
var
  Bytes: TBytes;
  Count, Len: Integer;
begin
  Result := '';
  Lossless := True;
  if Text = '' then
    Exit;
  Count := WideCharToMultiByte(CP_OEMCP, 0, PChar(Text), Length(Text), nil, 0, nil, nil);
  SetLength(Bytes, Count);
  WideCharToMultiByte(CP_OEMCP, 0, PChar(Text), Length(Text), PAnsiChar(@Bytes[0]), Count, nil, nil);
  Len := MultiByteToWideChar(CP_OEMCP, 0, PAnsiChar(@Bytes[0]), Count, nil, 0);
  SetLength(Result, Len);
  MultiByteToWideChar(CP_OEMCP, 0, PAnsiChar(@Bytes[0]), Count, PChar(Result), Len);
  Lossless := Result = Text;
end;

class function TTextCoding.BatchCodePage(const Text: string): Cardinal;
var
  Lossless: Boolean;
begin
  toOem(Text, Lossless);
  if Lossless then
    Result := GetOEMCP
  else
    Result := CP_UTF8;
end;

class function TTextCoding.ReadSourceFile(const FileName: string): string;
var
  Bytes: TBytes;
  Encoding: TEncoding;
  BomSize: Integer;
begin
  Bytes := TFile.ReadAllBytes(FileName);
  Encoding := nil;
  BomSize := TEncoding.GetBufferEncoding(Bytes, Encoding, TEncoding.UTF8);
  try
    Result := Encoding.GetString(Bytes, BomSize, Length(Bytes) - BomSize);
  except
    on EEncodingError do
      Result := TEncoding.ANSI.GetString(Bytes, BomSize, Length(Bytes) - BomSize);
  end;
end;

class function TTextCoding.findLossyName(const Folder, Name: string): string;
var
  SR: TSearchRec;
  Lossless: Boolean;
begin
  Result := '';
  if FindFirst(Folder + '\*', faAnyFile, SR) <> 0 then
    Exit;
  try
    repeat
      if SameText(toOem(SR.Name, Lossless), Name) then
      begin
        if Result <> '' then
          Exit('');   // Two names look the same in the OEM code page
        Result := SR.Name;
      end;
    until FindNext(SR) <> 0;
  finally
    System.SysUtils.FindClose(SR);
  end;
end;

class function TTextCoding.FindLossyPath(const Path: string): string;
var
  Part, Found: string;
begin
  Result := ExtractFileDrive(Path);
  if Result = '' then
    Exit;
  for Part in Copy(Path, Length(Result) + 1, MaxInt).Split(['\'], TStringSplitOptions.ExcludeEmpty) do
  begin
    // '?' is a wildcard for FileExists, so a name that holds it is never tested directly
    if (Pos('?', Part) = 0) and (DirectoryExists(Result + '\' + Part) or FileExists(Result + '\' + Part)) then
      Found := Part
    else
      Found := findLossyName(Result, Part);
    if Found = '' then
      Exit('');
    Result := Result + '\' + Found;
  end;
  if not FileExists(Result) then
    Result := '';
end;

end.
