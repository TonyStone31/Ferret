unit DemoMain;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

{ Choose a folder and type: the four components are linked in the Object
  Inspector, and the only code is the folder button and opening a hit. }

interface

uses Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs, LCLIntf, Ferret, FerretFiles, FerretControls;

type
  TDemoForm = class(TForm)
    FolderButton: TButton;
    StatusLabel: TFerretStatusLabel;
    SearchBox: TFerretSearchBox;
    ResultList: TFerretResultList;
    Index: TFerretIndex;
    Feed: TFerretFolderFeed;
    FolderDialog: TSelectDirectoryDialog;
    procedure FolderButtonClick(Sender: TObject);
    procedure ResultListOpen(Sender: TObject; const Hit: TFerretHit);
  end;

var
  DemoForm: TDemoForm;

implementation

{$R *.lfm}

procedure TDemoForm.FolderButtonClick(Sender: TObject);
begin
  if FolderDialog.Execute then Feed.Folder := FolderDialog.FileName;
end;

procedure TDemoForm.ResultListOpen(Sender: TObject; const Hit: TFerretHit);
begin
  OpenDocument(Feed.FileNameOf(Hit.Id));
end;

end.
