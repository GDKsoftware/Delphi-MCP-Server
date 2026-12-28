unit MCPServer.Tests.HttpRequestBody;

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  MCPServer.HttpRequestBody;

type
  [TestFixture]
  TMCPRequestBodyTests = class
  private
    FBody: TMCPRequestBody;
    procedure Receive(const ByteCount: Integer);
    function StoredBytes: Int64;

  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    [Test]
    procedure BodyWithinTheStoreLimit_IsKept;

    [Test]
    procedure BodyOfExactlyTheStoreLimit_IsKept;

    [Test]
    procedure BodyPastTheStoreLimit_KeepsNothing;

    [Test]
    procedure BodyOfExactlyTheReadLimit_IsAccepted;

    [Test]
    procedure BodyPastTheReadLimit_IsAbandoned;

    [Test]
    procedure AnnouncedSize_ReservesNothing;

    [Test]
    procedure SmallerSize_Truncates;

    [Test]
    procedure KeptBody_ReadsBackFromTheStart;
  end;

implementation

const
  STORE_LIMIT = 16;
  READ_LIMIT = 32;
  ANNOUNCED_BYTES = 64 * 1024 * 1024;
  FILLER: Byte = Ord('x');

{ TMCPRequestBodyTests }

procedure TMCPRequestBodyTests.Setup;
begin
  FBody := TMCPRequestBody.Create(STORE_LIMIT, READ_LIMIT);
end;

procedure TMCPRequestBodyTests.TearDown;
begin
  FBody.Free;
end;

procedure TMCPRequestBodyTests.Receive(const ByteCount: Integer);
begin
  var Bytes: TBytes;
  SetLength(Bytes, ByteCount);
  FillChar(Bytes[0], ByteCount, FILLER);

  FBody.WriteBuffer(Bytes[0], ByteCount);
end;

function TMCPRequestBodyTests.StoredBytes: Int64;
begin
  Result := FBody.Seek(0, soEnd);
end;

procedure TMCPRequestBodyTests.BodyWithinTheStoreLimit_IsKept;
begin
  Receive(STORE_LIMIT - 1);

  Assert.IsFalse(FBody.IsOverLimit);
  Assert.AreEqual(Int64(STORE_LIMIT - 1), StoredBytes);
end;

procedure TMCPRequestBodyTests.BodyOfExactlyTheStoreLimit_IsKept;
begin
  Receive(STORE_LIMIT);

  Assert.IsFalse(FBody.IsOverLimit);
  Assert.AreEqual(Int64(STORE_LIMIT), StoredBytes);
end;

procedure TMCPRequestBodyTests.BodyPastTheStoreLimit_KeepsNothing;
begin
  Receive(STORE_LIMIT);
  Receive(1);

  Assert.IsTrue(FBody.IsOverLimit);
  Assert.AreEqual(Int64(0), StoredBytes);
end;

procedure TMCPRequestBodyTests.BodyOfExactlyTheReadLimit_IsAccepted;
begin
  Receive(STORE_LIMIT);
  Receive(READ_LIMIT - STORE_LIMIT);

  Assert.IsTrue(FBody.IsOverLimit);
  Assert.AreEqual(Int64(0), StoredBytes);
end;

procedure TMCPRequestBodyTests.BodyPastTheReadLimit_IsAbandoned;
begin
  Receive(READ_LIMIT);

  Assert.WillRaise(
    procedure
    begin
      Receive(1);
    end,
    EMCPRequestBodyAbandoned);
  Assert.AreEqual(Int64(0), StoredBytes);
end;

procedure TMCPRequestBodyTests.AnnouncedSize_ReservesNothing;
begin
  FBody.Size := ANNOUNCED_BYTES;

  Assert.AreEqual(Int64(0), StoredBytes);
  Assert.IsFalse(FBody.IsOverLimit);
end;

procedure TMCPRequestBodyTests.SmallerSize_Truncates;
begin
  Receive(STORE_LIMIT);

  FBody.Size := STORE_LIMIT - 4;

  Assert.AreEqual(Int64(STORE_LIMIT - 4), StoredBytes);
end;

procedure TMCPRequestBodyTests.KeptBody_ReadsBackFromTheStart;
begin
  Receive(STORE_LIMIT);
  FBody.Position := 0;

  var Bytes: TBytes;
  SetLength(Bytes, STORE_LIMIT);
  const BytesRead = FBody.Read(Bytes[0], STORE_LIMIT);

  Assert.AreEqual<Int64>(STORE_LIMIT, BytesRead);
  Assert.AreEqual(FILLER, Bytes[STORE_LIMIT - 1]);
end;

end.
