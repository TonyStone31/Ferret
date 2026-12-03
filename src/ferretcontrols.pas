unit FerretControls;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

{ The visible side of Ferret: TFerretSearchBox, an edit that searches as
  it is typed in; TFerretResultList, which shows the hits; and
  TFerretStatusLabel, which shows what a folder feed is doing.  Linked in
  the Object Inspector they work with no code. }

interface

uses
  Classes, SysUtils, SyncObjs, Types, Math,
  // LCL
  LCLType, LCLIntf, LMessages, Controls, Graphics, StdCtrls, ExtCtrls, Forms,
  Ferret, FerretSync, FerretFiles;

type
  TFerretSearchBox = class;
  TFerretResultsEvent = procedure(Sender: TObject; const Hits: TFerretHits; Total: integer) of object;
  TFerretOpenEvent = procedure(Sender: TObject; const Hit: TFerretHit) of object;
  TFerretHitTextEvent = procedure(Sender: TObject; const Hit: TFerretHit; var Text: string) of object;
  TFerretErrorEvent = procedure(Sender: TObject; const Message: string) of object;

  // A stretch of one snippet line, drawn in one go.
  TFerretRun = record
    Left: integer;
    Text: string;
    Bold: boolean;
  end;
  TFerretRuns = array of TFerretRun;

  // Where one hit is drawn, measured for the current width and font.
  TFerretRow = record
    Top, Height: integer;
    Title, Info: string;
    Lines: array of TFerretRuns;
  end;

  { TFerretResultList }

  TFerretResultList = class(TCustomControl)
  private
    FHits: TFerretHits;
    FTotal, FItemIndex, FScrollTop, FSnippetLines: integer;
    FRows: array of TFerretRow;
    FContentHeight: integer;
    FNote, FEmptyText: string;
    FSearchInfo: TFerretSearchInfo;
    FShowingLabel, FSuggestionLabel: TLabel;
    FMeasuring: boolean;
    FHeaderHeight: integer;
    FSearchBox: TFerretSearchBox;
    FScrollBar: TScrollBar;
    FOnOpen: TFerretOpenEvent;
    FOnGetTitle, FOnGetInfo: TFerretHitTextEvent;
    FOnSelectionChange: TNotifyEvent;
    procedure SuggestionClick(Sender: TObject);
    procedure MeasureHeader(Room: integer);
    procedure MeasureLabels(Room: integer);
    procedure SetItemIndex(Value: integer);
    procedure SetSnippetLines(Value: integer);
    procedure SetEmptyText(const Value: string);
    function GetCount: integer;
    function IsEmptyTextStored: boolean;
    function Pad: integer;
    function ScrollBarWidth: integer;
    function ViewWidth: integer;
    function TitleOf(const Hit: TFerretHit): string;
    function InfoOf(const Hit: TFerretHit; const Title: string): string;
    function WrapSnippet(const Snippet: string; Room: integer): integer;
    procedure MeasureRows(Room: integer);
    procedure UpdateLayout;
    procedure PlaceScrollBar(Needed: boolean);
    procedure ScrollTo(Value: integer);
    procedure ScrollBarChange(Sender: TObject);
    procedure ShowItem(Item: integer);
    function ItemAt(Y: integer): integer;
    procedure PaintRow(const Row: TFerretRow; Selected: boolean);
    procedure PaintNote;
    procedure WMGetDlgCode(var Message: TLMNoParams); message LM_GETDLGCODE;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure CreateWnd; override;
    procedure FontChanged(Sender: TObject); override;
    procedure DoEnter; override;
    procedure DoExit; override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
    procedure DblClick; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: integer; MousePos: TPoint): boolean; override;
    class function GetControlClassDefaultSize: TSize; override;
  public
    constructor Create(AOwner: TComponent); override;
    // Shows these hits; Total is how many documents matched in all.  With
    // no hits the list shows EmptyText.
    procedure ShowHits(const Hits: TFerretHits; Total: integer); overload;
    procedure ShowHits(const Hits: TFerretHits; Total: integer; const Info: TFerretSearchInfo); overload;
    // Shows a line of text in place of hits: an error, for one.
    procedure ShowNote(const Note: string);
    // Empties the list; nothing is shown, as before the first search.
    procedure Clear;
    // Fires OnOpen for the selected hit, as Enter and a double click do.
    procedure OpenSelected;
    // The hits shown, best first.
    property Hits: TFerretHits read FHits;
    // How many hits are shown.
    property Count: integer read GetCount;
    // How many documents matched; more than Count when the search had a limit.
    property Total: integer read FTotal;
    // Correction and suggestion displayed above the hits.
    property SearchInfo: TFerretSearchInfo read FSearchInfo;
    // The selected hit's place in Hits; -1 when none is selected.
    property ItemIndex: integer read FItemIndex write SetItemIndex;
  published
    // Places the list against an edge of its parent; alClient fills it.
    property Align;
    // The parent edges the list keeps its distance to when the parent resizes.
    property Anchors;
    // Space around the list, to its neighbors and to the parent's edges.
    property BorderSpacing;
    // bsSingle draws the frame of a list box; bsNone draws none.
    property BorderStyle default bsSingle;
    // Background.  The default is the window color of the desktop theme.
    property Color default clWindow;
    // Smallest and largest width and height the list may take.
    property Constraints;
    // False takes no keys and no clicks.
    property Enabled;
    // The font of the text.  Titles and matched words use it in bold.
    property Font;
    // Tooltip text, shown when ShowHint is True.
    property Hint;
    // True takes Font from the parent.
    property ParentFont;
    // True takes ShowHint from the parent.
    property ParentShowHint;
    // The menu shown on a right click.
    property PopupMenu;
    // Shows Hint as a tooltip when the mouse rests on the list.
    property ShowHint;
    // The list's place in the form's Tab order.
    property TabOrder;
    // Tab moves the focus to the list.  Default True.
    property TabStop default True;
    // False hides the list.
    property Visible;
    // Shown when a search found nothing.  Default 'No results'.
    property EmptyText: string read FEmptyText write SetEmptyText stored IsEmptyTextStored;
    // How many lines of the matching passage each hit shows; 0 shows
    // none.  Default 2.
    property SnippetLines: integer read FSnippetLines write SetSnippetLines default 2;
    // A hit was chosen with Enter or a double click.  Hit.Id is the
    // document's id: a folder feed resolves it with FileNameOf.
    property OnOpen: TFerretOpenEvent read FOnOpen write FOnOpen;
    // Override the stored title; a missing title falls back to the id's name.
    property OnGetTitle: TFerretHitTextEvent read FOnGetTitle write FOnGetTitle;
    // Asks for the dim last line of a hit.  Text arrives as the id;
    // change it, or empty it to show no such line.
    property OnGetInfo: TFerretHitTextEvent read FOnGetInfo write FOnGetInfo;
    // Another hit was selected, by key, mouse or code.
    property OnSelectionChange: TNotifyEvent read FOnSelectionChange write FOnSelectionChange;
    // Fires before PopupMenu is shown; set Handled to True to show none.
    property OnContextPopup;
    // Fires when the list receives the focus.
    property OnEnter;
    // Fires when the list loses the focus.
    property OnExit;
    // Fires before the list handles a key; set Key to 0 to keep it out.
    property OnKeyDown;
  end;

  { TFerretSearchBox }

  TFerretSearchBox = class(TCustomEdit)
  private
    FIndex: TFerretIndex;
    FResultList: TFerretResultList;
    FDelay, FLimit: integer;
    FTimer: TTimer;
    FThread: TThread;
    // the number of the newest search asked for; older answers are dropped
    FSerial: integer;
    FLastError: string;
    FSearchInfo: TFerretSearchInfo;
    FAutoComplete: boolean;
    FCompletionPopup: TCustomForm;
    FCompletions: TFerretStrings;
    FCompletionIndex, FClosedSerial: integer;
    FOnResults: TFerretResultsEvent;
    FOnError: TFerretErrorEvent;
    procedure SetIndex(Value: TFerretIndex);
    procedure SetResultList(Value: TFerretResultList);
    procedure SetDelay(Value: integer);
    procedure SetLimit(Value: integer);
    procedure SetAutoComplete(Value: boolean);
    procedure HideCompletions(Sender: TObject);
    procedure DeliverCompletions;
    procedure ShowCompletions;
    function IsDormant: boolean;
    procedure TimerFired(Sender: TObject);
    procedure QueueSearch(Complete: boolean);
    procedure StopWork;
    procedure DeliverAnswer;
    procedure ShowResults(const Hits: TFerretHits; Total: integer);
    procedure Fail(const Message: string);
    procedure AcceptSuggestion(const Suggestion: string);
  protected
    procedure Change; override;
    procedure DoExit; override;
    procedure KeyDown(var Key: word; Shift: TShiftState); override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    // Searches for the text now, without waiting for Delay.
    procedure SearchNow;
    // Why the last search failed; empty when it did not.
    property LastError: string read FLastError;
    // Correction and suggestion from the latest completed search.
    property SearchInfo: TFerretSearchInfo read FSearchInfo;
    // Queries in the current drop-down, best first.
    property Completions: TFerretStrings read FCompletions;
    // The selected suggestion, or -1 before the arrow keys select one.
    property CompletionIndex: integer read FCompletionIndex;
  published
    // The index to search.
    property Index: TFerretIndex read FIndex write SetIndex;
    // A result list to fill with the hits; with it no code is needed.
    property ResultList: TFerretResultList read FResultList write SetResultList;
    // Milliseconds without a key before the text is searched for; 0
    // searches on every key.  Default 200.
    property Delay: integer read FDelay write SetDelay default 200;
    // The most hits one search returns.  Default 20.
    property Limit: integer read FLimit write SetLimit default 20;
    // Offer readable query completions under the box while typing. Default True.
    property AutoComplete: boolean read FAutoComplete write SetAutoComplete default True;
    // Places the box against an edge of its parent.
    property Align;
    // Left, right or centered text.
    property Alignment;
    // The parent edges the box keeps its distance to when the parent resizes.
    property Anchors;
    // Sets the height from the font.  Default True.
    property AutoSize;
    // A right-to-left mode for right-to-left text.
    property BiDiMode;
    // Space around the box, to its neighbors and to the parent's edges.
    property BorderSpacing;
    // bsSingle draws the frame of an edit box; bsNone draws none.
    property BorderStyle;
    // Background.  The default is the edit box color of the desktop theme.
    property Color;
    // Smallest and largest width and height the box may take.
    property Constraints;
    // False grays the box; it takes no focus and no keys.
    property Enabled;
    // The font of the text.
    property Font;
    // Tooltip text, shown when ShowHint is True.
    property Hint;
    // The most characters the box takes; 0 sets no limit.
    property MaxLength;
    // True takes BiDiMode from the parent.
    property ParentBiDiMode;
    // True takes Color from the parent.
    property ParentColor;
    // True takes Font from the parent.
    property ParentFont;
    // True takes ShowHint from the parent.
    property ParentShowHint;
    // The menu shown on a right click.
    property PopupMenu;
    // Shows Hint as a tooltip when the mouse rests on the box.
    property ShowHint;
    // The box's place in the form's Tab order.
    property TabOrder;
    // Tab moves the focus to the box.  Default True.
    property TabStop;
    // The words to search for.  Setting it in code searches too.
    property Text;
    // Gray text shown while the box is empty.  Default 'Search'; an
    // emptied hint comes back as the default, so use a space for none.
    property TextHint;
    // False hides the box.
    property Visible;
    // A search finished.  Hits are the best documents first, each with
    // its passage; Total is how many matched in all.  An emptied box
    // gives no hits and a Total of 0.  Runs on the main thread; answers
    // to text that was typed over since are dropped.
    property OnResults: TFerretResultsEvent read FOnResults write FOnResults;
    // A search failed: no index is set, or the words cannot be searched
    // for. Without a handler the message is
    // shown in ResultList.  It stays in LastError.
    property OnError: TFerretErrorEvent read FOnError write FOnError;
    // Fires on every change of the text, before any search.
    property OnChange;
    // Fires when the box receives the focus.
    property OnEnter;
    // Fires when the box loses the focus.
    property OnExit;
    // Fires before the box handles a key; set Key to 0 to keep it out.
    property OnKeyDown;
    // Fires for a character key.
    property OnKeyPress;
    // Fires when a key is released.
    property OnKeyUp;
  end;

  { TFerretStatusLabel }

  TFerretStatusLabel = class(TCustomLabel)
  private
    FFeed: TFerretFolderFeed;
    procedure SetFeed(Value: TFerretFolderFeed);
    procedure FeedChanged(Sender: TObject);
  protected
    procedure Loaded; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    destructor Destroy; override;
  published
    // The folder feed whose state the label shows: 'Indexing 12 of 340',
    // '340 files indexed', or what is missing or went wrong.
    property Feed: TFerretFolderFeed read FFeed write SetFeed;
    // Places the label against an edge of its parent.
    property Align;
    // Left, right or centered text.
    property Alignment;
    // The parent edges the label keeps its distance to when the parent resizes.
    property Anchors;
    // Sizes the label to its text.  Default True.
    property AutoSize;
    // Space around the label, to its neighbors and to the parent's edges.
    property BorderSpacing;
    // The text shown in the designer, and in the program until Feed is set.
    property Caption;
    // Background, when Transparent is False.
    property Color;
    // Smallest and largest width and height the label may take.
    property Constraints;
    // The font of the text.
    property Font;
    // Tooltip text, shown when ShowHint is True.
    property Hint;
    // Top, center or bottom, when the label is taller than its text.
    property Layout;
    // True takes Color from the parent.
    property ParentColor;
    // True takes Font from the parent.
    property ParentFont;
    // True takes ShowHint from the parent.
    property ParentShowHint;
    // Shows Hint as a tooltip when the mouse rests on the label.
    property ShowHint;
    // True lets the parent show through behind the text.
    property Transparent;
    // False hides the label.
    property Visible;
    // True breaks long text into lines.
    property WordWrap;
  end;

const
  // Around each matched word of a snippet; they cannot occur in text.
  FerretMarkOpen = #1;
  FerretMarkClose = #2;

implementation

type
  TCompletionPopup = class(TCustomForm)
  private
    FBox: TFerretSearchBox;
    function RowHeight: integer;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer); override;
  public
    constructor Create(Box: TFerretSearchBox); reintroduce;
  end;

  { One per search box.  It searches for the newest text asked for and
    keeps the answer for the main thread to fetch. }
  TSearchThread = class(TThread)
  private
    FBox: TFerretSearchBox;
    FIndex: TFerretIndex;
    FSlotLock: SyncObjs.TCriticalSection;
    FWake: TEvent;
    FAskedText: string;
    FAskedSerial, FAskedLimit: integer;
    FAskedComplete: boolean;
    FCompletionSerial: integer;
    FCompletions: TFerretStrings;
    FAnswerSerial, FAnswerTotal: integer;
    FAnswerHits: TFerretHits;
    FAnswerError: string;
    FAnswerInfo: TFerretSearchInfo;
    procedure Search(const Text: string; Serial, Limit: integer; Complete: boolean);
  protected
    procedure Execute; override;
  public
    constructor Create(ABox: TFerretSearchBox);
    destructor Destroy; override;
    procedure Ask(const Text: string; Serial, Limit: integer; Complete: boolean);
    procedure FetchCompletions(out Serial: integer; out Values: TFerretStrings);
    procedure Wake;
    procedure Fetch(out Serial: integer; out Hits: TFerretHits; out Total: integer; out Error: string; out Info: TFerretSearchInfo);
  end;

constructor TCompletionPopup.Create(Box: TFerretSearchBox);
begin
  inherited CreateNew(Box);
  FBox := Box;
  ControlStyle := ControlStyle + [csNoFocus];
  BorderStyle := bsNone;
  FormStyle := fsSplash;
  ShowInTaskBar := stNever;
  // GTK3 places a borderless window that has a popup parent relative to
  // that parent instead of the screen, so there the list goes without one:
  // it is a popup window that stays above the form by itself.
  {$IFNDEF LCLGtk3}
  PopupMode := pmExplicit;
  PopupParent := GetParentForm(Box);
  {$ENDIF}
  Color := clWindow;
end;

function TCompletionPopup.RowHeight: integer;
begin
  Canvas.Font := Font;
  Result := Canvas.TextHeight('Mg') + 8;
end;

procedure TCompletionPopup.Paint;
var
  I, H: integer;
  Row: TRect;
begin
  H := RowHeight;
  for I := 0 to High(FBox.FCompletions) do
  begin
    Row := Rect(1, 1 + I * H, ClientWidth - 1, 1 + (I + 1) * H);
    Canvas.Brush.Color := clWindow;
    Canvas.Font.Color := clWindowText;
    if I = FBox.FCompletionIndex then
    begin
      Canvas.Brush.Color := clHighlight;
      Canvas.Font.Color := clHighlightText;
    end;
    Canvas.FillRect(Row);
    Canvas.TextRect(Row, Row.Left + 4, Row.Top + 4, FBox.FCompletions[I]);
  end;
  Canvas.Brush.Style := bsClear;
  Canvas.Pen.Color := clWindowFrame;
  Canvas.Rectangle(ClientRect);
  Canvas.Brush.Style := bsSolid;
end;

procedure TCompletionPopup.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Item: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Button <> mbLeft) or (Y < 1) then Exit;
  Item := (Y - 1) div RowHeight;
  if Item >= Length(FBox.FCompletions) then Exit;
  FBox.AcceptSuggestion(FBox.FCompletions[Item]);
end;

constructor TSearchThread.Create(ABox: TFerretSearchBox);
begin
  FBox := ABox;
  FIndex := ABox.Index;
  FSlotLock := SyncObjs.TCriticalSection.Create;
  FWake := TEvent.Create(nil, True, False, '');
  inherited Create(False);
end;

destructor TSearchThread.Destroy;
begin
  inherited Destroy;
  FWake.Free;
  FSlotLock.Free;
end;

procedure TSearchThread.Ask(const Text: string; Serial, Limit: integer; Complete: boolean);
begin
  FSlotLock.Acquire;
  FAskedText := Text;
  FAskedSerial := Serial;
  FAskedLimit := Limit;
  FAskedComplete := Complete;
  FSlotLock.Release;
  Wake;
end;

procedure TSearchThread.FetchCompletions(out Serial: integer; out Values: TFerretStrings);
begin
  FSlotLock.Acquire;
  try
    Serial := FCompletionSerial;
    Values := FCompletions;
  finally
    FSlotLock.Release;
  end;
end;

procedure TSearchThread.Wake;
begin
  FWake.SetEvent;
end;

procedure TSearchThread.Fetch(out Serial: integer; out Hits: TFerretHits; out Total: integer; out Error: string; out Info: TFerretSearchInfo);
begin
  FSlotLock.Acquire;
  Serial := FAnswerSerial;
  Hits := FAnswerHits;
  Total := FAnswerTotal;
  Error := FAnswerError;
  Info := FAnswerInfo;
  FSlotLock.Release;
end;

procedure TSearchThread.Execute;
var
  Text: string;
  Serial, Limit: integer;
  Complete: boolean;
begin
  Serial := 0;
  while not Terminated do
  begin
    FWake.WaitFor(INFINITE);
    FWake.ResetEvent;
    FSlotLock.Acquire;
    Text := FAskedText;
    Limit := FAskedLimit;
    Complete := FAskedComplete;
    // nothing new: woken only to end
    if FAskedSerial = Serial then Text := '';
    Serial := FAskedSerial;
    FSlotLock.Release;
    if not Terminated and (Text <> '') then Search(Text, Serial, Limit, Complete);
  end;
end;

procedure TSearchThread.Search(const Text: string; Serial, Limit: integer; Complete: boolean);
var
  Query: TFerretQuery;
  Hits: TFerretHits;
  Total: integer;
  Error: string;
  Info: TFerretSearchInfo;
  Values: TFerretStrings;
begin
  if Complete then
  begin
    Values := nil;
    try
      Values := FIndex.Complete(Text);
    except
      // Search reports malformed input and storage errors through its usual channel.
      on E: Exception do Values := nil;
    end;
    FSlotLock.Acquire;
    FCompletionSerial := Serial;
    FCompletions := Values;
    FSlotLock.Release;
    FerretDeliver(Self, @FBox.DeliverCompletions);
  end;
  Hits := nil;
  Total := 0;
  Error := '';
  Info := Default(TFerretSearchInfo);
  Query := TFerretQuery.Create(Text);
  try
    Query.Limit := Limit;
    Query.CorrectSpelling := True;
    Query.OpenMarker := FerretMarkOpen;
    Query.CloseMarker := FerretMarkClose;
    try
      Hits := FIndex.Search(Query, Total, Info);
    except
      on E: Exception do Error := E.Message;
    end;
  finally
    Query.Free;
  end;
  FSlotLock.Acquire;
  FAnswerSerial := Serial;
  FAnswerHits := Hits;
  FAnswerTotal := Total;
  FAnswerError := Error;
  FAnswerInfo := Info;
  FSlotLock.Release;
  FerretDeliver(Self, @FBox.DeliverAnswer);
end;

function TextColorOf(Control: TControl): TColor;
begin
  Result := Control.Font.Color;
  if Result = clDefault then Result := clWindowText;
end;

{ TFerretResultList }

constructor TFerretResultList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle + [csOpaque, csClickEvents, csDoubleClicks] - [csSetCaption, csAcceptsControls];
  FItemIndex := -1;
  FSnippetLines := 2;
  FEmptyText := 'No results';
  BorderStyle := bsSingle;
  ParentColor := False;
  Color := clWindow;
  TabStop := True;
  FScrollBar := TScrollBar.Create(Self);
  FScrollBar.ControlStyle := FScrollBar.ControlStyle + [csNoDesignSelectable];
  FScrollBar.Kind := sbVertical;
  FScrollBar.TabStop := False;
  FScrollBar.Visible := False;
  FScrollBar.OnChange := @ScrollBarChange;
  FScrollBar.Parent := Self;
  FShowingLabel := TLabel.Create(Self);
  FShowingLabel.Parent := Self;
  FShowingLabel.Visible := False;
  // sized by the list: a label that sizes itself fights the bounds it is given
  FShowingLabel.AutoSize := False;
  FShowingLabel.WordWrap := True;
  FShowingLabel.Font.Color := clGrayText;
  FSuggestionLabel := TLabel.Create(Self);
  FSuggestionLabel.Parent := Self;
  FSuggestionLabel.Visible := False;
  // sized by the list: a label that sizes itself fights the bounds it is given
  FSuggestionLabel.AutoSize := False;
  FSuggestionLabel.WordWrap := True;
  FSuggestionLabel.Font.Color := clHotLight;
  FSuggestionLabel.Font.Style := [fsUnderline];
  FSuggestionLabel.Cursor := crHandPoint;
  FSuggestionLabel.OnClick := @SuggestionClick;
  with GetControlClassDefaultSize do SetInitialBounds(0, 0, CX, CY);
end;

class function TFerretResultList.GetControlClassDefaultSize: TSize;
begin
  Result.CX := 320;
  Result.CY := 240;
end;

function TFerretResultList.GetCount: integer;
begin
  Result := Length(FHits);
end;

function TFerretResultList.IsEmptyTextStored: boolean;
begin
  Result := FEmptyText <> 'No results';
end;

procedure TFerretResultList.SetEmptyText(const Value: string);
begin
  if Value = FEmptyText then Exit;
  FEmptyText := Value;
  Invalidate;
end;

procedure TFerretResultList.SetSnippetLines(Value: integer);
begin
  if Value < 0 then Value := 0;
  if Value = FSnippetLines then Exit;
  FSnippetLines := Value;
  UpdateLayout;
end;

procedure TFerretResultList.SetItemIndex(Value: integer);
begin
  if (Value < -1) or (Value >= Count) then Value := -1;
  if Value = FItemIndex then Exit;
  FItemIndex := Value;
  ShowItem(Value);
  Invalidate;
  if Assigned(FOnSelectionChange) then FOnSelectionChange(Self);
end;

procedure TFerretResultList.ShowHits(const Hits: TFerretHits; Total: integer);
begin
  ShowHits(Hits, Total, Default(TFerretSearchInfo));
end;

procedure TFerretResultList.ShowHits(const Hits: TFerretHits; Total: integer; const Info: TFerretSearchInfo);
begin
  FSearchInfo := Info;
  FShowingLabel.Visible := Info.ShowingResultsFor <> '';
  FShowingLabel.Caption := 'Showing results for ' + Info.ShowingResultsFor;
  FSuggestionLabel.Visible := Info.DidYouMean <> '';
  FSuggestionLabel.Caption := 'Did you mean ' + Info.DidYouMean + '?';
  FHits := Hits;
  FTotal := Total;
  FNote := '';
  if Count = 0 then FNote := FEmptyText;
  FItemIndex := -1;
  FScrollTop := 0;
  UpdateLayout;
  if Assigned(FOnSelectionChange) then FOnSelectionChange(Self);
end;

procedure TFerretResultList.ShowNote(const Note: string);
begin
  ShowHits(nil, 0);
  FNote := Note;
  Invalidate;
end;

procedure TFerretResultList.Clear;
begin
  ShowNote('');
end;

procedure TFerretResultList.OpenSelected;
begin
  if (FItemIndex >= 0) and Assigned(FOnOpen) then FOnOpen(Self, FHits[FItemIndex]);
end;

{ Measuring }

function TFerretResultList.Pad: integer;
begin
  Result := Scale96ToFont(8);
end;

function TFerretResultList.ScrollBarWidth: integer;
begin
  Result := GetSystemMetrics(SM_CXVSCROLL);
  if Result <= 0 then Result := Scale96ToFont(16);
end;

// The width hits are drawn in: the client area less the scroll bar.
function TFerretResultList.ViewWidth: integer;
begin
  Result := ClientWidth;
  if FScrollBar.Visible then Dec(Result, ScrollBarWidth);
end;

function TFerretResultList.TitleOf(const Hit: TFerretHit): string;
begin
  Result := Hit.Title;
  if Result = '' then Result := Copy(Hit.Id, LastDelimiter('/\', Hit.Id) + 1, MaxInt);
  if Assigned(FOnGetTitle) then FOnGetTitle(Self, Hit, Result);
end;

function TFerretResultList.InfoOf(const Hit: TFerretHit; const Title: string): string;
begin
  Result := Hit.Id;
  if Assigned(FOnGetInfo) then FOnGetInfo(Self, Hit, Result)
  // the id twice says nothing
  else if Result = Title then Result := '';
end;

// Breaks a snippet into the lines of the last row, at spaces and after
// punctuation; matched words, between the marks, become bold runs.
// Returns the line count.
function TFerretResultList.WrapSnippet(const Snippet: string; Room: integer): integer;
var
  Row: ^TFerretRow;
  Bold, SpaceBefore: boolean;
  I, Start, X, SpaceWidth: integer;

  procedure NewLine;
  begin
    SetLength(Row^.Lines, Length(Row^.Lines) + 1);
    X := 0;
  end;

  // False when the piece belongs on a line past the last one allowed.
  function Place(const Piece: string): boolean;
  var
    Line: ^TFerretRuns;
    Gap, W: integer;
  begin
    Result := True;
    if Bold then Canvas.Font.Style := [fsBold]
    else
      Canvas.Font.Style := [];
    W := Canvas.TextWidth(Piece);
    Gap := 0;
    if SpaceBefore and (X > 0) then Gap := SpaceWidth;
    if (X > 0) and (X + Gap + W > Room) then
    begin
      if Length(Row^.Lines) >= FSnippetLines then
      begin
        // the rest does not fit in the lines allowed
        Line := @Row^.Lines[High(Row^.Lines)];
        Line^[High(Line^)].Text := Line^[High(Line^)].Text + ' ...';
        Exit(False);
      end;
      NewLine;
      Gap := 0;
    end;
    Line := @Row^.Lines[High(Row^.Lines)];
    if (Length(Line^) > 0) and (Line^[High(Line^)].Bold = Bold) then
      Line^[High(Line^)].Text := Line^[High(Line^)].Text + StringOfChar(' ', Ord(Gap > 0)) + Piece
    else
    begin
      SetLength(Line^, Length(Line^) + 1);
      Line^[High(Line^)].Left := X + Gap;
      Line^[High(Line^)].Text := Piece;
      Line^[High(Line^)].Bold := Bold;
    end;
    Inc(X, Gap + W);
  end;

begin
  Row := @FRows[High(FRows)];
  Result := 0;
  if (FSnippetLines = 0) or (Trim(Snippet) = '') then Exit;
  Canvas.Font.Style := [];
  SpaceWidth := Canvas.TextWidth(' ');
  NewLine;
  Bold := False;
  SpaceBefore := False;
  I := 1;
  while I <= Length(Snippet) do
  begin
    Start := I;
    // source code has long stretches with no space: punctuation ends a piece too
    while (I <= Length(Snippet)) and (Snippet[I] > ' ') do
    begin
      Inc(I);
      if Snippet[I - 1] in [',', ';', ':', '.', ')', ']', '}', '=', '/', '\', '-', '+', '*', '<', '>', '|'] then Break;
    end;
    if I > Start then
    begin
      if not Place(Copy(Snippet, Start, I - Start)) then Break;
      SpaceBefore := False;
      Continue;
    end;
    case Snippet[I] of
      FerretMarkOpen: Bold := True;
      FerretMarkClose: Bold := False;
      else
        SpaceBefore := True;
    end;
    Inc(I);
  end;
  Result := Length(Row^.Lines);
end;

procedure TFerretResultList.MeasureRows(Room: integer);
var
  I, Y, LineHeight: integer;
begin
  Canvas.Font := Font;
  LineHeight := Canvas.TextHeight('Ag');
  SetLength(FRows, 0);
  MeasureHeader(Room);
  Y := FHeaderHeight;
  for I := 0 to High(FHits) do
  begin
    SetLength(FRows, I + 1);
    FRows[I].Top := Y;
    FRows[I].Title := TitleOf(FHits[I]);
    FRows[I].Info := InfoOf(FHits[I], FRows[I].Title);
    FRows[I].Height := Pad + LineHeight * (1 + WrapSnippet(FHits[I].Snippet, Room - 2 * Pad) + Ord(FRows[I].Info <> ''));
    Inc(Y, FRows[I].Height);
  end;
  FContentHeight := Y;
end;

procedure TFerretResultList.MeasureHeader(Room: integer);
begin
  FHeaderHeight := 0;
  // moving a label lays this control out again, which measures again
  if FMeasuring then Exit;
  FMeasuring := True;
  try
    MeasureLabels(Room);
  finally
    FMeasuring := False;
    Canvas.Font := Font;
  end;
end;

procedure TFerretResultList.MeasureLabels(Room: integer);
var
  Label_: TLabel;
  I: integer;
  Box: TRect;
begin
  for I := 0 to 1 do
  begin
    if I = 0 then Label_ := FShowingLabel
    else
      Label_ := FSuggestionLabel;
    if not Label_.Visible then Continue;
    if (Label_.Font.Name <> Font.Name) or (Label_.Font.Height <> Font.Height) then
    begin
      Label_.Font.Name := Font.Name;
      Label_.Font.Height := Font.Height;
    end;
    Canvas.Font.Assign(Label_.Font);
    Box := Rect(0, 0, Max(1, Room - 2 * Pad), 0);
    DrawText(Canvas.Handle, PChar(Label_.Caption), Length(Label_.Caption), Box, DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
    Label_.SetBounds(Pad, FHeaderHeight + Pad - FScrollTop, Max(1, Room - 2 * Pad), Box.Bottom);
    Inc(FHeaderHeight, Label_.Height + Pad);
  end;
end;

procedure TFerretResultList.SuggestionClick(Sender: TObject);
begin
  if (FSearchBox <> nil) and (FSearchInfo.DidYouMean <> '') then FSearchBox.AcceptSuggestion(FSearchInfo.DidYouMean);
end;

// Measures the hits for the current size, with the scroll bar shown only
// when they do not fit.
procedure TFerretResultList.UpdateLayout;
begin
  if not HandleAllocated or (csDestroying in ComponentState) then Exit;
  MeasureRows(ClientWidth);
  if FContentHeight > ClientHeight then MeasureRows(ClientWidth - ScrollBarWidth);
  PlaceScrollBar(FContentHeight > ClientHeight);
  ScrollTo(FScrollTop);
  Invalidate;
end;

procedure TFerretResultList.PlaceScrollBar(Needed: boolean);
begin
  FScrollBar.Visible := Needed;
  if not Needed then Exit;
  FScrollBar.SetBounds(ClientWidth - ScrollBarWidth, 0, ScrollBarWidth, ClientHeight);
  FScrollBar.SetParams(FScrollBar.Position, 0, FContentHeight, ClientHeight);
  FScrollBar.LargeChange := ClientHeight;
  FScrollBar.SmallChange := Canvas.TextHeight('Ag');
end;

procedure TFerretResultList.ScrollTo(Value: integer);
begin
  if Value > FContentHeight - ClientHeight then Value := FContentHeight - ClientHeight;
  if Value < 0 then Value := 0;
  if FScrollBar.Visible and (FScrollBar.Position <> Value) then FScrollBar.Position := Value;
  if Value = FScrollTop then Exit;
  FScrollTop := Value;
  MeasureHeader(ViewWidth);
  Invalidate;
end;

procedure TFerretResultList.ScrollBarChange(Sender: TObject);
begin
  ScrollTo(FScrollBar.Position);
end;

procedure TFerretResultList.ShowItem(Item: integer);
begin
  if (Item < 0) or (Item > High(FRows)) then Exit;
  if FRows[Item].Top < FScrollTop then ScrollTo(FRows[Item].Top)
  else if FRows[Item].Top + FRows[Item].Height > FScrollTop + ClientHeight then
    ScrollTo(FRows[Item].Top + FRows[Item].Height - ClientHeight);
end;

function TFerretResultList.ItemAt(Y: integer): integer;
begin
  for Result := 0 to High(FRows) do
    if (Y + FScrollTop >= FRows[Result].Top) and (Y + FScrollTop < FRows[Result].Top + FRows[Result].Height) then Exit;
  Result := -1;
end;

{ Drawing }

procedure TFerretResultList.Paint;
var
  I: integer;
begin
  Canvas.Font := Font;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(ClientRect);
  if Count = 0 then PaintNote
  else
    for I := 0 to High(FRows) do
      if (FRows[I].Top + FRows[I].Height > FScrollTop) and (FRows[I].Top < FScrollTop + ClientHeight) then PaintRow(FRows[I], I = FItemIndex);
end;

procedure TFerretResultList.PaintNote;
var
  Area: TRect;
  Style: TTextStyle;
begin
  if FNote = '' then Exit;
  Area := ClientRect;
  Area.Top := FHeaderHeight - FScrollTop;
  InflateRect(Area, -Pad, -Pad);
  Style := Canvas.TextStyle;
  Style.Alignment := taCenter;
  Style.Wordbreak := True;
  Style.SingleLine := False;
  Canvas.Font.Color := clGrayText;
  Canvas.Brush.Style := bsClear;
  Canvas.TextRect(Area, Area.Left, Area.Top, FNote, Style);
end;

procedure TFerretResultList.PaintRow(const Row: TFerretRow; Selected: boolean);
var
  Y, LineHeight, I, K: integer;
  Plain, Dim: TColor;
begin
  Y := Row.Top - FScrollTop;
  Plain := TextColorOf(Self);
  Dim := clGrayText;
  if Selected then
  begin
    // a selection without the focus keeps its place in a quieter color
    if Focused then Canvas.Brush.Color := clHighlight
    else
      Canvas.Brush.Color := clBtnShadow;
    Canvas.Brush.Style := bsSolid;
    Canvas.FillRect(0, Y, ViewWidth, Y + Row.Height);
    Plain := clHighlightText;
    Dim := clHighlightText;
  end;
  Canvas.Brush.Style := bsClear;
  LineHeight := Canvas.TextHeight('Ag');
  Inc(Y, Pad div 2);
  Canvas.Font.Color := Plain;
  Canvas.Font.Style := [fsBold];
  Canvas.TextOut(Pad, Y, Row.Title);
  for I := 0 to High(Row.Lines) do
  begin
    Inc(Y, LineHeight);
    for K := 0 to High(Row.Lines[I]) do
    begin
      if Row.Lines[I][K].Bold then Canvas.Font.Style := [fsBold]
      else
        Canvas.Font.Style := [];
      Canvas.TextOut(Pad + Row.Lines[I][K].Left, Y, Row.Lines[I][K].Text);
    end;
  end;
  if Row.Info = '' then Exit;
  Canvas.Font.Style := [];
  Canvas.Font.Color := Dim;
  Canvas.TextOut(Pad, Y + LineHeight, Row.Info);
end;

procedure TFerretResultList.Resize;
begin
  inherited Resize;
  UpdateLayout;
end;

procedure TFerretResultList.CreateWnd;
begin
  inherited CreateWnd;
  UpdateLayout;
end;

procedure TFerretResultList.FontChanged(Sender: TObject);
begin
  inherited FontChanged(Sender);
  UpdateLayout;
end;

procedure TFerretResultList.DoEnter;
begin
  inherited DoEnter;
  Invalidate;
end;

procedure TFerretResultList.DoExit;
begin
  inherited DoExit;
  Invalidate;
end;

{ Keys and mouse }

procedure TFerretResultList.WMGetDlgCode(var Message: TLMNoParams);
begin
  // the arrow keys move the selection, not the focus
  Message.Result := DLGC_WANTARROWS;
end;

procedure TFerretResultList.KeyDown(var Key: word; Shift: TShiftState);
var
  Page: integer;
begin
  inherited KeyDown(Key, Shift);
  if (Key = VK_RETURN) and (FItemIndex < 0) and (Shift = []) and (FSearchInfo.DidYouMean <> '') then
  begin
    SuggestionClick(Self);
    Key := 0;
    Exit;
  end;
  if (Count = 0) or (Shift <> []) then Exit;
  // about as many hits as fit in the list
  Page := Count * ClientHeight div (FContentHeight + 1);
  if Page < 1 then Page := 1;
  case Key of
    VK_DOWN: if FItemIndex < Count - 1 then ItemIndex := FItemIndex + 1;
    VK_UP: if FItemIndex > 0 then ItemIndex := FItemIndex - 1;
    VK_NEXT: if FItemIndex + Page < Count then ItemIndex := FItemIndex + Page
      else
        ItemIndex := Count - 1;
    VK_PRIOR: if FItemIndex > Page then ItemIndex := FItemIndex - Page
      else
        ItemIndex := 0;
    VK_HOME: ItemIndex := 0;
    VK_END: ItemIndex := Count - 1;
    VK_RETURN: OpenSelected;
    else
      Exit;
  end;
  Key := 0;
end;

procedure TFerretResultList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: integer);
var
  Item: integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if CanFocus and not (csDesigning in ComponentState) then SetFocus;
  Item := ItemAt(Y);
  if Item >= 0 then ItemIndex := Item;
end;

procedure TFerretResultList.DblClick;
begin
  inherited DblClick;
  OpenSelected;
end;

function TFerretResultList.DoMouseWheel(Shift: TShiftState; WheelDelta: integer; MousePos: TPoint): boolean;
begin
  Result := inherited DoMouseWheel(Shift, WheelDelta, MousePos);
  if Result then Exit;
  ScrollTo(FScrollTop - WheelDelta * 3 * Canvas.TextHeight('Ag') div 120);
  Result := True;
end;

{ TFerretSearchBox }

constructor TFerretSearchBox.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  ControlStyle := ControlStyle - [csSetCaption];
  FDelay := 200;
  FLimit := 20;
  FAutoComplete := True;
  FCompletionIndex := -1;
  FClosedSerial := -1;
  Application.AddOnDeactivateHandler(@HideCompletions);
  TextHint := 'Search';
end;

destructor TFerretSearchBox.Destroy;
begin
  Application.RemoveOnDeactivateHandler(@HideCompletions);
  SetResultList(nil);
  StopWork;
  TThread.RemoveQueuedEvents(@DeliverAnswer);
  TThread.RemoveQueuedEvents(@DeliverCompletions);
  inherited Destroy;
end;

procedure TFerretSearchBox.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if Operation <> opRemove then Exit;
  if AComponent = FResultList then FResultList := nil;
  if AComponent = FIndex then
  begin
    StopWork;
    FIndex := nil;
  end;
end;

// In the designer, while loading and while going away nothing is searched.
function TFerretSearchBox.IsDormant: boolean;
begin
  Result := ComponentState * [csDesigning, csLoading, csDestroying] <> [];
end;

procedure TFerretSearchBox.SetIndex(Value: TFerretIndex);
begin
  if Value = FIndex then Exit;
  StopWork;
  if FIndex <> nil then
  begin
    FIndex.RemoveFreeNotification(Self);
  end;
  FIndex := Value;
  if FIndex = nil then Exit;
  FIndex.FreeNotification(Self);
end;

procedure TFerretSearchBox.SetResultList(Value: TFerretResultList);
begin
  if Value = FResultList then Exit;
  if FResultList <> nil then
  begin
    FResultList.RemoveFreeNotification(Self);
    if FResultList.FSearchBox = Self then FResultList.FSearchBox := nil;
  end;
  FResultList := Value;
  if FResultList <> nil then
  begin
    if FResultList.FSearchBox <> nil then FResultList.FSearchBox.SetResultList(nil);
    FResultList.FSearchBox := Self;
    FResultList.FreeNotification(Self);
  end;
end;

procedure TFerretSearchBox.SetDelay(Value: integer);
begin
  if Value < 0 then Value := 0;
  FDelay := Value;
end;

procedure TFerretSearchBox.SetLimit(Value: integer);
begin
  if Value < 1 then Value := 1;
  FLimit := Value;
end;

procedure TFerretSearchBox.SetAutoComplete(Value: boolean);
begin
  if FAutoComplete = Value then Exit;
  FAutoComplete := Value;
  if not Value then HideCompletions(Self);
end;

procedure TFerretSearchBox.HideCompletions(Sender: TObject);
begin
  FClosedSerial := FSerial;
  FCompletions := nil;
  FCompletionIndex := -1;
  if FCompletionPopup <> nil then FCompletionPopup.Hide;
end;

procedure TFerretSearchBox.DoExit;
begin
  HideCompletions(Self);
  inherited DoExit;
end;

procedure TFerretSearchBox.ShowCompletions;
var
  Position: TPoint;
  Bounds: TRect;
  PopupHeight, PopupWidth: integer;
begin
  if Length(FCompletions) = 0 then Exit;
  if FCompletionPopup = nil then FCompletionPopup := TCompletionPopup.Create(Self);
  FCompletionPopup.Font := Font;
  Position := ClientToScreen(Point(0, Height));
  Bounds := Screen.MonitorFromPoint(Position).WorkareaRect;
  PopupWidth := Min(Width, Bounds.Right - Bounds.Left);
  PopupHeight := Length(FCompletions) * TCompletionPopup(FCompletionPopup).RowHeight + 2;
  Position.X := Max(Bounds.Left, Min(Position.X, Bounds.Right - PopupWidth));
  if Position.Y + PopupHeight > Bounds.Bottom then Position.Y := ClientToScreen(Point(0, 0)).Y - PopupHeight;
  Position.Y := Max(Bounds.Top, Position.Y);
  FCompletionPopup.SetBounds(Position.X, Position.Y, PopupWidth, PopupHeight);
  // Show would also raise and activate the form, which closes the list on focus loss.
  FCompletionPopup.Visible := True;
  FCompletionPopup.Invalidate;
end;

procedure TFerretSearchBox.DeliverCompletions;
var
  Serial: integer;
  Values: TFerretStrings;
begin
  if (FThread = nil) or IsDormant then Exit;
  TSearchThread(FThread).FetchCompletions(Serial, Values);
  if (Serial <> FSerial) or (Serial = FClosedSerial) or not FAutoComplete or not Focused then Exit;
  FCompletions := Values;
  FCompletionIndex := -1;
  if Length(Values) = 0 then HideCompletions(Self)
  else
    ShowCompletions;
end;

// Returns when no search of this box touches the index any more.
procedure TFerretSearchBox.StopWork;
begin
  if FTimer <> nil then FTimer.Enabled := False;
  // answers on their way are for a search nobody waits for now
  Inc(FSerial);
  HideCompletions(Self);
  if FThread = nil then Exit;
  FThread.Terminate;
  TSearchThread(FThread).Wake;
  FThread.WaitFor;
  TThread.RemoveQueuedEvents(FThread);
  FreeAndNil(FThread);
end;

procedure TFerretSearchBox.Change;
begin
  inherited Change;
  if IsDormant then Exit;
  Inc(FSerial);
  HideCompletions(Self);
  if Trim(Text) = '' then
  begin
    if FTimer <> nil then FTimer.Enabled := False;
    Inc(FSerial);
    FSearchInfo := Default(TFerretSearchInfo);
    ShowResults(nil, 0);
    if FResultList <> nil then FResultList.Clear;
    Exit;
  end;
  if FDelay = 0 then
  begin
    QueueSearch(FAutoComplete);
    Exit;
  end;
  if FTimer = nil then
  begin
    FTimer := TTimer.Create(Self);
    FTimer.OnTimer := @TimerFired;
  end;
  // every key starts the wait again
  FTimer.Enabled := False;
  FTimer.Interval := FDelay;
  FTimer.Enabled := True;
end;

procedure TFerretSearchBox.TimerFired(Sender: TObject);
begin
  QueueSearch(FAutoComplete);
end;

procedure TFerretSearchBox.SearchNow;
begin
  QueueSearch(False);
  HideCompletions(Self);
end;

procedure TFerretSearchBox.QueueSearch(Complete: boolean);
begin
  if FTimer <> nil then FTimer.Enabled := False;
  if IsDormant or (Trim(Text) = '') then Exit;
  Inc(FSerial);
  if (FIndex = nil) or (csDestroying in FIndex.ComponentState) then
  begin
    Fail('The search box has no index: set its Index property.');
    Exit;
  end;
  if FThread = nil then FThread := TSearchThread.Create(Self);
  TSearchThread(FThread).Ask(Text, FSerial, FLimit, Complete);
end;

procedure TFerretSearchBox.DeliverAnswer;
var
  Serial, Total: integer;
  Hits: TFerretHits;
  Error: string;
  Info: TFerretSearchInfo;
begin
  if (FThread = nil) or (csDestroying in ComponentState) then Exit;
  TSearchThread(FThread).Fetch(Serial, Hits, Total, Error, Info);
  // the text was typed over while this was searched for
  if Serial <> FSerial then Exit;
  if Error <> '' then Fail(Error)
  else
  begin
    FLastError := '';
    FSearchInfo := Info;
    ShowResults(Hits, Total);
  end;
end;

procedure TFerretSearchBox.ShowResults(const Hits: TFerretHits; Total: integer);
begin
  if FResultList <> nil then FResultList.ShowHits(Hits, Total, FSearchInfo);
  if Assigned(FOnResults) then FOnResults(Self, Hits, Total);
end;

procedure TFerretSearchBox.AcceptSuggestion(const Suggestion: string);
var
  Value: string;
begin
  Value := Suggestion;
  if Text <> Value then Text := Value;
  SearchNow;
end;

procedure TFerretSearchBox.Fail(const Message: string);
begin
  HideCompletions(Self);
  FLastError := Message;
  FSearchInfo := Default(TFerretSearchInfo);
  if Assigned(FOnError) then FOnError(Self, Message)
  // a program with no code still shows what is wrong
  else if FResultList <> nil then FResultList.ShowNote(Message);
end;

procedure TFerretSearchBox.KeyDown(var Key: word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if Shift <> [] then Exit;
  case Key of
    VK_RETURN:
    begin
      if (Length(FCompletions) > 0) and (FCompletionIndex >= 0) then AcceptSuggestion(FCompletions[FCompletionIndex])
      else
        SearchNow;
      HideCompletions(Self);
    end;
    VK_ESCAPE:
    begin
      if Length(FCompletions) = 0 then Exit;
      HideCompletions(Self);
    end;
    VK_DOWN, VK_UP:
    begin
      if Length(FCompletions) > 0 then
      begin
        if Key = VK_DOWN then FCompletionIndex := Min(FCompletionIndex + 1, High(FCompletions))
        else if FCompletionIndex < 0 then FCompletionIndex := High(FCompletions)
        else
          FCompletionIndex := Max(0, FCompletionIndex - 1);
        FCompletionPopup.Invalidate;
        Key := 0;
        Exit;
      end;
      if Key = VK_UP then Exit;
      if (FResultList = nil) or (FResultList.Count = 0) or not FResultList.CanFocus then Exit;
      if FResultList.ItemIndex < 0 then FResultList.ItemIndex := 0;
      FResultList.SetFocus;
    end;
    else
      Exit;
  end;
  Key := 0;
end;

{ TFerretStatusLabel }

destructor TFerretStatusLabel.Destroy;
begin
  if FFeed <> nil then FFeed.RemoveWatcher(@FeedChanged);
  inherited Destroy;
end;

procedure TFerretStatusLabel.Loaded;
begin
  inherited Loaded;
  FeedChanged(FFeed);
end;

procedure TFerretStatusLabel.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited Notification(AComponent, Operation);
  if (Operation = opRemove) and (AComponent = FFeed) then FFeed := nil;
end;

procedure TFerretStatusLabel.SetFeed(Value: TFerretFolderFeed);
begin
  if Value = FFeed then Exit;
  if FFeed <> nil then
  begin
    FFeed.RemoveFreeNotification(Self);
    FFeed.RemoveWatcher(@FeedChanged);
  end;
  FFeed := Value;
  if FFeed <> nil then
  begin
    FFeed.FreeNotification(Self);
    FFeed.AddWatcher(@FeedChanged);
  end;
  FeedChanged(FFeed);
end;

procedure TFerretStatusLabel.FeedChanged(Sender: TObject);
begin
  // in the designer the label keeps its own caption
  if (FFeed = nil) or (ComponentState * [csDesigning, csLoading, csDestroying] <> []) then Exit;
  Caption := FFeed.StatusText;
end;

end.
