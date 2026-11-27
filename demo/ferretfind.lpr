program FerretFind;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

uses
  SysUtils,
  Ferret,
  FerretConsole;

  procedure Run;
  var
    Index: TFerretIndex;
    Stats: TFerretFileStats;
    I: integer;
    Text: string;
  begin
    if ParamCount = 0 then
    begin
      WriteLn('Usage: ferretfind folder [query words]');
      WriteLn('With no query arguments, enter one query per line; end input to quit.');
      Exit;
    end;
    Index := TFerretIndex.Create('');
    try
      IndexFolder(Index, ParamStr(1), Stats);
      WriteLn('Indexed ', Stats.Documents, ' documents, ', Stats.Bytes, ' bytes; skipped ', Stats.Skipped, '.');
      if ParamCount > 1 then
      begin
        Text := ParamStr(2);
        for I := 3 to ParamCount do Text := Text + ' ' + ParamStr(I);
        PrintHits(Index, Text);
      end
      else
        while not EOF(Input) do
        begin
          ReadLn(Text);
          if Trim(Text) = '' then Continue;
          try
            PrintHits(Index, Text);
          except
            on E: EFerret do WriteLn(StdErr, E.Message);
          end;
        end;
    finally
      Index.Free;
    end;
  end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      WriteLn(StdErr, E.Message);
      Halt(1);
    end;
  end;
end.
