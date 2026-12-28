unit MCPServer.Tests.Processor;

interface

uses
  DUnitX.TestFramework,
  System.JSON,
  System.Rtti,
  MCPServer.Types,
  MCPServer.Settings,
  MCPServer.RequestContext,
  MCPServer.JsonRpcProcessor,
  MCPServer.Tests.Support,
  MCPServer.Tests.Harness;

type
  TProbeManager = class(TInterfacedObject, IMCPCapabilityManager, IMCPCapabilityManagerEx)
  private
    FSeenContext: IMCPRequestContext;
    FSeenCurrent: IMCPRequestContext;
  public
    function GetCapabilityName: string;
    function HandlesMethod(const Method: string): Boolean;
    function ExecuteMethod(const Method: string; const Params: TJSONObject): TValue;
    function ExecuteMethodWithContext(const Method: string; const Params: TJSONObject;
      const Context: IMCPRequestContext): TValue;
    property SeenContext: IMCPRequestContext read FSeenContext write FSeenContext;
    property SeenCurrent: IMCPRequestContext read FSeenCurrent write FSeenCurrent;
  end;

  TCountingManager = class(TInterfacedObject, IMCPCapabilityManager)
  private
    FCalls: Integer;
    FReleasedResults: Integer;
  public
    function GetCapabilityName: string;
    function HandlesMethod(const Method: string): Boolean;
    function ExecuteMethod(const Method: string; const Params: TJSONObject): TValue;
    procedure ResultReleased;
    property Calls: Integer read FCalls;
    property ReleasedResults: Integer read FReleasedResults;
  end;

  TTrackedResult = class
  private
    FOwner: TCountingManager;
  public
    constructor Create(const Owner: TCountingManager);
    destructor Destroy; override;
  end;

  TFailingManager = class(TInterfacedObject, IMCPCapabilityManager)
  public
    function GetCapabilityName: string;
    function HandlesMethod(const Method: string): Boolean;
    function ExecuteMethod(const Method: string; const Params: TJSONObject): TValue;
  end;

  [TestFixture]
  TProcessorLogLevelTests = class
  private
    FProcessor: TMCPJsonRpcProcessor;
    FLog: TMCPTestLogWatch;
    procedure AssertErrorCode(const Body: string; const ExpectedCode: Integer);
    procedure AssertLoggedAsRejection(const Code: Integer);
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    [TestCase('-32601 prompts/list on a server without prompts', '{"jsonrpc":"2.0","id":1,"method":"prompts/list"}|-32601', '|')]
    [TestCase('-32600 jsonrpc 1.0', '{"jsonrpc":"1.0","id":1,"method":"tools/list"}|-32600', '|')]
    [TestCase('-32600 jsonrpc missing', '{"id":1,"method":"tools/list"}|-32600', '|')]
    [TestCase('-32602 params not an object', '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":[]}|-32602', '|')]
    procedure ClientError_IsLoggedAsWarning(const RequestJson: string; const ExpectedCode: Integer);

    [Test]
    procedure HeaderMismatch_IsLoggedAsWarning;

    [Test]
    procedure ServerFault_IsLoggedAsError;

    [Test]
    procedure ServerFault_WithholdsTheExceptionMessage;

    [Test]
    procedure ServerFault_ExposesTheMessageWhenTheSettingAllowsIt;
  end;

  [TestFixture]
  TClientErrorTests = class
  public
    [Test]
    [TestCase('parse error', '-32700,True')]
    [TestCase('invalid request', '-32600,True')]
    [TestCase('method not found', '-32601,True')]
    [TestCase('invalid params', '-32602,True')]
    [TestCase('header mismatch', '-32020,True')]
    [TestCase('missing required client capability', '-32021,True')]
    [TestCase('unsupported protocol version', '-32022,True')]
    [TestCase('legacy resource not found', '-32002,True')]
    [TestCase('internal error', '-32603,False')]
    [TestCase('implementation-defined server error', '-32000,False')]
    [TestCase('application error', '1,False')]
    procedure IsClientError_PerCode_SaysWhetherTheRequestCausedIt(const Code: Integer; const Expected: Boolean);
  end;

  [TestFixture]
  TProcessorTests = class
  private
    FHarness: TMCPTestHarness;
    FSettings: TMCPSettings;
    FProcessor: TMCPJsonRpcProcessor;
    function Run(const RequestJson: string; const Hints: TMCPTransportHints): TMCPProcessResult;
    function Parse(const Body: string): TJSONObject;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Modern_UnknownMethod_Is404;

    [Test]
    procedure Legacy_UnknownMethod_Is200;

    [Test]
    procedure ParseError_ModernHeader_Is400_LegacyIs200;

    [Test]
    procedure Modern_MetaValidationError_Is400;

    [Test]
    procedure Modern_ApplicationInvalidParams_Is200;

    [Test]
    procedure Modern_ToolsList_HasEnvelopeAndCacheHints;

    [Test]
    procedure Modern_ToolsCall_HasResultTypeButNoCacheHints;

    [Test]
    procedure Modern_Discover_ListsModernVersionsAndCapabilities;

    [Test]
    procedure Modern_Discover_ListsLegacyVersions_WhenConfigured;

    [Test]
    procedure Modern_ServerInfo_UsesSettings;

    [Test]
    procedure Legacy_Initialize_NegotiatesAndDeclaresCapabilities;

    [Test]
    procedure Legacy_Result_IsUntouched;

    [Test]
    procedure Notification_Returns202WithoutBody;

    [Test]
    [TestCase('tools/list', 'tools/list')]
    [TestCase('tools/call', 'tools/call')]
    [TestCase('resources/list', 'resources/list')]
    [TestCase('resources/read', 'resources/read')]
    [TestCase('prompts/get', 'prompts/get')]
    [TestCase('initialize', 'initialize')]
    [TestCase('ping', 'ping')]
    [TestCase('server/discover', 'server/discover')]
    [TestCase('notification in the wrong case', 'Notifications/initialized')]
    procedure RequestMethodWithoutId_IsAcceptedButNotRun(const Method: string);

    [Test]
    procedure Notification_IsRun_AndItsResultObjectIsFreed;

    [Test]
    procedure ToolsListWithoutId_OnTheBuiltInManagers_Returns202WithoutBody;

    [Test]
    procedure ClientResponse_Legacy_IsIgnored_Modern_IsRejected;

    [Test]
    procedure ErrorData_IsEmitted;

    [Test]
    procedure Current_IsSetDuringDispatch_AndClearedAfter;

    [Test]
    procedure Concurrent_Initialize_AllSucceed;
  end;

implementation

uses
  System.SysUtils,
  System.Classes,
  System.Threading,
  MCPServer.ManagerRegistry,
  MCPServer.Errors,
  System.Generics.Collections;

const
  META = '"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}';
  FAILING_METHOD = 'probe/fail';
  FAILING_MESSAGE = 'the probe failed';
  FAILING_REQUEST = '{"jsonrpc":"2.0","id":1,"method":"%s"}';
  LOGGED_WITHHELD = 'Message withheld from the client: EInvalidOpException: ';
  LOGGED_ANY_REJECTION = '[WARN ] Request rejected';
  LOGGED_REJECTION = LOGGED_ANY_REJECTION + ' (%d): ';
  LOGGED_SERVER_FAULT = '[ERROR] Error processing request: ';
  CLASSIFIED_MESSAGE = 'classified error';

{ TProbeManager }

function TProbeManager.GetCapabilityName: string;
begin
  Result := 'probe';
end;

function TProbeManager.HandlesMethod(const Method: string): Boolean;
begin
  Result := Method = 'probe/run';
end;

function TProbeManager.ExecuteMethod(const Method: string; const Params: TJSONObject): TValue;
begin
  Result := ExecuteMethodWithContext(Method, Params, nil);
end;

function TProbeManager.ExecuteMethodWithContext(const Method: string; const Params: TJSONObject;
  const Context: IMCPRequestContext): TValue;
begin
  FSeenContext := Context;
  FSeenCurrent := TMCPRequestContext.Current;
  Result := TValue.From<TJSONObject>(TJSONObject.Create);
end;

{ TCountingManager }

function TCountingManager.GetCapabilityName: string;
begin
  Result := 'counting';
end;

function TCountingManager.HandlesMethod(const Method: string): Boolean;
begin
  Result := True;
end;

function TCountingManager.ExecuteMethod(const Method: string; const Params: TJSONObject): TValue;
begin
  Inc(FCalls);
  Result := TValue.From<TTrackedResult>(TTrackedResult.Create(Self));
end;

procedure TCountingManager.ResultReleased;
begin
  Inc(FReleasedResults);
end;

{ TTrackedResult }

constructor TTrackedResult.Create(const Owner: TCountingManager);
begin
  inherited Create;
  FOwner := Owner;
end;

destructor TTrackedResult.Destroy;
begin
  FOwner.ResultReleased;
  inherited;
end;

{ TFailingManager }

function TFailingManager.GetCapabilityName: string;
begin
  Result := 'failing';
end;

function TFailingManager.HandlesMethod(const Method: string): Boolean;
begin
  Result := (Method = FAILING_METHOD);
end;

function TFailingManager.ExecuteMethod(const Method: string; const Params: TJSONObject): TValue;
begin
  raise EInvalidOpException.Create(FAILING_MESSAGE);
end;

{ TProcessorLogLevelTests }

procedure TProcessorLogLevelTests.Setup;
begin
  const Failing: IMCPCapabilityManager = TFailingManager.Create;
  const Registry: IMCPManagerRegistry = TMCPManagerRegistry.Create;
  Registry.RegisterManager(Failing);
  FProcessor := TMCPJsonRpcProcessor.Create(Registry);
  FLog := TMCPTestLogWatch.Create;
end;

procedure TProcessorLogLevelTests.TearDown;
begin
  FLog.Free;
  FProcessor.Free;
end;

procedure TProcessorLogLevelTests.ClientError_IsLoggedAsWarning(const RequestJson: string; const ExpectedCode: Integer);
begin
  const Outcome = FProcessor.ProcessRequestEx(RequestJson, TMCPTransportHints.None);

  AssertErrorCode(Outcome.Body, ExpectedCode);
  AssertLoggedAsRejection(ExpectedCode);
end;

procedure TProcessorLogLevelTests.HeaderMismatch_IsLoggedAsWarning;
begin
  const Hints = TMCPTransportHints.ForHttp(True, MCP_LATEST_PROTOCOL_VERSION);
  const RequestJson = '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":' +
                      '{"io.modelcontextprotocol/protocolVersion":"2025-06-18","io.modelcontextprotocol/clientCapabilities":{}}}}';

  const Outcome = FProcessor.ProcessRequestEx(RequestJson, Hints);

  Assert.AreEqual(400, Outcome.HttpStatus);
  AssertErrorCode(Outcome.Body, MCP_ERROR_HEADER_MISMATCH);
  AssertLoggedAsRejection(MCP_ERROR_HEADER_MISMATCH);
end;

procedure TProcessorLogLevelTests.ServerFault_IsLoggedAsError;
begin
  const RequestJson = Format(FAILING_REQUEST, [FAILING_METHOD]);

  const Outcome = FProcessor.ProcessRequestEx(RequestJson, TMCPTransportHints.None);

  AssertErrorCode(Outcome.Body, JSONRPC_INTERNAL_ERROR);
  Assert.AreEqual(1, FLog.CountOf(LOGGED_SERVER_FAULT), 'a server fault is logged as an error');
  Assert.AreEqual(1, FLog.CountOf(LOGGED_WITHHELD + FAILING_MESSAGE), 'the log keeps the message the client does not get');
  Assert.AreEqual(0, FLog.CountOf(LOGGED_ANY_REJECTION), 'a server fault is not logged as a warning');
end;

procedure TProcessorLogLevelTests.ServerFault_WithholdsTheExceptionMessage;
begin
  const RequestJson = Format(FAILING_REQUEST, [FAILING_METHOD]);

  const Outcome = FProcessor.ProcessRequestEx(RequestJson, TMCPTransportHints.None);

  AssertErrorCode(Outcome.Body, JSONRPC_INTERNAL_ERROR);
  Assert.IsFalse(Outcome.Body.Contains(FAILING_MESSAGE), Outcome.Body);
end;

procedure TProcessorLogLevelTests.ServerFault_ExposesTheMessageWhenTheSettingAllowsIt;
begin
  const RequestJson = Format(FAILING_REQUEST, [FAILING_METHOD]);
  const Settings = TMCPSettings.Create('', False);
  try
    Settings.ExposeExceptionMessages := True;
    FProcessor.Settings := Settings;

    const Outcome = FProcessor.ProcessRequestEx(RequestJson, TMCPTransportHints.None);

    AssertErrorCode(Outcome.Body, JSONRPC_INTERNAL_ERROR);
    Assert.IsTrue(Outcome.Body.Contains(FAILING_MESSAGE), Outcome.Body);
  finally
    FProcessor.Settings := nil;
    Settings.Free;
  end;
end;

procedure TProcessorLogLevelTests.AssertErrorCode(const Body: string; const ExpectedCode: Integer);
begin
  const Response = TMCPTestJson.ParseObject(Body);
  try
    Assert.AreEqual(ExpectedCode, Response.GetValue<Integer>('error.code'), Body);
  finally
    Response.Free;
  end;
end;

procedure TProcessorLogLevelTests.AssertLoggedAsRejection(const Code: Integer);
begin
  const RejectionLine = Format(LOGGED_REJECTION, [Code]);
  Assert.AreEqual(1, FLog.CountOf(RejectionLine), 'a client error is logged once as a warning');
  Assert.AreEqual(0, FLog.CountOf(LOGGED_SERVER_FAULT), 'a client error is not logged as an error');
end;

{ TClientErrorTests }

procedure TClientErrorTests.IsClientError_PerCode_SaysWhetherTheRequestCausedIt(const Code: Integer;
  const Expected: Boolean);
begin
  const Error = EMCPError.Create(Code, CLASSIFIED_MESSAGE);
  try
    const Actual = Error.IsClientError;

    Assert.AreEqual(Expected, Actual);
  finally
    Error.Free;
  end;
end;

{ TProcessorTests }

procedure TProcessorTests.Setup;
begin
  FHarness := TMCPTestHarness.Create;
  FSettings := FHarness.Settings;
  FProcessor := TMCPJsonRpcProcessor.Create(FHarness.ManagerRegistry, FSettings);
end;

procedure TProcessorTests.TearDown;
begin
  FProcessor.Free;
  FHarness.Free;
end;

function TProcessorTests.Run(const RequestJson: string; const Hints: TMCPTransportHints): TMCPProcessResult;
begin
  Result := FProcessor.ProcessRequestEx(RequestJson, Hints);
end;

function TProcessorTests.Parse(const Body: string): TJSONObject;
begin
  Result := TJSONObject.ParseJSONValue(Body) as TJSONObject;
  Assert.IsNotNull(Result, 'response is not a JSON object: ' + Body);
end;

procedure TProcessorTests.Modern_UnknownMethod_Is404;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"totally/bogus/method","params":{' + META + '}}', TMCPTransportHints.None);
  Assert.AreEqual(404, Outcome.HttpStatus);
  Assert.AreEqual(TMCPProtocolEra.Modern, Outcome.Era);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual(JSONRPC_METHOD_NOT_FOUND, Response.GetValue<Integer>('error.code'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Legacy_UnknownMethod_Is200;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"totally/bogus/method"}', TMCPTransportHints.ForHttp(True, '2025-06-18'));
  Assert.AreEqual(200, Outcome.HttpStatus);
  Assert.AreEqual(TMCPProtocolEra.Legacy, Outcome.Era);
end;

procedure TProcessorTests.ParseError_ModernHeader_Is400_LegacyIs200;
begin
  Assert.AreEqual(400, Run('{not json', TMCPTransportHints.ForHttp(True, '2026-07-28')).HttpStatus);
  Assert.AreEqual(200, Run('{not json', TMCPTransportHints.ForHttp(True, '2025-06-18')).HttpStatus);
  Assert.AreEqual(200, Run('{not json', TMCPTransportHints.None).HttpStatus);
end;

procedure TProcessorTests.Modern_MetaValidationError_Is400;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}', TMCPTransportHints.None);
  Assert.AreEqual(400, Outcome.HttpStatus);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual(JSONRPC_INVALID_PARAMS, Response.GetValue<Integer>('error.code'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Modern_ApplicationInvalidParams_Is200;
begin
  var Probe := TProbeManager.Create;
  var Registry: IMCPManagerRegistry := TMCPManagerRegistry.Create;
  Registry.RegisterManager(Probe);
  var Processor := TMCPJsonRpcProcessor.Create(Registry, FSettings);
  try
    Probe.SeenContext := nil;
    var Outcome := Processor.ProcessRequestEx('{"jsonrpc":"2.0","id":1,"method":"probe/run","params":{' + META + '}}', TMCPTransportHints.None);
    Assert.AreEqual(200, Outcome.HttpStatus);
  finally
    Processor.Free;
  end;
end;

procedure TProcessorTests.Modern_ToolsList_HasEnvelopeAndCacheHints;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{' + META + '}}', TMCPTransportHints.None);
  Assert.AreEqual(200, Outcome.HttpStatus);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual('complete', Response.GetValue<string>('result.resultType'));
    Assert.AreEqual('delphi-mcp-server', Response.GetValue<string>('result._meta["io.modelcontextprotocol/serverInfo"].name'));
    Assert.AreEqual(0, Response.GetValue<Integer>('result.ttlMs'));
    Assert.AreEqual('private', Response.GetValue<string>('result.cacheScope'));
    Assert.IsNotNull(Response.FindValue('result.tools'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Modern_ToolsCall_HasResultTypeButNoCacheHints;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"message":"hi"},' + META + '}}', TMCPTransportHints.None);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual('complete', Response.GetValue<string>('result.resultType'));
    Assert.IsNull(Response.FindValue('result.ttlMs'));
    Assert.IsNull(Response.FindValue('result.cacheScope'));
    Assert.AreEqual('Echo: hi', Response.GetValue<string>('result.content[0].text'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Modern_Discover_ListsModernVersionsAndCapabilities;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":"d","method":"server/discover","params":{' + META + '}}', TMCPTransportHints.None);
  Assert.AreEqual(200, Outcome.HttpStatus);
  var Response := Parse(Outcome.Body);
  try
    var Versions := Response.FindValue('result.supportedVersions') as TJSONArray;
    Assert.AreEqual(1, Versions.Count);
    Assert.AreEqual('2026-07-28', Versions.Items[0].Value);
    Assert.IsTrue(Response.GetValue<Boolean>('result.capabilities.tools.listChanged'));
    Assert.IsTrue(Response.GetValue<Boolean>('result.capabilities.resources.subscribe'));
    Assert.IsNull(Response.FindValue('result.capabilities.logging'));
    Assert.AreEqual('public', Response.GetValue<string>('result.cacheScope'));
    Assert.AreEqual(0, Response.GetValue<Integer>('result.ttlMs'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Modern_Discover_ListsLegacyVersions_WhenConfigured;
begin
  FSettings.DiscoverListsLegacyVersions := True;
  var Outcome := Run('{"jsonrpc":"2.0","id":"d","method":"server/discover","params":{' + META + '}}', TMCPTransportHints.None);
  var Response := Parse(Outcome.Body);
  try
    var Versions := Response.FindValue('result.supportedVersions') as TJSONArray;
    Assert.AreEqual(3, Versions.Count);
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Modern_ServerInfo_UsesSettings;
begin
  FSettings.ServerTitle := 'Test Server';
  FSettings.ServerWebsiteUrl := 'https://example.com';
  FSettings.Instructions := 'Use the echo tool.';
  var Outcome := Run('{"jsonrpc":"2.0","id":"d","method":"server/discover","params":{' + META + '}}', TMCPTransportHints.None);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual('Test Server', Response.GetValue<string>('result._meta["io.modelcontextprotocol/serverInfo"].title'));
    Assert.AreEqual('https://example.com', Response.GetValue<string>('result._meta["io.modelcontextprotocol/serverInfo"].websiteUrl'));
    Assert.AreEqual('Use the echo tool.', Response.GetValue<string>('result.instructions'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Legacy_Initialize_NegotiatesAndDeclaresCapabilities;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{"roots":{}},"clientInfo":{"name":"c","version":"1"}}}', TMCPTransportHints.None);
  Assert.AreEqual(200, Outcome.HttpStatus);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual('2025-11-25', Response.GetValue<string>('result.protocolVersion'));
    Assert.IsFalse(Response.GetValue<Boolean>('result.capabilities.tools.listChanged'));
    Assert.IsNull(Response.FindValue('result.sessionId'));
    Assert.IsNull(Response.FindValue('result.capabilities.tools.supportsProgress'));
    Assert.IsNull(Response.FindValue('result.resultType'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Legacy_Result_IsUntouched;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":1,"method":"tools/list"}', TMCPTransportHints.None);
  var Response := Parse(Outcome.Body);
  try
    Assert.IsNull(Response.FindValue('result.resultType'));
    Assert.IsNull(Response.FindValue('result._meta'));
    Assert.IsNull(Response.FindValue('result.ttlMs'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Notification_Returns202WithoutBody;
begin
  var Outcome := Run('{"jsonrpc":"2.0","method":"notifications/initialized"}', TMCPTransportHints.None);
  Assert.AreEqual('', Outcome.Body);
  Assert.AreEqual(202, Outcome.HttpStatus);
  Assert.IsTrue(Outcome.IsNotification);
end;

procedure TProcessorTests.RequestMethodWithoutId_IsAcceptedButNotRun(const Method: string);
begin
  const Counting = TCountingManager.Create;
  const Registry: IMCPManagerRegistry = TMCPManagerRegistry.Create;
  Registry.RegisterManager(Counting);
  const Processor = TMCPJsonRpcProcessor.Create(Registry, FSettings);
  try
    const Message = Format('{"jsonrpc":"2.0","method":"%s","params":{}}', [Method]);

    const Outcome = Processor.ProcessRequestEx(Message, TMCPTransportHints.None);

    Assert.AreEqual(0, Counting.Calls);
    Assert.AreEqual('', Outcome.Body);
    Assert.AreEqual(202, Outcome.HttpStatus);
    Assert.IsTrue(Outcome.IsNotification);
  finally
    Processor.Free;
  end;
end;

procedure TProcessorTests.Notification_IsRun_AndItsResultObjectIsFreed;
begin
  const Counting = TCountingManager.Create;
  const Registry: IMCPManagerRegistry = TMCPManagerRegistry.Create;
  Registry.RegisterManager(Counting);
  const Processor = TMCPJsonRpcProcessor.Create(Registry, FSettings);
  try
    const Outcome = Processor.ProcessRequestEx('{"jsonrpc":"2.0","method":"notifications/probe"}', TMCPTransportHints.None);

    Assert.AreEqual(1, Counting.Calls);
    Assert.AreEqual(1, Counting.ReleasedResults);
    Assert.AreEqual('', Outcome.Body);
    Assert.AreEqual(202, Outcome.HttpStatus);
  finally
    Processor.Free;
  end;
end;

procedure TProcessorTests.ToolsListWithoutId_OnTheBuiltInManagers_Returns202WithoutBody;
begin
  const Outcome = Run('{"jsonrpc":"2.0","method":"tools/list"}', TMCPTransportHints.None);

  Assert.AreEqual('', Outcome.Body);
  Assert.AreEqual(202, Outcome.HttpStatus);
  Assert.IsTrue(Outcome.IsNotification);
end;

procedure TProcessorTests.ClientResponse_Legacy_IsIgnored_Modern_IsRejected;
begin
  var Legacy := Run('{"jsonrpc":"2.0","id":1,"result":{}}', TMCPTransportHints.None);
  Assert.AreEqual('', Legacy.Body);
  Assert.AreEqual(202, Legacy.HttpStatus);

  var Modern := Run('{"jsonrpc":"2.0","id":1,"result":{}}', TMCPTransportHints.ForHttp(True, '2026-07-28'));
  Assert.AreEqual(400, Modern.HttpStatus);
  Assert.IsTrue(Modern.Body.Contains('-32600'));
end;

procedure TProcessorTests.ErrorData_IsEmitted;
begin
  var Outcome := Run('{"jsonrpc":"2.0","id":7,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2030-01-01","io.modelcontextprotocol/clientCapabilities":{}}}}', TMCPTransportHints.None);
  Assert.AreEqual(400, Outcome.HttpStatus);
  var Response := Parse(Outcome.Body);
  try
    Assert.AreEqual(7, Response.GetValue<Integer>('id'));
    Assert.AreEqual(MCP_ERROR_UNSUPPORTED_PROTOCOL_VERSION, Response.GetValue<Integer>('error.code'));
    Assert.AreEqual('2030-01-01', Response.GetValue<string>('error.data.requested'));
    Assert.AreEqual('2026-07-28', Response.GetValue<string>('error.data.supported[0]'));
  finally
    Response.Free;
  end;
end;

procedure TProcessorTests.Current_IsSetDuringDispatch_AndClearedAfter;
begin
  var Probe := TProbeManager.Create;
  var Registry: IMCPManagerRegistry := TMCPManagerRegistry.Create;
  Registry.RegisterManager(Probe);
  var Processor := TMCPJsonRpcProcessor.Create(Registry, FSettings);
  try
    Processor.ProcessRequestEx('{"jsonrpc":"2.0","id":"x","method":"probe/run","params":{' + META + '}}', TMCPTransportHints.None);

    Assert.IsNotNull(Probe.SeenContext);
    Assert.AreSame(Probe.SeenContext, Probe.SeenCurrent);
    Assert.AreEqual('x', Probe.SeenContext.RequestId.AsText);
    Assert.AreEqual(TMCPProtocolEra.Modern, Probe.SeenContext.Era);
    Assert.IsNull(TMCPRequestContext.Current);
  finally
    Probe.SeenContext := nil;
    Probe.SeenCurrent := nil;
    Processor.Free;
  end;
end;

procedure TProcessorTests.Concurrent_Initialize_AllSucceed;
const
  REQUESTS = 50;
begin
  var Failures := 0;
  var Tasks: TArray<ITask>;
  SetLength(Tasks, REQUESTS);
  for var I := 0 to High(Tasks) do
    Tasks[I] := TTask.Run(
      procedure
      begin
        var Outcome := FProcessor.ProcessRequestEx(
          '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"c","version":"1"}}}',
          TMCPTransportHints.None);
        if not Outcome.Body.Contains('"protocolVersion":"2025-06-18"') or Outcome.Body.Contains('"error"') then
          AtomicIncrement(Failures);
      end);
  TTask.WaitForAll(Tasks);

  Assert.AreEqual(0, Failures);
end;

end.
