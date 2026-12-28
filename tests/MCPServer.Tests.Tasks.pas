unit MCPServer.Tests.Tasks;

interface

uses
  DUnitX.TestFramework,
  System.Rtti,
  System.JSON,
  MCPServer.Types,
  MCPServer.RequestContext,
  MCPServer.JsonRpcProcessor,
  MCPServer.Task.Types,
  MCPServer.TasksManager,
  MCPServer.Tool.Base,
  MCPServer.Tool.ContentSamples,
  MCPServer.Tests.Harness;

type
  [TaskExecution(TMCPTaskExecution.Optional)]
  TOptionalStarterTool = class(TMCPToolBase<TNoParams>, IMCPTaskStarter)
  protected
    function ExecuteWithContext(const Params: TNoParams; const Context: IMCPRequestContext): TValue; override;

  public
    constructor Create; override;
    procedure StartTask(const Arguments: TJSONObject; const Task: IMCPTaskHandle);
  end;

  [TaskExecution(TMCPTaskExecution.Optional)]
  TContextStarterTool = class(TMCPToolBase<TNoParams>, IMCPContextTaskStarter)
  protected
    function ExecuteWithContext(const Params: TNoParams; const Context: IMCPRequestContext): TValue; override;

  public
    constructor Create; override;
    procedure StartTask(const Arguments: TJSONObject; const Task: IMCPTaskHandle; const Context: IMCPRequestContext);
  end;

  [TaskExecution(TMCPTaskExecution.Optional)]
  TTaskIdEchoTool = class(TMCPToolBase<TNoParams>)
  protected
    function ExecuteWithContext(const Params: TNoParams; const Context: IMCPRequestContext): TValue; override;

  public
    constructor Create; override;
  end;

  [TestFixture]
  TTasksTests = class
  private
    FHarness: TMCPTestHarness;
    FStore: IMCPTaskStore;
    FTasks: TMCPTasksManager;
    FTasksService: IMCPTaskService;
    FProcessor: TMCPJsonRpcProcessor;
    function Send(const Method, ParamsJson, Capabilities: string; const Hints: TMCPTransportHints): TJSONObject; overload;
    function Send(const Method, ParamsJson, Capabilities: string; const Principal: string = ''): TJSONObject; overload;
    function CallTool(const Name, ArgumentsJson, Capabilities: string): TJSONObject;
    function CreateTask(const Name, ArgumentsJson: string): string;
    function CreateTaskAs(const Name, ArgumentsJson, Principal: string): string;
    function GetTask(const TaskId: string; const Principal: string = ''): TJSONObject;
    function TaskStatus(const TaskId: string): string;
    function WaitForStatus(const TaskId, Status: string): Boolean;
    function SendTaskMethod(const Method, TaskId: string; const ExtraParams: string = ''): TJSONObject;
    function ErrorCode(const Response: TJSONObject): Integer;
    procedure StartServer(const MaxRunningTasks: Integer);
    procedure StopServer;
    procedure AnswerTask(const TaskId, InputResponses: string);

  public
    [Setup]
    procedure Setup;

    [TearDown]
    procedure TearDown;

    [Test]
    procedure Discover_AdvertisesTasksExtension;

    [Test]
    [TestCase('Get', 'tasks/get,')]
    [TestCase('Update', 'tasks/update,"inputResponses":{}')]
    [TestCase('Cancel', 'tasks/cancel,')]
    procedure TaskMethod_ClientWithoutExtension_IsMissingCapability(const Method, ExtraParams: string);

    [Test]
    procedure TasksResult_IsMethodNotFound;

    [Test]
    procedure OptionalTool_ClientWithoutExtension_RunsSynchronously;

    [Test]
    procedure OptionalTool_ClientWithExtension_ReturnsCreateTaskResult;

    [Test]
    procedure OptionalStarter_ClientWithoutExtension_RunsSynchronously;

    [Test]
    procedure OptionalStarter_TasksNotOffered_RunsSynchronously;

    [Test]
    procedure OptionalStarter_ClientWithExtension_ReturnsCreateTaskResult;

    [Test]
    procedure HostReference_SetByTheStarter_IsKeptByTheStoreOnly;

    [Test]
    procedure ContextStarter_ReceivesTheRequestContext;

    [Test]
    procedure Shutdown_RunningTask_KeepsItsStoredStatus;

    [Test]
    procedure TaskRun_Context_CarriesTheTaskId;

    [Test]
    procedure SynchronousRun_Context_HasNoTaskId;

    [Test]
    procedure CreatedTask_IsRetrievableAtOnce;

    [Test]
    procedure CompletedTask_CarriesToolResult;

    [Test]
    procedure RequiredTool_ClientWithoutExtension_IsMissingCapability;

    [Test]
    procedure ToolError_EndsCompletedWithIsError;

    [Test]
    procedure ProtocolError_EndsFailedWithError;

    [Test]
    procedure Cancel_RunningTask_IsAcknowledgedAndCancelled;

    [Test]
    procedure Cancel_FinishedTask_IsAcknowledged;

    [Test]
    procedure InputRequired_UpdateWithAnswer_Completes;

    [Test]
    procedure InputRequired_UpdateWithUnknownKey_StaysWaiting;

    [Test]
    procedure InputRequired_PartialAnswer_KeepsRemainingRequest;

    [Test]
    procedure Starter_AsksInputBeforeTheTaskExists;

    [Test]
    procedure TasksGet_UnknownTaskId_IsInvalidParams;

    [Test]
    procedure TasksGet_OtherPrincipal_IsInvalidParams;

    [Test]
    procedure TasksGet_LegacyRequest_AsksForTheModernProtocol;

    [Test]
    procedure TasksGet_NameHeaderDiffersFromTaskId_IsHeaderMismatch;

    [Test]
    procedure MaxRunningTasks_QueuesTheTasksBeyondTheLimit;

    [Test]
    procedure InputRequired_WaitingTask_LeavesItsThreadFree;
  end;

  [TestFixture]
  TInMemoryTaskStoreTests = class
  private
    function NewTask(const TtlMs: Int64; const AgeMs: Integer): TMCPTaskSnapshot;
    procedure ExpectFull(const Store: IMCPTaskStore);

  public
    [Test]
    procedure TryUpdate_TerminalTask_IsRefused;

    [Test]
    procedure TryGet_ExpiredTask_IsGone;

    [Test]
    procedure TryGet_UnlimitedTtl_StaysAvailable;

    [Test]
    procedure Remove_KnownTask_IsGone;

    [Test]
    procedure Add_BelowTheTaskLimit_IsStored;

    [Test]
    procedure Add_AtTheTaskLimit_IsRefused;

    [Test]
    procedure Add_AfterATaskIsRemoved_HasRoomAgain;

    [Test]
    procedure Add_AfterATaskExpired_HasRoomAgain;

    [Test]
    procedure Add_WithoutATaskLimit_KeepsAccepting;
  end;

  [TestFixture]
  TTasksHostTests = class
  public
    [Test]
    procedure TasksEnabled_AdvertisesTheExtension;

    [Test]
    procedure TasksDisabled_HasNoTasksManager;
  end;

implementation

uses
  System.SysUtils,
  System.DateUtils,
  System.RegularExpressions,
  MCPServer.Settings,
  MCPServer.Capabilities,
  MCPServer.Errors,
  MCPServer.Host,
  MCPServer.TaskStore.Memory,
  MCPServer.Tool.Result,
  MCPServer.Tests.Support;

const
  TASK_TTL_MS = 60000;
  STORE_TASK_LIMIT = 2;
  TASK_POLL_INTERVAL_MS = 250;
  MAX_RUNNING_TASKS = 4;
  WAIT_TIMEOUT_MS = 5000;
  PROTOCOL_VERSION = '2026-07-28';
  CAPABILITIES_NONE = '{}';
  CAPABILITIES_TASKS = '{"elicitation":{},"extensions":{"io.modelcontextprotocol/tasks":{}}}';
  STATUS_WORKING = 'working';
  STATUS_INPUT_REQUIRED = 'input_required';
  STATUS_COMPLETED = 'completed';
  STATUS_FAILED = 'failed';
  STATUS_CANCELLED = 'cancelled';
  PATH_RESULT_TYPE = 'result.resultType';
  PATH_STATUS = 'result.status';
  PATH_TASK_ID = 'result.taskId';
  PATH_FIRST_TEXT = 'result.result.content[0].text';
  PATH_TEXT = 'result.content[0].text';
  TOOL_SLOW_COMPUTE = 'slow_compute';
  TOOL_CONFIRM_DELETE = 'confirm_delete';
  ARGUMENTS_ONE_SECOND = '{"seconds":1}';
  ARGUMENTS_LONG_RUN = '{"seconds":60}';
  ARGUMENTS_IMMEDIATE = '{"seconds":0,"label":"now"}';
  ARGUMENTS_FILE = '{"filename":"report.txt"}';
  ARGUMENTS_NONE = '{}';
  OWNER = 'alice';
  ISO_TIMESTAMP_PATTERN = '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}';
  RESULT_TYPE_COMPLETE = 'complete';
  TASK_ID_PARAM = '"taskId":"%s"';
  TOOL_CALL_PARAMS = '"name":"%s","arguments":%s';
  TOOL_FAILING_JOB = 'failing_job';
  TOOL_OPTIONAL_STARTER = 'test_optional_starter';
  TOOL_TASK_ID_ECHO = 'test_task_id_echo';
  TOOL_CONTEXT_STARTER = 'test_context_starter';
  TEXT_RAN_WITHOUT_TASK = 'ran without a task';
  TEXT_STARTED_AS_TASK = 'started as a task';
  HOST_REFERENCE = 'job-7';
  ANSWER_CONFIRM = '"inputResponses":{"confirm":{"action":"accept","content":{"confirm":true}}}';

{ TOptionalStarterTool }

constructor TOptionalStarterTool.Create;
begin
  inherited;
  FName := TOOL_OPTIONAL_STARTER;
  FDescription := 'Starts its own work as a task, or answers at once without one';
end;

function TOptionalStarterTool.ExecuteWithContext(const Params: TNoParams; const Context: IMCPRequestContext): TValue;
begin
  Result := TMCPToolResult.Text(TEXT_RAN_WITHOUT_TASK);
end;

procedure TOptionalStarterTool.StartTask(const Arguments: TJSONObject; const Task: IMCPTaskHandle);
begin
  Task.HostReference := HOST_REFERENCE;
  const Started = TMCPToolResult.Text(TEXT_STARTED_AS_TASK);
  try
    Task.Complete(Started);
  finally
    Started.Free;
  end;
end;

{ TContextStarterTool }

constructor TContextStarterTool.Create;
begin
  inherited;
  FName := TOOL_CONTEXT_STARTER;
  FDescription := 'Starts its own work as a task and answers with the principal of the request';
end;

function TContextStarterTool.ExecuteWithContext(const Params: TNoParams; const Context: IMCPRequestContext): TValue;
begin
  Result := TMCPToolResult.Text(TEXT_RAN_WITHOUT_TASK);
end;

procedure TContextStarterTool.StartTask(const Arguments: TJSONObject; const Task: IMCPTaskHandle;
  const Context: IMCPRequestContext);
begin
  const Started = TMCPToolResult.Text(Context.Principal);
  try
    Task.Complete(Started);
  finally
    Started.Free;
  end;
end;

{ TTaskIdEchoTool }

constructor TTaskIdEchoTool.Create;
begin
  inherited;
  FName := TOOL_TASK_ID_ECHO;
  FDescription := 'Answers with the task id of its request context';
end;

function TTaskIdEchoTool.ExecuteWithContext(const Params: TNoParams; const Context: IMCPRequestContext): TValue;
begin
  Result := TMCPToolResult.Text(Context.TaskId);
end;

{ TTasksTests }

procedure TTasksTests.Setup;
begin
  StartServer(MAX_RUNNING_TASKS);
end;

procedure TTasksTests.TearDown;
begin
  StopServer;
end;

procedure TTasksTests.StartServer(const MaxRunningTasks: Integer);
begin
  FHarness := TMCPTestHarness.Create;
  FStore := TMCPInMemoryTaskStore.Create;
  FTasks := TMCPTasksManager.Create(FStore, TASK_TTL_MS, TASK_POLL_INTERVAL_MS, MaxRunningTasks);
  FTasksService := FTasks;
  FHarness.ToolsManager.TaskService := FTasksService;
  FHarness.ToolsManager.AddTool(TOptionalStarterTool.Create);
  FHarness.ToolsManager.AddTool(TTaskIdEchoTool.Create);
  FHarness.ToolsManager.AddTool(TContextStarterTool.Create);
  FHarness.ManagerRegistry.RegisterManager(FTasks);
  FProcessor := TMCPJsonRpcProcessor.Create(FHarness.ManagerRegistry);
end;

procedure TTasksTests.StopServer;
begin
  FTasks.Shutdown;
  FProcessor.Free;
  FHarness.ToolsManager.TaskService := nil;
  FTasksService := nil;
  FStore := nil;
  FHarness.Free;
end;

function TTasksTests.Send(const Method, ParamsJson, Capabilities: string;
  const Hints: TMCPTransportHints): TJSONObject;
begin
  var Params := ParamsJson;
  const HasParams = (Params <> '');
  if HasParams then
    Params := Params + ',';

  const Body = Format('{"jsonrpc":"2.0","id":1,"method":"%s","params":{%s"_meta":{' +
    '"io.modelcontextprotocol/protocolVersion":"%s",' +
    '"io.modelcontextprotocol/clientCapabilities":%s}}}', [Method, Params, PROTOCOL_VERSION, Capabilities]);
  const Outcome = FProcessor.ProcessRequestEx(Body, Hints);
  Result := TMCPTestJson.ParseObject(Outcome.Body);
end;

function TTasksTests.Send(const Method, ParamsJson, Capabilities, Principal: string): TJSONObject;
begin
  var Hints := TMCPTransportHints.None;
  Hints.Principal := Principal;
  Result := Send(Method, ParamsJson, Capabilities, Hints);
end;

function TTasksTests.CallTool(const Name, ArgumentsJson, Capabilities: string): TJSONObject;
begin
  const Params = Format(TOOL_CALL_PARAMS, [Name, ArgumentsJson]);
  Result := Send(MCP_METHOD_TOOLS_CALL, Params, Capabilities);
end;

function TTasksTests.CreateTask(const Name, ArgumentsJson: string): string;
begin
  const Response = CallTool(Name, ArgumentsJson, CAPABILITIES_TASKS);
  try
    Assert.AreEqual(RESULT_TYPE_TASK, Response.GetValue<string>(PATH_RESULT_TYPE, ''), Response.ToJSON);
    Result := Response.GetValue<string>(PATH_TASK_ID);
  finally
    Response.Free;
  end;
end;

function TTasksTests.CreateTaskAs(const Name, ArgumentsJson, Principal: string): string;
begin
  const Params = Format(TOOL_CALL_PARAMS, [Name, ArgumentsJson]);
  const Response = Send(MCP_METHOD_TOOLS_CALL, Params, CAPABILITIES_TASKS, Principal);
  try
    Result := Response.GetValue<string>(PATH_TASK_ID);
  finally
    Response.Free;
  end;
end;

function TTasksTests.GetTask(const TaskId, Principal: string): TJSONObject;
begin
  const Params = Format(TASK_ID_PARAM, [TaskId]);
  Result := Send(MCP_METHOD_TASKS_GET, Params, CAPABILITIES_TASKS, Principal);
end;

function TTasksTests.TaskStatus(const TaskId: string): string;
begin
  const Response = GetTask(TaskId);
  try
    Result := Response.GetValue<string>(PATH_STATUS, '');
  finally
    Response.Free;
  end;
end;

function TTasksTests.WaitForStatus(const TaskId, Status: string): Boolean;
begin
  Result := TMCPTestWait.UntilTrue(
    function: Boolean
    begin
      Result := (TaskStatus(TaskId) = Status);
    end,
    WAIT_TIMEOUT_MS);
end;

function TTasksTests.SendTaskMethod(const Method, TaskId, ExtraParams: string): TJSONObject;
begin
  var Params := Format(TASK_ID_PARAM, [TaskId]);
  const HasExtraParams = (ExtraParams <> '');
  if HasExtraParams then
    Params := Params + ',' + ExtraParams;
  Result := Send(Method, Params, CAPABILITIES_TASKS);
end;

procedure TTasksTests.AnswerTask(const TaskId, InputResponses: string);
begin
  const Response = SendTaskMethod(MCP_METHOD_TASKS_UPDATE, TaskId, InputResponses);
  Response.Free;
end;

function TTasksTests.ErrorCode(const Response: TJSONObject): Integer;
begin
  Result := Response.GetValue<Integer>('error.code', 0);
end;

procedure TTasksTests.Discover_AdvertisesTasksExtension;
begin
  const Response = Send(MCP_METHOD_SERVER_DISCOVER, '', CAPABILITIES_NONE);
  try
    const Capabilities = Response.GetValue<TJSONObject>('result.capabilities');
    const Extensions = Capabilities.GetValue(MCP_KEY_EXTENSIONS) as TJSONObject;
    const Settings = Extensions.GetValue(MCP_EXTENSION_TASKS);

    Assert.IsTrue(Settings is TJSONObject);
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.TaskMethod_ClientWithoutExtension_IsMissingCapability(const Method, ExtraParams: string);
begin
  var Params := '"taskId":"gate-test"';
  const HasExtraParams = (ExtraParams <> '');
  if HasExtraParams then
    Params := Params + ',' + ExtraParams;

  const Response = Send(Method, Params, CAPABILITIES_NONE);
  try
    Assert.AreEqual(MCP_ERROR_MISSING_REQUIRED_CLIENT_CAPABILITY, ErrorCode(Response));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.TasksResult_IsMethodNotFound;
begin
  const Response = SendTaskMethod('tasks/result', 'probe');
  try
    Assert.AreEqual(JSONRPC_METHOD_NOT_FOUND, ErrorCode(Response));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.OptionalTool_ClientWithoutExtension_RunsSynchronously;
begin
  const Response = CallTool(TOOL_SLOW_COMPUTE, ARGUMENTS_IMMEDIATE, CAPABILITIES_NONE);
  try
    const ResultType = Response.GetValue<string>(PATH_RESULT_TYPE);
    const TaskId = Response.GetValue<string>(PATH_TASK_ID, '');

    Assert.AreEqual(RESULT_TYPE_COMPLETE, ResultType);
    Assert.AreEqual('', TaskId);
    Assert.Contains(Response.GetValue<string>(PATH_TEXT), 'now');
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.OptionalTool_ClientWithExtension_ReturnsCreateTaskResult;
begin
  const Response = CallTool(TOOL_SLOW_COMPUTE, ARGUMENTS_LONG_RUN, CAPABILITIES_TASKS);
  try
    const Created = Response.GetValue<TJSONObject>(MCP_KEY_RESULT);

    Assert.AreEqual(RESULT_TYPE_TASK, Created.GetValue<string>(MCP_KEY_RESULT_TYPE));
    Assert.AreEqual(STATUS_WORKING, Created.GetValue<string>('status'));
    const TaskId = Created.GetValue<string>(MCP_KEY_TASK_ID);
    const CreatedAt = Created.GetValue<string>('createdAt');
    const LastUpdatedAt = Created.GetValue<string>('lastUpdatedAt');
    Assert.IsTrue(TaskId.Length >= 40);
    Assert.IsTrue(TRegEx.IsMatch(CreatedAt, ISO_TIMESTAMP_PATTERN));
    Assert.IsTrue(TRegEx.IsMatch(LastUpdatedAt, ISO_TIMESTAMP_PATTERN));
    Assert.AreEqual(Int64(TASK_TTL_MS), Created.GetValue<Int64>(MCP_KEY_TTL_MS));
    Assert.AreEqual(TASK_POLL_INTERVAL_MS, Created.GetValue<Integer>('pollIntervalMs'));
    Assert.IsNull(Created.GetValue(MCP_KEY_RESULT));
    Assert.IsNull(Created.GetValue('requestState'));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.OptionalStarter_ClientWithoutExtension_RunsSynchronously;
begin
  const Response = CallTool(TOOL_OPTIONAL_STARTER, ARGUMENTS_NONE, CAPABILITIES_NONE);
  try
    Assert.AreEqual(RESULT_TYPE_COMPLETE, Response.GetValue<string>(PATH_RESULT_TYPE), Response.ToJSON);
    Assert.AreEqual(TEXT_RAN_WITHOUT_TASK, Response.GetValue<string>(PATH_TEXT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.OptionalStarter_TasksNotOffered_RunsSynchronously;
begin
  FHarness.ToolsManager.TaskService := nil;

  const Response = CallTool(TOOL_OPTIONAL_STARTER, ARGUMENTS_NONE, CAPABILITIES_TASKS);
  try
    Assert.AreEqual(RESULT_TYPE_COMPLETE, Response.GetValue<string>(PATH_RESULT_TYPE), Response.ToJSON);
    Assert.AreEqual(TEXT_RAN_WITHOUT_TASK, Response.GetValue<string>(PATH_TEXT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.OptionalStarter_ClientWithExtension_ReturnsCreateTaskResult;
begin
  const TaskId = CreateTask(TOOL_OPTIONAL_STARTER, ARGUMENTS_NONE);

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
  const Response = GetTask(TaskId);
  try
    Assert.AreEqual(TEXT_STARTED_AS_TASK, Response.GetValue<string>(PATH_FIRST_TEXT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.HostReference_SetByTheStarter_IsKeptByTheStoreOnly;
begin
  const TaskId = CreateTask(TOOL_OPTIONAL_STARTER, ARGUMENTS_NONE);

  var Stored: TMCPTaskSnapshot;
  Assert.IsTrue(FStore.TryGet(TaskId, Stored));
  Assert.AreEqual(HOST_REFERENCE, Stored.HostReference);
  Assert.AreNotEqual(HOST_REFERENCE, TaskId);

  const Response = GetTask(TaskId);
  try
    Assert.DoesNotContain(Response.ToJSON, HOST_REFERENCE);
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.ContextStarter_ReceivesTheRequestContext;
begin
  const TaskId = CreateTaskAs(TOOL_CONTEXT_STARTER, ARGUMENTS_NONE, OWNER);

  const Response = GetTask(TaskId, OWNER);
  try
    Assert.AreEqual(OWNER, Response.GetValue<string>(PATH_FIRST_TEXT), Response.ToJSON);
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.Shutdown_RunningTask_KeepsItsStoredStatus;
begin
  const TaskId = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_LONG_RUN);

  FTasks.Shutdown;

  var Stored: TMCPTaskSnapshot;
  Assert.IsTrue(FStore.TryGet(TaskId, Stored));
  Assert.AreEqual(Ord(TMCPTaskStatus.Working), Ord(Stored.Status));
end;

procedure TTasksTests.TaskRun_Context_CarriesTheTaskId;
begin
  const TaskId = CreateTask(TOOL_TASK_ID_ECHO, ARGUMENTS_NONE);

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
  const Response = GetTask(TaskId);
  try
    Assert.AreEqual(TaskId, Response.GetValue<string>(PATH_FIRST_TEXT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.SynchronousRun_Context_HasNoTaskId;
begin
  const Response = CallTool(TOOL_TASK_ID_ECHO, ARGUMENTS_NONE, CAPABILITIES_NONE);
  try
    Assert.AreEqual(RESULT_TYPE_COMPLETE, Response.GetValue<string>(PATH_RESULT_TYPE), Response.ToJSON);
    Assert.AreEqual('', Response.GetValue<string>(PATH_TEXT, ''));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.CreatedTask_IsRetrievableAtOnce;
begin
  const TaskId = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_LONG_RUN);

  const Response = GetTask(TaskId);
  try
    Assert.AreEqual(RESULT_TYPE_COMPLETE, Response.GetValue<string>(PATH_RESULT_TYPE));
    Assert.AreEqual(TaskId, Response.GetValue<string>(PATH_TASK_ID));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.CompletedTask_CarriesToolResult;
begin
  const TaskId = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_IMMEDIATE);

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
  const Response = GetTask(TaskId);
  try
    const Task = Response.GetValue<TJSONObject>(MCP_KEY_RESULT);
    Assert.Contains(Response.GetValue<string>(PATH_FIRST_TEXT), 'now');
    Assert.IsNull(Task.GetValue(MCP_KEY_ERROR));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.RequiredTool_ClientWithoutExtension_IsMissingCapability;
begin
  const Response = CallTool(TOOL_FAILING_JOB, ARGUMENTS_NONE, CAPABILITIES_NONE);
  try
    const Required = Response.GetValue<TJSONObject>('error.data.requiredCapabilities.extensions');
    const Settings = Required.GetValue(MCP_EXTENSION_TASKS);

    Assert.AreEqual(MCP_ERROR_MISSING_REQUIRED_CLIENT_CAPABILITY, ErrorCode(Response));
    Assert.IsTrue(Settings is TJSONObject);
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.ToolError_EndsCompletedWithIsError;
begin
  const TaskId = CreateTask(TOOL_FAILING_JOB, ARGUMENTS_NONE);

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
  const Response = GetTask(TaskId);
  try
    Assert.IsTrue(Response.GetValue<Boolean>('result.result.isError'));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.ProtocolError_EndsFailedWithError;
begin
  const TaskId = CreateTask('protocol_error_job', ARGUMENTS_NONE);

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_FAILED));
  const Response = GetTask(TaskId);
  try
    const Task = Response.GetValue<TJSONObject>(MCP_KEY_RESULT);

    Assert.AreEqual(JSONRPC_INTERNAL_ERROR, Task.GetValue<Integer>('error.code'));
    Assert.IsNotEmpty(Task.GetValue<string>('error.message'));
    Assert.IsNull(Task.GetValue(MCP_KEY_RESULT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.Cancel_RunningTask_IsAcknowledgedAndCancelled;
begin
  const TaskId = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_LONG_RUN);

  const Response = SendTaskMethod(MCP_METHOD_TASKS_CANCEL, TaskId);
  try
    const Ack = Response.GetValue<TJSONObject>(MCP_KEY_RESULT);

    Assert.AreEqual(RESULT_TYPE_COMPLETE, Ack.GetValue<string>(MCP_KEY_RESULT_TYPE));
    Assert.IsNull(Ack.GetValue(MCP_KEY_TASK_ID));
    Assert.IsNull(Ack.GetValue('status'));
  finally
    Response.Free;
  end;
  Assert.AreEqual(STATUS_CANCELLED, TaskStatus(TaskId));
end;

procedure TTasksTests.Cancel_FinishedTask_IsAcknowledged;
begin
  const TaskId = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_IMMEDIATE);
  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));

  const Response = SendTaskMethod(MCP_METHOD_TASKS_CANCEL, TaskId);
  try
    Assert.AreEqual(RESULT_TYPE_COMPLETE, Response.GetValue<string>(PATH_RESULT_TYPE));
  finally
    Response.Free;
  end;
  Assert.AreEqual(STATUS_COMPLETED, TaskStatus(TaskId));
end;

procedure TTasksTests.InputRequired_UpdateWithAnswer_Completes;
begin
  const TaskId = CreateTask(TOOL_CONFIRM_DELETE, ARGUMENTS_FILE);
  Assert.IsTrue(WaitForStatus(TaskId, STATUS_INPUT_REQUIRED));

  const Waiting = GetTask(TaskId);
  try
    Assert.AreEqual('elicitation/create', Waiting.GetValue<string>('result.inputRequests.confirm.method'));
  finally
    Waiting.Free;
  end;

  AnswerTask(TaskId, ANSWER_CONFIRM);

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
  const Response = GetTask(TaskId);
  try
    Assert.AreEqual('Deleted report.txt', Response.GetValue<string>(PATH_FIRST_TEXT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.InputRequired_UpdateWithUnknownKey_StaysWaiting;
begin
  const TaskId = CreateTask(TOOL_CONFIRM_DELETE, ARGUMENTS_FILE);
  Assert.IsTrue(WaitForStatus(TaskId, STATUS_INPUT_REQUIRED));

  const Response = SendTaskMethod(MCP_METHOD_TASKS_UPDATE, TaskId, '"inputResponses":{"unknown-key":{"ignored":true}}');
  try
    Assert.AreEqual(RESULT_TYPE_COMPLETE, Response.GetValue<string>(PATH_RESULT_TYPE));
  finally
    Response.Free;
  end;
  Assert.AreEqual(STATUS_INPUT_REQUIRED, TaskStatus(TaskId));
end;

procedure TTasksTests.InputRequired_PartialAnswer_KeepsRemainingRequest;
begin
  const TaskId = CreateTask('multi_input', ARGUMENTS_NONE);
  Assert.IsTrue(WaitForStatus(TaskId, STATUS_INPUT_REQUIRED));

  const FirstAnswer = '"inputResponses":{"input-a":{"action":"accept","content":{"value":"one"}}}';
  AnswerTask(TaskId, FirstAnswer);

  const Waiting = GetTask(TaskId);
  try
    const Requests = Waiting.GetValue<TJSONObject>('result.inputRequests');

    Assert.AreEqual(STATUS_INPUT_REQUIRED, Waiting.GetValue<string>(PATH_STATUS));
    Assert.IsNull(Requests.GetValue('input-a'));
    Assert.IsNotNull(Requests.GetValue('input-b'));
  finally
    Waiting.Free;
  end;

  const SecondAnswer = '"inputResponses":{"input-b":{"action":"accept","content":{"value":"two"}}}';
  AnswerTask(TaskId, SecondAnswer);
  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
end;

procedure TTasksTests.Starter_AsksInputBeforeTheTaskExists;
begin
  const FirstRound = CallTool('test_tool_with_task', ARGUMENTS_NONE, CAPABILITIES_TASKS);
  try
    const Answer = FirstRound.GetValue<TJSONObject>(MCP_KEY_RESULT);
    Assert.AreEqual(STATUS_INPUT_REQUIRED, Answer.GetValue<string>(MCP_KEY_RESULT_TYPE));
    Assert.IsNull(Answer.GetValue(MCP_KEY_TASK_ID));
  finally
    FirstRound.Free;
  end;

  const Params = '"name":"test_tool_with_task","arguments":{},' +
    '"inputResponses":{"user_name":{"action":"accept","content":{"name":"Alice"}}}';
  const SecondRound = Send(MCP_METHOD_TOOLS_CALL, Params, CAPABILITIES_TASKS);
  var TaskId := '';
  try
    Assert.AreEqual(RESULT_TYPE_TASK, SecondRound.GetValue<string>(PATH_RESULT_TYPE));
    TaskId := SecondRound.GetValue<string>(PATH_TASK_ID);
  finally
    SecondRound.Free;
  end;

  Assert.IsTrue(WaitForStatus(TaskId, STATUS_COMPLETED));
  const Response = GetTask(TaskId);
  try
    Assert.AreEqual('Hello, Alice! (async)', Response.GetValue<string>(PATH_FIRST_TEXT));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.TasksGet_UnknownTaskId_IsInvalidParams;
begin
  const Response = GetTask('tasks-conformance-nonexistent-12345');
  try
    Assert.AreEqual(JSONRPC_INVALID_PARAMS, ErrorCode(Response));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.TasksGet_OtherPrincipal_IsInvalidParams;
begin
  const TaskId = CreateTaskAs(TOOL_SLOW_COMPUTE, ARGUMENTS_LONG_RUN, OWNER);

  const AsOwner = GetTask(TaskId, OWNER);
  const AsStranger = GetTask(TaskId, 'mallory');
  try
    Assert.AreEqual(TaskId, AsOwner.GetValue<string>(PATH_TASK_ID));
    Assert.AreEqual(JSONRPC_INVALID_PARAMS, ErrorCode(AsStranger));
  finally
    AsOwner.Free;
    AsStranger.Free;
  end;
end;

procedure TTasksTests.TasksGet_LegacyRequest_AsksForTheModernProtocol;
begin
  const Body = '{"jsonrpc":"2.0","id":1,"method":"tasks/get","params":{"taskId":"probe"}}';
  const Outcome = FProcessor.ProcessRequestEx(Body, TMCPTransportHints.ForHttp(True, '2025-11-25'));
  const Response = TMCPTestJson.ParseObject(Outcome.Body);
  try
    Assert.AreEqual(JSONRPC_INVALID_PARAMS, ErrorCode(Response));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.TasksGet_NameHeaderDiffersFromTaskId_IsHeaderMismatch;
begin
  const TaskId = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_LONG_RUN);

  var Hints := TMCPTransportHints.ForHttp(True, PROTOCOL_VERSION);
  Hints.HasMethodHeader := True;
  Hints.MethodHeader := MCP_METHOD_TASKS_GET;
  Hints.HasNameHeader := True;
  Hints.NameHeader := 'some-other-task';
  const Params = Format(TASK_ID_PARAM, [TaskId]);
  const Response = Send(MCP_METHOD_TASKS_GET, Params, CAPABILITIES_TASKS, Hints);
  try
    Assert.AreEqual(MCP_ERROR_HEADER_MISMATCH, ErrorCode(Response));
  finally
    Response.Free;
  end;
end;

procedure TTasksTests.MaxRunningTasks_QueuesTheTasksBeyondTheLimit;
begin
  StopServer;
  StartServer(1);
  const FirstTask = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_ONE_SECOND);
  const SecondTask = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_ONE_SECOND);

  Assert.IsTrue(WaitForStatus(FirstTask, STATUS_COMPLETED));
  const SecondStatus = TaskStatus(SecondTask);

  Assert.AreEqual(STATUS_WORKING, SecondStatus);
  Assert.IsTrue(WaitForStatus(SecondTask, STATUS_COMPLETED));
end;

procedure TTasksTests.InputRequired_WaitingTask_LeavesItsThreadFree;
begin
  StopServer;
  StartServer(1);
  const WaitingTask = CreateTask(TOOL_CONFIRM_DELETE, ARGUMENTS_FILE);
  Assert.IsTrue(WaitForStatus(WaitingTask, STATUS_INPUT_REQUIRED));

  const NextTask = CreateTask(TOOL_SLOW_COMPUTE, ARGUMENTS_IMMEDIATE);

  Assert.IsTrue(WaitForStatus(NextTask, STATUS_COMPLETED));
  AnswerTask(WaitingTask, ANSWER_CONFIRM);
  Assert.IsTrue(WaitForStatus(WaitingTask, STATUS_COMPLETED));
end;

{ TInMemoryTaskStoreTests }

function TInMemoryTaskStoreTests.NewTask(const TtlMs: Int64; const AgeMs: Integer): TMCPTaskSnapshot;
begin
  Result := Default(TMCPTaskSnapshot);
  Result.TaskId := TGUID.NewGuid.ToString;
  Result.Status := TMCPTaskStatus.Working;
  Result.CreatedAt := IncMilliSecond(TMCPTaskSnapshot.NowUtc, -AgeMs);
  Result.LastUpdatedAt := Result.CreatedAt;
  Result.TtlMs := TtlMs;
end;

procedure TInMemoryTaskStoreTests.TryUpdate_TerminalTask_IsRefused;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create;
  var Task := NewTask(TASK_TTL_MS, 0);
  Store.Add(Task);
  Task.Status := TMCPTaskStatus.Completed;
  Assert.IsTrue(Store.TryUpdate(Task));

  Task.Status := TMCPTaskStatus.Cancelled;
  const IsUpdated = Store.TryUpdate(Task);

  var Stored: TMCPTaskSnapshot;
  Assert.IsFalse(IsUpdated);
  Assert.IsTrue(Store.TryGet(Task.TaskId, Stored));
  Assert.AreEqual(Ord(TMCPTaskStatus.Completed), Ord(Stored.Status));
end;

procedure TInMemoryTaskStoreTests.ExpectFull(const Store: IMCPTaskStore);
begin
  try
    Store.Add(NewTask(TASK_TTL_MS, 0));
    Assert.Fail('the store accepted a task past its limit');
  except
    on E: EMCPError do
      Assert.AreEqual(HTTP_STATUS_TOO_MANY_REQUESTS, E.HttpStatus, E.Message);
  end;
end;

procedure TInMemoryTaskStoreTests.Add_BelowTheTaskLimit_IsStored;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create(STORE_TASK_LIMIT);
  Store.Add(NewTask(TASK_TTL_MS, 0));
  const Last = NewTask(TASK_TTL_MS, 0);

  Store.Add(Last);

  var Stored: TMCPTaskSnapshot;
  Assert.IsTrue(Store.TryGet(Last.TaskId, Stored));
end;

procedure TInMemoryTaskStoreTests.Add_AtTheTaskLimit_IsRefused;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create(STORE_TASK_LIMIT);
  Store.Add(NewTask(TASK_TTL_MS, 0));
  Store.Add(NewTask(TASK_TTL_MS, 0));

  ExpectFull(Store);
end;

procedure TInMemoryTaskStoreTests.Add_AfterATaskIsRemoved_HasRoomAgain;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create(STORE_TASK_LIMIT);
  const First = NewTask(TASK_TTL_MS, 0);
  Store.Add(First);
  Store.Add(NewTask(TASK_TTL_MS, 0));
  Store.Remove(First.TaskId);
  const Replacement = NewTask(TASK_TTL_MS, 0);

  Store.Add(Replacement);

  var Stored: TMCPTaskSnapshot;
  Assert.IsTrue(Store.TryGet(Replacement.TaskId, Stored));
end;

procedure TInMemoryTaskStoreTests.Add_AfterATaskExpired_HasRoomAgain;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create(STORE_TASK_LIMIT);
  Store.Add(NewTask(1000, 2000));
  Store.Add(NewTask(TASK_TTL_MS, 0));
  const Replacement = NewTask(TASK_TTL_MS, 0);

  Store.Add(Replacement);

  var Stored: TMCPTaskSnapshot;
  Assert.IsTrue(Store.TryGet(Replacement.TaskId, Stored));
end;

procedure TInMemoryTaskStoreTests.Add_WithoutATaskLimit_KeepsAccepting;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create(0);
  for var Index := 1 to STORE_TASK_LIMIT + 1 do
  begin
    Store.Add(NewTask(TASK_TTL_MS, 0));
  end;
  const Last = NewTask(TASK_TTL_MS, 0);

  Store.Add(Last);

  var Stored: TMCPTaskSnapshot;
  Assert.IsTrue(Store.TryGet(Last.TaskId, Stored));
end;

procedure TInMemoryTaskStoreTests.TryGet_ExpiredTask_IsGone;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create;
  const Task = NewTask(1000, 2000);
  Store.Add(Task);

  var Stored: TMCPTaskSnapshot;
  const IsFound = Store.TryGet(Task.TaskId, Stored);

  Assert.IsFalse(IsFound);
end;

procedure TInMemoryTaskStoreTests.TryGet_UnlimitedTtl_StaysAvailable;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create;
  const Task = NewTask(0, 24 * 60 * 60 * 1000);
  Store.Add(Task);

  var Stored: TMCPTaskSnapshot;
  const IsFound = Store.TryGet(Task.TaskId, Stored);

  Assert.IsTrue(IsFound);
end;

procedure TInMemoryTaskStoreTests.Remove_KnownTask_IsGone;
begin
  const Store: IMCPTaskStore = TMCPInMemoryTaskStore.Create;
  const Task = NewTask(TASK_TTL_MS, 0);
  Store.Add(Task);

  Store.Remove(Task.TaskId);

  var Stored: TMCPTaskSnapshot;
  Assert.IsFalse(Store.TryGet(Task.TaskId, Stored));
end;

{ TTasksHostTests }

procedure TTasksHostTests.TasksEnabled_AdvertisesTheExtension;
begin
  const Host = TMCPServerHost.Create;
  try
    Host.Settings.TasksEnabled := True;

    const Capabilities = TMCPCapabilityBuilder.Build(Host.ManagerRegistry, TMCPProtocolEra.Modern);
    try
      const Extensions = Capabilities.GetValue(MCP_KEY_EXTENSIONS) as TJSONObject;

      Assert.IsNotNull(Host.Tasks);
      Assert.IsTrue(Extensions.GetValue(MCP_EXTENSION_TASKS) is TJSONObject);
    finally
      Capabilities.Free;
    end;
  finally
    Host.Free;
  end;
end;

procedure TTasksHostTests.TasksDisabled_HasNoTasksManager;
begin
  const Host = TMCPServerHost.Create;
  try
    const Capabilities = TMCPCapabilityBuilder.Build(Host.ManagerRegistry, TMCPProtocolEra.Modern);
    try
      Assert.IsNull(Host.Tasks);
      Assert.IsNull(Capabilities.GetValue(MCP_KEY_EXTENSIONS));
    finally
      Capabilities.Free;
    end;
  finally
    Host.Free;
  end;
end;

end.
