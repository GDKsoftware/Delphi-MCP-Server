unit MCPServer.Tests.HttpLimits;

// The limits the HTTP transport places on a connection, asserted over a plain socket so a test
// decides how a request is framed: the size of a body however it is sent, the time a connection
// may stay silent, and the addresses the server listens on without an authorizer.

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  IdTCPClient,
  MCPServer.Settings,
  MCPServer.IdHTTPServer,
  MCPServer.Tests.Harness;

type
  [TestFixture]
  THttpLimitsTests = class
  private
    FHarness: TMCPTestHarness;
    FSettings: TMCPSettings;
    FServer: TMCPIdHTTPServer;
    FSocket: TIdTCPClient;

    procedure Connect;
    procedure SendHead(const Headers: array of string);
    procedure SendSized(const Body: string; const Headers: array of string);
    procedure SendChunked(const Body: string; const ChunkBytes: Integer; const Headers: array of string);
    function ReadStatus: Integer;
    function PingOfBytes(const ByteCount: Integer): string;
    procedure StartOn(const BindAddress: string);
    function StatusOnASecondConnection: Integer;

  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure ChunkedBody_WithinTheLimit_IsServed;

    [Test]
    procedure ChunkedBody_OfExactlyTheLimit_IsServed;

    [Test]
    procedure ChunkedBody_PastTheLimit_Is413;

    [Test]
    procedure ChunkedBody_PastTwiceTheLimit_ClosesTheConnection;

    [Test]
    procedure SizedBody_OfExactlyTheLimit_IsServed;

    [Test]
    procedure SizedBody_PastTwiceTheLimit_ClosesTheConnection;

    [Test]
    procedure RefusedOrigin_BodyWithinTheLimit_Is403;

    [Test]
    procedure RefusedOrigin_BodyPastTheLimit_ClosesTheConnection;

    [Test]
    procedure RefusedOrigin_ChunkedBodyPastTheLimit_ClosesTheConnection;

    [Test]
    procedure MissingToken_BodyWithinTheLimit_Is401;

    [Test]
    procedure MissingToken_BodyPastTheLimit_ClosesTheConnection;

    [Test]
    procedure SilentConnection_IsClosedAfterTheReadTimeout;

    [Test]
    procedure StalledBody_IsClosedAfterTheReadTimeout;

    [Test]
    procedure RequestWithinTheReadTimeout_IsServed;

    [Test]
    procedure NoReadTimeout_KeepsASilentConnectionOpen;

    [Test]
    procedure ConnectionPastTheLimit_IsClosed;

    [Test]
    procedure NoConnectionLimit_ServesEveryConnection;

    [Test]
    procedure BeyondLoopback_WithoutAuthorizer_DoesNotStart;

    [Test]
    procedure BeyondLoopback_WithAuthorizer_Starts;

    [Test]
    procedure BeyondLoopback_Unauthenticated_StartsWhenTheSettingAllowsIt;

    [Test]
    procedure Loopback_WithoutAuthorizer_Starts;
  end;

implementation

uses
  IdGlobal,
  IdException,
  MCPServer.Errors,
  MCPServer.Authorization,
  MCPServer.Tests.Support;

const
  LOOPBACK = '127.0.0.1';
  EVERY_INTERFACE = '0.0.0.0';
  REQUEST_LINE = 'POST /mcp HTTP/1.1';
  HEADER_CHUNKED = 'Transfer-Encoding: chunked';
  HEADER_FOREIGN_ORIGIN = 'Origin: https://elsewhere.example';
  STATIC_TOKEN = 'limits-test-token';

  BODY_LIMIT = 64;
  PING_PREFIX = '{"jsonrpc":"2.0","id":1,"method":"ping","params":{"padding":"';
  PING_SUFFIX = '"}}';
  SMALL_PING = '{"jsonrpc":"2.0","id":1,"method":"ping"}';

  STATUS_OK = 200;
  STATUS_UNAUTHORIZED = 401;
  STATUS_FORBIDDEN = 403;
  STATUS_TOO_LARGE = 413;
  STATUS_CONNECTION_CLOSED = 0;
  STATUS_NO_ANSWER_YET = -1;

  CLIENT_WAIT_MS = 5000;
  SHORT_READ_TIMEOUT_MS = 200;
  SILENCE_MS = 600;
  SETTLE_MS = 300;
  UNAUTHENTICATED_WARNING = 'without an authorizer';

{ THttpLimitsTests }

procedure THttpLimitsTests.Setup;
begin
  FHarness := TMCPTestHarness.Create;
  FSettings := FHarness.Settings;
  FSettings.Port := 0;
  FSettings.CorsEnabled := False;
  FSettings.MaxRequestBodyBytes := BODY_LIMIT;

  FServer := TMCPIdHTTPServer.Create(nil);
  FServer.Settings := FSettings;
  FServer.ManagerRegistry := FHarness.ManagerRegistry;
  FServer.CoreManager := FHarness.CoreManager;

  FSocket := TIdTCPClient.Create(nil);
end;

procedure THttpLimitsTests.TearDown;
begin
  FSocket.Free;
  FServer.Free;
  FHarness.Free;
end;

procedure THttpLimitsTests.Connect;
begin
  if not FServer.Active then
    FServer.Start;

  FSocket.Host := LOOPBACK;
  FSocket.Port := FServer.Port;
  FSocket.ReadTimeout := CLIENT_WAIT_MS;
  FSocket.Connect;
end;

procedure THttpLimitsTests.SendHead(const Headers: array of string);
begin
  Connect;

  FSocket.IOHandler.WriteLn(REQUEST_LINE);
  FSocket.IOHandler.WriteLn(Format('Host: %s:%d', [LOOPBACK, FServer.Port]));
  FSocket.IOHandler.WriteLn('Content-Type: application/json');
  FSocket.IOHandler.WriteLn('Accept: application/json');
  for var Header in Headers do
  begin
    FSocket.IOHandler.WriteLn(Header);
  end;
  FSocket.IOHandler.WriteLn;
end;

procedure THttpLimitsTests.SendSized(const Body: string; const Headers: array of string);
begin
  const Payload = TEncoding.UTF8.GetBytes(Body);
  const LengthHeader = Format('Content-Length: %d', [Length(Payload)]);

  var AllHeaders: TArray<string> := [LengthHeader];
  for var Header in Headers do
  begin
    AllHeaders := AllHeaders + [Header];
  end;

  SendHead(AllHeaders);
  FSocket.IOHandler.Write(TIdBytes(Payload));
end;

procedure THttpLimitsTests.SendChunked(const Body: string; const ChunkBytes: Integer; const Headers: array of string);
begin
  var AllHeaders: TArray<string> := [HEADER_CHUNKED];
  for var Header in Headers do
  begin
    AllHeaders := AllHeaders + [Header];
  end;
  SendHead(AllHeaders);

  var Offset := 0;
  while Offset < Body.Length do
  begin
    const Chunk = Body.Substring(Offset, ChunkBytes);
    FSocket.IOHandler.WriteLn(IntToHex(Chunk.Length, 1));
    FSocket.IOHandler.WriteLn(Chunk);
    Inc(Offset, Chunk.Length);
  end;
  FSocket.IOHandler.WriteLn('0');
  FSocket.IOHandler.WriteLn;
end;

// The status code of the answer, STATUS_CONNECTION_CLOSED when the server closed the connection
// without one, and STATUS_NO_ANSWER_YET when the connection stayed open and silent.
function THttpLimitsTests.ReadStatus: Integer;
begin
  try
    const StatusLine = FSocket.IOHandler.ReadLn;
    if FSocket.IOHandler.ReadLnTimedout then
      Exit(STATUS_NO_ANSWER_YET);

    const Parts = StatusLine.Split([' ']);
    const HasStatus = (Length(Parts) > 1);
    if not HasStatus then
      Exit(STATUS_CONNECTION_CLOSED);

    Result := StrToIntDef(Parts[1], STATUS_CONNECTION_CLOSED);
  except
    on EIdException do
      Result := STATUS_CONNECTION_CLOSED;
  end;
end;

function THttpLimitsTests.PingOfBytes(const ByteCount: Integer): string;
begin
  const PaddingBytes = ByteCount - PING_PREFIX.Length - PING_SUFFIX.Length;
  Result := PING_PREFIX + StringOfChar('x', PaddingBytes) + PING_SUFFIX;
end;

procedure THttpLimitsTests.StartOn(const BindAddress: string);
begin
  FSettings.BindAddress := BindAddress;
  FServer.Start;
end;

procedure THttpLimitsTests.ChunkedBody_WithinTheLimit_IsServed;
begin
  SendChunked(SMALL_PING, 8, []);

  Assert.AreEqual(STATUS_OK, ReadStatus);
end;

procedure THttpLimitsTests.ChunkedBody_OfExactlyTheLimit_IsServed;
begin
  SendChunked(PingOfBytes(BODY_LIMIT), 16, []);

  Assert.AreEqual(STATUS_OK, ReadStatus);
end;

procedure THttpLimitsTests.ChunkedBody_PastTheLimit_Is413;
begin
  SendChunked(PingOfBytes(BODY_LIMIT + 1), 16, []);

  Assert.AreEqual(STATUS_TOO_LARGE, ReadStatus);
end;

procedure THttpLimitsTests.ChunkedBody_PastTwiceTheLimit_ClosesTheConnection;
begin
  SendChunked(PingOfBytes((2 * BODY_LIMIT) + 1), 16, []);

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.SizedBody_OfExactlyTheLimit_IsServed;
begin
  SendSized(PingOfBytes(BODY_LIMIT), []);

  Assert.AreEqual(STATUS_OK, ReadStatus);
end;

procedure THttpLimitsTests.SizedBody_PastTwiceTheLimit_ClosesTheConnection;
begin
  SendSized(PingOfBytes((2 * BODY_LIMIT) + 1), []);

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.RefusedOrigin_BodyWithinTheLimit_Is403;
begin
  SendSized(SMALL_PING, [HEADER_FOREIGN_ORIGIN]);

  Assert.AreEqual(STATUS_FORBIDDEN, ReadStatus);
end;

procedure THttpLimitsTests.RefusedOrigin_BodyPastTheLimit_ClosesTheConnection;
begin
  SendSized(PingOfBytes(BODY_LIMIT + 1), [HEADER_FOREIGN_ORIGIN]);

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.RefusedOrigin_ChunkedBodyPastTheLimit_ClosesTheConnection;
begin
  SendChunked(PingOfBytes(BODY_LIMIT + 1), 16, [HEADER_FOREIGN_ORIGIN]);

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.MissingToken_BodyWithinTheLimit_Is401;
begin
  FServer.Authorizer := TMCPStaticBearerAuthorizer.Create([STATIC_TOKEN]);

  SendSized(SMALL_PING, []);

  Assert.AreEqual(STATUS_UNAUTHORIZED, ReadStatus);
end;

procedure THttpLimitsTests.MissingToken_BodyPastTheLimit_ClosesTheConnection;
begin
  FServer.Authorizer := TMCPStaticBearerAuthorizer.Create([STATIC_TOKEN]);

  SendSized(PingOfBytes(BODY_LIMIT + 1), []);

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.SilentConnection_IsClosedAfterTheReadTimeout;
begin
  FSettings.ReadTimeoutMs := SHORT_READ_TIMEOUT_MS;

  Connect;

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.StalledBody_IsClosedAfterTheReadTimeout;
begin
  FSettings.ReadTimeoutMs := SHORT_READ_TIMEOUT_MS;

  SendHead([Format('Content-Length: %d', [SMALL_PING.Length])]);
  FSocket.IOHandler.Write(SMALL_PING.Substring(0, 2));

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, ReadStatus);
end;

procedure THttpLimitsTests.RequestWithinTheReadTimeout_IsServed;
begin
  FSettings.ReadTimeoutMs := CLIENT_WAIT_MS;

  SendSized(SMALL_PING, []);

  Assert.AreEqual(STATUS_OK, ReadStatus);
end;

procedure THttpLimitsTests.NoReadTimeout_KeepsASilentConnectionOpen;
begin
  FSettings.ReadTimeoutMs := 0;

  Connect;
  FSocket.IOHandler.WriteLn(REQUEST_LINE);
  FSocket.ReadTimeout := SILENCE_MS;

  Assert.AreEqual(STATUS_NO_ANSWER_YET, ReadStatus);
end;

function THttpLimitsTests.StatusOnASecondConnection: Integer;
begin
  Connect;
  // The server counts a connection once its thread runs; a started request shows that it does.
  FSocket.IOHandler.WriteLn(REQUEST_LINE);
  FSocket.IOHandler.CheckForDataOnSource(SETTLE_MS);

  const First = FSocket;
  FSocket := TIdTCPClient.Create(nil);
  try
    try
      SendSized(SMALL_PING, []);
      Result := ReadStatus;
    except
      // The server may close the connection while the request is still being written.
      on EIdException do
        Result := STATUS_CONNECTION_CLOSED;
    end;
  finally
    First.Free;
  end;
end;

procedure THttpLimitsTests.ConnectionPastTheLimit_IsClosed;
begin
  FSettings.MaxConnections := 1;

  Assert.AreEqual(STATUS_CONNECTION_CLOSED, StatusOnASecondConnection);
end;

procedure THttpLimitsTests.NoConnectionLimit_ServesEveryConnection;
begin
  FSettings.MaxConnections := TMCPSettings.UNLIMITED_CONNECTIONS;

  Assert.AreEqual(STATUS_OK, StatusOnASecondConnection);
end;

procedure THttpLimitsTests.BeyondLoopback_WithoutAuthorizer_DoesNotStart;
begin
  Assert.WillRaise(
    procedure
    begin
      StartOn(EVERY_INTERFACE);
    end,
    EMCPConfigurationError);
  Assert.IsFalse(FServer.Active);
end;

procedure THttpLimitsTests.BeyondLoopback_WithAuthorizer_Starts;
begin
  FServer.Authorizer := TMCPStaticBearerAuthorizer.Create([STATIC_TOKEN]);

  StartOn(EVERY_INTERFACE);

  Assert.IsTrue(FServer.Active);
end;

procedure THttpLimitsTests.BeyondLoopback_Unauthenticated_StartsWhenTheSettingAllowsIt;
begin
  FSettings.AllowUnauthenticatedNetwork := True;
  const Log = TMCPTestLogWatch.Create;
  try
    StartOn(EVERY_INTERFACE);

    Assert.IsTrue(FServer.Active);
    Assert.AreEqual(1, Log.CountOf(UNAUTHENTICATED_WARNING));
  finally
    Log.Free;
  end;
end;

procedure THttpLimitsTests.Loopback_WithoutAuthorizer_Starts;
begin
  StartOn(LOOPBACK);

  Assert.IsTrue(FServer.Active);
end;

end.
