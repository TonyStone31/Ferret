unit FerretRead;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

{ Readers: a file becomes a title and a body of plain UTF-8 text.  Plain
  text, Markdown, HTML and Pascal source are here; a program adds its own
  with RegisterFerretReader. }

interface

uses Classes, SysUtils;

type
  // Source is the file's text as valid UTF-8.  A reader that finds no
  // title leaves it empty; the caller then uses the file's name.
  TFerretReader = procedure(const Source: string; out Title, Body: string);

  TFerretReadResult = (frRead, frTooBig, frBinary, frUnreadable);

const
  // Files larger than this are skipped unless the caller gives another limit.
  FerretDefaultMaxFileSize = 4 * 1024 * 1024;

// Extension with or without its dot, any case.  A later registration of
// the same extension replaces the earlier one.  Register before the
// first scan starts: scans read the list from their own thread.
procedure RegisterFerretReader(const Extension: string; Reader: TFerretReader);
// The reader for a file name, or nil when its extension has none.
function FerretReaderFor(const FileName: string): TFerretReader;
// The registered extensions as masks: *.txt;*.md;...
function FerretReaderMasks: string;

// Reads a file through the reader of its extension; an extension with no
// reader is read as plain text.
function FerretReadFile(const FileName: string; MaxSize: int64; out Title, Body: string): TFerretReadResult;

// Bytes of unknown encoding to valid UTF-8: UTF-8 and UTF-16 by their
// marks, valid UTF-8 as it is, anything else from the system code page
// or Latin-1.  Control characters other than line ends and tabs become
// spaces.
function FerretToUTF8(const Bytes: rawbytestring): string;
function FerretValidUTF8(const S: rawbytestring): boolean;

procedure ReadPlainText(const Source: string; out Title, Body: string);
procedure ReadMarkdown(const Source: string; out Title, Body: string);
procedure ReadHtml(const Source: string; out Title, Body: string);
procedure ReadPascal(const Source: string; out Title, Body: string);

implementation

uses HTMLDefs;

var
  // extension, lower case with its dot; the reader is in Objects
  Readers: TStringList;

function NormalExtension(const Extension: string): string;
begin
  Result := LowerCase(Extension);
  if (Result <> '') and (Result[1] <> '.') then Result := '.' + Result;
end;

procedure RegisterFerretReader(const Extension: string; Reader: TFerretReader);
var
  Ext: string;
  I: integer;
begin
  Ext := NormalExtension(Extension);
  I := Readers.IndexOf(Ext);
  if I < 0 then I := Readers.Add(Ext);
  Readers.Objects[I] := TObject(Pointer(Reader));
end;

function FerretReaderFor(const FileName: string): TFerretReader;
var
  I: integer;
begin
  I := Readers.IndexOf(LowerCase(ExtractFileExt(FileName)));
  if I < 0 then Result := nil
  else
    Result := TFerretReader(Pointer(Readers.Objects[I]));
end;

function FerretReaderMasks: string;
var
  I: integer;
begin
  Result := '';
  for I := 0 to Readers.Count - 1 do
  begin
    if Result <> '' then Result := Result + ';';
    Result := Result + '*' + Readers[I];
  end;
end;

{ Encoding }

// The length of the well-formed UTF-8 sequence at P, 0 when it is not one.
function SequenceLength(P, Last: pbyte): integer;
var
  Code: cardinal;
  I: integer;
begin
  case P^ of
    $00..$7F: Exit(1);
    $C2..$DF: Result := 2;
    $E0..$EF: Result := 3;
    $F0..$F4: Result := 4;
    else
      Exit(0);
  end;
  if P + Result - 1 > Last then Exit(0);
  Code := P^ and ($FF shr (Result + 1));
  for I := 1 to Result - 1 do
  begin
    if P[I] and $C0 <> $80 then Exit(0);
    Code := (Code shl 6) or (P[I] and $3F);
  end;
  // too long a form, a surrogate, or past the last code point
  if ((Result = 3) and (Code < $800)) or ((Result = 4) and (Code < $10000)) or ((Code >= $D800) and (Code <= $DFFF)) or (Code > $10FFFF) then Result := 0;
end;

function FerretValidUTF8(const S: rawbytestring): boolean;
var
  P, Last: pbyte;
  N: integer;
begin
  Result := True;
  if S = '' then Exit;
  P := pbyte(S);
  Last := P + Length(S) - 1;
  while P <= Last do
  begin
    N := SequenceLength(P, Last);
    if N = 0 then Exit(False);
    Inc(P, N);
  end;
end;

function Latin1ToUTF8(const S: rawbytestring): string;
var
  I, N: integer;
begin
  Result := '';
  SetLength(Result, 2 * Length(S));
  N := 0;
  for I := 1 to Length(S) do
    if Ord(S[I]) < $80 then
    begin
      Inc(N);
      Result[N] := S[I];
    end
    else
    begin
      Result[N + 1] := Chr($C0 or (Ord(S[I]) shr 6));
      Result[N + 2] := Chr($80 or (Ord(S[I]) and $3F));
      Inc(N, 2);
    end;
  SetLength(Result, N);
end;

function UTF16ToUTF8(const S: rawbytestring; BigEndian: boolean): string;
var
  Wide: unicodestring;
  I: integer;
begin
  Wide := '';
  SetLength(Wide, (Length(S) - 2) div 2);
  for I := 1 to Length(Wide) do
    if BigEndian then Wide[I] := widechar(Ord(S[2 * I + 1]) shl 8 or Ord(S[2 * I + 2]))
    else
      Wide[I] := widechar(Ord(S[2 * I + 2]) shl 8 or Ord(S[2 * I + 1]));
  Result := UTF8Encode(Wide);
end;

// A text file of the system code page, where the system has one that is
// not UTF-8 (Windows); empty when that cannot be told or converted.
function SystemCodePageToUTF8(const S: rawbytestring): string;
var
  Copied: rawbytestring;
begin
  Result := '';
  if (DefaultSystemCodePage = CP_UTF8) or (DefaultSystemCodePage = CP_ACP) or (DefaultSystemCodePage = CP_NONE) then Exit;
  Copied := S;
  SetCodePage(Copied, DefaultSystemCodePage, False);
  SetCodePage(Copied, CP_UTF8, True);
  if not FerretValidUTF8(Copied) then Exit;
  // UTF-8 bytes under the label every other string here has
  SetCodePage(Copied, CP_ACP, False);
  Result := Copied;
end;

procedure BlankControlCharacters(var S: string);
var
  I: integer;
begin
  for I := 1 to Length(S) do
    if (S[I] < ' ') and not (S[I] in [#9, #10, #13]) then S[I] := ' ';
end;

function FerretToUTF8(const Bytes: rawbytestring): string;
begin
  if Copy(Bytes, 1, 3) = #$EF#$BB#$BF then Result := Copy(Bytes, 4, MaxInt)
  else if Copy(Bytes, 1, 2) = #$FF#$FE then Result := UTF16ToUTF8(Bytes, False)
  else if Copy(Bytes, 1, 2) = #$FE#$FF then Result := UTF16ToUTF8(Bytes, True)
  else
    Result := Bytes;
  if not FerretValidUTF8(Result) then
  begin
    Result := SystemCodePageToUTF8(Bytes);
    if Result = '' then Result := Latin1ToUTF8(Bytes);
  end;
  BlankControlCharacters(Result);
end;

{ Files }

function LooksBinary(const Bytes: rawbytestring): boolean;
var
  I: integer;
begin
  Result := False;
  // UTF-16 text is full of zero bytes and is not binary
  if (Copy(Bytes, 1, 2) = #$FF#$FE) or (Copy(Bytes, 1, 2) = #$FE#$FF) then Exit;
  for I := 1 to Length(Bytes) do
    if Bytes[I] = #0 then Exit(True)
    else if I >= 8192 then Exit;
end;

function LoadBytes(const FileName: string; MaxSize: int64; out Bytes: rawbytestring): TFerretReadResult;
var
  Stream: TFileStream;
begin
  Bytes := '';
  try
    Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
    try
      if Stream.Size > MaxSize then Exit(frTooBig);
      SetLength(Bytes, Stream.Size);
      if Bytes <> '' then Stream.ReadBuffer(Bytes[1], Length(Bytes));
    finally
      Stream.Free;
    end;
    Result := frRead;
  except
    on EStreamError do Result := frUnreadable;
  end;
end;

function FerretReadFile(const FileName: string; MaxSize: int64; out Title, Body: string): TFerretReadResult;
var
  Bytes: rawbytestring;
  Reader: TFerretReader;
begin
  Title := '';
  Body := '';
  Result := LoadBytes(FileName, MaxSize, Bytes);
  if Result <> frRead then Exit;
  if LooksBinary(Bytes) then Exit(frBinary);
  Reader := FerretReaderFor(FileName);
  if Reader = nil then Reader := @ReadPlainText;
  Reader(FerretToUTF8(Bytes), Title, Body);
end;

{ Plain text }

procedure ReadPlainText(const Source: string; out Title, Body: string);
begin
  Title := '';
  Body := Source;
end;

{ Markdown }

// [text](address) and ![text](address) leave their text.
function DropLinkAddresses(const Line: string): string;
var
  I, Close, Stop: integer;
begin
  Result := '';
  I := 1;
  while I <= Length(Line) do
  begin
    if Line[I] = '[' then
    begin
      Close := Pos('](', Copy(Line, I, MaxInt));
      Stop := 0;
      if Close > 0 then Stop := Pos(')', Copy(Line, I + Close, MaxInt));
      if Stop > 0 then
      begin
        Result := Result + Copy(Line, I + 1, Close - 2);
        Inc(I, Close + Stop);
        Continue;
      end;
    end;
    if not ((Line[I] = '!') and (I < Length(Line)) and (Line[I + 1] = '[')) then Result := Result + Line[I];
    Inc(I);
  end;
end;

function DropMarkdownMarks(const Line: string): string;
var
  I: integer;
begin
  Result := DropLinkAddresses(Line);
  for I := Length(Result) downto 1 do
    if Result[I] in ['*', '`', '~'] then Delete(Result, I, 1);
  // heading and quote marks at the start of the line
  I := 1;
  while (I <= Length(Result)) and (Result[I] in ['#', '>', ' ']) do Inc(I);
  if Pos('#', Copy(Result, 1, I - 1)) + Pos('>', Copy(Result, 1, I - 1)) > 0 then Delete(Result, 1, I - 1);
end;

function IsMarkdownRule(const Line: string): boolean;
var
  I: integer;
begin
  Result := Length(Line) >= 3;
  for I := 1 to Length(Line) do
    if not (Line[I] in ['-', '=', '`', '~', ':', '|', ' ']) then Exit(False);
end;

procedure ReadMarkdown(const Source: string; out Title, Body: string);
var
  Lines: TStringList;
  I: integer;
  Line: string;
begin
  Title := '';
  Lines := TStringList.Create;
  try
    Lines.Text := Source;
    for I := Lines.Count - 1 downto 0 do
    begin
      Line := TrimRight(Lines[I]);
      // code fences, heading underlines and table rules carry no words
      if IsMarkdownRule(Trim(Line)) or (Copy(TrimLeft(Line), 1, 3) = '```') then
      begin
        Lines.Delete(I);
        Continue;
      end;
      Lines[I] := DropMarkdownMarks(Line);
      if Copy(TrimLeft(Line), 1, 1) = '#' then Title := Trim(Lines[I]);
    end;
    Body := Lines.Text;
  finally
    Lines.Free;
  end;
end;

{ HTML }

function CodePointText(Code: integer): string;
var
  Point: UCS4String;
begin
  Point := nil;
  SetLength(Point, 2);
  Point[0] := Code;
  Point[1] := 0;
  Result := UTF8Encode(UCS4StringToUnicodeString(Point));
end;

function EntityText(const Name: string): string;
var
  Code: integer;
  Entity: widechar;
begin
  Result := '';
  Entity := #0;
  if Name = '' then Exit;
  if Name[1] <> '#' then
  begin
    if ResolveHTMLEntityReference(WideString(Name), Entity) then Result := UTF8Encode(unicodestring(Entity));
    Exit;
  end;
  if (Length(Name) > 1) and (Name[2] in ['x', 'X']) then Code := StrToIntDef('$' + Copy(Name, 3, 8), -1)
  else
    Code := StrToIntDef(Copy(Name, 2, 8), -1);
  if (Code >= 32) and (Code <= $10FFFF) and not ((Code >= $D800) and (Code <= $DFFF)) then
    Result := CodePointText(Code);
end;

function DecodeEntities(const S: string): string;
var
  I, Stop: integer;
  Decoded: string;
begin
  Result := '';
  I := 1;
  while I <= Length(S) do
  begin
    Decoded := '';
    if S[I] = '&' then
    begin
      Stop := I + 1;
      while (Stop <= Length(S)) and (Stop - I <= 10) and (S[Stop] in ['#', '0'..'9', 'A'..'Z', 'a'..'z']) do Inc(Stop);
      if (Stop <= Length(S)) and (S[Stop] = ';') then Decoded := EntityText(Copy(S, I + 1, Stop - I - 1));
    end;
    if Decoded = '' then
    begin
      Result := Result + S[I];
      Inc(I);
    end
    else
    begin
      Result := Result + Decoded;
      I := Stop + 1;
    end;
  end;
end;

// The element name of the tag starting at S[Start] = '<', lower case,
// with a leading slash for a closing tag.
function TagName(const S: string; Start: integer): string;
var
  I: integer;
begin
  I := Start + 1;
  if (I <= Length(S)) and (S[I] = '/') then Inc(I);
  while (I <= Length(S)) and (S[I] in ['0'..'9', 'A'..'Z', 'a'..'z']) do Inc(I);
  Result := LowerCase(Copy(S, Start + 1, I - Start - 1));
end;

// Where the text after the tag at Start begins; a script or style goes
// with everything up to its closing tag, a comment up to its end.
function AfterTag(const S: string; Start: integer; const Name: string): integer;
var
  Lower: string;
  Found: integer;
begin
  if Copy(S, Start, 4) = '<!--' then
  begin
    Found := Pos('-->', Copy(S, Start, MaxInt));
    if Found = 0 then Exit(Length(S) + 1);
    Exit(Start + Found + 2);
  end;
  if (Name = 'script') or (Name = 'style') then
  begin
    Lower := LowerCase(Copy(S, Start, MaxInt));
    Found := Pos('</' + Name, Lower);
    if Found = 0 then Exit(Length(S) + 1);
    Start := Start + Found - 1;
  end;
  Found := Pos('>', Copy(S, Start, MaxInt));
  if Found = 0 then Result := Length(S) + 1
  else
    Result := Start + Found;
end;

function IsInlineTag(const Name: string): boolean;
const
  Inlines = ' a abbr b bdi bdo cite code em font i kbd mark q s samp small span strong sub sup u var ';
var
  Bare: string;
begin
  Bare := Name;
  if Copy(Bare, 1, 1) = '/' then Delete(Bare, 1, 1);
  Result := Pos(' ' + Bare + ' ', Inlines) > 0;
end;

function CollapseBlankLines(const S: string): string;
var
  Lines: TStringList;
  I: integer;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := S;
    for I := Lines.Count - 1 downto 0 do
    begin
      Lines[I] := Trim(Lines[I]);
      if Lines[I] = '' then Lines.Delete(I);
    end;
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

procedure ReadHtml(const Source: string; out Title, Body: string);
var
  I, TextStart, Next: integer;
  Name, Heading, Wanted: string;

// text between tags goes to the body, or to the title being collected
  procedure TakeText(Stop: integer);
  var
    Part: string;
  begin
    Part := Copy(Source, TextStart, Stop - TextStart);
    if Wanted = 'title' then Title := Title + Part
    else
    begin
      if Wanted = 'h1' then Heading := Heading + Part;
      Body := Body + Part;
    end;
  end;

begin
  Title := '';
  Body := '';
  Heading := '';
  Wanted := '';
  I := 1;
  TextStart := 1;
  while I <= Length(Source) do
  begin
    if (Source[I] <> '<') or (I = Length(Source)) or not (Source[I + 1] in ['!', '/', '?', 'A'..'Z', 'a'..'z']) then
    begin
      Inc(I);
      Continue;
    end;
    TakeText(I);
    Name := TagName(Source, I);
    Next := AfterTag(Source, I, Name);
    if (Name = 'title') or ((Name = 'h1') and (Heading = '')) then Wanted := Name
    else if Name = '/' + Wanted then Wanted := '';
    // words on either side of a block tag are separate words
    if not IsInlineTag(Name) then Body := Body + LineEnding;
    I := Next;
    TextStart := Next;
  end;
  TakeText(Length(Source) + 1);
  Title := Trim(DecodeEntities(Title));
  if Title = '' then Title := Trim(DecodeEntities(Heading));
  Body := CollapseBlankLines(DecodeEntities(Body));
end;

{ Pascal }

// Skips blanks and comments from I on.
procedure SkipPascalSpace(const S: string; var I: integer);
var
  Found: integer;
begin
  while I <= Length(S) do
    if S[I] <= ' ' then Inc(I)
    else
    begin
      if S[I] = '{' then Found := Pos('}', Copy(S, I, MaxInt))
      else if Copy(S, I, 2) = '(*' then Found := Pos('*)', Copy(S, I, MaxInt)) + 1
      else if Copy(S, I, 2) = '//' then Found := Pos(#10, Copy(S, I, MaxInt))
      else
        Exit;
      if Found <= 1 then I := Length(S) + 1
      else
        Inc(I, Found);
    end;
end;

function PascalWord(const S: string; var I: integer): string;
var
  Start: integer;
begin
  SkipPascalSpace(S, I);
  Start := I;
  while (I <= Length(S)) and (S[I] in ['0'..'9', 'A'..'Z', 'a'..'z', '_', '.', '&']) do Inc(I);
  Result := Copy(S, Start, I - Start);
end;

procedure ReadPascal(const Source: string; out Title, Body: string);
var
  I: integer;
  Keyword: string;
begin
  Body := Source;
  Title := '';
  I := 1;
  Keyword := LowerCase(PascalWord(Source, I));
  if (Keyword = 'unit') or (Keyword = 'program') or (Keyword = 'library') or (Keyword = 'package') then Title := PascalWord(Source, I);
end;

initialization
  Readers := TStringList.Create;
  RegisterFerretReader('.txt', @ReadPlainText);
  RegisterFerretReader('.md', @ReadMarkdown);
  RegisterFerretReader('.markdown', @ReadMarkdown);
  RegisterFerretReader('.htm', @ReadHtml);
  RegisterFerretReader('.html', @ReadHtml);
  RegisterFerretReader('.pas', @ReadPascal);
  RegisterFerretReader('.pp', @ReadPascal);
  RegisterFerretReader('.inc', @ReadPascal);
  RegisterFerretReader('.lpr', @ReadPascal);
  RegisterFerretReader('.dpr', @ReadPascal);

finalization
  FreeAndNil(Readers);
end.
