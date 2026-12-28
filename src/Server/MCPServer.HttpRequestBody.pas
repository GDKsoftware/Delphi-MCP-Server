unit MCPServer.HttpRequestBody;

interface

uses
  System.SysUtils,
  System.Classes;

type
  EMCPRequestBodyAbandoned = class(Exception);

  TMCPRequestBody = class(TStream)
  strict private
    FStoreLimit: Int64;
    FReadLimit: Int64;
    FReceived: Int64;
    FStored: TMemoryStream;

  protected
    procedure SetSize(const NewSize: Int64); override;

  public
    constructor Create(const StoreLimit: Int64; const ReadLimit: Int64);
    destructor Destroy; override;

    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;

    function IsOverLimit: Boolean;
  end;

implementation

const
  MESSAGE_ABANDONED = 'The request body continues past %d bytes';

{ TMCPRequestBody }

constructor TMCPRequestBody.Create(const StoreLimit: Int64; const ReadLimit: Int64);
begin
  inherited Create;

  FStoreLimit := StoreLimit;
  FReadLimit  := ReadLimit;
  FStored     := TMemoryStream.Create;
end;

destructor TMCPRequestBody.Destroy;
begin
  FStored.Free;
  inherited;
end;

function TMCPRequestBody.Read(var Buffer; Count: Longint): Longint;
begin
  Result := FStored.Read(Buffer, Count);
end;

function TMCPRequestBody.Write(const Buffer; Count: Longint): Longint;
begin
  const Received = FReceived + Count;
  const ContinuesPastReadLimit = (Received > FReadLimit);
  if ContinuesPastReadLimit then
    raise EMCPRequestBodyAbandoned.CreateFmt(MESSAGE_ABANDONED, [FReadLimit]);

  FReceived := Received;
  Result    := Count;

  if IsOverLimit then
    FStored.Clear
  else
    FStored.WriteBuffer(Buffer, Count);
end;

function TMCPRequestBody.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  Result := FStored.Seek(Offset, Origin);
end;

// The HTTP server sizes the stream to the announced length before it reads the
// body. Only a shrink is applied, so memory follows the bytes that arrived.
procedure TMCPRequestBody.SetSize(const NewSize: Int64);
begin
  const Shrinks = (NewSize < FStored.Size);
  if Shrinks then
    FStored.Size := NewSize;
end;

function TMCPRequestBody.IsOverLimit: Boolean;
begin
  Result := (FReceived > FStoreLimit);
end;

end.
