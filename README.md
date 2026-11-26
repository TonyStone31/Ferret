# Ferret

<img src="images/ferret-logo.png" alt="The Ferret logo: a ferret looking through a magnifying glass" width="160" align="right">

A full-text search library for Free Pascal and Lazarus. A program gives it
documents with named fields. A search returns ranked results, each with the
passage that matched.

**Status:** the code is not in this repository yet. The engine, two feeds
that fill an index from a folder or a dataset, and three form controls are
written (23 units, about 12,300 lines), and the automated checks pass on
Linux x86-64. I want to try it behind the search of a live site first, and
that is not in service yet. When that has gone well, the code will be
published here under 0BSD.

## Why

I wanted search in my own programs that puts the best match first, shows
the passage that matched and tolerates a typo. Free Pascal comes with
fpindexer, a word index with readers for text, HTML and Pascal files. It
keeps its index in an SQL database or in memory and orders results by
their number of matches. I did not find a maintained library for Free
Pascal that ranks by relevance and handles phrases, word forms and typos,
so I wrote one. Ferret is new code with its own index files. I am a
hobbyist, not a search specialist, so this page lists what was measured
and what was not.

## In code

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

`notes.ferret` is a folder, created on the first change. An empty name
keeps the index in memory. This is the real interface, not a sketch. The
program compiles against the present code and prints:

```
Reading a file: Read [text] one [line] at a time
```

Each hit has the document's id, its title, a score and the passage that
matched, with the matched words marked.

## On a form

![The demo program on Linux: a Folder button, a status label reading 982 files indexed, a search box with a query typed in, and a list of six results with the matched words in bold](images/demo-linux.png)

The demo program on Linux (GTK3), after indexing a folder of example
programs and readme files from the Free Pascal source tree. The form holds
a `TFerretIndex`, a `TFerretFolderFeed`, a `TFerretSearchBox`, a
`TFerretResultList` and a `TFerretStatusLabel`, linked through their
properties in the form file. The only code in its unit chooses the folder
and opens a result. The dim line under each result is the document's id.

There is no stop-word list, so the "a" in the query is matched like any
other word. An identifier is marked whole when one of its parts matches,
which is why `aStream` and `aWidth` are bold.

## The components

| | Component | Visual | What it is for |
|---|---|---|---|
| ![TFerretIndex icon](images/icons/tferretindex.png) | `TFerretIndex` | no | Stores the index and searches it. At design time it does not open or create an index. |
| ![TFerretFolderFeed icon](images/icons/tferretfolderfeed.png) | `TFerretFolderFeed` | no | Keeps an index current with a folder of files. It reads on its own thread. A later scan reads only the changed files and removes the missing ones. |
| ![TFerretDataFeed icon](images/icons/tferretdatafeed.png) | `TFerretDataFeed` | no | Indexes the rows of a `TDataSet` and follows posts and deletions. |
| ![TFerretSearchBox icon](images/icons/tferretsearchbox.png) | `TFerretSearchBox` | yes | An edit that searches as the user types, on a worker thread, with typo correction on. It offers completions (the drop-down has an open fault, see below). |
| ![TFerretResultList icon](images/icons/tferretresultlist.png) | `TFerretResultList` | yes | Shows the results: title, passage with the matched words in bold, and a dim info line. |
| ![TFerretStatusLabel icon](images/icons/tferretstatuslabel.png) | `TFerretStatusLabel` | yes | A label that shows what a folder feed is doing, such as "340 files indexed". |

The engine and both feeds use only the RTL and FCL. The index needs no
database, no server and no external library. Only the three visual
controls need the LCL.

The console checks of the engine and the feeds pass with the released FPC
3.2.2 and with FPC trunk (3.3.1). The package and the form controls were
built and checked with the development versions of FPC and Lazarus only.

How far each one has been checked:

- The index and both feeds are checked in console programs. The dataset
  feed was tried with `TBufDataset` only, not with an SQL dataset.
- The search box and the result list pass one automated check, on GTK3.
- The status label and the folder feed inside a program with a form have
  no automated check. They ran in the demo for the picture above.
- The drop-down of completions under the search box passes its automated
  check, but in the demo it closed as soon as it opened. That fault is
  open.
- The package compiles. Installing it in the IDE, the palette tab and the
  Object Inspector help have not been inspected yet.

## What is built

- **Documents.** An id the program chooses, named text fields with weights,
  and optional facts, which are values kept with the document for
  filtering (string, integer, date). Add, replace by id, remove.
- **Ranking.** BM25F: rare words count more, a field such as the title can
  weigh more than the body, and length is normalized. A phrase, and words
  near each other, score higher.
- **Queries.** `red blue` needs both words, `red OR blue` either one,
  `red -blue` leaves one out, and `"line by line"` is a phrase. The last
  word can match as a prefix while the user is typing.
- **Unicode.** Words are split by Unicode letters and numbers. Case and
  accents are folded for matching and kept for display. The tables are
  compiled in, so no system Unicode library is used.
- **Identifiers.** `TStringList.LoadFromFile` is found by `TStringList`,
  `loadfromfile` and `"load from file"`.
- **Word forms.** With a language set, `reading` finds `read` and `reads`.
  Eleven languages, through the Snowball stemmers: Danish, Dutch, English,
  Finnish, French, German, Italian, Norwegian, Portuguese, Spanish and
  Swedish. Off by default.
- **Typos.** When a typed word matches two or fewer documents, a word one
  edit away is also found, two edits for words of eight or more
  characters, and ranked below exact matches. Quoted phrases and excluded
  words are not corrected. Off by default. A search can also return a
  "Showing results for" and a "Did you mean" line.
- **Completions.** `Complete` returns whole queries for what has been
  typed so far, up to eight unless the program asks for another number.
- **Filters and permissions.** Facts filter by equality or by a list of
  values. A permission callback decides for each document, and a rejected
  document does not appear in results, totals, suggestions or completions.
- **Storage.** One folder on disk, or memory only. One writer and many
  readers, also across processes. A process stopped at each of 75 write
  steps left an index that opens and takes another write.
- **Rebuild while in use.** `Rebuild` fills a new index and switches when
  it is complete. Searches use the old documents until then.
- **Memory.** Pending index data is limited, 32 MB by default. Opening
  does not load the index. Terms and text are read as needed.
- **Files.** The folder feed reads plain text, Markdown, HTML and Pascal
  source, and a program can register a reader for another extension.

Every item in this list has automated console checks that pass on Linux
x86-64. The one exception is how little is read when an index is opened.
That has no check of its own and rests on the open times below.

## Measured

| What | Result |
|---|---|
| Indexing the Pascal, text, Markdown and HTML files under `rtl` in the FPC source tree (2,456 files, 48.1 MB) | 4.56 s, index 61.4 MB, peak memory 59.5 MB |
| The same file types in the whole FPC source tree (23,136 files, 264.3 MB) | 35.2 s, index 336.1 MB, peak memory 61.3 MB |
| Opening those two indexes (mean of 100) | 0.64 ms and 1.32 ms |
| A repeated search on the larger index (mean of 500 calls, 20 results, snippets off) | 0.14 to 2.8 ms for words, a phrase and a prefix. 4.4 ms with a typo corrected |
| The first search on the larger index, newly opened (one sample each) | 3 to 16 ms. 67 ms with a typo corrected |
| Completions on the larger index, repeated (mean of 20 calls) | 0.8 to 12.5 ms. Through a permission callback 1.6 to 28 ms, and 96 ms for a single letter |
| A search through a permission filter, 200,000 short synthetic documents | first search 29 to 38 ms, repeated 7 to 13 ms |
| 600 seconds with 16 reader threads and one writer, over an index of at most 1,024 small documents | 184,316 checked searches and 3,001 commits, no wrong answer. Longest search 688 ms |
| Relevance: 60 programmer queries kept out of tuning (of 180 written), over 24,537 files of FPC and Lazarus source and documentation | Mean reciprocal rank 0.280, where 1.0 means the wanted file is always first. 52% of the wanted files were in the first ten results |

These are one machine's numbers: an AMD Ryzen 9 9950X desktop on Linux
x86-64 with FPC trunk 3.3.1. Each measurement was run once, while the
machine did other work. All rows used `-O2` except the 600 second run,
which was built with range and overflow checks. That run and the
permission row were measured a day earlier, on the code before
completions, rebuild and the last speed changes.

The index kept a compressed copy of the text and used the default limits,
except that each reader in the 600 second run had a 1 MB cache. Word forms
were off, except in the relevance row, which used English. The real text
is Pascal source with some text files, read as it is, not prose. Files
that are not valid UTF-8 were skipped: 25 and 345. The 200,000 document
and 600 second rows use synthetic documents. The operating system's file
cache was always warm, so nothing here was measured from a cold disk. Disk
type, filesystem and RAM size were not recorded. In the table MB is
1,000,000 bytes.

The index is larger than the text: 1.27 to 1.28 times the source here, and
1.55 to 1.58 times with English word forms. Its size without the stored
text was not measured. Searches are slower with word forms on: `reading`
on the larger index took 0.97 ms repeated, against 0.14 ms. The slowest
completion, a single letter through a permission callback, asks the
callback about 49,000 times on each call.

The wanted files for the relevance row were chosen for this project from
the source and the documentation, before any ranked results were
inspected. They are not judgments collected from independent users.

## Limits

What it does not do:

- It is not a crawler and not a server. It is a library inside a program,
  and it indexes what that program gives it, a local folder, or a dataset.
- No readers for PDF, office documents, email or archives.
- No search by meaning, no synonyms and no stop-word list.
- Query text has no parentheses, no field operators and no ranges.
- Results cannot be sorted or weighted by date. Weighting by date and a
  compatibility layer for programs that use fpindexer are planned, not
  built.
- Chinese, Japanese and Thai are matched by character pairs, not by word
  segmentation.
- The folder feed does not watch the file system. It rescans on a timer or
  on request.
- Adding, saving, merging and rebuilding run on the calling thread. Only
  the folder feed and the search box have workers of their own.

What has not been tried:

- It has run on Linux x86-64 only. An earlier state of the engine and the
  stemmers cross-compiled for Windows x86-64. The present code has not
  been cross-compiled since, and nothing has run there. I have no build
  result to report for macOS, 32-bit targets or ARM. GTK3 is the only
  widgetset tried.
- It has not been built with Delphi, and Delphi support is not promised.
- There are no speed numbers for FPC 3.2.2.
- The largest index built from real files held 24,537 files, 319 MB of
  text. The largest synthetic one held 200,000 short documents. Millions of
  documents have not been tried.
- The interrupted-save check simulates a stopped process, not a power
  failure. Network filesystems have not been tested.
- No program uses it yet, and there is no release.

## License

Ferret will be published under [0BSD](LICENSE). Copyright (c) 2026 Tony
Stone. The eleven Snowball stemmers keep their BSD 3-clause license and the
compiled Unicode tables keep their data notices.
