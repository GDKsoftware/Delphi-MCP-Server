unit MCPServer.ClientAddress;

interface

uses
  MCPServer.IpNetwork;

type
  // Finds the address of the client behind the proxies that the configuration names. Anyone can
  // send an X-Forwarded-For header, so it only counts when the connection comes from one of those
  // proxies, and only as far as such proxies wrote it: every proxy adds the address it saw at the
  // end, so the list is read from the end, and the first address that is no trusted proxy is the
  // client. What stands before it may be made up and is ignored.
  TMCPClientAddressResolver = class
  private
    FTrustedProxies: TArray<TMCPIpNetwork>;

    function IsTrustedProxy(const Address: string): Boolean;

  public
    constructor Create(const TrustedProxies: TArray<string>);

    function Resolve(const PeerAddress: string; const ForwardedFor: string): string;
  end;

implementation

uses
  System.SysUtils,
  MCPServer.Errors;

const
  MESSAGE_INVALID_PROXY = '[Security] TrustedProxies: "%s" is not an IP address or a CIDR range';

{ TMCPClientAddressResolver }

constructor TMCPClientAddressResolver.Create(const TrustedProxies: TArray<string>);
begin
  inherited Create;
  for var TrustedProxy in TrustedProxies do
  begin
    var Network: TMCPIpNetwork;
    const IsNetwork = TMCPIpNetwork.TryParse(TrustedProxy, Network);
    if not IsNetwork then
      raise EMCPConfigurationError.CreateFmt(MESSAGE_INVALID_PROXY, [TrustedProxy]);

    FTrustedProxies := FTrustedProxies + [Network];
  end;
end;

function TMCPClientAddressResolver.Resolve(const PeerAddress: string; const ForwardedFor: string): string;
begin
  Result := PeerAddress;

  const Forwarded = ForwardedFor.Split([',']);
  for var Index := High(Forwarded) downto 0 do
  begin
    if not IsTrustedProxy(Result) then
      Exit;

    const Candidate = Forwarded[Index].Trim;
    var Address: TMCPIpAddress;
    const IsAddress = TMCPIpAddress.TryParse(Candidate, Address);
    if not IsAddress then
      Exit;

    Result := Candidate;
  end;
end;

function TMCPClientAddressResolver.IsTrustedProxy(const Address: string): Boolean;
begin
  var Parsed: TMCPIpAddress;
  const IsAddress = TMCPIpAddress.TryParse(Address, Parsed);
  if not IsAddress then
    Exit(False);

  for var TrustedProxy in FTrustedProxies do
  begin
    if TrustedProxy.Contains(Parsed) then
      Exit(True);
  end;

  Result := False;
end;

end.
