unit MCPServer.Tests.IpNetwork;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TIpNetworkTests = class
  public
    [Test]
    [TestCase('IPv4',             '192.0.2.1,192.0.2.1,True')]
    [TestCase('Other IPv4',       '192.0.2.1,192.0.2.2,False')]
    [TestCase('Inside /8',        '10.0.0.0/8,10.255.1.2,True')]
    [TestCase('Outside /8',       '10.0.0.0/8,11.0.0.1,False')]
    [TestCase('Last of /21',      '192.0.8.0/21,192.0.15.255,True')]
    [TestCase('Past /21',         '192.0.8.0/21,192.0.16.0,False')]
    [TestCase('Host bits set',    '192.0.9.7/21,192.0.8.1,True')]
    [TestCase('Everything',       '0.0.0.0/0,203.0.113.9,True')]
    [TestCase('IPv6',             '2001:db8::1,2001:0db8:0:0:0:0:0:1,True')]
    [TestCase('Inside /32',       '2001:db8::/32,2001:db8:ffff::9,True')]
    [TestCase('Outside /32',      '2001:db8::/32,2001:db9::1,False')]
    [TestCase('Loopback',         '::1,::1,True')]
    [TestCase('Zone',             'fe80::/10,fe80::1%eth0,True')]
    [TestCase('Mapped IPv4',      '127.0.0.1,::ffff:127.0.0.1,True')]
    [TestCase('Other family',     '0.0.0.0/0,::1,False')]
    procedure Contains_Address_ComparesThePrefix(const NetworkText: string; const AddressText: string; const Expected: Boolean);

    [Test]
    [TestCase('Empty',            '')]
    [TestCase('Host name',        'localhost')]
    [TestCase('Three parts',      '192.0.2')]
    [TestCase('Octet too high',   '192.0.2.256')]
    [TestCase('Hexadecimal',      '0x7f.0.0.1')]
    [TestCase('With port',        '192.0.2.1:80')]
    [TestCase('IPv6 too long',    '1:2:3:4:5:6:7:8:9')]
    [TestCase('Prefix too long',  '192.0.2.0/33')]
    [TestCase('Negative prefix',  '192.0.2.0/-1')]
    [TestCase('Prefix no number', '192.0.2.0/x')]
    [TestCase('Two prefixes',     '192.0.2.0/8/8')]
    procedure TryParse_NoNetwork_ReturnsFalse(const Text: string);
  end;

implementation

uses
  MCPServer.IpNetwork;

{ TIpNetworkTests }

procedure TIpNetworkTests.Contains_Address_ComparesThePrefix(const NetworkText: string; const AddressText: string; const Expected: Boolean);
begin
  var Network: TMCPIpNetwork;
  var Address: TMCPIpAddress;
  Assert.IsTrue(TMCPIpNetwork.TryParse(NetworkText, Network));
  Assert.IsTrue(TMCPIpAddress.TryParse(AddressText, Address));

  const Actual = Network.Contains(Address);

  Assert.AreEqual(Expected, Actual);
end;

procedure TIpNetworkTests.TryParse_NoNetwork_ReturnsFalse(const Text: string);
begin
  var Network: TMCPIpNetwork;

  const Actual = TMCPIpNetwork.TryParse(Text, Network);

  Assert.IsFalse(Actual);
end;

end.
