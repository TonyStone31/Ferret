unit FerretFiles;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

{ TFerretFolderFeed keeps an index current with a folder of files.  Link
  it to an index, name the folder, and it reads the files on a thread of
  its own.  It remembers each file's time and size, so a later scan reads
  only what changed and removes what is gone. }

interface

uses Classes, SysUtils, SyncObjs, StrUtils, Ferret, FerretRead, FerretSync, FerretCodec;

type
  TFerretFeedProgressEvent = procedure(Sender: TObject; Done, Total: integer; const FileName: string) of object;
  TFerretFeedDoneEvent = procedure(Sender: TObject; Added, Changed, Removed, Skipped: integer) of object;
  TFerretFeedErrorEvent = procedure(Sender: TObject; const Message: string) of object;

  TFerretFolderFeed = class(TComponent)
  private
    FIndex: TFerretIndex;
    FFolder, FMasks: string;
    FRecursive, FActive: boolean;
    FInterval: integer;
    FMaxFileSize: int64;
    FOnProgress: TFerretFeedProgressEvent;
    FOnDone: TFerretFeedDoneEvent;
    FOnError: TFerretFeedErrorEvent;
    FThread: TThread;
    // one scan at a time; the notes below belong to the running scan
    FScanLock: TCriticalSection;
    // relative path of each file seen, with a TFileNote
    FNotes: TStringList;
    // the folder and the notes file the notes were made for
    FNotesFolder, FNotesKey, FIdPrefix: string;
    FCancel: boolean;
    // what a scan tells the main thread; guarded by FStateLock
    FStateLock: TCriticalSection;
    FBusy, FProgressPending: boolean;
    FDone, FTotal, FAdded, FChanged, FRemoved, FSkipped, FFileCount: integer;
    FCurrentFile, FLastError, FAddError: string;
    FWatchers: array of TNotifyEvent;
    procedure SetIndex(Value: TFerretIndex);
    procedure SetFolder(const Value: string);
    procedure SetMasks(const Value: string);
    procedure SetRecursive(Value: boolean);
    procedure SetActive(Value: boolean);
    procedure SetInterval(Value: integer);
    procedure SetMaxFileSize(Value: int64);
    function GetBusy: boolean;
    function GetFileCount: integer;
    function GetLastError: string;
    function GetStatusText: string;
    function IsDormant: boolean;
    procedure UpdateRunning;
    procedure StopWork;
    procedure RunScan;
    procedure DoScan;
    procedure UseNotesFor(const Root: string);
    procedure ClearNotes;
    procedure LoadNotes;
    procedure SaveNotes;
    procedure ReconcileDocuments(Found: TStringList);
    procedure ListFiles(const Dir, Relative: string; Wanted, Found: TStrings);
    function AddDocument(Doc: TFerretDocument): boolean;
    procedure IndexFile(const Relative: string; Note: TObject);
    procedure RemoveFile(const Relative: string);
    procedure RemoveMissing(Found: TStringList);
    procedure StartCounting;
    procedure ReportProgress(const Relative: string; Total: integer);
    procedure Deliver(const Method: TThreadMethod);
    procedure DeliverProgress;
    procedure DeliverDone;
    procedure DeliverError;
    procedure NotifyWatchers;
  protected
    procedure Loaded; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    // Scans now and returns when done, on the calling thread, with the
    // events fired from inside the call.  For console programs and tests;
    // a program with a form sets Active instead.  False when it failed:
    // LastError says why.
    function Scan: boolean;
    // Looks for changes now, in the background.  Sets Active.
    procedure Rescan;
    // The full file name of a document id this feed made.
    function FileNameOf(const Id: string): string;
    // Stable document id for a path relative to this folder.
    function DocumentId(const Relative: string): string;
    // Called on the main thread whenever StatusText changes; for controls
    // that show the feed's state.
    procedure AddWatcher(const Watcher: TNotifyEvent);
    procedure RemoveWatcher(const Watcher: TNotifyEvent);
    // A scan is running.
    property Busy: boolean read GetBusy;
    // Files of the folder that are in the index.
    property FileCount: integer read GetFileCount;
    // Why the last scan failed; empty when it did not.
    property LastError: string read GetLastError;
    // The state in words: 'Indexing 12 of 340', '340 files indexed', or
    // what is missing or went wrong.
    property StatusText: string read GetStatusText;
  published
    // The index the files go into.
    property Index: TFerretIndex read FIndex write SetIndex;
    // The folder to index.  A document's id is the file's path below it,
    // with forward slashes.
    property Folder: string read FFolder write SetFolder;
    // Which files, as *.txt;*.md.  Empty takes every file type that has a
    // reader: text, Markdown, HTML and Pascal source, and those the
    // program registered.
    property Masks: string read FMasks write SetMasks;
    // Also the folders inside Folder.  Folders whose name starts with a
    // dot, and linked folders, are left out.  Default True.
    property Recursive: boolean read FRecursive write SetRecursive default True;
    // True scans in the background once Index and Folder are set, in any
    // order.  Nothing is scanned in the designer.  Default True.
    property Active: boolean read FActive write SetActive default True;
    // Seconds between scans for changes while Active; 0 scans once and
    // then only on Rescan.  Default 0.
    property Interval: integer read FInterval write SetInterval default 0;
    // Larger files are skipped.  Default 4 MB.
    property MaxFileSize: int64 read FMaxFileSize write SetMaxFileSize default FerretDefaultMaxFileSize;
    // A file is about to be read: Done of Total new or changed files.
    // Runs on the main thread.
    property OnProgress: TFerretFeedProgressEvent read FOnProgress write FOnProgress;
    // A scan finished: how many files were added, changed, removed, and
    // skipped as binary, too large or unreadable.  Runs on the main thread.
    property OnDone: TFerretFeedDoneEvent read FOnDone write FOnDone;
    // A scan failed, or files could not be added to the index.  The
    // message stays in LastError and StatusText.  Runs on the main thread.
    property OnError: TFerretFeedErrorEvent read FOnError write FOnError;
  end;

implementation

const
  NotesHeader = 'FerretFiles 2';

type
  // What was known of a file when it was last looked at.
  TFileNote = class
    Seconds, Size: int64;
    // False for a file that was skipped; it is not read again until it changes
    Indexed: boolean;
  end;

  TFeedThread = class(TThread)
  private
    FFeed: TFerretFolderFeed;
    FWake: TEvent;
  protected
    procedure Execute; override;
  public
    constructor Create(AFeed: TFerretFolderFeed);
    destructor Destroy; override;
    procedure Wake;
  end;

function NewNotes: TStringList;
begin
  Result := TStringList.Create;
  Result.UseLocale := False;
  Result.CaseSensitive := True;
  Result.Sorted := True;
  Result.OwnsObjects := True;
end;

function SameNote(A, B: TFileNote): boolean;
begin
  Result := (A.Seconds = B.Seconds) and (A.Size = B.Size);
end;

function NoteOf(const Rec: TSearchRec): TFileNote;
begin
  Result := TFileNote.Create;
  Result.Size := Rec.Size;
  try
    Result.Seconds := Round(Rec.TimeStamp * SecsPerDay);
  except
    // a time the system cannot express as a date
    on EConvertError do Result.Seconds := 0;
  end;
end;

function SplitMasks(const Masks: string): TStringList;
begin
  Result := TStringList.Create;
  Result.Delimiter := ';';
  Result.StrictDelimiter := True;
  if Trim(Masks) = '' then Result.DelimitedText := FerretReaderMasks
  else
    Result.DelimitedText := Masks;
end;

function MatchesMasks(const Name: string; Masks: TStrings): boolean;
var
  I: integer;
begin
  Result := False;
  for I := 0 to Masks.Count - 1 do
    if IsWild(Name, Trim(Masks[I]), True) then Exit(True);
end;

{ TFeedThread }

constructor TFeedThread.Create(AFeed: TFerretFolderFeed);
begin
  FFeed := AFeed;
  FWake := TEvent.Create(nil, True, False, '');
  inherited Create(True);
end;

destructor TFeedThread.Destroy;
begin
  inherited Destroy;
  FWake.Free;
end;

procedure TFeedThread.Wake;
begin
  FWake.SetEvent;
end;

procedure TFeedThread.Execute;
begin
  repeat
    FWake.ResetEvent;
    FFeed.RunScan;
    if Terminated then Break;
    if FFeed.FInterval > 0 then FWake.WaitFor(cardinal(FFeed.FInterval) * 1000)
    else
      FWake.WaitFor(INFINITE);
  until Terminated;
end;

{ TFerretFolderFeed }

constructor TFerretFolderFeed.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FRecursive := True;
  FActive := True;
  FMaxFileSize := FerretDefaultMaxFileSize;
  FScanLock := TCriticalSection.Create;
  FStateLock := TCriticalSection.Create;
  FNotes := NewNotes;
end;

destructor TFerretFolderFeed.Destroy;
begin
  StopWork;
  TThread.RemoveQueuedEvents(@DeliverProgress);
  TThread.RemoveQueuedEvents(@DeliverDone);
  TThread.RemoveQueuedEvents(@DeliverError);
  TThread.RemoveQueuedEvents(@NotifyWatchers);
  FNotes.Free;
  FStateLock.Free;
  FScanLock.Free;
  inherited Destroy;
end;

procedure TFerretFolderFeed.Loaded;
begin
  inherited Loaded;
  UpdateRunning;
end;

procedure TFerretFolderFeed.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FIndex) then
  begin
    StopWork;
    FIndex := nil;
  end;
end;

// In the designer, while loading and while going away nothing runs.
function TFerretFolderFeed.IsDormant: boolean;
begin
  Result := ComponentState * [csDesigning, csLoading, csDestroying] <> [];
end;

procedure TFerretFolderFeed.SetIndex(Value: TFerretIndex);
begin
  if Value = FIndex then Exit;
  StopWork;
  if FIndex <> nil then
  begin
    FIndex.RemoveFreeNotification(Self);
  end;
  FIndex := Value;
  ClearNotes;
  FNotesKey := '';
  FNotesFolder := '';
  if FIndex <> nil then
  begin
    FIndex.FreeNotification(Self);
    FNotesKey := '';
  end;
  UpdateRunning;
end;

procedure TFerretFolderFeed.SetFolder(const Value: string);
begin
  if Value = FFolder then Exit;
  StopWork;
  FFolder := Value;
  UpdateRunning;
end;

procedure TFerretFolderFeed.SetMasks(const Value: string);
begin
  if Value = FMasks then Exit;
  StopWork;
  FMasks := Value;
  UpdateRunning;
end;

procedure TFerretFolderFeed.SetRecursive(Value: boolean);
begin
  if Value = FRecursive then Exit;
  StopWork;
  FRecursive := Value;
  UpdateRunning;
end;

procedure TFerretFolderFeed.SetMaxFileSize(Value: int64);
begin
  if Value = FMaxFileSize then Exit;
  StopWork;
  FMaxFileSize := Value;
  UpdateRunning;
end;

procedure TFerretFolderFeed.SetActive(Value: boolean);
begin
  if Value = FActive then Exit;
  FActive := Value;
  UpdateRunning;
end;

procedure TFerretFolderFeed.SetInterval(Value: integer);
begin
  if Value < 0 then Value := 0;
  if Value = FInterval then Exit;
  FInterval := Value;
  // the thread takes the new pause after one more look
  if FThread <> nil then TFeedThread(FThread).Wake;
end;

// Starts or stops the thread so that it runs exactly while Active is set
// and there is an index and a folder to work with.
procedure TFerretFolderFeed.UpdateRunning;
var
  Wanted: boolean;
begin
  Wanted := FActive and not IsDormant and (FIndex <> nil) and not (csDestroying in FIndex.ComponentState) and (FFolder <> '');
  if Wanted and (FThread = nil) then
  begin
    // started only once FThread is set: the scan hands its events to it
    FThread := TFeedThread.Create(Self);
    FThread.Start;
  end
  else if not Wanted then StopWork;
  NotifyWatchers;
end;

// Returns when no scan touches the index or the notes any more.
procedure TFerretFolderFeed.StopWork;
begin
  FCancel := True;
  if FThread <> nil then
  begin
    FThread.Terminate;
    TFeedThread(FThread).Wake;
    FThread.WaitFor;
    TThread.RemoveQueuedEvents(FThread);
    FreeAndNil(FThread);
  end;
  // a Scan called on another thread
  FScanLock.Acquire;
  FScanLock.Release;
  FCancel := False;
  FProgressPending := False;
end;

procedure TFerretFolderFeed.Rescan;
begin
  if FThread <> nil then TFeedThread(FThread).Wake
  else
    Active := True;
end;

function TFerretFolderFeed.Scan: boolean;
begin
  RunScan;
  Result := LastError = '';
end;

function TFerretFolderFeed.DocumentId(const Relative: string): string;
begin
  Result := FIdPrefix + Relative;
end;

function TFerretFolderFeed.FileNameOf(const Id: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ExpandFileName(FFolder)) + StringReplace(Copy(Id, Length(FIdPrefix) + 1, MaxInt), '/', PathDelim, [rfReplaceAll]);
end;

{ The scan; on the feed's thread, or on the caller's in Scan }

procedure TFerretFolderFeed.RunScan;
var
  Failure: string;
begin
  FScanLock.Acquire;
  try
    Failure := '';
    StartCounting;
    Deliver(@NotifyWatchers);
    try
      DoScan;
    except
      on E: Exception do Failure := E.Message;
    end;
    if (Failure = '') and (FAddError <> '') then Failure := FAddError;
    FStateLock.Acquire;
    FBusy := False;
    FLastError := Failure;
    FStateLock.Release;
  finally
    FScanLock.Release;
  end;
  if FCancel then Exit;
  Deliver(@DeliverDone);
  if Failure <> '' then Deliver(@DeliverError);
end;

procedure TFerretFolderFeed.StartCounting;
begin
  FStateLock.Acquire;
  FBusy := True;
  FDone := 0;
  FTotal := 0;
  FAdded := 0;
  FChanged := 0;
  FRemoved := 0;
  FSkipped := 0;
  FCurrentFile := '';
  FAddError := '';
  FStateLock.Release;
end;

procedure TFerretFolderFeed.DoScan;
var
  Root: string;
  Wanted, Found, Work: TStringList;
  I, K: integer;
begin
  if FIndex = nil then raise EFerret.Create('The folder feed has no index: set its Index property.');
  if FFolder = '' then raise EFerret.Create('The folder feed has no folder: set its Folder property.');
  Root := IncludeTrailingPathDelimiter(ExpandFileName(FFolder));
  if not DirectoryExists(Root) then raise EFerret.Create('There is no folder ' + Root);
  FIndex.Open;
  UseNotesFor(Root);
  if FIndex.Count = 0 then ClearNotes;
  Wanted := SplitMasks(FMasks);
  Found := NewNotes;
  Work := TStringList.Create;
  try
    ListFiles(Root, '', Wanted, Found);
    if FCancel then Exit;
    ReconcileDocuments(Found);
    RemoveMissing(Found);
    for I := 0 to Found.Count - 1 do
      if not FNotes.Find(Found[I], K) or not SameNote(TFileNote(FNotes.Objects[K]), TFileNote(Found.Objects[I])) then
        Work.AddObject(Found[I], Found.Objects[I]);
    for I := 0 to Work.Count - 1 do
    begin
      if FCancel then Break;
      ReportProgress(Work[I], Work.Count);
      IndexFile(Work[I], Work.Objects[I]);
    end;
    if (Work.Count > 0) or (FRemoved > 0) then
    begin
      SaveNotes;
      FIndex.Commit;
    end;
  finally
    Work.Free;
    Found.Free;
    Wanted.Free;
  end;
end;

procedure TFerretFolderFeed.ListFiles(const Dir, Relative: string; Wanted, Found: TStrings);
var
  Rec: TSearchRec;
begin
  if FindFirst(Dir + AllFilesMask, faAnyFile, Rec) <> 0 then Exit;
  try
    repeat
      if FCancel then Exit;
      if Rec.Attr and faDirectory <> 0 then
      begin
        {$warn symbol_platform off}
        if FRecursive and (Rec.Name[1] <> '.') and (Rec.Attr and faSymLink = 0) then
          ListFiles(Dir + Rec.Name + PathDelim, Relative + Rec.Name + '/', Wanted, Found);
        {$warn symbol_platform on}
      end
      else if MatchesMasks(Rec.Name, Wanted) then Found.AddObject(Relative + Rec.Name, NoteOf(Rec));
    until FindNext(Rec) <> 0;
  finally
    FindClose(Rec);
  end;
end;

procedure TFerretFolderFeed.ReconcileDocuments(Found: TStringList);
var
  Entries: TFerretDocumentList;
  Owned: TStringList;
  I, K: integer;
  Relative: string;
begin
  Entries := FIndex.Documents;
  Owned := TStringList.Create;
  Owned.CaseSensitive := True;
  Owned.Sorted := True;
  try
    for I := 0 to High(Entries) do
    begin
      if Copy(Entries[I].Id, 1, Length(FIdPrefix)) <> FIdPrefix then Continue;
      Relative := Copy(Entries[I].Id, Length(FIdPrefix) + 1, MaxInt);
      Owned.Add(Relative);
      if not Found.Find(Relative, K) and not FNotes.Find(Relative, K) then
      begin
        FIndex.Remove(Entries[I].Id);
        Inc(FRemoved);
      end;
    end;
    for I := FNotes.Count - 1 downto 0 do
      if TFileNote(FNotes.Objects[I]).Indexed and (Owned.IndexOf(FNotes[I]) < 0) then
      begin
        FNotes.Delete(I);
        Dec(FFileCount);
      end;
  finally
    Owned.Free;
  end;
end;

procedure TFerretFolderFeed.RemoveMissing(Found: TStringList);
var
  I, K: integer;
begin
  for I := FNotes.Count - 1 downto 0 do
    if not Found.Find(FNotes[I], K) then RemoveFile(FNotes[I]);
end;

procedure TFerretFolderFeed.RemoveFile(const Relative: string);
var
  K: integer;
begin
  if not FNotes.Find(Relative, K) then Exit;
  if TFileNote(FNotes.Objects[K]).Indexed then
  begin
    FIndex.Remove(DocumentId(Relative));
    FStateLock.Acquire;
    Inc(FRemoved);
    Dec(FFileCount);
    FStateLock.Release;
  end;
  FNotes.Delete(K);
end;

function FileDocument(const Relative, Title, Body: string; Note: TFileNote): TFerretDocument;
begin
  Result := TFerretDocument.Create(Relative);
  if Title = '' then Result.AddField('title', ChangeFileExt(ExtractFileName(Relative), ''), 3)
  else
    Result.AddField('title', Title, 3);
  Result.AddField('body', Body);
  Result.SetDate('time', Note.Seconds / SecsPerDay);
  Result.SetFact('size', Note.Size);
  Result.SetFact('type', LowerCase(Copy(ExtractFileExt(Relative), 2, MaxInt)));
end;

// False when the index refuses the document; the first refusal is kept
// for OnError.
function TFerretFolderFeed.AddDocument(Doc: TFerretDocument): boolean;
begin
  Result := True;
  try
    FIndex.Add(Doc);
  except
    on E: EFerret do
    begin
      Result := False;
      if FAddError = '' then FAddError := Doc.Id + ': ' + E.Message;
    end;
  end;
end;

// Reads one new or changed file into the index and notes what it was.
procedure TFerretFolderFeed.IndexFile(const Relative: string; Note: TObject);
var
  Title, Body: string;
  Doc: TFerretDocument;
  Kept: TFileNote;
  K: integer;
  WasIndexed, Read: boolean;
begin
  WasIndexed := FNotes.Find(Relative, K) and TFileNote(FNotes.Objects[K]).Indexed;
  Read := FerretReadFile(FileNameOf(DocumentId(Relative)), FMaxFileSize, Title, Body) = frRead;
  if Read then
  begin
    Doc := FileDocument(DocumentId(Relative), Title, Body, TFileNote(Note));
    try
      Read := AddDocument(Doc);
    finally
      Doc.Free;
    end;
  end;
  // what the index holds of a file that can no longer be read is stale
  if WasIndexed and not Read then RemoveFile(Relative);
  Kept := TFileNote.Create;
  Kept.Seconds := TFileNote(Note).Seconds;
  Kept.Size := TFileNote(Note).Size;
  Kept.Indexed := Read;
  if FNotes.Find(Relative, K) then FNotes.Delete(K);
  FNotes.AddObject(Relative, Kept);
  FStateLock.Acquire;
  if not Read then Inc(FSkipped)
  else if WasIndexed then Inc(FChanged)
  else
  begin
    Inc(FAdded);
    Inc(FFileCount);
  end;
  FStateLock.Release;
end;

procedure TFerretFolderFeed.UseNotesFor(const Root: string);
var
  Key: string;
  I: integer;
begin
  Key := 'folder:' + Root;
  if Key = FNotesKey then
  begin
    ClearNotes;
    LoadNotes;
    Exit;
  end;
  // Changing this feed's folder removes only its previous documents.
  if FNotesFolder <> '' then
  begin
    for I := FNotes.Count - 1 downto 0 do RemoveFile(FNotes[I]);
    SaveNotes;
  end;
  FNotesKey := Key;
  FNotesFolder := Root;
  // The complete root makes namespaces independent without hash collisions.
  FIdPrefix := 'files:' + Root + ':';
  ClearNotes;
  LoadNotes;
end;

procedure TFerretFolderFeed.ClearNotes;
begin
  FNotes.Clear;
  FStateLock.Acquire;
  FFileCount := 0;
  FStateLock.Release;
end;

procedure TFerretFolderFeed.LoadNotes;
var
  D: TFerretDecoder;
  I, Count: integer;
  Note: TFileNote;
  Relative, Data: string;
begin
  Data := FIndex.ReadValue(FNotesKey);
  if Data = '' then Exit;
  D.Start(Data);
  if D.Text <> NotesHeader then Exit;
  if D.Text <> FNotesFolder then Exit;
  Count := D.Number;
  if Count > Length(Data) div 11 then raise EFerret.Create('Folder bookkeeping is damaged. Rebuild this index.');
  for I := 0 to Count - 1 do
  begin
    Relative := D.Text;
    Note := TFileNote.Create;
    try
      Note.Seconds := D.Fixed(8);
      Note.Size := D.U;
      Note.Indexed := D.Fixed(1) <> 0;
      FNotes.AddObject(Relative, Note);
      Note := nil;
    finally
      Note.Free;
    end;
  end;
  D.Finish;
  Count := 0;
  for I := 0 to FNotes.Count - 1 do
    if TFileNote(FNotes.Objects[I]).Indexed then Inc(Count);
  FStateLock.Acquire;
  FFileCount := Count;
  FStateLock.Release;
end;

procedure TFerretFolderFeed.SaveNotes;
var
  B: TFerretBuffer;
  I: integer;
  Note: TFileNote;
begin
  if FNotesKey = '' then Exit;
  B := TFerretBuffer.Create;
  try
    B.Text(NotesHeader);
    B.Text(FNotesFolder);
    B.U(FNotes.Count);
    for I := 0 to FNotes.Count - 1 do
    begin
      Note := TFileNote(FNotes.Objects[I]);
      B.Text(FNotes[I]);
      B.Fixed(Note.Seconds, 8);
      B.U(Note.Size);
      B.Fixed(Ord(Note.Indexed), 1);
    end;
    FIndex.WriteValue(FNotesKey, B.Data);
  finally
    B.Free;
  end;
end;

{ From the scan to the main thread }

procedure TFerretFolderFeed.Deliver(const Method: TThreadMethod);
begin
  FerretDeliver(FThread, Method);
end;

procedure TFerretFolderFeed.ReportProgress(const Relative: string; Total: integer);
var
  Wanted: boolean;
begin
  FStateLock.Acquire;
  Inc(FDone);
  FTotal := Total;
  FCurrentFile := Relative;
  // one waiting call shows the newest numbers; more would only queue up
  Wanted := not FProgressPending;
  FProgressPending := True;
  FStateLock.Release;
  if Wanted then Deliver(@DeliverProgress);
end;

procedure TFerretFolderFeed.DeliverProgress;
var
  Done, Total: integer;
  Current: string;
begin
  FStateLock.Acquire;
  FProgressPending := False;
  Done := FDone;
  Total := FTotal;
  Current := FCurrentFile;
  FStateLock.Release;
  if csDestroying in ComponentState then Exit;
  if Assigned(FOnProgress) then FOnProgress(Self, Done, Total, FileNameOf(Current));
  NotifyWatchers;
end;

procedure TFerretFolderFeed.DeliverDone;
begin
  // a form that is closing gets no more events
  if csDestroying in ComponentState then Exit;
  if Assigned(FOnDone) then FOnDone(Self, FAdded, FChanged, FRemoved, FSkipped);
  NotifyWatchers;
end;

procedure TFerretFolderFeed.DeliverError;
begin
  if csDestroying in ComponentState then Exit;
  if Assigned(FOnError) then FOnError(Self, LastError);
end;

procedure TFerretFolderFeed.AddWatcher(const Watcher: TNotifyEvent);
begin
  RemoveWatcher(Watcher);
  SetLength(FWatchers, Length(FWatchers) + 1);
  FWatchers[High(FWatchers)] := Watcher;
end;

procedure TFerretFolderFeed.RemoveWatcher(const Watcher: TNotifyEvent);
var
  I: integer;
begin
  for I := High(FWatchers) downto 0 do
    if (TMethod(FWatchers[I]).Code = TMethod(Watcher).Code) and (TMethod(FWatchers[I]).Data = TMethod(Watcher).Data) then
      Delete(FWatchers, I, 1);
end;

procedure TFerretFolderFeed.NotifyWatchers;
var
  Watchers: array of TNotifyEvent;
  I: integer;
begin
  if csDestroying in ComponentState then Exit;
  Watchers := Copy(FWatchers);
  for I := 0 to High(Watchers) do Watchers[I](Self);
end;

function TFerretFolderFeed.GetBusy: boolean;
begin
  Result := FBusy;
end;

function TFerretFolderFeed.GetFileCount: integer;
begin
  Result := FFileCount;
end;

function TFerretFolderFeed.GetLastError: string;
begin
  FStateLock.Acquire;
  Result := FLastError;
  FStateLock.Release;
end;

function TFerretFolderFeed.GetStatusText: string;
var
  Done, Total: integer;
begin
  FStateLock.Acquire;
  Done := FDone;
  Total := FTotal;
  FStateLock.Release;
  if csDesigning in ComponentState then Result := ''
  else if FIndex = nil then Result := 'No index: set the feed''s Index property'
  else if FFolder = '' then Result := 'No folder chosen'
  else if FBusy and (Total > 0) then Result := Format('Indexing %d of %d', [Done, Total])
  else if FBusy then Result := 'Looking for changes'
  else if LastError <> '' then Result := LastError
  else if not FActive and (FFileCount = 0) then Result := 'Not active'
  else
    Result := Format('%d files indexed', [FFileCount]);
end;

end.
