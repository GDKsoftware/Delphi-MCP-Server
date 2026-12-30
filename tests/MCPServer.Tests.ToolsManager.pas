unit MCPServer.Tests.ToolsManager;

interface

uses
  DUnitX.TestFramework,
  System.Rtti,
  System.JSON,
  MCPServer.Types,
  MCPServer.Tool.Base,
  MCPServer.ToolsManager;

type
  TStructuredParams = class
  private
    FValue: Integer;
  public
    property Value: Integer read FValue write FValue;
  end;

  TStructuredOutput = class
  private
    FDoubled: Integer;
  public
    property Doubled: Integer read FDoubled write FDoubled;
  end;

  TDoublingTool = class(TMCPToolBase<TStructuredParams, TStructuredOutput>)
  protected
    function ExecuteWithParams(const Params: TStructuredParams): TStructuredOutput; override;
  public
    constructor Create; override;
  end;

  THandWrittenTool = class(TMCPToolBase)
  protected
    function BuildSchema: TJSONObject; override;
    function DoExecute(const Arguments: TJSONObject): TValue; override;
  public
    constructor Create; override;
  end;

  TReadOnlyTool = class(THandWrittenTool)
  public
    constructor Create; override;
  end;

  TProbeTool = class(TMCPToolBase)
  protected
    function BuildSchema: TJSONObject; override;
    function DoExecute(const Arguments: TJSONObject): TValue; override;
  public
    constructor CreateNamed(const AName: string);
  end;

  TLegacyDoneEvent = procedure of object;

  TLegacyParams = class
  private
    FAnything: Variant;
    FThing: IInterface;
    FOnDone: TLegacyDoneEvent;
    FKind: TClass;
    FCount: Integer;
  public
    property Anything: Variant read FAnything write FAnything;
    property Thing: IInterface read FThing write FThing;
    property OnDone: TLegacyDoneEvent read FOnDone write FOnDone;
    property Kind: TClass read FKind write FKind;
    property Count: Integer read FCount write FCount;
  end;

  TLegacyTool = class(TMCPToolBase<TLegacyParams>)
  protected
    function ExecuteWithParams(const Params: TLegacyParams): string; override;
  public
    constructor Create; override;
  end;

  TConstrainedParams = class
  private
    FTag: string;
    FCount: Integer;
    FColour: string;
  public
    [SchemaPattern('^[a-z]+$')]
    property Tag: string read FTag write FTag;
    [SchemaMinimum(1)]
    [SchemaMaximum(10)]
    property Count: Integer read FCount write FCount;
    [SchemaEnum('red', 'green')]
    property Colour: string read FColour write FColour;
  end;

  TConstrainedTextTool = class(TMCPToolBase<TConstrainedParams>)
  protected
    function ExecuteWithParams(const Params: TConstrainedParams): string; override;
  public
    constructor Create; override;
  end;

  TConstrainedStructuredTool = class(TMCPToolBase<TConstrainedParams, TStructuredOutput>)
  protected
    function ExecuteWithParams(const Params: TConstrainedParams): TStructuredOutput; override;
  public
    constructor Create; override;
  end;

  TCrashingTool = class(TMCPToolBase<TStructuredParams>)
  protected
    function ExecuteWithParams(const Params: TStructuredParams): string; override;
  public
    constructor Create; override;
  end;

  [TestFixture]
  TToolsManagerTests = class
  private
    FManager: TMCPToolsManager;
    function Call(const ParamsJson: string; Era: TMCPProtocolEra): TJSONObject;
    procedure ExpectError(const ParamsJson: string; Era: TMCPProtocolEra; ExpectedCode: Integer);
    procedure AddConstrainedTools;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure UnknownTool_IsInvalidParams_WithName;

    [Test]
    procedure MissingName_IsInvalidParams;

    [Test]
    procedure ArgumentsNotObject_IsInvalidParams;

    [Test]
    procedure MissingRequiredArgument_IsErrorResult;

    [Test]
    procedure WrongArgumentType_IsErrorResult;

    [Test]
    procedure Calculate_DecimalCommaLocale_WritesDecimalPoint;

    [Test]
    procedure UnknownArgument_IsErrorResult;

    [Test]
    procedure ToolError_IsErrorResult;

    [Test]
    procedure ContentBlocks_FromToolResult;

    [Test]
    procedure StructuredResult_HasTextFallback;

    [Test]
    procedure List_IsInRegistrationOrder_WithAnnotations;

    [Test]
    procedure UndescribableProperties_AreStringsAndHideNoOtherTool;

    [Test]
    procedure MarkReadOnly_SetsBothHints_Once;

    [Test]
    procedure List_CacheHints_ModernOnly;

    [Test]
    procedure List_Cursor_IsInvalidParams;

    [Test]
    procedure HandWrittenTool_ValidArguments_Runs;

    [Test]
    procedure HandWrittenTool_MissingRequired_IsErrorResult;

    [Test]
    procedure HandWrittenTool_WrongType_IsErrorResult;

    [Test]
    [TestCase('text tool', 'constrained_text')]
    [TestCase('structured tool', 'constrained_structured')]
    procedure RecordTool_ArgumentsOnTheSchemaBounds_Run(const ToolName: string);

    [Test]
    [TestCase('text tool, pattern', 'constrained_text|{"tag":"ABC","count":5,"colour":"red"}', '|')]
    [TestCase('text tool, above the maximum', 'constrained_text|{"tag":"abc","count":11,"colour":"red"}', '|')]
    [TestCase('text tool, below the minimum', 'constrained_text|{"tag":"abc","count":0,"colour":"red"}', '|')]
    [TestCase('text tool, outside the enum', 'constrained_text|{"tag":"abc","count":5,"colour":"blue"}', '|')]
    [TestCase('structured tool, pattern', 'constrained_structured|{"tag":"ABC","count":5,"colour":"red"}', '|')]
    [TestCase('structured tool, above the maximum', 'constrained_structured|{"tag":"abc","count":11,"colour":"red"}', '|')]
    [TestCase('structured tool, outside the enum', 'constrained_structured|{"tag":"abc","count":5,"colour":"blue"}', '|')]
    procedure RecordTool_ArgumentOutsideTheSchema_IsErrorResultAndDoesNotRun(const ToolName, Arguments: string);

    [Test]
    procedure UnexpectedException_WithholdsItsMessage;

    [Test]
    procedure UnexpectedException_ExposesItsMessageWhenTheSettingAllowsIt;
  end;

  [TestFixture]
  TToolsManagerIsolationTests = class
  private
    function ToolNames(const Manager: TMCPToolsManager): TArray<string>;
    function NewManagerWith(const SeedFromRegistry: Boolean; const ToolName: string): TMCPToolsManager;
    function FirstRegisteredToolName: string;
  public
    [Test]
    procedure Registry_HasAtLeastOneTool;

    [Test]
    procedure NoSeed_PublishesNoRegistryTool;

    [Test]
    procedure NoSeed_ListsOnlyItsOwnTool;

    [Test]
    procedure NoSeed_TwoManagersDoNotShareTools;

    [Test]
    procedure NoSeed_CallingARegistryTool_IsInvalidParams;

    [Test]
    procedure NoSeed_RunsItsOwnTool;

    [Test]
    procedure Parameterless_SeedsFromRegistry;

    [Test]
    procedure SeedTrue_MatchesTheParameterlessConstructor;
  end;

implementation

uses
  System.SysUtils,
  MCPServer.Errors,
  MCPServer.Registration,
  System.Generics.Collections;

const
  PROBE_FIRST = 'probe_first';
  PROBE_SECOND = 'probe_second';
  CONSTRAINED_TEXT = 'constrained_text';
  CONSTRAINED_STRUCTURED = 'constrained_structured';
  CONSTRAINED_CALL = '{"name":"%s","arguments":%s}';
  CONSTRAINED_RAN = 'the constrained tool ran';
  CRASHING_TOOL = 'crashing';
  CRASH_MESSAGE = 'connection string of the crashed tool';
  CRASHING_CALL = '{"name":"crashing","arguments":{"value":1}}';
  FIRST_TEXT = 'content[0].text';
  IS_ERROR = 'isError';

{ TConstrainedTextTool }

constructor TConstrainedTextTool.Create;
begin
  inherited;
  FName := CONSTRAINED_TEXT;
  FDescription := 'A tool whose parameters carry schema constraints';
end;

function TConstrainedTextTool.ExecuteWithParams(const Params: TConstrainedParams): string;
begin
  Result := CONSTRAINED_RAN;
end;

{ TConstrainedStructuredTool }

constructor TConstrainedStructuredTool.Create;
begin
  inherited;
  FName := CONSTRAINED_STRUCTURED;
  FDescription := 'A structured tool whose parameters carry schema constraints';
end;

function TConstrainedStructuredTool.ExecuteWithParams(const Params: TConstrainedParams): TStructuredOutput;
begin
  Result := TStructuredOutput.Create;
  Result.Doubled := Params.Count * 2;
end;

{ TCrashingTool }

constructor TCrashingTool.Create;
begin
  inherited;
  FName := CRASHING_TOOL;
  FDescription := 'A tool that raises an exception it did not plan for';
end;

function TCrashingTool.ExecuteWithParams(const Params: TStructuredParams): string;
begin
  raise EInvalidOpException.Create(CRASH_MESSAGE);
end;

{ TDoublingTool }

constructor TDoublingTool.Create;
begin
  inherited;
  FName := 'doubling';
  FDescription := 'Doubles a number';
end;

function TDoublingTool.ExecuteWithParams(const Params: TStructuredParams): TStructuredOutput;
begin
  Result := TStructuredOutput.Create;
  Result.Doubled := Params.Value * 2;
end;

{ THandWrittenTool }

constructor THandWrittenTool.Create;
begin
  inherited;
  FName := 'hand_written';
  FDescription := 'A tool with a hand-written schema';
end;

{ TReadOnlyTool }

constructor TReadOnlyTool.Create;
begin
  inherited;
  FName := 'read_only';
  MarkReadOnly(True);
  MarkReadOnly(True);
end;

{ TLegacyTool }

constructor TLegacyTool.Create;
begin
  inherited;
  FName := 'legacy_variant';
  FDescription := 'A tool whose parameter class predates the schema rules';
end;

function TLegacyTool.ExecuteWithParams(const Params: TLegacyParams): string;
begin
  Result := Params.Count.ToString;
end;

function THandWrittenTool.BuildSchema: TJSONObject;
begin
  Result := TJSONObject.ParseJSONValue(
    '{"type":"object","required":["count"],"properties":{"count":{"type":"integer"}}}') as TJSONObject;
end;

function THandWrittenTool.DoExecute(const Arguments: TJSONObject): TValue;
begin
  Result := TValue.From<string>('count was ' + Arguments.GetValue<Integer>('count').ToString);
end;

{ TToolsManagerTests }

procedure TToolsManagerTests.Setup;
begin
  FManager := TMCPToolsManager.Create;
  FManager.AddTool(TDoublingTool.Create);
  FManager.AddTool(THandWrittenTool.Create);
end;

procedure TToolsManagerTests.TearDown;
begin
  FManager.Free;
end;

function TToolsManagerTests.Call(const ParamsJson: string; Era: TMCPProtocolEra): TJSONObject;
begin
  var Params := TJSONObject.ParseJSONValue(ParamsJson) as TJSONObject;
  try
    Result := FManager.CallTool(Params, Era).AsType<TJSONObject>;
  finally
    Params.Free;
  end;
end;

procedure TToolsManagerTests.ExpectError(const ParamsJson: string; Era: TMCPProtocolEra; ExpectedCode: Integer);
begin
  try
    Call(ParamsJson, Era).Free;
    Assert.Fail('expected EMCPError ' + ExpectedCode.ToString + ' for ' + ParamsJson);
  except
    on E: EMCPError do
      Assert.AreEqual(ExpectedCode, E.Code, E.Message);
  end;
end;

procedure TToolsManagerTests.AddConstrainedTools;
begin
  FManager.AddTool(TConstrainedTextTool.Create);
  FManager.AddTool(TConstrainedStructuredTool.Create);
end;

procedure TToolsManagerTests.RecordTool_ArgumentsOnTheSchemaBounds_Run(const ToolName: string);
begin
  AddConstrainedTools;
  const LowestCount = Format(CONSTRAINED_CALL, [ToolName, '{"tag":"abc","count":1,"colour":"red"}']);
  const HighestCount = Format(CONSTRAINED_CALL, [ToolName, '{"tag":"abc","count":10,"colour":"green"}']);

  for var Request in [LowestCount, HighestCount] do
  begin
    const Json = Call(Request, TMCPProtocolEra.Modern);
    try
      Assert.IsNull(Json.FindValue(IS_ERROR), Json.ToJSON);
    finally
      Json.Free;
    end;
  end;
end;

procedure TToolsManagerTests.RecordTool_ArgumentOutsideTheSchema_IsErrorResultAndDoesNotRun(const ToolName, Arguments: string);
begin
  AddConstrainedTools;

  const Json = Call(Format(CONSTRAINED_CALL, [ToolName, Arguments]), TMCPProtocolEra.Modern);
  try
    Assert.IsTrue(Json.GetValue<Boolean>(IS_ERROR), Json.ToJSON);
    Assert.StartsWith('Invalid arguments: ', Json.GetValue<string>(FIRST_TEXT));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.UnexpectedException_WithholdsItsMessage;
begin
  FManager.AddTool(TCrashingTool.Create);

  const Json = Call(CRASHING_CALL, TMCPProtocolEra.Modern);
  try
    const Text = Json.GetValue<string>(FIRST_TEXT);

    Assert.IsTrue(Json.GetValue<Boolean>(IS_ERROR));
    Assert.IsFalse(Text.Contains(CRASH_MESSAGE), Text);
    Assert.IsTrue(Text.Contains(TMCPUnexpectedFailure.WITHHELD_TEXT), Text);
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.UnexpectedException_ExposesItsMessageWhenTheSettingAllowsIt;
begin
  FManager.AddTool(TCrashingTool.Create);
  FManager.ExposeExceptionMessages := True;

  const Json = Call(CRASHING_CALL, TMCPProtocolEra.Modern);
  try
    const Text = Json.GetValue<string>(FIRST_TEXT);

    Assert.IsTrue(Json.GetValue<Boolean>(IS_ERROR));
    Assert.IsTrue(Text.Contains(CRASH_MESSAGE), Text);
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.UnknownTool_IsInvalidParams_WithName;
begin
  for var Era in [TMCPProtocolEra.Legacy, TMCPProtocolEra.Modern] do
    try
      Call('{"name":"nope","arguments":{}}', Era).Free;
      Assert.Fail('expected -32602');
    except
      on E: EMCPError do
      begin
        Assert.AreEqual(JSONRPC_INVALID_PARAMS, E.Code);
        Assert.AreEqual('nope', (E.Data as TJSONObject).GetValue<string>('name'));
      end;
    end;
end;

procedure TToolsManagerTests.MissingName_IsInvalidParams;
begin
  ExpectError('{}', TMCPProtocolEra.Legacy, JSONRPC_INVALID_PARAMS);
  ExpectError('{"name":""}', TMCPProtocolEra.Modern, JSONRPC_INVALID_PARAMS);
  ExpectError('{"name":5}', TMCPProtocolEra.Modern, JSONRPC_INVALID_PARAMS);
end;

procedure TToolsManagerTests.ArgumentsNotObject_IsInvalidParams;
begin
  ExpectError('{"name":"echo","arguments":[1]}', TMCPProtocolEra.Modern, JSONRPC_INVALID_PARAMS);
end;

procedure TToolsManagerTests.MissingRequiredArgument_IsErrorResult;
begin
  var Json := Call('{"name":"echo"}', TMCPProtocolEra.Modern);
  try
    Assert.IsTrue(Json.GetValue<Boolean>('isError'));
    Assert.IsTrue(Json.GetValue<string>('content[0].text').Contains('Missing required parameter "message"'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.WrongArgumentType_IsErrorResult;
begin
  var Json := Call('{"name":"calculate","arguments":{"operation":"add","a":"two","b":3}}', TMCPProtocolEra.Legacy);
  try
    Assert.IsTrue(Json.GetValue<Boolean>('isError'));
    Assert.IsTrue(Json.GetValue<string>('content[0].text').Contains('Parameter "a": expected a number'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.Calculate_DecimalCommaLocale_WritesDecimalPoint;
begin
  const SavedDecimalSeparator = FormatSettings.DecimalSeparator;
  FormatSettings.DecimalSeparator := ',';
  try
    const Json = Call('{"name":"calculate","arguments":{"operation":"add","a":2,"b":3.5}}', TMCPProtocolEra.Legacy);
    try
      Assert.AreEqual('2 add 3.5 = 5.5', Json.GetValue<string>('content[0].text'));
    finally
      Json.Free;
    end;
  finally
    FormatSettings.DecimalSeparator := SavedDecimalSeparator;
  end;
end;

procedure TToolsManagerTests.UnknownArgument_IsErrorResult;
begin
  var Json := Call('{"name":"echo","arguments":{"message":"hi","extra":1}}', TMCPProtocolEra.Legacy);
  try
    Assert.IsTrue(Json.GetValue<Boolean>('isError'));
    Assert.IsTrue(Json.GetValue<string>('content[0].text').Contains('Unknown parameter "extra"'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.ToolError_IsErrorResult;
begin
  var Json := Call('{"name":"test_error_handling","arguments":{}}', TMCPProtocolEra.Modern);
  try
    Assert.IsTrue(Json.GetValue<Boolean>('isError'));
    Assert.IsTrue(Json.GetValue<string>('content[0].text').Contains('always fails'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.ContentBlocks_FromToolResult;
begin
  var Json := Call('{"name":"test_multiple_content_types","arguments":{}}', TMCPProtocolEra.Modern);
  try
    Assert.AreEqual(3, (Json.GetValue('content') as TJSONArray).Count);
    Assert.AreEqual('text', Json.GetValue<string>('content[0].type'));
    Assert.AreEqual('image', Json.GetValue<string>('content[1].type'));
    Assert.AreEqual('resource', Json.GetValue<string>('content[2].type'));
    Assert.IsNull(Json.GetValue('isError'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.StructuredResult_HasTextFallback;
begin
  var Json := Call('{"name":"doubling","arguments":{"value":21}}', TMCPProtocolEra.Legacy);
  try
    Assert.AreEqual(42, Json.GetValue<Integer>('structuredContent.doubled'));
    Assert.AreEqual('{"doubled":42}', Json.GetValue<string>('content[0].text'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.List_IsInRegistrationOrder_WithAnnotations;
begin
  var Json := FManager.ListTools(nil, TMCPProtocolEra.Legacy).AsType<TJSONObject>;
  try
    var Tools := Json.GetValue('tools') as TJSONArray;
    Assert.AreEqual('echo', Json.GetValue<string>('tools[0].name'), 'registration order starts with echo');
    Assert.AreEqual('hand_written', Tools.Items[Tools.Count - 1].GetValue<string>('name'),
      'the last-added tool comes last');
    Assert.AreEqual('doubling', Tools.Items[Tools.Count - 2].GetValue<string>('name'));
    var ReadOnly := False;
    for var Tool in Tools do
      if Tool.GetValue<string>('name') = 'test_simple_text' then
        ReadOnly := Tool.GetValue<Boolean>('annotations.readOnlyHint');
    Assert.IsTrue(ReadOnly);
    Assert.AreEqual('integer',
      Json.GetValue<string>('tools[' + (Tools.Count - 2).ToString + '].inputSchema.properties.value.type'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.UndescribableProperties_AreStringsAndHideNoOtherTool;
begin
  FManager.AddTool(TLegacyTool.Create);

  const Json = FManager.ListTools(nil, TMCPProtocolEra.Legacy).AsType<TJSONObject>;
  try
    const Tools = Json.GetValue('tools') as TJSONArray;
    const Last = Tools.Count - 1;
    Assert.AreEqual('legacy_variant', Tools.Items[Last].GetValue<string>('name'));
    Assert.AreEqual('hand_written', Tools.Items[Last - 1].GetValue<string>('name'),
      'a property the generator cannot describe hides no tool that was listed before it');
    Assert.AreEqual('doubling', Tools.Items[Last - 2].GetValue<string>('name'));
    Assert.AreEqual('echo', Json.GetValue<string>('tools[0].name'));

    const Prefix = Format('tools[%d].inputSchema.properties.', [Last]);
    Assert.AreEqual('string', Json.GetValue<string>(Prefix + 'anything.type'));
    Assert.AreEqual('string', Json.GetValue<string>(Prefix + 'thing.type'));
    Assert.AreEqual('string', Json.GetValue<string>(Prefix + 'ondone.type'));
    Assert.AreEqual('string', Json.GetValue<string>(Prefix + 'kind.type'));
    Assert.AreEqual('integer', Json.GetValue<string>(Prefix + 'count.type'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.MarkReadOnly_SetsBothHints_Once;
begin
  FManager.AddTool(TReadOnlyTool.Create);
  var Json := FManager.ListTools(nil, TMCPProtocolEra.Legacy).AsType<TJSONObject>;
  try
    const Tools = Json.GetValue('tools') as TJSONArray;
    var Annotations: TJSONObject := nil;
    for var Tool in Tools do
    begin
      const IsReadOnlyTool = (Tool.GetValue<string>('name') = 'read_only');
      if IsReadOnlyTool then
        Annotations := (Tool as TJSONObject).GetValue('annotations') as TJSONObject;
    end;

    Assert.IsNotNull(Annotations, 'the tool is listed with its annotations');
    Assert.IsTrue(Annotations.GetValue<Boolean>('readOnlyHint'), 'the tool reads only');
    Assert.IsTrue(Annotations.GetValue<Boolean>('openWorldHint'), 'the tool reaches outside the server');
    Assert.AreEqual(2, Annotations.Count, 'marking twice leaves one pair per hint');
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.List_CacheHints_ModernOnly;
begin
  FManager.ListTtlMs := 300000;
  FManager.ListCacheScope := MCP_CACHE_SCOPE_PUBLIC;

  var Legacy := FManager.ListTools(nil, TMCPProtocolEra.Legacy).AsType<TJSONObject>;
  var Modern := FManager.ListTools(nil, TMCPProtocolEra.Modern).AsType<TJSONObject>;
  try
    Assert.IsNull(Legacy.GetValue('ttlMs'));
    Assert.AreEqual(300000, Modern.GetValue<Integer>('ttlMs'));
    Assert.AreEqual('public', Modern.GetValue<string>('cacheScope'));
  finally
    Legacy.Free;
    Modern.Free;
  end;
end;

procedure TToolsManagerTests.List_Cursor_IsInvalidParams;
begin
  var Params := TJSONObject.ParseJSONValue('{"cursor":"abc"}') as TJSONObject;
  try
    try
      FManager.ListTools(Params, TMCPProtocolEra.Modern).AsType<TJSONObject>.Free;
      Assert.Fail('expected -32602');
    except
      on E: EMCPError do
        Assert.AreEqual(JSONRPC_INVALID_PARAMS, E.Code);
    end;
  finally
    Params.Free;
  end;
end;

procedure TToolsManagerTests.HandWrittenTool_ValidArguments_Runs;
begin
  var Json := Call('{"name":"hand_written","arguments":{"count":3}}', TMCPProtocolEra.Modern);
  try
    Assert.IsNull(Json.GetValue('isError'));
    Assert.AreEqual('count was 3', Json.GetValue<string>('content[0].text'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.HandWrittenTool_MissingRequired_IsErrorResult;
begin
  var Json := Call('{"name":"hand_written","arguments":{}}', TMCPProtocolEra.Modern);
  try
    Assert.IsTrue(Json.GetValue<Boolean>('isError'));
    Assert.IsTrue(Json.GetValue<string>('content[0].text').Contains('missing required property "count"'));
  finally
    Json.Free;
  end;
end;

procedure TToolsManagerTests.HandWrittenTool_WrongType_IsErrorResult;
begin
  var Json := Call('{"name":"hand_written","arguments":{"count":"three"}}', TMCPProtocolEra.Modern);
  try
    Assert.IsTrue(Json.GetValue<Boolean>('isError'));
    Assert.IsTrue(Json.GetValue<string>('content[0].text').Contains('expected integer'));
  finally
    Json.Free;
  end;
end;

{ TProbeTool }

constructor TProbeTool.CreateNamed(const AName: string);
begin
  inherited Create;
  FName := AName;
  FDescription := 'A probe tool handed to a single manager';
end;

function TProbeTool.BuildSchema: TJSONObject;
begin
  Result := TJSONObject.ParseJSONValue(
    '{"type":"object","properties":{},"additionalProperties":false}') as TJSONObject;
end;

function TProbeTool.DoExecute(const Arguments: TJSONObject): TValue;
begin
  Result := TValue.From<string>(FName + ' ran');
end;

{ TToolsManagerIsolationTests }

function TToolsManagerIsolationTests.ToolNames(const Manager: TMCPToolsManager): TArray<string>;
begin
  Result := nil;
  var Json := Manager.ListTools(nil, TMCPProtocolEra.Modern).AsType<TJSONObject>;
  try
    for var Tool in Json.GetValue('tools') as TJSONArray do
      Result := Result + [Tool.GetValue<string>('name')];
  finally
    Json.Free;
  end;
end;

function TToolsManagerIsolationTests.NewManagerWith(const SeedFromRegistry: Boolean;
  const ToolName: string): TMCPToolsManager;
begin
  Result := TMCPToolsManager.Create(SeedFromRegistry);
  Result.AddTool(TProbeTool.CreateNamed(ToolName));
end;

function TToolsManagerIsolationTests.FirstRegisteredToolName: string;
begin
  var Names := TMCPRegistry.GetToolNames;
  Assert.IsTrue(Length(Names) > 0, 'no tool is registered globally');
  Result := Names[0];
end;

procedure TToolsManagerIsolationTests.Registry_HasAtLeastOneTool;
begin
  Assert.IsTrue(Length(TMCPRegistry.GetToolNames) > 0,
    'the seeding tests only mean something while the registry holds a tool');
end;

procedure TToolsManagerIsolationTests.NoSeed_PublishesNoRegistryTool;
begin
  var Manager := TMCPToolsManager.Create(False);
  try
    for var ToolName in TMCPRegistry.GetToolNames do
      Assert.IsFalse(Manager.HasTool(ToolName), 'an unseeded manager must not publish ' + ToolName);
    Assert.AreEqual<NativeInt>(0, Length(ToolNames(Manager)), 'an unseeded manager starts empty');
  finally
    Manager.Free;
  end;
end;

procedure TToolsManagerIsolationTests.NoSeed_ListsOnlyItsOwnTool;
begin
  var Manager := NewManagerWith(False, PROBE_FIRST);
  try
    var Names := ToolNames(Manager);
    Assert.AreEqual<NativeInt>(1, Length(Names), 'only the added tool is listed');
    Assert.AreEqual(PROBE_FIRST, Names[0]);
  finally
    Manager.Free;
  end;
end;

procedure TToolsManagerIsolationTests.NoSeed_TwoManagersDoNotShareTools;
begin
  var First := NewManagerWith(False, PROBE_FIRST);
  try
    var Second := NewManagerWith(False, PROBE_SECOND);
    try
      Assert.IsTrue(First.HasTool(PROBE_FIRST));
      Assert.IsFalse(First.HasTool(PROBE_SECOND), 'the first manager sees only what it was given');
      Assert.IsTrue(Second.HasTool(PROBE_SECOND));
      Assert.IsFalse(Second.HasTool(PROBE_FIRST), 'the second manager sees only what it was given');
    finally
      Second.Free;
    end;
  finally
    First.Free;
  end;
end;

procedure TToolsManagerIsolationTests.NoSeed_CallingARegistryTool_IsInvalidParams;
begin
  var Manager := NewManagerWith(False, PROBE_FIRST);
  try
    var Params := TJSONObject.ParseJSONValue(
      '{"name":"' + FirstRegisteredToolName + '","arguments":{}}') as TJSONObject;
    try
      try
        Manager.CallTool(Params, TMCPProtocolEra.Modern).AsType<TJSONObject>.Free;
        Assert.Fail('a globally registered tool must not be callable on an unseeded manager');
      except
        on E: EMCPError do
          Assert.AreEqual(JSONRPC_INVALID_PARAMS, E.Code, E.Message);
      end;
    finally
      Params.Free;
    end;
  finally
    Manager.Free;
  end;
end;

procedure TToolsManagerIsolationTests.NoSeed_RunsItsOwnTool;
begin
  var Manager := NewManagerWith(False, PROBE_FIRST);
  try
    var Params := TJSONObject.ParseJSONValue(
      '{"name":"' + PROBE_FIRST + '","arguments":{}}') as TJSONObject;
    try
      var Json := Manager.CallTool(Params, TMCPProtocolEra.Modern).AsType<TJSONObject>;
      try
        Assert.IsNull(Json.GetValue('isError'));
        Assert.AreEqual(PROBE_FIRST + ' ran', Json.GetValue<string>('content[0].text'));
      finally
        Json.Free;
      end;
    finally
      Params.Free;
    end;
  finally
    Manager.Free;
  end;
end;

procedure TToolsManagerIsolationTests.Parameterless_SeedsFromRegistry;
begin
  var Manager := TMCPToolsManager.Create;
  try
    for var ToolName in TMCPRegistry.GetToolNames do
      Assert.IsTrue(Manager.HasTool(ToolName), 'the parameterless constructor still seeds ' + ToolName);
  finally
    Manager.Free;
  end;
end;

procedure TToolsManagerIsolationTests.SeedTrue_MatchesTheParameterlessConstructor;
begin
  var Seeded := TMCPToolsManager.Create(True);
  try
    var Parameterless := TMCPToolsManager.Create;
    try
      Assert.AreEqual(string.Join(',', ToolNames(Parameterless)), string.Join(',', ToolNames(Seeded)),
        'Create(True) and Create publish the same tools in the same order');
    finally
      Parameterless.Free;
    end;
  finally
    Seeded.Free;
  end;
end;

end.
