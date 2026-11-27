unit FerretConsole;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

interface

uses Classes, SysUtils, Ferret;

type
  TFerretFileStats = record
    Documents, Skipped: integer;
    Bytes: int64;
  end;

function ReadTextFile(const Name: string): string;
procedure IndexFolder(Index: TFerretIndex; const Folder: string; out Stats: TFerretFileStats);
procedure PrintHits(Index: TFerretIndex; const Text: string);

implementation

function ReadTextFile(const Name: string): string;
var
  Stream: TFileStream;
begin
  Result := '';
  Stream := TFileStream.Create(Name, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, Stream.Size);
    if Result <> '' then Stream.ReadBuffer(Result[1], Length(Result));
  finally
    Stream.Free;
  end;
end;

function TextExtension(const Name: string): boolean;
var
  Ext: string;
begin
  Ext := LowerCase(ExtractFileExt(Name));
  Result := (Ext = '.txt') or (Ext = '.md') or (Ext = '.pas') or (Ext = '.pp') or (Ext = '.inc') or (Ext = '.html');
end;

procedure Walk(Index: TFerretIndex; const Folder: string; var Stats: TFerretFileStats);
var
  Found: TSearchRec;
  Name, Text: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Folder) + AllFilesMask, faAnyFile, Found) <> 0 then Exit;
  try
    repeat
      if (Found.Name = '.') or (Found.Name = '..') then Continue;
      // A symbolic directory can lead back to a parent folder.
      if Found.Attr and faSymLink <> 0 then Continue;
      Name := IncludeTrailingPathDelimiter(Folder) + Found.Name;
      if Found.Attr and faDirectory <> 0 then Walk(Index, Name, Stats)
      else if TextExtension(Name) then
      begin
        try
          Text := ReadTextFile(Name);
          Index.Add(Name, ['title', Found.Name, 'body', Text]);
          Inc(Stats.Documents);
          Inc(Stats.Bytes, Length(Text));
        except
          on E: EFerret do Inc(Stats.Skipped);
          on E: EFOpenError do Inc(Stats.Skipped);
          on E: EReadError do Inc(Stats.Skipped);
        end;
      end;
    until FindNext(Found) <> 0;
  finally
    FindClose(Found);
  end;
end;

procedure IndexFolder(Index: TFerretIndex; const Folder: string; out Stats: TFerretFileStats);
begin
  Stats := Default(TFerretFileStats);
  if not DirectoryExists(Folder) then raise EFerret.Create('Folder does not exist: ' + Folder);
  Walk(Index, ExpandFileName(Folder), Stats);
end;

procedure PrintHits(Index: TFerretIndex; const Text: string);
var
  Query: TFerretQuery;
  Hits: TFerretHits;
  I, Total: integer;
begin
  Query := TFerretQuery.Create(Text);
  try
    Hits := Index.Search(Query, Total);
    WriteLn(Total, ' results');
    for I := 0 to High(Hits) do
    begin
      WriteLn(I + 1: 3, ' ', Hits[I].Score: 0: 4, ' ', Hits[I].Id);
      WriteLn('    ', StringReplace(StringReplace(Hits[I].Snippet, #10, ' ', [rfReplaceAll]), #13, '', [rfReplaceAll]));
    end;
  finally
    Query.Free;
  end;
end;

end.
