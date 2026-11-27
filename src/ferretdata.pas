unit FerretData;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

{ Dataset indexing runs on the dataset's thread, including console programs. }

interface

uses Classes, SysUtils, DB, Ferret;

type
  TFerretDataErrorEvent = procedure(Sender: TObject; const Message: string) of object;

  TFerretDataFeed = class(TComponent)
  private
    FIndex: TFerretIndex;
    FDataSet: TDataSet;
    FSource: TDataSource;
    FLink: TDataLink;
    FFields: TStringList;
    FKeyField, FTitleField, FLastError: string;
    FActive, FScanning, FLinked: boolean;
    FAfterPost, FAfterDelete: TDataSetNotifyEvent;
    FOnError: TFerretDataErrorEvent;
    function FeedKey: string;
    procedure SetIndex(Value: TFerretIndex);
    procedure SetDataSet(Value: TDataSet);
    procedure SetKeyField(const Value: string);
    procedure SetTitleField(const Value: string);
    function GetFields: TStrings;
    procedure SetFields(Value: TStrings);
    procedure SetActive(Value: boolean);
    procedure FieldsChanged(Sender: TObject);
    procedure UpdateLink;
    procedure Unlink;
    procedure AfterPost(Data: TDataSet);
    procedure AfterDelete(Data: TDataSet);
    procedure ScanRows;
    function IndexedIds: TStringList;
    function MakeDocument: TFerretDocument;
    function Selected(Field: TField): boolean;
  protected
    procedure Loaded; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    // Reconcile the currently visible rows, preserving the current record.
    function Rescan: boolean;
    property LastError: string read FLastError;
  published
    // The index receiving the rows; it opens when needed.
    property Index: TFerretIndex read FIndex write SetIndex;
    // An open dataset is scanned as soon as both links are set.
    property DataSet: TDataSet read FDataSet write SetDataSet;
    // Unique, nonempty row key; empty uses the field named id, else the first field.
    property KeyField: string read FKeyField write SetKeyField;
    // Field names to search; empty includes every string and memo field.
    property Fields: TStrings read GetFields write SetFields;
    // Title source; empty uses title when present, else the first selected field.
    property TitleField: string read FTitleField write SetTitleField;
    // Follow dataset opening, posts and deletions; no work runs in the designer.
    property Active: boolean read FActive write SetActive default True;
    // A failed scan leaves an actionable message in LastError.
    property OnError: TFerretDataErrorEvent read FOnError write FOnError;
  end;

implementation

type
  TFeedLink = class(TDataLink)
    Feed: TFerretDataFeed;
    procedure ActiveChanged; override;
  end;

procedure TFeedLink.ActiveChanged;
begin
  inherited ActiveChanged;
  Feed.UpdateLink;
end;

function SameEvent(const A, B: TDataSetNotifyEvent): boolean;
begin
  Result := (TMethod(A).Code = TMethod(B).Code) and (TMethod(A).Data = TMethod(B).Data);
end;

constructor TFerretDataFeed.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FActive := True;
  FFields := TStringList.Create;
  FFields.OnChange := @FieldsChanged;
  FSource := TDataSource.Create(nil);
  FLink := TFeedLink.Create;
  TFeedLink(FLink).Feed := Self;
  FLink.DataSource := FSource;
end;

destructor TFerretDataFeed.Destroy;
begin
  Unlink;
  FLink.Free;
  FSource.Free;
  FFields.Free;
  inherited Destroy;
end;

procedure TFerretDataFeed.Loaded;
begin
  inherited Loaded;
  UpdateLink;
end;

procedure TFerretDataFeed.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation <> opRemove then Exit;
  if AComponent = FIndex then
  begin
    Unlink;
    FIndex := nil;
  end;
  if AComponent = FDataSet then
  begin
    Unlink;
    FDataSet := nil;
    FSource.DataSet := nil;
  end;
end;

procedure TFerretDataFeed.SetIndex(Value: TFerretIndex);
begin
  if Value = FIndex then Exit;
  Unlink;
  if FIndex <> nil then FIndex.RemoveFreeNotification(Self);
  FIndex := Value;
  if FIndex <> nil then FIndex.FreeNotification(Self);
  UpdateLink;
end;

procedure TFerretDataFeed.SetDataSet(Value: TDataSet);
begin
  if Value = FDataSet then Exit;
  Unlink;
  if FDataSet <> nil then FDataSet.RemoveFreeNotification(Self);
  FDataSet := Value;
  if FDataSet <> nil then FDataSet.FreeNotification(Self);
  FSource.DataSet := Value;
  UpdateLink;
end;

procedure TFerretDataFeed.SetKeyField(const Value: string);
begin
  if Value = FKeyField then Exit;
  FKeyField := Value;
  UpdateLink;
end;

procedure TFerretDataFeed.SetTitleField(const Value: string);
begin
  if Value = FTitleField then Exit;
  FTitleField := Value;
  UpdateLink;
end;

function TFerretDataFeed.GetFields: TStrings;
begin
  Result := FFields;
end;

procedure TFerretDataFeed.SetFields(Value: TStrings);
begin
  FFields.Assign(Value);
end;

procedure TFerretDataFeed.FieldsChanged(Sender: TObject);
begin
  UpdateLink;
end;

procedure TFerretDataFeed.SetActive(Value: boolean);
begin
  if Value = FActive then Exit;
  FActive := Value;
  UpdateLink;
end;

procedure TFerretDataFeed.Unlink;
begin
  if not FLinked then Exit;
  FLinked := False;
  if SameEvent(FDataSet.AfterPost, @AfterPost) then FDataSet.AfterPost := FAfterPost;
  if SameEvent(FDataSet.AfterDelete, @AfterDelete) then FDataSet.AfterDelete := FAfterDelete;
end;

procedure TFerretDataFeed.UpdateLink;
begin
  if FScanning then Exit;
  if (ComponentState * [csLoading, csDesigning, csDestroying] <> []) or not FActive or (FIndex = nil) or (FDataSet = nil) then
  begin
    Unlink;
    Exit;
  end;
  if not FLinked then
  begin
    FAfterPost := FDataSet.AfterPost;
    FAfterDelete := FDataSet.AfterDelete;
    FDataSet.AfterPost := @AfterPost;
    FDataSet.AfterDelete := @AfterDelete;
    FLinked := True;
  end;
  if FDataSet.Active then Rescan;
end;

procedure TFerretDataFeed.AfterPost(Data: TDataSet);
begin
  Rescan;
  if Assigned(FAfterPost) then FAfterPost(Data);
end;

procedure TFerretDataFeed.AfterDelete(Data: TDataSet);
begin
  Rescan;
  if Assigned(FAfterDelete) then FAfterDelete(Data);
end;

function TFerretDataFeed.Selected(Field: TField): boolean;
begin
  if FFields.Count > 0 then Exit(FFields.IndexOf(Field.FieldName) >= 0);
  Result := Field.DataType in [ftString, ftWideString, ftFixedChar, ftFixedWideChar, ftMemo, ftWideMemo, ftFmtMemo];
end;

function TFerretDataFeed.FeedKey: string;
begin
  Result := 'dataset:' + Name + ':' + FDataSet.Name;
end;

function TFerretDataFeed.MakeDocument: TFerretDocument;
var
  Key, Title, Field: TField;
  I: integer;
begin
  if FKeyField <> '' then Key := FDataSet.FindField(FKeyField)
  else
  begin
    Key := FDataSet.FindField('id');
    if (Key = nil) and (FDataSet.FieldCount > 0) then Key := FDataSet.Fields[0];
  end;
  if Key = nil then raise EFerret.Create('Set KeyField to a unique field in the dataset.');
  if Key.IsNull or (Key.AsString = '') then raise EFerret.Create('Give every row a nonempty, unique KeyField value.');
  Title := nil;
  if FTitleField <> '' then
  begin
    Title := FDataSet.FindField(FTitleField);
    if Title = nil then raise EFerret.Create('TitleField was not found. Set it to a dataset field name.');
  end
  else
    Title := FDataSet.FindField('title');
  if Title = nil then
    for I := 0 to FDataSet.FieldCount - 1 do
      if Selected(FDataSet.Fields[I]) then
      begin
        Title := FDataSet.Fields[I];
        Break;
      end;
  Result := TFerretDocument.Create(Key.AsString);
  Result.SetFact('$ferret.data', FeedKey);
  try
    if Title <> nil then Result.AddField('title', Title.AsString, 3);
    for I := 0 to FDataSet.FieldCount - 1 do
    begin
      Field := FDataSet.Fields[I];
      if Selected(Field) and (Field <> Title) and ((Title = nil) or (Field.FieldName <> 'title')) then Result.AddField(Field.FieldName, Field.AsString);
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TFerretDataFeed.IndexedIds: TStringList;
var
  Entries: TFerretDocumentList;
  I, J: integer;
begin
  Result := TStringList.Create;
  try
    Entries := FIndex.Documents(True);
    for I := 0 to High(Entries) do
      for J := 0 to High(Entries[I].Facts) do
        if (Entries[I].Facts[J].Name = '$ferret.data') and (Entries[I].Facts[J].Text = FeedKey) then Result.Add(Entries[I].Id);
  except
    Result.Free;
    raise;
  end;
end;

procedure TFerretDataFeed.ScanRows;
var
  Mark: TBookmark;
  Seen, Previous: TStringList;
  Doc: TFerretDocument;
  I: integer;
begin
  if FIndex = nil then raise EFerret.Create('Set the data feed Index property.');
  if (FDataSet = nil) or not FDataSet.Active then raise EFerret.Create('Set DataSet to an open dataset, then call Rescan.');
  if FDataSet.State <> dsBrowse then raise EFerret.Create('Post or cancel the current edit before calling Rescan.');
  if FDataSet.IsUniDirectional then raise EFerret.Create('Use a dataset that supports First and bookmarks.');
  for I := 0 to FFields.Count - 1 do
    if FDataSet.FindField(FFields[I]) = nil then raise EFerret.Create('Field "' + FFields[I] + '" was not found. Correct the Fields list.');
  Seen := TStringList.Create;
  Seen.Sorted := True;
  Seen.CaseSensitive := True;
  Previous := nil;
  try
    Previous := IndexedIds;
    Mark := FDataSet.GetBookmark;
    FDataSet.DisableControls;
    try
      FDataSet.First;
      while not FDataSet.EOF do
      begin
        Doc := MakeDocument;
        try
          if Seen.IndexOf(Doc.Id) >= 0 then raise EFerret.Create('KeyField contains duplicate values. Choose a unique key field.');
          Seen.Add(Doc.Id);
          FIndex.Add(Doc);
        finally
          Doc.Free;
        end;
        FDataSet.Next;
      end;
      for I := 0 to Previous.Count - 1 do
        if Seen.IndexOf(Previous[I]) < 0 then FIndex.Remove(Previous[I]);
      FIndex.Commit;
    finally
      if FDataSet.BookmarkValid(Mark) then FDataSet.GotoBookmark(Mark);
      FDataSet.FreeBookmark(Mark);
      FDataSet.EnableControls;
    end;
  finally
    Seen.Free;
    Previous.Free;
  end;
end;

function TFerretDataFeed.Rescan: boolean;
begin
  Result := False;
  if FScanning or (ComponentState * [csDesigning, csLoading, csDestroying] <> []) then Exit;
  FScanning := True;
  try
    FLastError := '';
    try
      ScanRows;
      Result := True;
    except
      on E: Exception do FLastError := E.Message;
    end;
  finally
    FScanning := False;
  end;
  if (FLastError <> '') and Assigned(FOnError) then FOnError(Self, FLastError);
end;

end.
