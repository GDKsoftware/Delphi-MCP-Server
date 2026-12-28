unit MCPServer.Tests.Settings;

interface

uses
  DUnitX.TestFramework,
  MCPServer.Settings;

type
  [TestFixture]
  TMCPSettingsTest = class
  private
    FDirectory: string;
    function TempSettingsPath: string;
    function LoadWithMaxConnections(const Stored: Integer): TMCPSettings;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure Create_WithoutFile_LoadsExpectedDefaults;

    [Test]
    procedure Create_WithoutFile_LoadsExpectedLimitDefaults;

    [Test]
    procedure Create_EmptyPathAndNoCreate_CreatesNoFile;

    [Test]
    procedure Create_MissingPathAndNoCreate_CreatesNoFile;

    [Test]
    procedure Create_MissingPathAndCreate_WritesDefaultsToFile;

    [Test]
    procedure Protocol_SslDisabled_ReturnsHttp;

    [Test]
    procedure Protocol_SslEnabled_ReturnsHttps;

    [Test]
    procedure SetProperties_ReadBack_ReturnsAssignedValues;

    [Test]
    procedure LoadFromFile_ExistingFile_OverridesDefaults;

    [Test]
    procedure SaveToFile_ReloadedByNewInstance_RoundTripsValues;

    [Test]
    procedure SaveToFile_ReloadedByNewInstance_RoundTripsLimits;

    [Test]
    procedure LoadFromFile_LimitsOfZero_StayZero;

    [Test]
    [TestCase('zero is the default limit', '0,256')]
    [TestCase('one', '1,1')]
    [TestCase('a positive value is the limit', '7,7')]
    procedure ConnectionLimit_FromFile_IsLimited(const Stored, ExpectedLimit: Integer);

    [Test]
    [TestCase('minus one', '-1')]
    [TestCase('any negative value', '-20')]
    procedure ConnectionLimit_NegativeInFile_IsUnlimited(const Stored: Integer);

    [Test]
    procedure ConnectionLimit_FileTheServerWrites_KeepsTheDefaultLimit;

    [Test]
    procedure AllowedOrigins_SecurityOriginsEmpty_FallsBackToCorsOrigins;

    [Test]
    procedure AllowedOrigins_SecurityOriginsSet_WinsOverCorsOrigins;

    [Test]
    procedure AllowedHostList_MixedSpacingAndBlanks_ReturnsTrimmedEntries;

    [Test]
    procedure BearerTokenList_EmptyValue_ReturnsEmptyArray;

    [Test]
    procedure ScopesSupportedList_TwoScopes_ReturnsBothScopes;
  end;

implementation

uses
  System.SysUtils,
  System.IniFiles,
  System.IOUtils;

{ TMCPSettingsTest }

procedure TMCPSettingsTest.Setup;
begin
  FDirectory := TPath.Combine(TPath.GetTempPath, 'mcp-settings-' + TGuid.NewGuid.ToString);
  TDirectory.CreateDirectory(FDirectory);
end;

procedure TMCPSettingsTest.TearDown;
begin
  if TDirectory.Exists(FDirectory) then
    TDirectory.Delete(FDirectory, True);
end;

function TMCPSettingsTest.TempSettingsPath: string;
begin
  Result := TPath.Combine(FDirectory, 'settings.ini');
end;

procedure TMCPSettingsTest.Create_WithoutFile_LoadsExpectedDefaults;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Assert.AreEqual<Integer>(3000, Settings.Port);
    Assert.AreEqual('localhost', Settings.Host);
    Assert.AreEqual('delphi-mcp-server', Settings.ServerName);
    Assert.AreEqual('1.0.0', Settings.ServerVersion);
    Assert.AreEqual('/mcp', Settings.Endpoint);
    Assert.IsTrue(Settings.CorsEnabled);
    Assert.IsFalse(Settings.SSLEnabled);
    Assert.IsTrue(Settings.ExposeDiagnosticsResources);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.Create_WithoutFile_LoadsExpectedLimitDefaults;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_REQUEST_BODY_BYTES, Settings.MaxRequestBodyBytes);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_JSON_DEPTH, Settings.MaxJsonDepth);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_CONCURRENT_REQUESTS, Settings.MaxConcurrentRequests);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_REQUEST_STATE_TTL_SECONDS, Settings.RequestStateTtlSeconds);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_CONNECTIONS, Settings.MaxConnections);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_READ_TIMEOUT_MS, Settings.ReadTimeoutMs);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_SUBSCRIPTIONS, Settings.MaxSubscriptions);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_TASKS, Settings.MaxTasks);
    Assert.IsFalse(Settings.AllowUnauthenticatedNetwork);
    Assert.IsFalse(Settings.ExposeExceptionMessages);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.Create_EmptyPathAndNoCreate_CreatesNoFile;
begin
  const ExpectedFile = TPath.Combine(ExtractFilePath(ParamStr(0)), 'settings.ini');
  const ExistedBefore = TFile.Exists(ExpectedFile);

  const Settings = TMCPSettings.Create('', False);
  try
    Assert.AreEqual(ExpectedFile, Settings.SettingsFile);
    Assert.AreEqual(ExistedBefore, TFile.Exists(ExpectedFile),
      'Create with an empty path and ACreateFile False must never write a settings file');
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.Create_MissingPathAndNoCreate_CreatesNoFile;
begin
  const SettingsFile = TempSettingsPath;

  const Settings = TMCPSettings.Create(SettingsFile, False);
  try
    Assert.AreEqual(SettingsFile, Settings.SettingsFile);
    Assert.IsFalse(TFile.Exists(SettingsFile));
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.Create_MissingPathAndCreate_WritesDefaultsToFile;
begin
  const SettingsFile = TempSettingsPath;

  const Settings = TMCPSettings.Create(SettingsFile, True);
  try
    Assert.IsTrue(TFile.Exists(SettingsFile));
  finally
    Settings.Free;
  end;

  const IniFile = TIniFile.Create(SettingsFile);
  try
    Assert.AreEqual<Integer>(3000, IniFile.ReadInteger('Server', 'Port', 0));
    Assert.AreEqual('localhost', IniFile.ReadString('Server', 'Host', ''));
    Assert.IsFalse(IniFile.ReadBool('SSL', 'Enabled', True));
  finally
    IniFile.Free;
  end;
end;

procedure TMCPSettingsTest.Protocol_SslDisabled_ReturnsHttp;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Assert.IsFalse(Settings.SSLEnabled);

    Assert.AreEqual('http', Settings.Protocol);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.Protocol_SslEnabled_ReturnsHttps;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Settings.SSLEnabled := True;

    Assert.AreEqual('https', Settings.Protocol);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.SetProperties_ReadBack_ReturnsAssignedValues;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Settings.Port := 8080;
    Settings.Host := '127.0.0.1';
    Settings.ServerName := 'custom-server';
    Settings.Endpoint := '/agent';

    Assert.AreEqual<Integer>(8080, Settings.Port);
    Assert.AreEqual('127.0.0.1', Settings.Host);
    Assert.AreEqual('custom-server', Settings.ServerName);
    Assert.AreEqual('/agent', Settings.Endpoint);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.LoadFromFile_ExistingFile_OverridesDefaults;
begin
  const SettingsFile = TempSettingsPath;

  const IniFile = TIniFile.Create(SettingsFile);
  try
    IniFile.WriteInteger('Server', 'Port', 9123);
    IniFile.WriteString('Server', 'Name', 'from-file');
    IniFile.WriteBool('SSL', 'Enabled', True);
    IniFile.WriteString('Security', 'AllowedHosts', 'localhost:9123');
    IniFile.WriteString('Security', 'TrustedProxies', '127.0.0.1, 10.0.0.0/8');
  finally
    IniFile.Free;
  end;

  const Settings = TMCPSettings.Create(SettingsFile, False);
  try
    Assert.AreEqual<Integer>(9123, Settings.Port);
    Assert.AreEqual('from-file', Settings.ServerName);
    Assert.AreEqual('https', Settings.Protocol);
    Assert.AreEqual('localhost:9123', Settings.AllowedHosts);
    Assert.AreEqual('127.0.0.1|10.0.0.0/8', string.Join('|', Settings.TrustedProxyList));
    Assert.AreEqual('localhost', Settings.Host, 'A key absent from the file keeps its default');
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.SaveToFile_ReloadedByNewInstance_RoundTripsValues;
begin
  const SettingsFile = TempSettingsPath;

  const Written = TMCPSettings.Create(SettingsFile, False);
  try
    Written.Port := 8123;
    Written.ServerName := 'round-trip';
    Written.BearerTokens := 'alpha,beta';
    Written.MaxJsonDepth := 12;
    Written.SaveToFile;
  finally
    Written.Free;
  end;

  const Reloaded = TMCPSettings.Create(SettingsFile, False);
  try
    Assert.AreEqual<Integer>(8123, Reloaded.Port);
    Assert.AreEqual('round-trip', Reloaded.ServerName);
    Assert.AreEqual('alpha,beta', Reloaded.BearerTokens);
    Assert.AreEqual<Integer>(12, Reloaded.MaxJsonDepth);
    Assert.AreEqual<NativeInt>(2, Length(Reloaded.BearerTokenList));
  finally
    Reloaded.Free;
  end;
end;

procedure TMCPSettingsTest.SaveToFile_ReloadedByNewInstance_RoundTripsLimits;
begin
  const SettingsFile = TempSettingsPath;

  const Written = TMCPSettings.Create(SettingsFile, False);
  try
    Written.MaxConnections := 7;
    Written.ReadTimeoutMs := 1234;
    Written.MaxSubscriptions := 3;
    Written.MaxTasks := 9;
    Written.AllowUnauthenticatedNetwork := True;
    Written.ExposeExceptionMessages := True;
    Written.SaveToFile;
  finally
    Written.Free;
  end;

  const Reloaded = TMCPSettings.Create(SettingsFile, False);
  try
    Assert.AreEqual<Integer>(7, Reloaded.MaxConnections);
    Assert.AreEqual<Integer>(1234, Reloaded.ReadTimeoutMs);
    Assert.AreEqual<Integer>(3, Reloaded.MaxSubscriptions);
    Assert.AreEqual<Integer>(9, Reloaded.MaxTasks);
    Assert.IsTrue(Reloaded.AllowUnauthenticatedNetwork);
    Assert.IsTrue(Reloaded.ExposeExceptionMessages);
  finally
    Reloaded.Free;
  end;
end;

procedure TMCPSettingsTest.LoadFromFile_LimitsOfZero_StayZero;
begin
  const SettingsFile = TempSettingsPath;

  const IniFile = TIniFile.Create(SettingsFile);
  try
    IniFile.WriteInteger('Server', 'ReadTimeoutMs', 0);
    IniFile.WriteInteger('Server', 'MaxSubscriptions', 0);
    IniFile.WriteInteger('Tasks', 'MaxTasks', 0);
  finally
    IniFile.Free;
  end;

  const Settings = TMCPSettings.Create(SettingsFile, False);
  try
    Assert.AreEqual<Integer>(0, Settings.ReadTimeoutMs);
    Assert.AreEqual<Integer>(0, Settings.MaxSubscriptions);
    Assert.AreEqual<Integer>(0, Settings.MaxTasks);
  finally
    Settings.Free;
  end;
end;

function TMCPSettingsTest.LoadWithMaxConnections(const Stored: Integer): TMCPSettings;
begin
  const SettingsFile = TempSettingsPath;

  const IniFile = TIniFile.Create(SettingsFile);
  try
    IniFile.WriteInteger('Server', 'MaxConnections', Stored);
  finally
    IniFile.Free;
  end;

  Result := TMCPSettings.Create(SettingsFile, False);
end;

procedure TMCPSettingsTest.ConnectionLimit_FromFile_IsLimited(const Stored, ExpectedLimit: Integer);
begin
  const Settings = LoadWithMaxConnections(Stored);
  try
    var Limit: Integer;
    const IsLimited = Settings.TryGetConnectionLimit(Limit);

    Assert.IsTrue(IsLimited);
    Assert.AreEqual<Integer>(ExpectedLimit, Limit);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.ConnectionLimit_NegativeInFile_IsUnlimited(const Stored: Integer);
begin
  const Settings = LoadWithMaxConnections(Stored);
  try
    var Limit: Integer;
    const IsLimited = Settings.TryGetConnectionLimit(Limit);

    Assert.IsFalse(IsLimited);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.ConnectionLimit_FileTheServerWrites_KeepsTheDefaultLimit;
begin
  const SettingsFile = TempSettingsPath;
  const Written = TMCPSettings.Create(SettingsFile, True);
  Written.Free;

  const Reloaded = TMCPSettings.Create(SettingsFile, False);
  try
    var Limit: Integer;
    const IsLimited = Reloaded.TryGetConnectionLimit(Limit);

    Assert.IsTrue(IsLimited);
    Assert.AreEqual<Integer>(TMCPSettings.DEFAULT_MAX_CONNECTIONS, Limit);
  finally
    Reloaded.Free;
  end;
end;

procedure TMCPSettingsTest.AllowedOrigins_SecurityOriginsEmpty_FallsBackToCorsOrigins;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Settings.CorsAllowedOrigins := 'http://localhost';
    Settings.SecurityAllowedOrigins := '';

    Assert.AreEqual('http://localhost', Settings.AllowedOrigins);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.AllowedOrigins_SecurityOriginsSet_WinsOverCorsOrigins;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Settings.CorsAllowedOrigins := 'http://localhost';
    Settings.SecurityAllowedOrigins := 'https://example.test';

    Assert.AreEqual('https://example.test', Settings.AllowedOrigins);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.AllowedHostList_MixedSpacingAndBlanks_ReturnsTrimmedEntries;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Settings.AllowedHosts := ' localhost:3000 , ,127.0.0.1:3000';

    const Hosts = Settings.AllowedHostList;

    Assert.AreEqual<NativeInt>(2, Length(Hosts));
    Assert.AreEqual('localhost:3000', Hosts[0]);
    Assert.AreEqual('127.0.0.1:3000', Hosts[1]);
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.BearerTokenList_EmptyValue_ReturnsEmptyArray;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Assert.AreEqual('', Settings.BearerTokens);

    Assert.AreEqual<NativeInt>(0, Length(Settings.BearerTokenList));
  finally
    Settings.Free;
  end;
end;

procedure TMCPSettingsTest.ScopesSupportedList_TwoScopes_ReturnsBothScopes;
begin
  const Settings = TMCPSettings.Create(TempSettingsPath, False);
  try
    Settings.ScopesSupported := 'mcp:read, mcp:write';

    const Scopes = Settings.ScopesSupportedList;

    Assert.AreEqual<NativeInt>(2, Length(Scopes));
    Assert.AreEqual('mcp:read', Scopes[0]);
    Assert.AreEqual('mcp:write', Scopes[1]);
  finally
    Settings.Free;
  end;
end;

end.
