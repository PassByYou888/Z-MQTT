unit _1100_Common;

{ Shared helpers for the MQTT demo ports (1101-1127).

  Every bench of this suite needs the same three things, and getting one of them
  wrong would look like a bug in the bench instead of a bug in the helper, so
  they live here once:

    1. paths    - everything a demo reads or writes sits next to its own .exe,
                  named after that .exe, so the pair can be copied anywhere;
    2. snapshot - the window photographs itself. That is the only way an
                  unattended run can prove fonts, colours, clipping and anchors
                  are right without a human looking at the screen;
    3. text     - MQTT payloads are UTF-8 bytes and Lazarus holds UTF-8 in its
                  AnsiString, so the conversion between the two must not go
                  through the active code page (Chinese would turn into '?').

  Nothing here touches the MQTT library: it is pure UI plumbing. }

{$mode objfpc}{$H+}

interface

uses
  { Windows first: its TBitmap/TRect names must lose against Graphics/Types. }
  {$IFDEF MSWINDOWS}Windows,{$ENDIF}
  SysUtils, Classes, Types, Forms, Controls, Graphics, Z.Core, Z.MQTT.Types;

/// Folder of the running executable, with a trailing backslash.
function ExeFolder: string;

/// Executable file name without folder and without extension.
function ExeBaseName: string;

/// <exe folder><exe name><Suffix>; pass '_run.log', '_screen.png', '_data.json'.
function ExeSideFile(const Suffix: string): string;

/// A relative name means "next to the .exe", not next to the shell's current
/// folder, so a demo copied to a test machine still writes its evidence beside
/// itself whatever folder it was started from. Absolute names pass through
/// untouched - only command line switches ever carry one.
function ResolveExeSide(const FileName: string): string;

/// Create the parent folder of a file about to be written. An empty parent means
/// "current folder" and must not reach ForceDirectories, which raises
/// EInOutError for ''.
procedure EnsureParentDir(const FileName: string);

/// UTF-8 payload bytes -> the UTF-8 AnsiString the LCL expects.
function Utf8TextOf(const Data: TBytes): string;

/// The reverse of Utf8TextOf: raw bytes of a UTF-8 AnsiString, no code page
/// round trip. TEncoding.UTF8.GetBytes must NOT be used here - on FPC it treats
/// the already-UTF-8 AnsiString as a single-byte string and double encodes it.
function Utf8BytesOf(const S: string): TBytes;

/// Native (UTF-8) text -> TMqttText through .Bytes.
///
/// Measured defect, not a guess: on FPC, TMqttText is TUPascalString and its
/// .Text setter reads the incoming AnsiString with the system ANSI code page
/// (936 on this machine), so assigning a UTF-8 literal silently produced
/// E6 B6 93 .. instead of E4 B8 BB .. on the wire. Going through .Bytes keeps
/// the UTF-8 contract the MQTT library documents.
function Utf8ToMqttText(const S: string): TMqttText;

/// TMqttText -> native (UTF-8) text, same byte path.
function MqttTextToUtf8(const T: TMqttText): string;

/// Run the message loop for Ms milliseconds; the library needs the window alive
/// while an unattended pass waits for traffic to arrive.
procedure PumpMessages(const Ms: Integer);

/// Draw the live window into a PNG next to the exe. PaintTo, not a redraw, so
/// the file shows what the user actually sees (clipping included).
procedure SnapshotForm(AForm: TCustomForm; const FileName: string);

/// True when every sampled pixel has the same colour. A window photographed
/// before its first paint comes out as one flat sheet, which is exactly what
/// the retry loop in SnapshotForm needs to detect.
function SnapshotLooksBlank(Bmp: TBitmap): Boolean;

/// Save a text file as UTF-8 (the strings are already UTF-8 in Lazarus).
procedure SaveTextFile(SL: TStrings; const FileName: string);

/// Append a startup/crash note to <exe>_startup_error.txt. A demo copied to a
/// test machine has no debugger attached, so the only useful evidence is a file
/// next to the exe that says what refused to run and why.
procedure ReportFatal(const Where, Text_: string);

/// Optional heartbeat log. A frozen GUI writes nothing, so the only way to see
/// where it stopped is a line per step, flushed immediately. Off unless the
/// command line carries -trace, so a normal run leaves no noise behind.
procedure TraceInit(const Switch: string);
procedure Trace(const Text_: string);

type
  /// Assign one instance to Application.OnException: LCL then reports a crashed
  /// message loop into the same file instead of a modal dialog nobody can see
  /// in an unattended run.
  TAppExceptionSink = class
  public
    procedure HandleException(Sender: TObject; E: Exception);
  end;

implementation

function ExeFolder: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

function ExeBaseName: string;
begin
  Result := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  if Result = '' then
    Result := 'mqtt_demo';
end;

function ExeSideFile(const Suffix: string): string;
begin
  Result := ExeFolder + ExeBaseName + Suffix;
end;

function ResolveExeSide(const FileName: string): string;
begin
  if FileName = '' then
    Result := ''
  else if ExtractFileDrive(FileName) <> '' then
    Result := FileName
  else
    Result := ExeFolder + FileName;
end;

procedure EnsureParentDir(const FileName: string);
var
  D: string;
begin
  D := ExtractFileDir(FileName);
  if D <> '' then
    ForceDirectories(D);
end;

function Utf8TextOf(const Data: TBytes): string;
begin
  Result := '';
  // Byte-for-byte copy: Lazarus keeps AnsiString in UTF-8, and a code page
  // round trip would silently replace every CJK character.
  SetLength(Result, Length(Data));
  if Length(Data) > 0 then
    Move(Data[0], Result[1], Length(Data));
end;

function Utf8BytesOf(const S: string): TBytes;
begin
  Result := nil;
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function Utf8ToMqttText(const S: string): TMqttText;
begin
  // .Bytes decodes real UTF-8, which is the only lossless entry point on FPC.
  Result.Bytes := Utf8BytesOf(S);
end;

function MqttTextToUtf8(const T: TMqttText): string;
begin
  Result := '';
  Result := Utf8TextOf(T.Bytes);
end;

procedure PumpMessages(const Ms: Integer);
var
  T0: QWord;
begin
  T0 := GetTickCount64;
  while (GetTickCount64 - T0) < QWord(Ms) do
  begin
    Sleep(10);
    Application.ProcessMessages;
    // Main thread: drain whatever the library posted from its reactors.
    MainThreadProgress.Progress;
  end;
end;

function SnapshotLooksBlank(Bmp: TBitmap): Boolean;
var
  x, y: Integer;
  First, C: TColor;
begin
  Result := True;
  if (Bmp.Width < 2) or (Bmp.Height < 2) then
    Exit;
  First := Bmp.Canvas.Pixels[0, 0];
  y := 0;
  while y < Bmp.Height do
  begin
    x := 0;
    while x < Bmp.Width do
    begin
      C := Bmp.Canvas.Pixels[x, y];
      if C <> First then
        Exit(False);
      Inc(x, 29);
    end;
    Inc(y, 23);
  end;
end;

procedure SnapshotForm(AForm: TCustomForm; const FileName: string);
var
  Bmp: TBitmap;
  Png: TPortableNetworkGraphic;
  Stream: TMemoryStream;
  Attempt: Integer;
  Target: string;
  {$IFDEF MSWINDOWS}
  Full: TBitmap;
  WR: TRect;
  Origin: TPoint;
  OX, OY, W, H: Integer;
  {$ENDIF}

  procedure PaintOnce(Dest: TBitmap);
  begin
    AForm.PaintTo(Dest.Canvas, 0, 0);
  end;

  { Encode in memory, then replace the file in one step. Writing the PNG
    straight to disk created a 0-byte _screen.png whenever the encoder refused
    the bitmap (window closed, client area gone), and a 0-byte "evidence" file
    is worse than a missing one because it looks like a real capture. }
  procedure SavePng;
  begin
    Png.Assign(Bmp);
    Stream.Size := 0;
    Stream.Position := 0;
    Png.SaveToStream(Stream);
    if Stream.Size < 512 then
      Exit;
    if FileExists(Target) then
      DeleteFile(Target);
    Stream.SaveToFile(Target);
  end;

begin
  { A closing or minimised window has no client area to photograph. Bail out
    before any file is created, so a failed capture leaves no artifact at all. }
  if (AForm = nil) or (AForm.ClientWidth < 2) or (AForm.ClientHeight < 2) then
    Exit;
  Target := ResolveExeSide(FileName);
  Bmp := TBitmap.Create;
  Png := TPortableNetworkGraphic.Create;
  Stream := TMemoryStream.Create;
  {$IFDEF MSWINDOWS}
  Full := TBitmap.Create;
  {$ENDIF}
  try
    Bmp.PixelFormat := pf24bit;
    Bmp.Width := AForm.ClientWidth;
    Bmp.Height := AForm.ClientHeight;
    {$IFDEF MSWINDOWS}
    { TForm.PaintTo on Windows prints the whole window, frame and caption
      included, anchored at the bitmap origin. Painting straight into a
      client-sized bitmap therefore pushed everything down by the caption height
      and cut the bottom row off. Paint into a window-sized bitmap and copy the
      client rectangle out of it, using the real frame offsets. }
    Full.PixelFormat := pf24bit;
    if GetWindowRect(AForm.Handle, WR) and (WR.Right > WR.Left) and
       (WR.Bottom > WR.Top) then
    begin
      Full.Width := WR.Right - WR.Left;
      Full.Height := WR.Bottom - WR.Top;
      Origin := AForm.ClientToScreen(Point(0, 0));
      OX := Origin.X - WR.Left;
      OY := Origin.Y - WR.Top;
      W := AForm.ClientWidth;
      H := AForm.ClientHeight;
      if (OX >= 0) and (OY >= 0) and (OX + W <= Full.Width) and
         (OY + H <= Full.Height) then
      begin
        Attempt := 0;
        repeat
          PaintOnce(Full);
          Bmp.Canvas.CopyRect(Rect(0, 0, W, H), Full.Canvas,
            Rect(OX, OY, OX + W, OY + H));
          if not SnapshotLooksBlank(Bmp) then
            Break;
          Inc(Attempt);
          Sleep(150);
          Application.ProcessMessages;
        until Attempt >= 6;
      end
      else
      begin
        PaintOnce(Full);
        Bmp.Canvas.CopyRect(Rect(0, 0, W, H), Full.Canvas, Rect(0, 0, W, H));
      end;
      if not SnapshotLooksBlank(Bmp) then
        SavePng;
      Exit;
    end;
    {$ENDIF}
    // A window captured before its first paint comes out black. That happens on
    // an unattended machine where nothing forces a redraw, so retry a few times
    // instead of shipping an empty picture as evidence.
    Attempt := 0;
    repeat
      PaintOnce(Bmp);
      if not SnapshotLooksBlank(Bmp) then
        Break;
      Inc(Attempt);
      Sleep(150);
      Application.ProcessMessages;
    until Attempt >= 6;
    if not SnapshotLooksBlank(Bmp) then
      SavePng;
  finally
    Stream.Free;
    Png.Free;
    Bmp.Free;
    {$IFDEF MSWINDOWS}
    Full.Free;
    {$ENDIF}
  end;
end;

procedure SaveTextFile(SL: TStrings; const FileName: string);
var
  Name: string;
begin
  Name := ResolveExeSide(FileName);
  EnsureParentDir(Name);
  SL.SaveToFile(Name);
end;

procedure ReportFatal(const Where, Text_: string);
var
  SL: TStringList;
  Name: string;
begin
  try
    Name := ExeSideFile('_startup_error.txt');
    SL := TStringList.Create;
    try
      if FileExists(Name) then
        SL.LoadFromFile(Name);
      SL.Add('--- ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
      SL.Add('when : ' + Where);
      SL.Add('exe  : ' + ParamStr(0));
      SL.Add('text : ' + Text_);
      SL.SaveToFile(Name);
    finally
      SL.Free;
    end;
  except
    // Nothing sensible left to do if even the dump cannot be written.
  end;
end;

procedure TAppExceptionSink.HandleException(Sender: TObject; E: Exception);
begin
  ReportFatal('message loop', E.ClassName + ': ' + E.Message);
  // Unattended runs must never hang: without this the window survives the
  // exception, keeps the .exe locked and the caller waits for a shot that will
  // never be written. The note above already says what went wrong.
  Application.Terminate;
end;

var
  GTrace: Boolean = False;

procedure TraceInit(const Switch: string);
begin
  GTrace := SameText(Switch, '-trace');
end;

procedure Trace(const Text_: string);
var
  F: TextFile;
  Name: string;
begin
  if not GTrace then
    Exit;
  Name := ExeSideFile('_trace.log');
  AssignFile(F, Name);
  try
    if FileExists(Name) then
      Append(F)
    else
      Rewrite(F);
    WriteLn(F, FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + Text_);
  finally
    CloseFile(F);
  end;
end;

end.
