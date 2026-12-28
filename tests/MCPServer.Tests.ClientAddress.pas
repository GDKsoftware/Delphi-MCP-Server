unit MCPServer.Tests.ClientAddress;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TClientAddressTests = class
  public
    [Test]
    [TestCase('No proxy trusted',           '#127.0.0.1#203.0.113.9#127.0.0.1', '#')]
    [TestCase('No header',                  '127.0.0.1#127.0.0.1##127.0.0.1', '#')]
    [TestCase('Trusted proxy',              '127.0.0.1#127.0.0.1#203.0.113.9#203.0.113.9', '#')]
    [TestCase('Peer is no trusted proxy',   '127.0.0.1#198.51.100.4#203.0.113.9#198.51.100.4', '#')]
    [TestCase('Client made up an address',  '127.0.0.1#127.0.0.1#10.1.1.1, 203.0.113.9#203.0.113.9', '#')]
    [TestCase('Client claims to be proxy',  '127.0.0.1#127.0.0.1#127.0.0.1, 203.0.113.9#203.0.113.9', '#')]
    [TestCase('Two trusted proxies',        '127.0.0.1 10.0.0.0/8#127.0.0.1#203.0.113.9, 10.1.1.1#203.0.113.9', '#')]
    [TestCase('Only trusted addresses',     '127.0.0.1 10.0.0.0/8#127.0.0.1#10.1.1.2, 10.1.1.1#10.1.1.2', '#')]
    [TestCase('No address in the header',   '127.0.0.1#127.0.0.1#unknown#127.0.0.1', '#')]
    [TestCase('Garbage behind a proxy',     '127.0.0.1 10.0.0.0/8#127.0.0.1#203.0.113.9, x, 10.1.1.1#10.1.1.1', '#')]
    [TestCase('IPv6 client',                '::1#::1#2001:db8::7#2001:db8::7', '#')]
    procedure Resolve_Connection_ReadsTheHeaderOnlyFromTrustedProxies(const TrustedProxies: string; const PeerAddress: string; const ForwardedFor: string; const Expected: string);

    [Test]
    procedure Create_InvalidProxy_RaisesConfigurationError;
  end;

implementation

uses
  System.SysUtils,
  MCPServer.Errors,
  MCPServer.ClientAddress;

{ TClientAddressTests }

procedure TClientAddressTests.Resolve_Connection_ReadsTheHeaderOnlyFromTrustedProxies(const TrustedProxies: string; const PeerAddress: string; const ForwardedFor: string; const Expected: string);
begin
  const Proxies  = TrustedProxies.Split([' '], TStringSplitOptions.ExcludeEmpty);
  const Resolver = TMCPClientAddressResolver.Create(Proxies);
  try
    const Actual = Resolver.Resolve(PeerAddress, ForwardedFor);

    Assert.AreEqual(Expected, Actual);
  finally
    Resolver.Free;
  end;
end;

procedure TClientAddressTests.Create_InvalidProxy_RaisesConfigurationError;
begin
  Assert.WillRaise(
    procedure
    begin
      TMCPClientAddressResolver.Create(['localhost']).Free;
    end,
    EMCPConfigurationError);
end;

end.
