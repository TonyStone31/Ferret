unit FerretSync;

{$mode objfpc}{$H+}
// Copyright (c) 2026 Tony Stone. 0BSD; see LICENSE.

{ Worker event delivery for console and visual applications. }

interface

uses Classes;

// Runs Method on the main thread, later, when the program has a message
// loop (the LCL installs WakeMainThread); at once otherwise, as in a
// console program, and when already on the main thread.
procedure FerretDeliver(Thread: TThread; const Method: TThreadMethod);

implementation

procedure FerretDeliver(Thread: TThread; const Method: TThreadMethod);
begin
  if (GetCurrentThreadId = MainThreadID) or not Assigned(WakeMainThread) then Method()
  else
    TThread.Queue(Thread, Method);
end;

end.
