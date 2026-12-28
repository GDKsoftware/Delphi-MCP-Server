unit MCPServer.TaskStore.Memory;

interface

uses
  System.SysUtils,
  System.SyncObjs,
  System.Generics.Collections,
  MCPServer.Task.Types;

type
  TMCPInMemoryTaskStore = class(TInterfacedObject, IMCPTaskStore)
  private
    FTasks: TDictionary<string, TMCPTaskSnapshot>;
    FLock: TCriticalSection;
    FMaxTasks: Integer;
    procedure PurgeExpired;

  public
    constructor Create; overload;
    constructor Create(const MaxTasks: Integer); overload;
    destructor Destroy; override;

    procedure Add(const Task: TMCPTaskSnapshot);
    function TryGet(const TaskId: string; out Task: TMCPTaskSnapshot): Boolean;
    function TryUpdate(const Task: TMCPTaskSnapshot): Boolean;
    procedure Remove(const TaskId: string);
  end;

implementation

uses
  MCPServer.Errors,
  MCPServer.Settings;

const
  MESSAGE_DUPLICATE_TASK_ID = 'A task with id ''%s'' already exists';
  MESSAGE_TASK_LIMIT = 'The server holds the maximum of %d tasks';

{ TMCPInMemoryTaskStore }

constructor TMCPInMemoryTaskStore.Create;
begin
  Create(TMCPSettings.DEFAULT_MAX_TASKS);
end;

constructor TMCPInMemoryTaskStore.Create(const MaxTasks: Integer);
begin
  inherited Create;
  FTasks := TDictionary<string, TMCPTaskSnapshot>.Create;
  FLock := TCriticalSection.Create;
  FMaxTasks := MaxTasks;
end;

destructor TMCPInMemoryTaskStore.Destroy;
begin
  FTasks.Free;
  FLock.Free;
  inherited;
end;

procedure TMCPInMemoryTaskStore.Add(const Task: TMCPTaskSnapshot);
begin
  FLock.Enter;
  try
    PurgeExpired;
    const IsDuplicate = FTasks.ContainsKey(Task.TaskId);
    if IsDuplicate then
      raise EMCPError.InternalError(Format(MESSAGE_DUPLICATE_TASK_ID, [Task.TaskId]));

    const IsFull = ((FMaxTasks > 0) and (FTasks.Count >= FMaxTasks));
    if IsFull then
    begin
      const Reason = Format(MESSAGE_TASK_LIMIT, [FMaxTasks]);
      raise EMCPError.LimitReached(Reason);
    end;

    FTasks.Add(Task.TaskId, Task);
  finally
    FLock.Leave;
  end;
end;

function TMCPInMemoryTaskStore.TryGet(const TaskId: string; out Task: TMCPTaskSnapshot): Boolean;
begin
  FLock.Enter;
  try
    PurgeExpired;
    Result := FTasks.TryGetValue(TaskId, Task);
  finally
    FLock.Leave;
  end;
end;

function TMCPInMemoryTaskStore.TryUpdate(const Task: TMCPTaskSnapshot): Boolean;
begin
  FLock.Enter;
  try
    PurgeExpired;
    var Stored: TMCPTaskSnapshot;
    if not FTasks.TryGetValue(Task.TaskId, Stored) then
      Exit(False);
    if Stored.Status.IsTerminal then
      Exit(False);

    FTasks[Task.TaskId] := Task;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TMCPInMemoryTaskStore.Remove(const TaskId: string);
begin
  FLock.Enter;
  try
    FTasks.Remove(TaskId);
  finally
    FLock.Leave;
  end;
end;

procedure TMCPInMemoryTaskStore.PurgeExpired;
begin
  const NowUtc = TMCPTaskSnapshot.NowUtc;
  var Expired: TArray<string> := nil;
  for var Task in FTasks.Values do
  begin
    if Task.IsExpired(NowUtc) then
      Expired := Expired + [Task.TaskId];
  end;

  for var TaskId in Expired do
  begin
    FTasks.Remove(TaskId);
  end;
end;

end.
