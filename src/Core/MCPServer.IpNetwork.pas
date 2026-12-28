unit MCPServer.IpNetwork;

interface

uses
  System.SysUtils;

type
  // An IPv4 or IPv6 address as its bytes: 4 or 16 of them. An IPv4 address that a dual-stack
  // socket writes as IPv6 (::ffff:192.0.2.1) is read as the IPv4 address it is.
  TMCPIpAddress = record
  private
    FBytes: TBytes;

    class function TryParseIPv4(const Text: string; out Bytes: TBytes): Boolean; static;
    class function TryParseIPv6(const Text: string; out Bytes: TBytes): Boolean; static;
    class function UnwrapMappedIPv4(const Bytes: TBytes): TBytes; static;

  public
    class function TryParse(const Text: string; out Address: TMCPIpAddress): Boolean; static;

    function IsIPv6: Boolean;

    property Bytes: TBytes read FBytes;
  end;

  // A range of addresses in CIDR notation, or one address.
  TMCPIpNetwork = record
  private
    FAddress: TMCPIpAddress;
    FPrefixLength: Integer;

  public
    class function TryParse(const Text: string; out Network: TMCPIpNetwork): Boolean; static;

    function Contains(const Address: TMCPIpAddress): Boolean;
  end;

implementation

uses
  IdGlobal;

const
  IPV4_LENGTH          = 4;
  IPV6_LENGTH          = 16;
  MAPPED_PREFIX_LENGTH = 12;
  BITS_PER_BYTE        = 8;
  PREFIX_SEPARATOR     = '/';
  ZONE_SEPARATOR       = '%';

{ TMCPIpAddress }

class function TMCPIpAddress.TryParse(const Text: string; out Address: TMCPIpAddress): Boolean;
begin
  Address := Default(TMCPIpAddress);

  const Trimmed = Text.Trim;
  Result := TryParseIPv4(Trimmed, Address.FBytes) or TryParseIPv6(Trimmed, Address.FBytes);
end;

class function TMCPIpAddress.TryParseIPv4(const Text: string; out Bytes: TBytes): Boolean;
begin
  Bytes := nil;

  const Parts         = Text.Split(['.']);
  const HasFourParts  = (Length(Parts) = IPV4_LENGTH);
  if not HasFourParts then
    Exit(False);

  var Parsed: TBytes := nil;
  for var Part in Parts do
  begin
    const HasLength = ((Part.Length >= 1) and (Part.Length <= 3));
    if not HasLength then
      Exit(False);

    for var Character in Part do
    begin
      const IsDigit = CharInSet(Character, ['0'..'9']);
      if not IsDigit then
        Exit(False);
    end;

    const Number  = Part.ToInteger;
    const IsOctet = (Number <= High(Byte));
    if not IsOctet then
      Exit(False);

    Parsed := Parsed + [Byte(Number)];
  end;

  Bytes  := Parsed;
  Result := True;
end;

class function TMCPIpAddress.TryParseIPv6(const Text: string; out Bytes: TBytes): Boolean;
begin
  Bytes := nil;

  const ZoneIndex = Text.IndexOf(ZONE_SEPARATOR);
  const HasZone   = (ZoneIndex >= 0);
  var WithoutZone := Text;
  if HasZone then
    WithoutZone := Text.Substring(0, ZoneIndex);

  const Canonical = MakeCanonicalIPv6Address(WithoutZone);
  if Canonical.IsEmpty then
    Exit(False);

  var Groups: TIdIPv6Address;
  var HasError := False;
  IPv6ToIdIPv6Address(Canonical, Groups, HasError);
  if HasError then
    Exit(False);

  var Parsed: TBytes := nil;
  for var Group in Groups do
  begin
    Parsed := Parsed + [Byte(Group shr BITS_PER_BYTE), Byte(Group and High(Byte))];
  end;

  Bytes  := UnwrapMappedIPv4(Parsed);
  Result := True;
end;

class function TMCPIpAddress.UnwrapMappedIPv4(const Bytes: TBytes): TBytes;
const
  MAPPED_PREFIX: array[0..MAPPED_PREFIX_LENGTH - 1] of Byte = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, $FF, $FF);
begin
  const IsMapped = CompareMem(@Bytes[0], @MAPPED_PREFIX[0], MAPPED_PREFIX_LENGTH);
  if IsMapped then
    Result := Copy(Bytes, MAPPED_PREFIX_LENGTH, IPV4_LENGTH)
  else
    Result := Bytes;
end;

function TMCPIpAddress.IsIPv6: Boolean;
begin
  Result := (Length(FBytes) = IPV6_LENGTH);
end;

{ TMCPIpNetwork }

class function TMCPIpNetwork.TryParse(const Text: string; out Network: TMCPIpNetwork): Boolean;
begin
  Network := Default(TMCPIpNetwork);

  const Parts     = Text.Split([PREFIX_SEPARATOR]);
  const PartCount = Length(Parts);
  const IsShaped  = ((PartCount = 1) or (PartCount = 2));
  if not IsShaped then
    Exit(False);

  const IsAddress = TMCPIpAddress.TryParse(Parts[0], Network.FAddress);
  if not IsAddress then
    Exit(False);

  const AddressLength = Integer(Length(Network.FAddress.Bytes)) * BITS_PER_BYTE;
  Network.FPrefixLength := AddressLength;

  const HasPrefix = (PartCount = 2);
  if not HasPrefix then
    Exit(True);

  const IsNumber = TryStrToInt(Parts[1].Trim, Network.FPrefixLength);
  Result := (IsNumber and (Network.FPrefixLength >= 0) and (Network.FPrefixLength <= AddressLength));
end;

function TMCPIpNetwork.Contains(const Address: TMCPIpAddress): Boolean;
begin
  const IsSameFamily = (Length(Address.Bytes) = Length(FAddress.Bytes));
  if not IsSameFamily then
    Exit(False);

  const WholeBytes    = FPrefixLength div BITS_PER_BYTE;
  const RemainingBits = FPrefixLength mod BITS_PER_BYTE;
  for var Index := 0 to WholeBytes - 1 do
  begin
    const IsSameByte = (Address.Bytes[Index] = FAddress.Bytes[Index]);
    if not IsSameByte then
      Exit(False);
  end;

  const EndsOnByte = (RemainingBits = 0);
  if EndsOnByte then
    Exit(True);

  const Shift     = BITS_PER_BYTE - RemainingBits;
  const Asked     = (Address.Bytes[WholeBytes] shr Shift);
  const Available = (FAddress.Bytes[WholeBytes] shr Shift);
  Result := (Asked = Available);
end;

end.
