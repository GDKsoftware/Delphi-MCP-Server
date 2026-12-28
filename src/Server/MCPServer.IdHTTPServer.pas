unit MCPServer.IdHTTPServer;

interface

{$I MCPServer.inc}

uses
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.Rtti,
  System.IOUtils,
  System.Generics.Collections,
  IdHTTPServer,
  IdContext,
  IdCustomHTTPServer,
  IdHeaderList,
  IdGlobal,
  IdGlobalProtocols,
  IdSocketHandle,
  IdStack,
  {$IFDEF USE_TAURUS_TLS}
  TaurusTLS,
  {$ELSE}
  IdSSLOpenSSL,
  {$ENDIF}
  IdServerIOHandler,
  MCPServer.Types,
  MCPServer.Settings,
  MCPServer.Authorization,
  MCPServer.RequestContext,
  MCPServer.ClientAddress,
  MCPServer.JsonRpcProcessor;

type
  TMCPIdHTTPServer = class(TComponent)
  private
    FHTTPServer: TIdHTTPServer;
    {$IFDEF USE_TAURUS_TLS}
    FSSLHandler: TTaurusTLSServerIOHandler;
    {$ELSE}
    FSSLHandler: TIdServerIOHandlerSSLOpenSSL;
    {$ENDIF}
    FManagerRegistry: IMCPManagerRegistry;
    FCoreManager: IMCPCapabilityManager;
    FJsonRpcProcessor: TMCPJsonRpcProcessor;
    FClientAddressResolver: TMCPClientAddressResolver;
    FPort: Word;
    FActive: Boolean;
    FSettings: TMCPSettings;
    FAuthorizer: IMCPAuthorizer;
    procedure ConfigureClientAddressResolver;
    procedure ConfigureSSL;
    procedure ApplyConnectionLimit;
    procedure ConfigureBindings;
    procedure AddBinding(const IP: string; IPVersion: TIdIPVersion);
    procedure AddDualStackBindings(const IPv4Address, IPv6Address: string);
    function ClaimEphemeralPort(const IP: string): Word;
    procedure HandleQuerySSLPort(APort: Word; var VUseSSL: Boolean);
    procedure HandleParseAuthentication(Context: TIdContext; const AuthType, AuthData: string;
      var VUsername, VPassword: string; var VHandled: Boolean);
    procedure HandleHTTPRequest(Context: TIdContext; RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo);
    function AllowedOrigins: TArray<string>;
    function ValidateOrigin(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo): Boolean;
    function ValidateHost(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo): Boolean;
    function IsOriginAllowed(Headers: TIdHeaderList): Boolean;
    function IsHostAllowed(const Host: string): Boolean;
    function IsBearerHeader(const AuthorizationHeader: string): Boolean;
    function PassesHeaderChecks(Headers: TIdHeaderList): Boolean;
    function DeclaredBodyBytes(Headers: TIdHeaderList): Int64;
    procedure RequireAuthorizerBeyondLoopback;
    function ListensBeyondLoopback: Boolean;
    function ReadTimeoutMs: Integer;
    procedure HandleConnect(Context: TIdContext);
    procedure HandleConnectionException(Context: TIdContext; Error: Exception);
    procedure ApplyCorsHeaders(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo);
    procedure HandleEndpointInfo(ResponseInfo: TIdHTTPResponseInfo);
    function ConfiguredResourceUri: string;
    function IsPublicResourceMetadataPath(const Document: string): Boolean;
    function IsProtectedResourceMetadataPath(const Document: string): Boolean;
    function ResourceUri: string;
    function ResourceMetadataUrl: string;
    procedure HandleProtectedResourceMetadata(ResponseInfo: TIdHTTPResponseInfo);
    function TryAuthenticate(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
      out Principal: TMCPPrincipal): Boolean;
    procedure SendChallenge(ResponseInfo: TIdHTTPResponseInfo; Status: Integer; const Challenge: TMCPAuthChallenge;
      const Message: string);
    procedure HandlePostRequest(Context: TIdContext; RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
      const Principal: TMCPPrincipal);
    function BuildTransportHints(RequestInfo: TIdHTTPRequestInfo): TMCPTransportHints;
    function ForwardedFor(RequestInfo: TIdHTTPRequestInfo): string;
    procedure EchoLegacySessionId(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo);
    procedure SendEmpty(ResponseInfo: TIdHTTPResponseInfo; Status: Integer);
    procedure SendJson(ResponseInfo: TIdHTTPResponseInfo; Status: Integer; const Body: string);
    procedure SendSse(ResponseInfo: TIdHTTPResponseInfo; const Body: string);
    procedure SendJsonRpcError(ResponseInfo: TIdHTTPResponseInfo; Status, Code: Integer; const Message: string);
    procedure SendMethodNotAllowed(ResponseInfo: TIdHTTPResponseInfo);
    function HeaderPresent(Headers: TIdHeaderList; const Name: string): Boolean;
    procedure CloseSubscriptions;
    function HeaderValue(Headers: TIdHeaderList; const Name: string): string;
    function IsListedHeader(const List, Name: string): Boolean;
    procedure HandleCreatePostStream(Context: TIdContext; Headers: TIdHeaderList; var VPostStream: TStream);
    function MaxBodyBytes: Integer;
    function MaxJsonDepth: Integer;
    function IsBodyWithinLimits(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
      const Body: string): Boolean;
    function ReadBody(RequestInfo: TIdHTTPRequestInfo): string;
    procedure SendOutcome(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
      const Outcome: TMCPProcessResult; const AcceptsEventStream: Boolean);
  public
    constructor Create(Owner: TComponent); override;
    destructor Destroy; override;
    procedure Start;
    procedure Stop;
    function BoundAddresses: TArray<string>;
    function BoundPort: Word;
    property Port: Word read FPort write FPort;
    property Active: Boolean read FActive;
    property ManagerRegistry: IMCPManagerRegistry read FManagerRegistry write FManagerRegistry;
    property CoreManager: IMCPCapabilityManager read FCoreManager write FCoreManager;
    property Settings: TMCPSettings read FSettings write FSettings;
    property Authorizer: IMCPAuthorizer read FAuthorizer write FAuthorizer;
  end;

implementation

uses
  MCPServer.Resource.Server,
  MCPServer.Errors,
  MCPServer.HttpHeaders,
  MCPServer.HttpStream,
  MCPServer.HttpRequestBody,
  MCPServer.Logger;

const
  HOST_LOCALHOST = 'localhost';
  DEFAULT_ENDPOINT = '/mcp';
  HEADER_ALLOW_ORIGIN = 'Access-Control-Allow-Origin';
  MESSAGE_NO_CERTIFICATE = 'SSL certificate file not found: %s';
  MESSAGE_NO_KEY = 'SSL key file not found: %s';
  DEFAULT_MCP_PORT = 3000;

  HTTP_NO_CONTENT = 204;
  HTTP_UNAUTHORIZED = 401;
  HTTP_FORBIDDEN = 403;
  HTTP_METHOD_NOT_ALLOWED = 405;
  HTTP_PAYLOAD_TOO_LARGE = 413;

  SUBSCRIPTION_CLOSE_GRACE_MS = 1000;
  SUBSCRIPTION_CLOSE_POLL_MS = 10;

  CORS_MAX_AGE = 86400;
  CORS_ALLOW_METHODS = 'POST, OPTIONS';
  CORS_ALLOW_HEADERS = 'Accept, Content-Type, Authorization, ' + MCP_HEADER_PROTOCOL_VERSION + ', ' +
    MCP_HEADER_METHOD + ', ' + MCP_HEADER_NAME + ', ' + MCP_HEADER_SESSION_ID + ', Last-Event-ID';
  CORS_EXPOSE_HEADERS = MCP_HEADER_SESSION_ID + ', WWW-Authenticate';
  ALLOW_HEADER = 'POST, OPTIONS';

  HEADER_ORIGIN = 'Origin';
  HEADER_HOST = 'Host';
  HEADER_CONTENT_LENGTH = 'Content-Length';
  HEADER_FORWARDED_FOR = 'X-Forwarded-For';
  HEADER_AUTHORIZATION = 'Authorization';
  HEADER_WWW_AUTHENTICATE = 'WWW-Authenticate';
  BEARER_PREFIX = 'Bearer ';
  METADATA_CACHE_CONTROL = 'max-age=3600';
  HEADER_ACCEPT = 'Accept';


  LOOPBACK_IPV4 = '127.0.0.1';
  LOOPBACK_IPV6 = '::1';
  ANY_IPV4 = '0.0.0.0';
  ANY_IPV6 = '::';
  LOOPBACK_IPV4_PREFIX = '127.';
  INDY_NO_CONNECTION_LIMIT = 0;

  MESSAGE_AUTHORIZER_REQUIRED = 'The server listens beyond loopback on %s without an authorizer. Set [Auth] BearerTokens, ' +
    'assign an authorizer, or set [Security] AllowUnauthenticatedNetwork=1 to serve every caller that reaches the port';
  MESSAGE_UNAUTHENTICATED_NETWORK = 'Listening beyond loopback on %s without an authorizer: every caller that reaches the port is served';
  MESSAGE_CONNECTION_CLOSED = 'Connection closed: %s';

{ TMCPIdHTTPServer }

constructor TMCPIdHTTPServer.Create(Owner: TComponent);
begin
  inherited Create(Owner);
  FPort := DEFAULT_MCP_PORT;
  FActive := False;
  FJsonRpcProcessor := nil;

  FHTTPServer := TIdHTTPServer.Create(Self);
  FHTTPServer.KeepAlive := True;
  FHTTPServer.OnCommandGet := HandleHTTPRequest;
  FHTTPServer.OnCommandOther := HandleHTTPRequest;
  FHTTPServer.OnQuerySSLPort := HandleQuerySSLPort;
  FHTTPServer.OnParseAuthentication := HandleParseAuthentication;
  FHTTPServer.OnCreatePostStream := HandleCreatePostStream;
  FHTTPServer.OnConnect := HandleConnect;
  FHTTPServer.OnException := HandleConnectionException;
  FSSLHandler := nil;
end;

destructor TMCPIdHTTPServer.Destroy;
begin
  if FActive then
    Stop;
  FHTTPServer.Free;
  if Assigned(FSSLHandler) then
    FSSLHandler.Free;
  FJsonRpcProcessor.Free;
  FClientAddressResolver.Free;
  inherited;
end;

procedure TMCPIdHTTPServer.Start;
begin
  if FActive then
    Exit;

  if not Assigned(FManagerRegistry) then
    raise EMCPConfigurationError.Create('Manager registry not assigned');

  FJsonRpcProcessor.Free;
  FJsonRpcProcessor := TMCPJsonRpcProcessor.Create(FManagerRegistry, FSettings);
  ConfigureClientAddressResolver;

  if Assigned(FSettings) then
  begin
    FPort := Word(FSettings.Port);
    ApplyConnectionLimit;

    if FSettings.SSLEnabled then
      ConfigureSSL;
  end;

  if Assigned(FAuthorizer) and (not Assigned(FSettings) or (Length(FSettings.AuthorizationServerList) = 0)) then
    TLogger.Warning('An authorizer is configured without [Auth] AuthorizationServers: clients cannot discover an authorization server, only pre-shared tokens work');

  FHTTPServer.DefaultPort := FPort;
  ConfigureBindings;
  RequireAuthorizerBeyondLoopback;
  FHTTPServer.Active := True;
  FActive := True;

  if (FPort = 0) and (FHTTPServer.Bindings.Count > 0) then
    FPort := FHTTPServer.Bindings[0].Port;

  TLogger.Info('MCP Server listening on ' + string.Join(', ', BoundAddresses));
end;

procedure TMCPIdHTTPServer.ConfigureClientAddressResolver;
begin
  var TrustedProxies: TArray<string> := nil;
  if Assigned(FSettings) then
    TrustedProxies := FSettings.TrustedProxyList;

  FreeAndNil(FClientAddressResolver);
  FClientAddressResolver := TMCPClientAddressResolver.Create(TrustedProxies);
end;

procedure TMCPIdHTTPServer.CloseSubscriptions;
var
  Hub: IMCPSubscriptionHub;
begin
  if not Assigned(FManagerRegistry) or
    not Supports(FManagerRegistry.GetManagerForMethod(MCP_METHOD_SUBSCRIPTIONS_LISTEN), IMCPSubscriptionHub, Hub) then
    Exit;

  var Deadline := TThread.GetTickCount64 + SUBSCRIPTION_CLOSE_GRACE_MS;
  repeat
    Hub.CloseAll('server stopping');
    if Hub.ActiveCount = 0 then
      Break;
    Sleep(SUBSCRIPTION_CLOSE_POLL_MS);
  until TThread.GetTickCount64 >= Deadline;
end;

procedure TMCPIdHTTPServer.Stop;
begin
  if not FActive then
    Exit;

  CloseSubscriptions;
  FHTTPServer.Active := False;
  FActive := False;
  TLogger.Info('MCP Server stopped');
end;

function TMCPIdHTTPServer.BoundAddresses: TArray<string>;
begin
  Result := nil;
  for var I := 0 to FHTTPServer.Bindings.Count - 1 do
  begin
    var Binding := FHTTPServer.Bindings[I];
    const IsId_IPv6 = (Binding.IPVersion = Id_IPv6);
    if IsId_IPv6 then
      Result := Result + [Format('[%s]:%d', [Binding.IP, Binding.Port])]
    else
      Result := Result + [Format('%s:%d', [Binding.IP, Binding.Port])];
  end;
end;

function TMCPIdHTTPServer.BoundPort: Word;
begin
  if FHTTPServer.Bindings.Count > 0 then
    Result := Word(FHTTPServer.Bindings[0].Port)
  else
    Result := FPort;
end;

procedure TMCPIdHTTPServer.AddBinding(const IP: string; IPVersion: TIdIPVersion);
begin
  var Binding := FHTTPServer.Bindings.Add;
  Binding.IP := IP;
  Binding.Port := FPort;
  Binding.IPVersion := IPVersion;
end;

function TMCPIdHTTPServer.ClaimEphemeralPort(const IP: string): Word;
begin
  const Probe = TIdSocketHandle.Create(nil);
  try
    Probe.IPVersion := Id_IPv4;
    Probe.IP := IP;
    Probe.Port := 0;
    Probe.AllocateSocket;
    Probe.Bind;
    Result := Word(Probe.Port);
    Probe.CloseSocket;
  finally
    Probe.Free;
  end;
end;

procedure TMCPIdHTTPServer.AddDualStackBindings(const IPv4Address, IPv6Address: string);
begin
  const BindsBothFamilies = GStack.SupportsIPv6;
  const SystemPicksThePort = (FPort = 0);
  if BindsBothFamilies and SystemPicksThePort then
    FPort := ClaimEphemeralPort(IPv4Address);

  AddBinding(IPv4Address, Id_IPv4);
  if BindsBothFamilies then
    AddBinding(IPv6Address, Id_IPv6);
end;

procedure TMCPIdHTTPServer.ConfigureBindings;
begin
  FHTTPServer.Bindings.Clear;

  var Address := '';
  var Host := HOST_LOCALHOST;
  if Assigned(FSettings) then
  begin
    Address := FSettings.BindAddress.Trim;
    Host := FSettings.Host.Trim;
  end;

  const HasAddress = (Address <> '');
  if HasAddress then
  begin
    if (Address = ANY_IPV4) or (Address = ANY_IPV6) then
      TLogger.Warning('BindAddress ' + Address + ': the server is reachable from every network interface');
    if Address.Contains(':') then
      AddBinding(Address, Id_IPv6)
    else
      AddBinding(Address, Id_IPv4);
    Exit;
  end;

  if SameText(Host, HOST_LOCALHOST) or (Host = LOOPBACK_IPV4) or (Host = LOOPBACK_IPV6) then
  begin
    AddDualStackBindings(LOOPBACK_IPV4, LOOPBACK_IPV6);
  end
  else
  begin
    TLogger.Info('Host ' + Host + ' is not loopback; listening on every network interface (set BindAddress to narrow this)');
    AddDualStackBindings(ANY_IPV4, ANY_IPV6);
  end;
end;

function TMCPIdHTTPServer.ListensBeyondLoopback: Boolean;
begin
  Result := False;
  for var I := 0 to FHTTPServer.Bindings.Count - 1 do
  begin
    const Address = FHTTPServer.Bindings[I].IP;
    const IsLoopback = (Address.StartsWith(LOOPBACK_IPV4_PREFIX) or (Address = LOOPBACK_IPV6));
    if not IsLoopback then
      Exit(True);
  end;
end;

procedure TMCPIdHTTPServer.RequireAuthorizerBeyondLoopback;
begin
  const IsOpenToTheNetwork = (ListensBeyondLoopback and not Assigned(FAuthorizer));
  if not IsOpenToTheNetwork then
    Exit;

  const Addresses = string.Join(', ', BoundAddresses);
  const IsAccepted = (Assigned(FSettings) and FSettings.AllowUnauthenticatedNetwork);
  if not IsAccepted then
    raise EMCPConfigurationError.CreateFmt(MESSAGE_AUTHORIZER_REQUIRED, [Addresses]);

  TLogger.Warning(MESSAGE_UNAUTHENTICATED_NETWORK, [Addresses]);
end;

procedure TMCPIdHTTPServer.ApplyConnectionLimit;
begin
  var Limit: Integer;
  const IsLimited = FSettings.TryGetConnectionLimit(Limit);
  if IsLimited then
    FHTTPServer.MaxConnections := Limit
  else
    FHTTPServer.MaxConnections := INDY_NO_CONNECTION_LIMIT;
end;

procedure TMCPIdHTTPServer.ConfigureSSL;
begin
  if not TFile.Exists(FSettings.SSLCertFile) then
  begin
    TLogger.Error(Format(MESSAGE_NO_CERTIFICATE, [FSettings.SSLCertFile]));
    raise EMCPConfigurationError.CreateFmt(MESSAGE_NO_CERTIFICATE, [FSettings.SSLCertFile]);
  end;

  if not TFile.Exists(FSettings.SSLKeyFile) then
  begin
    TLogger.Error(Format(MESSAGE_NO_KEY, [FSettings.SSLKeyFile]));
    raise EMCPConfigurationError.CreateFmt(MESSAGE_NO_KEY, [FSettings.SSLKeyFile]);
  end;

  {$IFDEF USE_TAURUS_TLS}
  FSSLHandler := TTaurusTLSServerIOHandler.Create(Self);
  FSSLHandler.DefaultCert.PublicKey := FSettings.SSLCertFile;
  FSSLHandler.DefaultCert.PrivateKey := FSettings.SSLKeyFile;
  {$ELSE}
  FSSLHandler := TIdServerIOHandlerSSLOpenSSL.Create(Self);
  FSSLHandler.SSLOptions.CertFile := FSettings.SSLCertFile;
  FSSLHandler.SSLOptions.KeyFile := FSettings.SSLKeyFile;

  if (FSettings.SSLRootCertFile <> '') and TFile.Exists(FSettings.SSLRootCertFile) then
    FSSLHandler.SSLOptions.RootCertFile := FSettings.SSLRootCertFile;

  FSSLHandler.SSLOptions.Method := sslvTLSv1_2;
  FSSLHandler.SSLOptions.SSLVersions := [sslvTLSv1_2];
  FSSLHandler.SSLOptions.Mode := sslmServer;
  {$ENDIF}

  FHTTPServer.IOHandler := FSSLHandler;

  TLogger.Info('SSL configured successfully');
  TLogger.Info('Certificate: ' + FSettings.SSLCertFile);
  TLogger.Info('Private Key: ' + FSettings.SSLKeyFile);
  const HasSSLRootCertFile = (FSettings.SSLRootCertFile <> '');
  if HasSSLRootCertFile then
    TLogger.Info('Root Certificate: ' + FSettings.SSLRootCertFile);
end;

procedure TMCPIdHTTPServer.HandleParseAuthentication(Context: TIdContext; const AuthType, AuthData: string;
  var VUsername, VPassword: string; var VHandled: Boolean);
begin
  VUsername := '';
  VPassword := '';
  VHandled := True;
end;

procedure TMCPIdHTTPServer.HandleQuerySSLPort(APort: Word; var VUseSSL: Boolean);
begin
  VUseSSL := Assigned(FSettings) and FSettings.SSLEnabled and (APort = FPort);
end;

function TMCPIdHTTPServer.HeaderPresent(Headers: TIdHeaderList; const Name: string): Boolean;
begin
  Result := Headers.IndexOfName(Name) >= 0;
end;

function TMCPIdHTTPServer.HeaderValue(Headers: TIdHeaderList; const Name: string): string;
begin
  Result := Trim(Headers.Values[Name]);
end;

function TMCPIdHTTPServer.IsListedHeader(const List, Name: string): Boolean;
begin
  for var Listed in List.Split([',']) do
  begin
    if SameText(Listed.Trim, Name) then
      Exit(True);
  end;
  Result := False;
end;

function TMCPIdHTTPServer.MaxBodyBytes: Integer;
begin
  Result := TMCPSettings.DEFAULT_MAX_REQUEST_BODY_BYTES;
  if Assigned(FSettings) then
    Result := FSettings.MaxRequestBodyBytes;
end;

function TMCPIdHTTPServer.ReadTimeoutMs: Integer;
begin
  Result := TMCPSettings.DEFAULT_READ_TIMEOUT_MS;
  if Assigned(FSettings) then
    Result := FSettings.ReadTimeoutMs;
end;

procedure TMCPIdHTTPServer.HandleConnect(Context: TIdContext);
begin
  const Timeout = ReadTimeoutMs;
  const IsLimited = (Timeout > 0);
  if IsLimited then
    Context.Connection.IOHandler.ReadTimeout := Timeout;
end;

procedure TMCPIdHTTPServer.HandleConnectionException(Context: TIdContext; Error: Exception);
begin
  const IsAbandonedBody = (Error is EMCPRequestBodyAbandoned);
  if IsAbandonedBody then
    TLogger.Warning(MESSAGE_CONNECTION_CLOSED, [Error.Message]);
end;

function TMCPIdHTTPServer.DeclaredBodyBytes(Headers: TIdHeaderList): Int64;
begin
  const Declared = HeaderValue(Headers, HEADER_CONTENT_LENGTH);
  Result := StrToInt64Def(Declared, 0);
end;

// Runs on the headers alone, before the body is read, and refuses only what
// HandleHTTPRequest refuses as well: that handler writes the response.
function TMCPIdHTTPServer.PassesHeaderChecks(Headers: TIdHeaderList): Boolean;
begin
  const Host = HeaderValue(Headers, HEADER_HOST);
  const HostIsRefused = ((Host <> '') and not IsHostAllowed(Host));
  const Authorization = HeaderValue(Headers, HEADER_AUTHORIZATION);
  const TokenIsMissing = (Assigned(FAuthorizer) and not IsBearerHeader(Authorization));

  Result := (not HostIsRefused and
             IsOriginAllowed(Headers) and
             not TokenIsMissing);
end;

// Called before the body is read, for a body with a Content-Length and for a
// chunked one. The stream keeps at most StoreLimit bytes and ends the
// connection when the body continues past ReadLimit.
procedure TMCPIdHTTPServer.HandleCreatePostStream(Context: TIdContext; Headers: TIdHeaderList;
  var VPostStream: TStream);
begin
  const Limit: Int64 = MaxBodyBytes;
  const IsAdmitted = PassesHeaderChecks(Headers);
  const Declared = DeclaredBodyBytes(Headers);
  const FitsTheLimit = (Declared <= Limit);

  var StoreLimit: Int64 := 0;
  var ReadLimit := Limit;
  if IsAdmitted then
    ReadLimit := 2 * Limit;
  if IsAdmitted and FitsTheLimit then
    StoreLimit := Limit;

  VPostStream := TMCPRequestBody.Create(StoreLimit, ReadLimit);
end;

procedure TMCPIdHTTPServer.HandleHTTPRequest(Context: TIdContext;
  RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo);
begin
  TServerStatusResource.ConnectionOpened;
  try
    TServerStatusResource.IncrementRequestCount;

    ApplyCorsHeaders(RequestInfo, ResponseInfo);

    if not ValidateHost(RequestInfo, ResponseInfo) or not ValidateOrigin(RequestInfo, ResponseInfo) then
      Exit;

    var Endpoint := DEFAULT_ENDPOINT;
    var EndpointInfoPath := '';
    if Assigned(FSettings) then
    begin
      Endpoint := FSettings.Endpoint;
      EndpointInfoPath := FSettings.EndpointInfoPath;
    end;

    if (EndpointInfoPath <> '') and (RequestInfo.Document = EndpointInfoPath) and (RequestInfo.CommandType = hcGET) then
    begin
      HandleEndpointInfo(ResponseInfo);
      Exit;
    end;

    if Assigned(FAuthorizer) and (RequestInfo.CommandType = hcGET) and
      IsProtectedResourceMetadataPath(RequestInfo.Document) then
    begin
      HandleProtectedResourceMetadata(ResponseInfo);
      Exit;
    end;

    const IsNotEndpoint = (RequestInfo.Document <> Endpoint);
    if IsNotEndpoint then
    begin
      SendEmpty(ResponseInfo, HTTP_STATUS_NOT_FOUND);
      Exit;
    end;

    if RequestInfo.Command = 'OPTIONS' then
    begin
      SendEmpty(ResponseInfo, HTTP_NO_CONTENT);
      Exit;
    end;

    var Principal := TMCPPrincipal.None;
    if Assigned(FAuthorizer) and not TryAuthenticate(RequestInfo, ResponseInfo, Principal) then
      Exit;

    if RequestInfo.CommandType = hcPOST then
      HandlePostRequest(Context, RequestInfo, ResponseInfo, Principal)
    else
      SendMethodNotAllowed(ResponseInfo);
  finally
    TServerStatusResource.ConnectionClosed;
  end;
end;

function TMCPIdHTTPServer.AllowedOrigins: TArray<string>;
begin
  Result := nil;
  if not Assigned(FSettings) then
    Exit;

  var List := FSettings.AllowedOrigins;
  const ListIsEmpty = (List.Trim = '');
  if ListIsEmpty then
    Exit;

  for var Entry in List.Split([',']) do
    if Entry.Trim <> '' then
      Result := Result + [Entry.Trim];
end;

function TMCPIdHTTPServer.IsOriginAllowed(Headers: TIdHeaderList): Boolean;
begin
  const Origin = HeaderValue(Headers, HEADER_ORIGIN);
  Result := TMCPOriginPolicy.IsAllowed(Origin, AllowedOrigins);
end;

function TMCPIdHTTPServer.ValidateOrigin(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo): Boolean;
begin
  if not HeaderPresent(RequestInfo.RawHeaders, HEADER_ORIGIN) then
    Exit(True);

  var Origin := HeaderValue(RequestInfo.RawHeaders, HEADER_ORIGIN);
  ResponseInfo.CustomHeaders.Values['Vary'] := HEADER_ORIGIN;

  if IsOriginAllowed(RequestInfo.RawHeaders) then
    Exit(True);

  const LoggedOrigin = TLogger.ExternalText(Origin);
  TLogger.Warning('Origin not allowed: %s', [LoggedOrigin]);
  SendJsonRpcError(ResponseInfo, HTTP_FORBIDDEN, JSONRPC_INVALID_REQUEST, 'Origin not allowed');
  Result := False;
end;

function TMCPIdHTTPServer.IsHostAllowed(const Host: string): Boolean;
begin
  Result := not Assigned(FSettings) or TMCPHostPolicy.IsAllowed(Host, FSettings.AllowedHostList);
end;

function TMCPIdHTTPServer.ValidateHost(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo): Boolean;
begin
  if IsHostAllowed(RequestInfo.Host) then
    Exit(True);

  const LoggedHost = TLogger.ExternalText(RequestInfo.Host);
  TLogger.Warning('Host not allowed: %s', [LoggedHost]);
  SendJsonRpcError(ResponseInfo, HTTP_FORBIDDEN, JSONRPC_INVALID_REQUEST, 'Host not allowed');
  Result := False;
end;

procedure TMCPIdHTTPServer.ApplyCorsHeaders(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo);
begin
  if not Assigned(FSettings) or not FSettings.CorsEnabled then
    Exit;

  var Origin := HeaderValue(RequestInfo.RawHeaders, HEADER_ORIGIN);
  var AllowAll := False;
  for var Entry in AllowedOrigins do
    if Entry = TMCPOriginPolicy.ALLOW_ALL then
      AllowAll := True;

  if (Origin = '') or AllowAll then
    ResponseInfo.CustomHeaders.Values[HEADER_ALLOW_ORIGIN] := TMCPOriginPolicy.ALLOW_ALL
  else
    ResponseInfo.CustomHeaders.Values[HEADER_ALLOW_ORIGIN] := Origin;

  var AllowHeaders := CORS_ALLOW_HEADERS;
  for var Requested in HeaderValue(RequestInfo.RawHeaders, 'Access-Control-Request-Headers').Split([',']) do
  begin
    const Name = Requested.Trim;
    const IsNew = ((Name <> '') and not IsListedHeader(AllowHeaders, Name));
    if IsNew then
      AllowHeaders := Format('%s, %s', [AllowHeaders, Name]);
  end;

  ResponseInfo.CustomHeaders.Values['Access-Control-Allow-Methods'] := CORS_ALLOW_METHODS;
  ResponseInfo.CustomHeaders.Values['Access-Control-Allow-Headers'] := AllowHeaders;
  ResponseInfo.CustomHeaders.Values['Access-Control-Expose-Headers'] := CORS_EXPOSE_HEADERS;
  ResponseInfo.CustomHeaders.Values['Access-Control-Max-Age'] := CORS_MAX_AGE.ToString;
end;

procedure TMCPIdHTTPServer.HandleEndpointInfo(ResponseInfo: TIdHTTPResponseInfo);
begin
  var Info := TJSONObject.Create;
  try
    Info.AddPair('url', FSettings.Protocol + '://' + FSettings.Host + ':' + IntToStr(FPort) + FSettings.Endpoint);
    Info.AddPair('transport', 'streamable-http');
    var Versions := TJSONArray.Create;
    Info.AddPair('protocolVersions', Versions);
    for var Version in MCP_MODERN_PROTOCOL_VERSIONS do
    begin
      Versions.Add(Version);
    end;
    for var Version in MCP_LEGACY_PROTOCOL_VERSIONS do
    begin
      Versions.Add(Version);
    end;
    SendJson(ResponseInfo, HTTP_STATUS_OK, Info.ToJSON);
  finally
    Info.Free;
  end;
end;

function TMCPIdHTTPServer.ConfiguredResourceUri: string;
begin
  Result := '';
  if not Assigned(FSettings) then
    Exit;

  const ResourceUriSetting = FSettings.ResourceUri;
  Result := ResourceUriSetting.Trim;
end;

function TMCPIdHTTPServer.IsPublicResourceMetadataPath(const Document: string): Boolean;
begin
  const PublicResourceUri = ConfiguredResourceUri;
  const PublicMetadataPath = TMCPProtectedResourceMetadata.PathFor(PublicResourceUri);
  const HasPublicMetadataPath = (PublicMetadataPath <> '');

  Result := (HasPublicMetadataPath and (Document = PublicMetadataPath));
end;

function TMCPIdHTTPServer.IsProtectedResourceMetadataPath(const Document: string): Boolean;
begin
  var Endpoint := DEFAULT_ENDPOINT;
  if Assigned(FSettings) then
    Endpoint := FSettings.Endpoint;
  const IsPublicPath = IsPublicResourceMetadataPath(Document);

  Result := ((Document = TMCPProtectedResourceMetadata.WELL_KNOWN_PATH) or
             (Document = TMCPProtectedResourceMetadata.WELL_KNOWN_PATH + Endpoint) or
             IsPublicPath);
end;

function TMCPIdHTTPServer.ResourceUri: string;
begin
  Result := '';
  if Assigned(FSettings) then
    Result := FSettings.ResourceUri.Trim;
  const HasResult = (Result <> '');
  if HasResult then
    Exit;

  Result := Format('%s://%s:%d%s', [FSettings.Protocol.ToLower, FSettings.Host.ToLower, FPort, FSettings.Endpoint]);
end;

function TMCPIdHTTPServer.ResourceMetadataUrl: string;
begin
  Result := '';
  if not Assigned(FSettings) or (Length(FSettings.AuthorizationServerList) = 0) then
    Exit;

  const ExplicitMetadataUrl = FSettings.ResourceMetadataUrl.Trim;
  const HasExplicitMetadataUrl = (ExplicitMetadataUrl <> '');
  if HasExplicitMetadataUrl then
    Exit(ExplicitMetadataUrl);

  const PublicResourceUri = ConfiguredResourceUri;
  const PublicMetadataUrl = TMCPProtectedResourceMetadata.UrlFor(PublicResourceUri);
  const HasPublicMetadataUrl = (PublicMetadataUrl <> '');
  if HasPublicMetadataUrl then
    Exit(PublicMetadataUrl);

  Result := Format('%s://%s:%d%s%s', [FSettings.Protocol.ToLower, FSettings.Host.ToLower, FPort,
    TMCPProtectedResourceMetadata.WELL_KNOWN_PATH, FSettings.Endpoint]);
end;

procedure TMCPIdHTTPServer.HandleProtectedResourceMetadata(ResponseInfo: TIdHTTPResponseInfo);
begin
  var Metadata := TMCPProtectedResourceMetadata.Build(ResourceUri, FSettings.ServerName,
    FSettings.AuthorizationServerList, FSettings.ScopesSupportedList);
  try
    ResponseInfo.CustomHeaders.Values['Cache-Control'] := METADATA_CACHE_CONTROL;
    SendJson(ResponseInfo, HTTP_STATUS_OK, Metadata.ToJSON);
  finally
    Metadata.Free;
  end;
end;

procedure TMCPIdHTTPServer.SendChallenge(ResponseInfo: TIdHTTPResponseInfo; Status: Integer;
  const Challenge: TMCPAuthChallenge; const Message: string);
begin
  ResponseInfo.CustomHeaders.Values[HEADER_WWW_AUTHENTICATE] := TMCPBearerChallenge.Build(ResourceMetadataUrl, Challenge);
  SendJsonRpcError(ResponseInfo, Status, JSONRPC_INVALID_REQUEST, Message);
end;

function TMCPIdHTTPServer.IsBearerHeader(const AuthorizationHeader: string): Boolean;
begin
  Result := (AuthorizationHeader.StartsWith(BEARER_PREFIX, True) and
             (AuthorizationHeader.Length > BEARER_PREFIX.Length));
end;

function TMCPIdHTTPServer.TryAuthenticate(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
  out Principal: TMCPPrincipal): Boolean;
begin
  Principal := TMCPPrincipal.None;
  Result := False;

  const Header = HeaderValue(RequestInfo.RawHeaders, HEADER_AUTHORIZATION);
  const IsMissing = (Header = '');
  if IsMissing then
  begin
    SendChallenge(ResponseInfo, HTTP_UNAUTHORIZED, TMCPAuthChallenge.None, 'Authorization required');
    Exit;
  end;

  if not IsBearerHeader(Header) then
  begin
    SendChallenge(ResponseInfo, HTTP_STATUS_BAD_REQUEST,
      TMCPAuthChallenge.InvalidRequest('Only the Bearer scheme is supported'), 'Malformed Authorization header');
    Exit;
  end;

  const Token = Header.Substring(BEARER_PREFIX.Length).Trim;
  const Outcome = FAuthorizer.Authorize(Token, RequestInfo.Command, RequestInfo.Document);
  Principal := Outcome.Principal;
  case Outcome.Decision of
    TMCPAuthDecision.Allow:
      Result := True;
    TMCPAuthDecision.Unauthorized:
      SendChallenge(ResponseInfo, HTTP_UNAUTHORIZED, Outcome.Challenge, 'Unauthorized');
    TMCPAuthDecision.Forbidden:
      SendChallenge(ResponseInfo, HTTP_FORBIDDEN, Outcome.Challenge, 'Forbidden');
    TMCPAuthDecision.BadRequest:
      SendChallenge(ResponseInfo, HTTP_STATUS_BAD_REQUEST, Outcome.Challenge, 'Malformed authorization request');
  else
    SendChallenge(ResponseInfo, HTTP_UNAUTHORIZED, Outcome.Challenge, 'Unauthorized');
  end;
end;

function TMCPIdHTTPServer.BuildTransportHints(RequestInfo: TIdHTTPRequestInfo): TMCPTransportHints;
begin
  Result := TMCPTransportHints.ForHttp(
    HeaderPresent(RequestInfo.RawHeaders, MCP_HEADER_PROTOCOL_VERSION), HeaderValue(RequestInfo.RawHeaders, MCP_HEADER_PROTOCOL_VERSION));
  Result.HasMethodHeader := HeaderPresent(RequestInfo.RawHeaders, MCP_HEADER_METHOD);
  Result.MethodHeader := HeaderValue(RequestInfo.RawHeaders, MCP_HEADER_METHOD);
  Result.HasNameHeader := HeaderPresent(RequestInfo.RawHeaders, MCP_HEADER_NAME);
  Result.NameHeader := HeaderValue(RequestInfo.RawHeaders, MCP_HEADER_NAME);
  Result.ClientAddress := FClientAddressResolver.Resolve(RequestInfo.RemoteIP, ForwardedFor(RequestInfo));
end;

// A proxy may add a header line of its own instead of extending the one it got.
function TMCPIdHTTPServer.ForwardedFor(RequestInfo: TIdHTTPRequestInfo): string;
begin
  const Lines = TStringList.Create;
  try
    RequestInfo.RawHeaders.Extract(HEADER_FORWARDED_FOR, Lines);
    Result := string.Join(',', Lines.ToStringArray);
  finally
    Lines.Free;
  end;
end;

procedure TMCPIdHTTPServer.EchoLegacySessionId(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo);
begin
  var SessionId := HeaderValue(RequestInfo.RawHeaders, MCP_HEADER_SESSION_ID);
  if (SessionId <> '') and TMCPHeaderValue.IsHeaderSafe(SessionId) and not SessionId.Contains(' ') then
    ResponseInfo.CustomHeaders.Values[MCP_HEADER_SESSION_ID] := SessionId;
end;

procedure TMCPIdHTTPServer.HandlePostRequest(Context: TIdContext; RequestInfo: TIdHTTPRequestInfo;
  ResponseInfo: TIdHTTPResponseInfo; const Principal: TMCPPrincipal);
begin
  const RequestBody = ReadBody(RequestInfo);
  if not IsBodyWithinLimits(RequestInfo, ResponseInfo, RequestBody) then
    Exit;
  TLogger.DebugJson('Request', RequestBody);

  const AcceptsEventStream = TMCPAcceptHeader.Accepts(HeaderValue(RequestInfo.RawHeaders, HEADER_ACCEPT), MEDIA_TYPE_EVENT_STREAM);
  var Hints := BuildTransportHints(RequestInfo);
  Hints.Principal := Principal.Subject;
  Hints.Scopes := Principal.Scopes;

  var Stream: TMCPHttpResponseStream := nil;
  var StreamRef: IMCPMessageSink := nil;
  if AcceptsEventStream then
  begin
    Stream := TMCPHttpResponseStream.Create(Context, ResponseInfo);
    StreamRef := Stream;
    Hints.Sink := Stream;
    Hints.Tracker := Stream;
  end;

  var Outcome: TMCPProcessResult;
  const Message = TJSONObject.ParseJSONValue(RequestBody);
  try
    Outcome := FJsonRpcProcessor.ProcessRequestEx(Message, Hints);
  finally
    Message.Free;
  end;

  const IsStreamed = (Assigned(Stream) and Stream.Opened);
  if IsStreamed then
  begin
    TLogger.DebugJson('Response (streamed)', Outcome.Body);
    Stream.Finish(Outcome.Body);
    Exit;
  end;

  SendOutcome(RequestInfo, ResponseInfo, Outcome, AcceptsEventStream);
end;

function TMCPIdHTTPServer.MaxJsonDepth: Integer;
begin
  Result := TMCPSettings.DEFAULT_MAX_JSON_DEPTH;
  if Assigned(FSettings) then
    Result := FSettings.MaxJsonDepth;
end;

function TMCPIdHTTPServer.ReadBody(RequestInfo: TIdHTTPRequestInfo): string;
begin
  Result := '';
  const HasBody = (Assigned(RequestInfo.PostStream) and (RequestInfo.PostStream.Size > 0));
  if not HasBody then
    Exit;

  RequestInfo.PostStream.Position := 0;
  Result := ReadStringFromStream(RequestInfo.PostStream, -1, IndyTextEncoding_UTF8);
end;

function TMCPIdHTTPServer.IsBodyWithinLimits(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
  const Body: string): Boolean;
begin
  const Limit = MaxBodyBytes;
  const ReceivedBody = RequestInfo.PostStream;
  const IsTooLarge = ((ReceivedBody is TMCPRequestBody) and TMCPRequestBody(ReceivedBody).IsOverLimit);
  if IsTooLarge then
  begin
    SendJsonRpcError(ResponseInfo, HTTP_PAYLOAD_TOO_LARGE, JSONRPC_INVALID_REQUEST,
      Format('Request body exceeds %d bytes', [Limit]));
    Exit(False);
  end;

  const Depth = MaxJsonDepth;
  const IsTooDeep = (TMCPJsonLimits.NestingDepth(Body) > Depth);
  if IsTooDeep then
  begin
    SendJsonRpcError(ResponseInfo, HTTP_STATUS_BAD_REQUEST, JSONRPC_PARSE_ERROR,
      Format('JSON nesting exceeds %d levels', [Depth]));
    Exit(False);
  end;
  Result := True;
end;

procedure TMCPIdHTTPServer.SendOutcome(RequestInfo: TIdHTTPRequestInfo; ResponseInfo: TIdHTTPResponseInfo;
  const Outcome: TMCPProcessResult; const AcceptsEventStream: Boolean);
begin
  if Outcome.Era = TMCPProtocolEra.Legacy then
    EchoLegacySessionId(RequestInfo, ResponseInfo);
  const HasRequiredScope = (Outcome.RequiredScope <> '');
  if HasRequiredScope then
    ResponseInfo.CustomHeaders.Values[HEADER_WWW_AUTHENTICATE] :=
      TMCPBearerChallenge.Build(ResourceMetadataUrl, TMCPAuthChallenge.InsufficientScope(Outcome.RequiredScope));

  const IsEmpty = (Outcome.Body = '');
  if IsEmpty then
  begin
    SendEmpty(ResponseInfo, Outcome.HttpStatus);
    Exit;
  end;

  TLogger.DebugJson('Response', Outcome.Body);

  const AsEventStream = ((Outcome.HttpStatus = HTTP_STATUS_OK) and AcceptsEventStream);
  if AsEventStream then
    SendSse(ResponseInfo, Outcome.Body)
  else
    SendJson(ResponseInfo, Outcome.HttpStatus, Outcome.Body);
end;

procedure TMCPIdHTTPServer.SendEmpty(ResponseInfo: TIdHTTPResponseInfo; Status: Integer);
begin
  ResponseInfo.ResponseNo := Status;
  ResponseInfo.ContentStream := TMemoryStream.Create;
  ResponseInfo.FreeContentStream := True;
end;

procedure TMCPIdHTTPServer.SendJson(ResponseInfo: TIdHTTPResponseInfo; Status: Integer; const Body: string);
begin
  ResponseInfo.ResponseNo := Status;
  ResponseInfo.ContentType := MEDIA_TYPE_JSON;
  ResponseInfo.ContentStream := TStringStream.Create(Body, TEncoding.UTF8);
  ResponseInfo.FreeContentStream := True;
end;

procedure TMCPIdHTTPServer.SendSse(ResponseInfo: TIdHTTPResponseInfo; const Body: string);
begin
  ResponseInfo.ResponseNo := HTTP_STATUS_OK;
  ResponseInfo.ContentType := MEDIA_TYPE_EVENT_STREAM;
  ResponseInfo.CharSet := CHARSET_UTF8;
  ResponseInfo.CustomHeaders.Values['Cache-Control'] := 'no-cache';
  ResponseInfo.CustomHeaders.Values['X-Accel-Buffering'] := 'no';
  ResponseInfo.ContentStream := TStringStream.Create(TMCPHttpResponseStream.EventText(Body), TEncoding.UTF8);
  ResponseInfo.FreeContentStream := True;
end;

procedure TMCPIdHTTPServer.SendJsonRpcError(ResponseInfo: TIdHTTPResponseInfo; Status, Code: Integer; const Message: string);
begin
  var Response := TJSONObject.Create;
  try
    Response.AddPair(MCP_KEY_JSONRPC, '2.0');
    var Error := TJSONObject.Create;
    Response.AddPair(MCP_KEY_ERROR, Error);
    Error.AddPair('code', TJSONNumber.Create(Code));
    Error.AddPair('message', Message);
    SendJson(ResponseInfo, Status, Response.ToJSON);
  finally
    Response.Free;
  end;
end;

procedure TMCPIdHTTPServer.SendMethodNotAllowed(ResponseInfo: TIdHTTPResponseInfo);
begin
  ResponseInfo.CustomHeaders.Values['Allow'] := ALLOW_HEADER;
  SendEmpty(ResponseInfo, HTTP_METHOD_NOT_ALLOWED);
end;

end.
