{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit FerretPkg;

{$warn 5023 off : no warning about unused units}
interface

uses
  Ferret, FerretTypes, FerretText, FerretIO, FerretCodec, FerretSegment,
  FerretStore, FerretQuery, FerretRank, FerretSnip, FerretRead, FerretSync,
  FerretFiles, FerretControls, FerretReg, FerretData, FerretCache,
  FerretCompress, FerretCRC, FerretStem, FerretSpell, FerretSuggest,
  FerretComplete, LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('FerretReg', @FerretReg.Register);
end;

initialization
  RegisterPackage('FerretPkg', @Register);
end.
