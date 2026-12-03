# <img src="images/ferret-logo.png" alt="Ferret logo" width="96" align="left"> Ferret

Full-text search for Free Pascal. Give it documents with named fields.
Search for words and get ranked results with the passage that matched.
The engine uses only the RTL and FCL. No database or server is needed.

**Status:** new, and in its first real use. The search of
[pascal.chat](https://pascal.chat) has run on it since 27 Nov 2026. I am
a hobbyist, not a search specialist, so expect rough edges and tell me what
you find. Known today: the list of suggestions under `TFerretSearchBox`
can come up in the wrong place on GTK3, and nothing has been run on
Windows or macOS.

## Use it

```pascal
program SearchNotes;
{$mode objfpc}{$H+}
uses Ferret;
var
  Index: TFerretIndex;
  Hit: TFerretHit;
begin
  Index := TFerretIndex.Create('notes.ferret');
  try
    Index.Add('doc-17', ['title', 'Reading a file', 'body', 'Read text one line at a time.']);
    for Hit in Index.Search('text line') do
      WriteLn(Hit.Title, ': ', Hit.Snippet);
  finally
    Index.Free;
  end;
end.
```

`Search` returns a `TFerretHits` array of `TFerretHit` records. The filename names
an index folder. `''` keeps the index in memory. Adding an existing id
replaces that document.
`Index.Remove(Id)` removes it and returns whether it existed.

In Lazarus, drop `TFerretIndex` on a form and set `FileName`. `Add` and
`Search` open it when needed. `Active` and `Open` / `Close` are available,
but there is no required sequence of calls. The designer never opens or
writes the index. Close the index before changing its filename.

## Saving and reading

Changes are visible immediately in the index that made them. They are
saved by `Commit`, by `Close`, when the component is freed, or when the
pending memory budget is reached. `MemoryLimit` defaults to 32 MB and
has a minimum of 64 KB. It limits pending storage. The current document,
temporary buffers, and query results also use memory. A single large
document can exceed the budget. Text is tokenized in small pieces ending
at whitespace, preserving identifier and phrase positions.

```pascal
Index.Add('doc-17', ['title', 'Reading a file', 'body', BodyText]);
Index.Commit;              // Make this batch available to other programs.
WriteLn(Index.Count);       // Current documents, including pending changes.
WriteLn(Index.SizeOnDisk);  // Bytes in the index folder; zero in memory.
```

Opening allows reading without reserving the writer. The first change
reserves it until `Close`. Another writer receives `EFerret` explaining
that another program has the index open for writing. Readers see complete
saved generations. Searches check for a newer manifest. `Refresh` does
the same check explicitly. Pending changes are private to their writer.

The folder contains immutable segments, a small manifest, and a writer
lock file. Saving syncs new files before replacing the manifest by rename.
Removed and replaced documents are marked until a merge discards them.
Merges run during commits when a size tier contains four segments.
`Optimize` saves pending changes and merges everything. These calls run
on the calling thread. Copy a closed index folder to move or back it up.
An unsupported version or damaged record raises `EFerret` with recovery
instructions. Records are checked as they are read.

Add `src` and `src/snowball` to the unit path. To build the console demo with plain FPC:

```sh
mkdir -p lib
fpc -Fusrc -Fusrc/snowball -FUlib -FElib demo/ferretfind.lpr
lib/ferretfind ./notes 'reading text file "line by line"'
```

Without query arguments, the demo reads one query per line from standard
input. It indexes subfolders and treats `.txt`, `.md`, `.pas`, `.pp`, `.inc`
and `.html` as plain UTF-8 text. Symbolic links are skipped. Files it cannot
read or decode are skipped and counted.

## Rebuilding

`Rebuild` fills a new index from your source and switches to it when it is
complete. Use it for the first load, to replace an existing index, or after
restoring a backup. The index must have a disk folder. Searches keep using
the old documents while the new segments are built in a temporary folder.
Publication replaces the manifest in one step. An interrupted build leaves
the old index in use. Interruption during publication leaves either the old
index or the complete new one.

Supply two methods:

```pascal
function TMyHost.NextDocument: TFerretDocument;
function TMyHost.RebuildProgress(Done, Total: Int64): Boolean;
```

NextDocument returns one newly created document, or nil at the end. The
engine frees each returned document after adding it. Progress receives zero
first, then the number of documents added. Return True to continue or False
to stop. Total is the supplied count, or -1 when unknown.

```pascal
Complete := Index.Rebuild(@NextDocument, @RebuildProgress, DocumentCount);
// Select a different language list for the replacement:
Complete := Index.Rebuild('en,de', @NextDocument, @RebuildProgress, DocumentCount);
```

Omit the progress method and total when they are not needed. A stopped build
returns False. A completed switch returns True. Rewind your source before
starting again. Temporary build folders are removed on completion or
cancellation. The next rebuild clears folders left by a stopped process.
Saved values from ReadValue and WriteValue are kept.

The call and its callbacks run on the caller's thread. It uses the index's
MemoryLimit, CacheLimit and StoreText for the new build. The old reader's
cache can remain in memory too. The temporary build needs space alongside
the old segments. Only one document at a time is requested.
Use a consistent source snapshot, then replay later source changes after
the switch. Changes indexed during a build are replaced by that source
snapshot. Close the index after the rebuild finishes.

## Search

| Query | Matches |
|---|---|
| `red blue` | Both words, in any fields. |
| `red OR blue` | Either word. Uppercase `OR` separates branches. |
| `red -blue` | Red, without blue. A minus applies within its branch. |
| `"line by line"` | Consecutive words in the same field. |
| `reading fi` | Reading and a last word beginning with fi. |

AND binds more tightly than OR. A phrase and an excluded word are exact.
A trailing space completes the last word and disables prefix matching.
There are no parentheses or field operators in query text. Empty queries
return no results. With the default `PrefixLast = True`, an unfinished
quote is closed for searching, and a trailing minus or OR waits for more
input. `PrefixLast := False` uses strict parsing. Malformed queries raise
`EFerret` with a correction to make.

Very common short words do not decide an ordinary multiword search.
With at least eight indexed documents, a completed word of up to four
characters found in at least half the documents is left out when its branch
has another required term. It contributes neither ranking nor snippet
marks. Quotes, exclusions, unfinished prefixes,
identifiers, and branches containing only short common words keep their
meaning. Quote a short word to require it explicitly.

Search leaves out recognized English question openings such as `what is`
and `how to` when the question has a subject. It also leaves out completed,
unquoted articles in those questions.

Matching the whole stored title raises the score within the match tier.
Two words that cover a complete identifier title, such as `string list`
in `TStringList`, receive a higher title bonus. Title bonuses use the case- and
accent-folded stored title, precede fact preferences, and apply only
when the title field is searched.

Unicode letters and numbers form words. Case and accents are folded for
matching. Display keeps the original text. Camel case, dots and underscores
produce identifier parts and whole names: `TStringList.LoadFromFile` is
found by `TStringList`, `loadfromfile`, or `"load from file"`. Chinese,
Japanese and Thai runs use overlapping character pairs, with single
characters retained too. Splitting uses Unicode categories with these
search rules. It is not linguistic word segmentation.

## Languages and typos

Set `Index.Languages := 'en'` before adding documents to match word forms:
`reading` also finds `read` and `reads`. A comma-separated list selects
several languages. Codes are `da`, `de`, `en`, `es`, `fi`, `fr`, `it`, `nl`,
`no`, `pt`, and `sv`. The default is empty, for exact words only. A document's
Language selects one of those languages. An unnamed document uses the
index's list. The list is saved in the index and loaded when another object
opens it. Changing the list while the index has documents raises EFerret.
Rebuild into a new index with the new list. Older indexes without a saved
list open with exact words only.

Exact words rank above word forms. Quoted phrases and excluded words keep
exact matching. Identifiers are not stemmed. Snowball's Pascal algorithms
accept Latin-1. Words containing characters outside that range keep exact
matching. Source text and snippets stay UTF-8.

Set `Query.CorrectSpelling := True` to include typo matches when a word has
at most two readable matching documents. One edit is allowed, or two for
words of eight or more characters. Swapping adjacent characters is one
edit. An unfinished prefix is corrected only when it has no readable hits.
Typo matches rank below exact words and word forms. Correction is off by
default in engine queries, preserving existing exact-search behavior.

`Index.Search(Query, Total, Info)` also returns a `TFerretSearchInfo` record.
`Info.ShowingResultsFor` gives the corrected query used by returned typo
hits. `Info.DidYouMean` suggests a whole query with a readable result.
Quotes, OR, and excluded words are preserved. Empty strings mean there is
no correction or suggestion. Candidates, their popularity, and whole-query
checks honor the query's fields, filters, and permission callback.

Among candidates the nearest word wins, and at the same distance the more
common one. A correction is shown as the word is written in a document the
asker may read, so `tstringlsit` reports `TStringList`. The spelling comes
from the first such document that stores its text. An occurrence identical
to the folded matching word takes priority over a capitalized one.
Accented words can retain title capitalization. Without stored text the
word is shown in lower case without accents.

`Index.IsKnownWord(Word, Query)` checks exact vocabulary membership.
`Index.SuggestWords(Word, Query)` returns up to five alternatives from that
same readable vocabulary. Both accept an omitted Query for unrestricted
use. Pass the asker's query scope when documents have restricted access.

`Index.Complete(Typed, Query, Count)` offers whole queries while typing.
The scope is optional and the count defaults to eight. Completions finish
the last word, offer short titles, and read following words from a small
page of matching documents. Unknown words of at least three characters
are corrected first. Shorter input is left as typed. A correction never
reduces an offer to a one-character word. Fields, facts, and the
permission callback apply to every source and word count.
Identifiers keep their whole source spelling. Source text must be stored
to offer its original words. Stored titles remain available without bodies.
Completion accepts ordinary words. Quotes, OR, and exclusions use Search.

`Index.Offers(Typed, Query, Count)` returns the same suggestions with
their kind: up to `Count` titles (`foTitle`), then up to `Count` queries
(`foWords`). A title offer carries the document id when one readable
document has that title, so a page can link straight to it. Shared titles
have an empty `Id`. Titles that begin with the typed text come first,
then titles with a later word that
begins with it, shorter ones first. `Complete` returns the texts of the
same offers and keeps up to half of its places for queries. An index
gains these title offers for documents added after this version, and a
rebuild gives all of them.

```pascal
for Offer in Index.Offers('compiler op') do
  if (Offer.Kind = foTitle) and (Offer.Id <> '') then
    AddLink(Offer.Text, Offer.Id)
  else
    AddSuggestion(Offer.Text);
```

## Fields and facts

The short `Add` form gives `title` a weight of 3 and every other field a
weight of 1. For other weights, languages and facts, use a document:

```pascal
Doc := TFerretDocument.Create('doc-17');
try
  Doc.Language := 'en';
  Doc.AddField('title', 'Reading a file', 3);
  Doc.AddField('body', BodyText);
  Doc.SetFact('room', Int64(3));
  Doc.SetFact('kind', 'note');
  Doc.SetDate('updated', Now);
  Index.Add(Doc);
finally
  Doc.Free;
end;
```

`Add` takes a snapshot. The caller owns the document. Field and fact names
are case-sensitive. Each name occurs once per document. Weights must be
finite, positive and at most 1,000,000.

```pascal
Query := TFerretQuery.Create('reading file');
try
  Query.RequireAny('room', [Int64(3), Int64(7), Int64(12)]);
  Query.RequireFact('kind', 'note');
  Query.OnAllow := @CanRead;
  Query.Offset := 0;
  Query.Limit := 10;
  Query.OpenMarker := '<b>';
  Query.CloseMarker := '</b>';
  Hits := Index.Search(Query, Total);
finally
  Query.Free;
end;
```

The allow method has this signature:

```pascal
function TMyHost.CanRead(const Id: string; const Facts: TFerretFacts): Boolean;
```

Facts are strings, Int64 integers or dates. Filters support equality and
IN. `RequireDate` compares a `TDateTime` exactly. Filters are combined with
AND. For member searches, pass the allowed room values to `RequireAny`
and keep the allow callback for the final check. The engine sorts a private
copy of each set once per search and looks up each candidate in that set.
Fact types stay distinct: integer 3 differs from string `'3'`. The
allow callback runs after fact filters for matching candidates,
before totals and pagination. Rejected documents are never included in
results or totals. Spelling and suggestion checks can also call the callback
while considering vocabulary candidates. Ranking uses corpus-wide term and field statistics.

`Query.PreferHigh('links', 10, 0.25)` lets a number stored as a fact
settle near ties. A document with ten links earns half of a 25 percent
raise, and no count earns more than the full 25 percent.
`Query.PreferRecent('changed', 365, 0.3)` does the same for a date fact,
with half of the raise at one year old. Age counts from the moment of the
call, or from a day passed as a fourth argument. Several preferences add
their raises. The numbers here are examples. Try them on your own
documents. A preference never brings in a document that does not match,
and never lifts a word-form or typo match above an exact one. Give every
kind of document in an index a value for a preferred fact. Kinds without
one sink a little.

`Hit.Title` contains the stored field named `title`. The result list
uses it automatically. Titles are kept in metadata, so a search with
snippets disabled does not read stored bodies. With omitted source text, `OnText` may supply the
title too.

`Query.Fields` restricts matching to named fields. `PrefixLast := False`
turns off prefix matching and unfinished-query handling. Prefix expansion
is limited to `FerretPrefixLimit` (64) terms, shortest first, then binary
alphabetical order. A broad prefix can therefore omit longer completions. Defaults are offset 0, limit 20, snippets on,
160 source characters, and `[` / `]` markers. A zero limit returns only
the total. `Query.Prune` defaults to True. False selects the plain scoring
path for comparisons, with the same matching and ranking rules. Ties are ordered by id. The query and returned arrays belong
to the caller.

A snippet shows the passage that holds the most of the query's words,
with text on both sides. It starts at a sentence when one is near, and
joins two short passages when the words are far apart. The field named
`title` is the snippet only when nothing else matched. Snippets preserve
whole words and UTF-8 characters, and write a run of spaces, tabs and
line breaks as one space. A single word longer than the requested length
is kept whole. Markers and ellipses do not count toward that length.
Identifiers and continuous unspaced runs are kept whole.

A sentence start is the start of the field, of a line, or the word after
a period, question mark or exclamation mark. It is used when the text
from it to the matched words fits the length. Two passages are shown
from a `SnippetLength` of 80 when the best passage lacks a query word
that the same field holds elsewhere and both together show more of the
words. Each gets half the length, and ` ... ` stands between them.

Text and markers are returned as they are, so HTML escaping is the host's
responsibility unless `Query.SnippetHtml := True`, which escapes the text
for a web page before the markers go in. `Query.MarkTitle := True` fills
`Hit.MarkedTitle` with the title and the same markers. A hit matched only
in its title then gets the start of its text as the snippet, from the
first field with text that the query searches. A field left out by
`Query.Fields` is never shown.

```pascal
Query.OpenMarker := '<mark>';
Query.CloseMarker := '</mark>';
Query.SnippetHtml := True;
Query.MarkTitle := True;
Hits := Index.Search(Query);
// Hits[I].MarkedTitle and Hits[I].Snippet can go into the page as they are.
```

`Index.StoreText := False` omits source text for subsequent additions.
Set `Index.OnText` to a method returning the original text when a snippet
is needed:

```pascal
function TMyHost.FetchText(const Id, Field: string): string;
```

The returned text must have the same bytes as the indexed field. Without
stored text or a provider, the snippet is empty. `Query.Snippets := False`
skips passage generation.

## Components

| Icon | Component | Purpose | Visual |
|---|---|---|---|
| ![](src/icons/tferretindex_200.png) | `TFerretIndex` | Stores and searches the full-text index. | No |
| ![](src/icons/tferretfolderfeed_200.png) | `TFerretFolderFeed` | Feeds a folder of files into an index. | No |
| ![](src/icons/tferretdatafeed_200.png) | `TFerretDataFeed` | Feeds dataset rows into an index. | No |
| ![](src/icons/tferretsearchbox_200.png) | `TFerretSearchBox` | Searches typed words and offers suggestions. | Yes |
| ![](src/icons/tferretresultlist_200.png) | `TFerretResultList` | Shows ranked results with the matching passage. | Yes |
| ![](src/icons/tferretstatuslabel_200.png) | `TFerretStatusLabel` | Shows what the index is doing. | Yes |

Open `ferretpkg.lpk` in Lazarus, compile it, and choose **Use > Install**.
The Ferret palette contains six components. The engine and feeders also
work in console programs. Only the three visual controls require the LCL.

The smallest form needs no code:

1. Drop `TFerretIndex`, `TFerretFolderFeed`, `TFerretSearchBox`, and
   `TFerretResultList` on a form.
2. Set FolderFeed.Index to the index and FolderFeed.Folder to your folder.
3. Set SearchBox.Index to the index and SearchBox.ResultList to the list.
4. Optionally add `TFerretStatusLabel` and set Feed to the folder feed.
5. Run and type. Titles and marked passages appear automatically.

`TFerretFolderFeed.Active` defaults to True. It starts when Index and
Folder are set, in either order, and never reads files in the designer.
`Interval` is seconds between background scans. Zero scans once, with
`Rescan` available for later changes. `Scan` runs synchronously and returns
False on failure. `LastError`, `StatusText`, `Busy`, and `FileCount` report
its state. `OnProgress`, `OnDone`, and `OnError` report changes. FileCount
counts this feed's files currently held as documents, and OnDone reports
how many files the scan skipped. Visual applications receive those
events on the main thread. Console background
events run on the worker. Use Scan when events should run on the caller.

`Masks` empty includes every extension with a registered reader. Text,
Markdown, HTML, and Pascal readers are included. Register another with
`RegisterFerretReader('.ext', @MyReader)`. Non-UTF-8 files are converted
from the system code page or Latin-1. Binary files, dot folders, linked
folders, and files over `MaxFileSize` (4 MB) are skipped. `Recursive`
defaults to True. Bookkeeping is saved inside the index. Folder feeds use
separate document namespaces. Resolve a returned id with
`Feed.FileNameOf(Hit.Id)`, or get an id with `Feed.DocumentId(RelativePath)`.
Changing a feed's folder removes only that feed's previous documents.
The GUI feeder and console demo can report different counts for the same
folder: the feeder converts legacy text encodings and accepts every
registered extension by default, while the console uses six extensions
and requires UTF-8. Their folder, size, and binary-file rules also differ.

For a dataset, drop `TFerretDataFeed`, then set Index and DataSet. An open
dataset is indexed immediately. A closed one is indexed when it opens.
KeyField defaults to the field named id, or the first field. Set it to a
unique, nonempty key when that default does not fit. Document ids are key
values. Fields is a list of dataset field names. Empty includes every
string and memo field. TitleField defaults to title, or the first selected
field. Active defaults to True. Posts and deletions trigger a Rescan on the
dataset's thread, preserving its current record and existing event
handlers. Rescan also catches changes made elsewhere after the dataset
has refreshed them. It returns False and sets LastError on failure.
OnError receives the same message. Rows hidden by a dataset filter are
outside that feed's current set. The dataset must support First and
bookmarks. A large rescan occupies the dataset's thread until it finishes.
Multiple data feeds need distinct component or dataset Names
and disjoint key values. If dataset event handlers are replaced after
linking, use Rescan for changes the feed no longer sees.

The smallest console program using the folder feeder is:

```pascal
program FindFiles;
{$mode objfpc}{$H+}
uses
  {$ifdef unix}cthreads,{$endif}
  SysUtils, Ferret, FerretFiles;
var
  Index: TFerretIndex;
  Feed: TFerretFolderFeed;
  Hit: TFerretHit;
begin
  Index := TFerretIndex.Create('');
  Feed := TFerretFolderFeed.Create(nil);
  try
    Feed.Active := False;
    Feed.Index := Index;
    Feed.Folder := 'docs';
    if not Feed.Scan then raise EFerret.Create(Feed.LastError);
    for Hit in Index.Search('text file') do
      WriteLn(Hit.Title, ': ', Hit.Snippet);
  finally
    Feed.Free;
    Index.Free;
  end;
end.
```

`TFerretSearchBox` has Index, ResultList, Delay (200 ms), and Limit (20).
It enables typo correction automatically. The linked result list shows
"Showing results for" and "Did you mean" above the hits. Clicking the
suggestion searches for it. SearchInfo on either control exposes those
strings. In the result list, Enter accepts a correction suggestion when
no result is selected.
The box offers query completions in a drop-down by default. Up and Down
select a row. Enter or a click accepts its text and searches. For title
links that open a document directly, use the engine's `Offers` records
and their ids. Escape closes the drop-down and keeps the text.
The list leaves keyboard focus in the edit
and closes on focus loss or application deactivation. Set AutoComplete
to False to turn it off.
Completion and search run on the worker, and further typing discards both
older answers. Without an open drop-down, Enter searches immediately and
Down moves to the result list.
OnResults supplies hits and the total. OnError and LastError report
failures. A newer request discards an older answer. A search made during
indexing shows that moment's documents. Type again to refresh it.

`TFerretResultList` provides ShowHits, ShowNote, Clear, OpenSelected, Hits,
Count, Total, and ItemIndex. EmptyText defaults to 'No results'.
SnippetLines defaults to 2. OnOpen receives a chosen hit. OnGetTitle and
OnGetInfo optionally customize its display, and OnSelectionChange reports
selection. Arrows, Page Up/Down, Home, End, and Enter work in the list.
Opening a file is the event most programs add:

```pascal
procedure TMyForm.ResultListOpen(Sender: TObject; const Hit: TFerretHit);
begin
  OpenDocument(Feed.FileNameOf(Hit.Id));
end;
```

OpenDocument is in LCLIntf. The result list uses desktop system colors.
The demo project is `demo/FerretDemo.lpi`. Its build outputs are under lib.

## Index snapshots and caching

Calls on one `TFerretIndex` are guarded internally, so program code can
search while a feeder adds documents. Callbacks run on the calling thread
and must not change that index. Destruction notifies linked components
before saving and releasing storage. A server can keep a reader index per
worker thread and a separate writer, so a commit or merge does not hold
the reader's object lock. Give each request its own query and permission
callback context. Do not change a query while it is running.

`Index.Documents` returns an owned array in id order. Use
`Index.Documents(True)` to include copied Facts. Source text is not read.
`ReadValue(Name)` and `WriteValue(Name, Value)` keep private named values
in the manifest, committed with the index. An empty value removes its
name. Names must be nonempty and cannot contain a zero byte. These values
are absent from search results and Count.

`CacheLimit` defaults to 64 MB, shared between decoded dictionaries,
block skip directories, metadata, frequency blocks, position blocks,
and decoded storage blocks. Zero disables retention. The limit covers
retained entries. Active cursors, query arrays and result pages also use
memory. A cursor can keep its current frequency and position file blocks
until that query ends, including with a zero budget. `MemoryLimit`
continues to govern pending indexing data separately.

Manifest format 4 saves the language list and also reads format 3, which
uses exact words only. Segment format 3 compresses storage in independently
checked 64 KB blocks. Earlier unsupported formats are refused with
instructions to rebuild. Stored bodies are read only when returned hits
need snippets.
Frequency blocks cover at most 128 document numbers. Their skip entries
contain document masks and score bounds, so AND queries skip document
ranges and top-k ranking skips score blocks before decoding them. Phrase
and nearness positions are read for their candidates. Exact totals and
permission callbacks remain available when score pruning is enabled.

## What works today

The engine supports weighted fields, facts, add,
replace and remove, BM25F ranking, Boolean queries, phrases, nearness,
prefixes, word forms, typo corrections in source spelling, spelling
suggestions, query completions, title `Offers` with document ids, filters,
numeric and date preferences from facts, permission callbacks and snippets.
Snippets use sentence starts and can show two passages. `SnippetHtml`
escapes source text and `MarkTitle` supplies a marked title. Disk and memory
indexes share `TFerretSegmentStore`: packed pending postings and immutable
segments. Opening reads headers and compact footers. Dictionary skip
tables are decoded on the first dictionary lookup. Terms, postings and
document data are fetched as needed. Ranking reads metadata without
loading stored bodies. `TFerretMemoryStore` remains available.
A custom `TFerretStore` can be
passed to the index constructor. The index takes ownership of it.

Built and checked on Linux x86-64 with FPC 3.2.2 and development FPC 3.3.1.
Checks cover Unicode, queries, ranking properties, filters, updates,
snippets, disk round trips, interrupted saves, merges, separate readers
and writers, version refusal, saved languages, rebuild cancellation,
interrupted rebuilds, and copied indexes. A ten-minute check exercised
sixteen readers during repeated commits and merges. Memory and reopened
disk results agree across the fixed relevance set, which returns all
wanted answers in the first five results. An earlier state of the engine
cross-compiled for Windows x86-64. Nothing has been run on Windows, macOS
or a 32-bit target.

## Limits and plans

- fpindexer compatibility is planned. The console search demo reads
  markup verbatim. The folder component uses registered readers.
- Callbacks must not modify their index. Separate indexes have independent
  state. Calls through a single index are guarded internally.
- Large result offsets, prefix skip directories, and the plain comparison
  ranker can use substantial query memory. Default queries, including
  word-form and typo alternatives, read frequencies by block and preserve
  match tiers, including with cache retention disabled.
  `MemoryLimit` covers pending indexing data. Indexing and merges run
  synchronously. A host can put sustained indexing on its own worker.
- Crash checks simulate a stopped process, not a power failure. Network
  filesystems and their locking or durability behavior have not been tested.
- Ferret does not understand meaning, translate, answer questions, or
  search text it was never given.

## License

[0BSD](LICENSE), by Tony Stone. The compiled Unicode tables retain their
[data notices](src/UNICODE-LICENSE.txt). Category and decomposition data
use Unicode 14.0. Full case folds use Unicode 15.0. No runtime Unicode
library is needed.

The eleven Snowball stemmers and runtime retain their
[BSD 3-clause license](src/snowball/COPYING).
