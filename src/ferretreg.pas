unit FerretReg;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

interface

procedure Register;

implementation

uses Classes, LResources, Ferret, FerretFiles, FerretData, FerretControls;

procedure Register;
begin
  RegisterComponents('Ferret', [TFerretIndex, TFerretFolderFeed, TFerretDataFeed, TFerretSearchBox, TFerretResultList, TFerretStatusLabel]);
end;

initialization
  {$I ferretpalette.lrs}
end.
