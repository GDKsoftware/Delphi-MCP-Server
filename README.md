# Delphi MCP Server

![Delphi](https://img.shields.io/badge/Delphi-11%2B-red)
![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux-lightgrey)
![License](https://img.shields.io/badge/license-MIT-blue)
![MCP](https://img.shields.io/badge/MCP-2026--07--28%20(dual--era)-green)

A Model Context Protocol (MCP) server implementation in Delphi, designed to integrate with Claude Code, Codex, and other MCP-compatible clients for AI-powered Delphi development workflows.

## Table of Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [Transport Modes](#transport-modes)
- [Protocol Versions and Dual-Era Behaviour](#protocol-versions-and-dual-era-behaviour)
- [Using as a Library](#using-as-a-library)
- [Integration with Claude Code](#integration-with-claude-code)
- [Integration with Codex](#integration-with-codex)
- [Testing with MCP Inspector](#testing-with-mcp-inspector)
- [Available Example Tools](#available-example-tools)
- [Available Example Prompts](#available-example-prompts)
- [Available Example Resources](#available-example-resources)
- [Configuration](#configuration)
  - [Authentication](#authentication)
  - [Network and Security](#network-and-security)
- [License](#license)
- [Contributing](#contributing)
- [About GDK Software](#about-gdk-software)
- [Support](#support)
- [Commercial Support](#commercial-support)

## Features

- **Dual-era MCP**: Serves MCP 2026-07-28 (per-request `_meta`, `server/discover`) and the initialize-based revisions 2025-06-18 and 2025-11-25 on the same endpoint and the same stdio process; see [Protocol versions](#protocol-versions-and-dual-era-behaviour)
- **Dual Transport Support**: HTTP (Streamable HTTP with SSE) and STDIO (stdin/stdout)
- **Dual Response Mode**: Supports both JSON-RPC and Server-Sent Events in the same server
- **Tool System**: Extensible tool system with RTTI-based discovery and execution
- **Resource Management**: Modular resource system supporting various content types
- **Security**: `Origin` and `Host` validation against DNS rebinding on every request, loopback binding by default, CORS headers for browser clients, request size and nesting limits, opt-in bearer authentication with OAuth 2.1 resource-server discovery
- **Multi round-trip requests, streaming and subscriptions**: `InputRequiredResult` with signed `requestState`, progress and log notifications on the response stream, `subscriptions/listen` for change notifications
- **Native HTTP stack**: Indy HTTP server with keep-alive, no external runtime
- **Optional Parameters**: Support for optional tool parameters using custom attributes
- **Cross-Platform**: Supports Windows (Win32/Win64) and Linux (x64)

## Requirements

- Delphi 11 Alexandria or later. The source uses no language feature beyond inline variables (10.3) and no RTL unit newer than Delphi 11; development happens on Delphi 12 Athens, which is what the default project files target.
- Windows (Win32/Win64) or Linux (x64)
- No external dependencies (all required libraries included)

### Building with Delphi 11 Alexandria

`build.bat` and `build-tests.bat` compile the `.dpr` directly, so only `DELPHI_PATH` needs to point at your installation:

```bash
set DELPHI_PATH=C:\Program Files (x86)\Embarcadero\Studio\22.0
build.bat
```

For the IDE and for the Linux64 build, open `src/MCPServer.D11.dproj` (tests: `tests/MCPServerTests.D11.dproj`) instead of the Athens project files. They carry the same units and settings, write their output to a separate `D11` subdirectory, and exist because Alexandria will not load a `ProjectVersion 20.3` project file.

A server built with Alexandria writes every `/` in a JSON string as `\/`, the way its `System.JSON` escapes it. Both forms are valid JSON and a client reads the same value from them.

## Installation

### For Standalone Usage

1. Clone the repository:
```bash
git clone https://github.com/GDKsoftware/delphi-mcp-server.git
cd delphi-mcp-server
```

2. Build the project:

#### Windows Build
```bash
build.bat
```

Or specify configuration and platform:
```bash
build.bat Debug Win32
build.bat Release Win64
```

The script picks up the highest TaurusTLS version installed in the CatalogRepository of the Studio release that `DELPHI_PATH` points at. To build against a copy somewhere else, set `TAURUS_PATH` to its `Source` directory first:
```bash
set TAURUS_PATH=C:\path\to\TaurusTLS\Source
build.bat Release Win64
```

#### Linux Build

**Prerequisites:**
- Delphi Enterprise with Linux platform support
- PAServer running on Linux target machine
- Linux SDK configured in RAD Studio

From the batch file:
```bash
build.bat Release Linux64
```

Or from RAD Studio IDE:
1. Open MCPServer.dproj
2. Select Linux64 platform
3. Build

## Transport Modes

The server supports two transport modes:

### HTTP Transport (Default)

Start the server without arguments for HTTP transport with Server-Sent Events (SSE):

```bash
Win32\Debug\MCPServer.exe
```

The server will listen on `http://localhost:3000/mcp` by default (configurable via settings.ini).

**Use HTTP transport for:**
- Claude Code (SSE support)
- MCP Inspector
- Web-based clients
- Remote connections

### STDIO Transport

Start the server with `--stdio` flag for stdin/stdout communication:

```bash
Win32\Debug\MCPServer.exe --stdio
```

The server will:
- Read JSON-RPC messages from stdin, UTF-8, one per line, no byte-order mark
- Write JSON-RPC messages to stdout the same way
- Log diagnostic messages to stderr, never to stdout
- Answer `notifications/cancelled` by stopping the named request; it gets no response
- Send `notifications/progress` for a request that carries `_meta.progressToken`, before its response
- Exit within `[Server] MaxConcurrentRequests` worker threads' drain time (2 seconds by default) once stdin closes

**Use STDIO transport for:**
- Codex (OpenAI)
- Local MCP clients that use process spawning
- Automated testing and scripting

**Supported flag variants:** `--stdio`, `-stdio`, `/stdio`

By default requests are answered one at a time, in the order they arrive.
`[Server] MaxConcurrentRequests` in `settings.ini` raises the number of worker
threads for a client that issues concurrent requests over the same process; a
stdio server never writes `settings.ini` on its own, so this and the other
`[Server]` limits still need explicit configuration when they should differ
from the defaults.

A tool sees the request it is answering through `TMCPRequestContext.Current`:
`CheckCancelled` raises once the client cancels, `ReportProgress` sends a
`notifications/progress` when the request carries a progress token, and
`Log` sends a `notifications/message` when the request carries
`_meta.io.modelcontextprotocol/logLevel` and the message's level is at or
above it. See `test_tool_with_progress` and `test_logging_tool` in
`MCPServer.Tool.ContentSamples` for worked examples.

Over HTTP the same notifications reach the client on the response: when the
request accepts `text/event-stream` and a tool sends one, the response turns
into an SSE stream (chunked, `X-Accel-Buffering: no`) that carries the
notifications first and the JSON-RPC response as its last event. A request
that sends none is answered as before. A client that closes the stream
cancels the request: the server's next write to it fails and the tool sees
`IsCancelled`. That is the HTTP cancellation. A `notifications/cancelled`
naming the same request is answered `202` and dropped, because the tracker a
request consults is its own response stream and a notification always arrives
on a connection of its own; only over stdio, where every message shares one
channel, does the notification stop a running request.

### Change notifications (`subscriptions/listen`)

A modern client that wants to hear about changes opens a long-lived
`subscriptions/listen` request with a `notifications` filter
(`toolsListChanged`, `promptsListChanged`, `resourcesListChanged`,
`resourceSubscriptions`: a list of URIs). `TMCPSubscriptionsManager`
(`MCPServer.SubscriptionsManager`) answers with
`notifications/subscriptions/acknowledged` carrying the honoured filter and
keeps the stream open: over HTTP as an SSE response with a keep-alive comment
every 15 seconds, over stdio on a thread of its own so the worker threads stay
free. Every message on the subscription carries
`_meta.io.modelcontextprotocol/subscriptionId`, the JSON-RPC id of the
`subscriptions/listen` request. Closing the SSE stream, or sending
`notifications/cancelled` for that id over stdio, ends the subscription;
when the server stops (or stdin closes) it answers the request with a
completion result first.

Notifications are delivered synchronously on the thread that causes the
change, so a subscriber that stops reading can hold up that thread until its
socket buffer drains.

The server keeps at most `[Server] MaxSubscriptions` (64) subscriptions open;
a `subscriptions/listen` past that is answered `-32600` (HTTP `429`) and
succeeds again once another subscription ends.

Assign the manager as `ChangeNotifier` of the tools, prompts and resources
managers, as `MCPServer.dpr` does, and the `tools`, `prompts` and `resources`
capabilities announce `listChanged` (and `resources.subscribe`) to modern
clients. `AddTool`, `RemoveTool`, `AddPrompt`, `RemovePrompt`, `AddResource`,
`RemoveResource` and `AddResourceTemplate` then notify the subscribed clients,
and `TMCPResourcesManager.ResourceUpdated(Uri)` reports a changed resource to
the clients that subscribed to that URI. Without a `ChangeNotifier` nothing is
announced and nothing is sent.

## Protocol Versions and Dual-Era Behaviour

The server decides per request which protocol era it is speaking; nothing is negotiated per connection and no session is minted.

| Request | Era | Served as |
|---|---|---|
| `params._meta` with `io.modelcontextprotocol/protocolVersion` | modern | `2026-07-28`. `clientCapabilities` is required (`-32602`); an unknown revision gets `-32022` with the supported list; `initialize`, `ping`, `logging/setLevel` and `resources/subscribe` do not exist in this era (`-32601`). |
| `initialize` without modern `_meta` | legacy | The requested revision when it is `2025-06-18` or `2025-11-25`, otherwise `2025-11-25`. The result carries `capabilities` and `serverInfo` only. |
| `server/discover` without `_meta` | modern, malformed | `-32602` |
| Anything else | legacy | The revision negotiated by `initialize` on this stdio process, the `MCP-Protocol-Version` header on HTTP, or `2025-11-25` when nothing is known. |

Modern results carry `resultType`, `_meta.io.modelcontextprotocol/serverInfo` and, on `server/discover`, `tools/list`, `resources/list`, `resources/templates/list` and `resources/read`, the cache hints `ttlMs` and `cacheScope`. Legacy results are unchanged. Client responses (`result` or `error` without `method`) are ignored.

Legacy clients do not get the features that 2026-07-28 deprecates or removes. `logging/setLevel`, `resources/subscribe` and `resources/unsubscribe` answer `-32601`, and the `initialize` result does not announce `logging` or `resources.subscribe`. The server sends no requests to the client (`sampling/createMessage`, `elicitation/create`, `roots/list`), so a request whose tool, resource or prompt needs input from the client answers `-32603`. Modern clients get these through `_meta["io.modelcontextprotocol/logLevel"]`, `subscriptions/listen` and the multi round-trip requests described under [Asking the client for input](#asking-the-client-for-input-multi-round-trip-requests).

Over HTTP, modern requests must carry `MCP-Protocol-Version`, `Mcp-Method` and, for `tools/call`, `resources/read`, `prompts/get` and `tasks/*`, `Mcp-Name` (the tool or prompt name, the resource URI or the task id; Base64 sentinel encoding accepted); a missing or different header is `400` with `-32020`. Modern protocol errors get `400`, an unknown method `404`; legacy requests get `200` for every JSON-RPC error, except `400` for an unknown `MCP-Protocol-Version` header. Notifications get `202` with an empty body. Every 4xx to a modern request carries a JSON-RPC error body, so dual-era clients can tell a modern server from a legacy one.

Handlers can read the era, the negotiated revision and the client's declared capabilities through `TMCPRequestContext.Current` (`MCPServer.RequestContext`) or by implementing `IMCPCapabilityManagerEx`, and can raise `EMCPError` (`MCPServer.Errors`) to send a specific JSON-RPC error code.

`settings.ini` keys: `[Server] Title`, `Description`, `WebsiteUrl` and `Instructions` fill `serverInfo` and `instructions`; `[Protocol] LenientModernPing` answers `ping` in the modern era anyway, `DiscoverListsLegacyVersions` also lists the legacy revisions in `server/discover`, and `DiscoverTtlMs` is the cache hint on `server/discover`.

`2025-03-26` is accepted on `initialize` but answered with `2025-11-25`; JSON-RPC batch arrays are rejected with `-32600`.

## Using as a Library

The Delphi MCP Server is designed to be used both as a standalone application and as a library for your own MCP server implementations. This section covers how to integrate it into your existing Delphi projects.

### Project Setup for Library Usage

#### Option 1: Git Submodule (Recommended)

```bash
# Add MCPServer as a submodule to your project
git submodule add https://github.com/GDKsoftware/delphi-mcp-server.git lib/mcpserver
git submodule update --init --recursive
```

#### Option 2: Direct Source Inclusion

Copy the `src` folder from MCPServer into your project and add the units to your uses clauses.

#### Delphi Project Configuration

1. **Search Paths**: Add the MCPServer source directories to your project search path:
   - `lib\mcpserver\src\Core`
   - `lib\mcpserver\src\Managers` 
   - `lib\mcpserver\src\Protocol`
   - `lib\mcpserver\src\Server`
   - `lib\mcpserver\src\Tools`
   - `lib\mcpserver\src\Resources`
   - `lib\mcpserver\src\Prompts`

2. **Required Units**: `MCPServer.Host` is the only unit a host needs; it pulls
   in the managers, the HTTP server and the stdio transport:
   ```pascal
   MCPServer.Host,              // TMCPServerHost, the library facade
   MCPServer.Types,             // Interfaces, protocol constants, schema attributes
   MCPServer.Registration       // TMCPRegistry, for self-registering tools
   ```
   Composing the managers by hand instead needs `MCPServer.Settings`,
   `MCPServer.ManagerRegistry`, `MCPServer.CoreManager`, the managers you want,
   and `MCPServer.IdHTTPServer` or `MCPServer.StdioTransport`.

### Library Integration

`TMCPServerHost` (`MCPServer.Host`) is the whole composition behind one class:
it builds the managers, owns the HTTP server and drives either transport.
`StartHttp` returns as soon as the server listens, so the host fits into an
application that has a message loop of its own:

```pascal
program YourMCPServer;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  MCPServer.Host in 'lib\mcpserver\src\Server\MCPServer.Host.pas',
  YourProject.Tool.Custom in 'YourProject.Tool.Custom.pas';

begin
  const Host = TMCPServerHost.Create;
  try
    Host.Settings.Port := 3000;
    Host.AddTool(TCustomTool.Create);
    Host.StartHttp;

    Writeln('MCP Server running on port ', Host.BoundPort);
    Readln;

    Host.Stop;
  finally
    Host.Free;
  end;
end.
```

**What a host starts with.** Nothing. A fresh host publishes only the tools,
resources, resource templates and prompts it was handed through `AddTool`,
`AddResource` and `AddPrompt`, so two hosts in one process publish exactly what
each of them was given. `SeedFromGlobalRegistry := True` takes everything from
`TMCPRegistry` instead, which is what the standalone server does; set it before
the first call that builds the managers, or it raises
`EMCPConfigurationError`. `[Server] ExposeDiagnosticsResources` is honoured
either way: with it off, `server://status`, `logs://recent` and `logs://{level}`
never reach the lists.

**Settings.** `Create` reads no file at all and starts from the built-in
defaults, which `Host.Settings` then lets you change in code.
`Create(SettingsFile)` reads the `.ini` you name and writes none.
`Create(Settings)` takes a `TMCPSettings` you built yourself and keep owning.
Only the standalone server reads `settings.ini` from the executable's own
directory.

**Ports.** `Settings.Port := 0` asks the operating system for a free port and
`BoundPort` reports the one it gave. A loopback server takes that same port on
both its IPv4 and its IPv6 binding, so `localhost` reaches it whichever family
the client resolves first. `StartHttp` and `Stop` are both idempotent.

**Transports.** `RunStdio` blocks and is a console entry point only: the stdio
transport claims stdout and redirects the logger to stderr for the whole
process, so a GUI application must never call it. `RunStdioWith(Input, Output)`
runs the same dispatch over two streams, which is how a test drives one line in
and reads one line out.

Composing the managers by hand still works, and is what to do when you need a
manager the host does not build:

```pascal
var
  ManagerRegistry: IMCPManagerRegistry;
begin
  const Settings = TMCPSettings.Create;
  try
    ManagerRegistry := TMCPManagerRegistry.Create;
    ManagerRegistry.RegisterManager(TMCPCoreManager.Create(Settings));
    ManagerRegistry.RegisterManager(TMCPToolsManager.Create(False));
    ManagerRegistry.RegisterManager(TMCPResourcesManager.Create(False));

    const Server = TMCPIdHTTPServer.Create(nil);
    try
      Server.Settings := Settings;
      Server.ManagerRegistry := ManagerRegistry;
      Server.Start;

      Writeln('MCP Server running on port ', Server.BoundPort);
      Readln;

      Server.Stop;
    finally
      Server.Free;
    end;
  finally
    Settings.Free;
  end;
end.
```

#### Library checklist

- **Register before you start, or hand them over afterwards.** The parameterless `TMCPToolsManager.Create`, `TMCPResourcesManager.Create` and `TMCPPromptsManager.Create` read `TMCPRegistry` once, so a registration made after the managers exist is not picked up: register your tools, resources and prompts (normally from unit `initialization` sections) first. `Create(False)`, and a `TMCPServerHost` left at its default `SeedFromGlobalRegistry`, read the registry not at all and publish only what you hand them, which you can do at any time.
- **STDIO: keep stdout clean.** Everything on stdout must be an MCP message. `TMCPStdioTransport.Create` forces `TLogger.UseStdErr := True` and sets `TLogger.StdoutReserved`, so console logging goes to stderr and an attempt to switch it back is refused with a one-time warning. Never `Writeln` from tools, managers or resources; log through `TLogger`.
- **`server://status` is registered by default** by the unit initialization of `MCPServer.Resource.Server`, and reaches every manager that seeds from the registry. `TServerStatusResource.SetNamePrefix('myapp_')` renames it to `server://myapp_status`; call it before the managers are created. `[Server] ExposeDiagnosticsResources = false` keeps it, `logs://recent` and `logs://{level}` out of the lists altogether.
- **Error codes and protocol constants** live in `MCPServer.Types` (`JSONRPC_*`, `MCP_ERROR_*`, `MCP_PROTOCOL_VERSION_*`, `MCP_META_*`, and the header names `MCP_HEADER_SESSION_ID`, `MCP_HEADER_PROTOCOL_VERSION`, `MCP_HEADER_METHOD` and `MCP_HEADER_NAME`). The `JSONRPC_*` names in `MCPServer.JsonRpcProcessor` remain as aliases. `TMCPHeaderValue.Encode` (`MCPServer.HttpHeaders`) writes a value into a header the way `TryDecode` reads one back: a header-safe value passes through, anything else is wrapped in the `=?base64?...?=` sentinel.
- **Prompts and completion are optional managers**, registered the same way as tools and resources: `ManagerRegistry.RegisterManager(TMCPPromptsManager.Create)` and, if you want argument completion, `ManagerRegistry.RegisterManager(TMCPCompletionManager.Create(PromptsManager, ResourcesManager))` (it needs the concrete manager instances, not the `IMCPCapabilityManager` interface, to look prompts and resource templates up by name). The `prompts` and `completions` capabilities are only advertised when these managers are registered.

### Creating Custom Tools

```pascal
unit YourProject.Tool.Custom;

interface

uses
  MCPServer.Tool.Base,
  MCPServer.Types,
  MCPServer.Registration;

type
  TCustomToolParams = class
  private
    FInput: string;
    FCount: Integer;
  public
    [SchemaDescription('Text input to process')]
    property Input: string read FInput write FInput;
    
    [Optional]
    [SchemaDescription('Number of times to repeat (default: 1)')]
    property Count: Integer read FCount write FCount;
  end;

  TCustomTool = class(TMCPToolBase<TCustomToolParams>)
  protected
    function ExecuteWithParams(const AParams: TCustomToolParams): string; override;
  public
    constructor Create; override;
  end;

implementation

constructor TCustomTool.Create;
begin
  inherited;
  FName := 'custom_tool';
  FDescription := 'A custom tool that processes input';
end;

function TCustomTool.ExecuteWithParams(const AParams: TCustomToolParams): string;
var
  I: Integer;
  Output: string;
begin
  Output := '';
  for I := 1 to AParams.Count do
    Output := Output + AParams.Input + #13#10;
  Result := 'Processed: ' + Output;
end;

initialization
  TMCPRegistry.RegisterTool('custom_tool',
    function: IMCPTool
    begin
      Result := TCustomTool.Create;
    end
  );

end.
```

Arguments are validated against the generated schema before the tool runs: a
missing property without `[Optional]`, a value of the wrong JSON type or an
unknown enumeration name is answered as an `isError` result that names the
parameter. Integer properties are published as `integer`, `TDateTime` as a
`string` with `format: date-time`, enumerations and sets with their names;
`[SchemaTitle]`, `[SchemaFormat]`, `[SchemaMinimum]` and `[SchemaMaximum]`
add the corresponding keywords. The constraints in the schema are enforced as
well: a number outside `[SchemaMinimum]` or `[SchemaMaximum]`, a string that
breaks `[SchemaMinLength]`, `[SchemaMaxLength]` or `[SchemaPattern]`, or a
value that is not in `[SchemaEnum]` is an `isError` result, and the tool does
not run.

Dates and times travel as ISO 8601 strings in both directions, the shape
their schema announces:

| Delphi type | Schema | Written as | Read from |
|---|---|---|---|
| `TDateTime` | `string`, `format: date-time` | `2026-10-18T14:30:00.000+02:00` | an ISO 8601 date-time; without an offset it is local time |
| `TDate` | `string`, `format: date` | `2026-10-18` | `yyyy-mm-dd` only |
| `TTime` | `string` with a `pattern` and a description | `14:30:00`, or `14:30:00.250` | `hh:mm`, `hh:mm:ss`, `hh:mm:ss.fff` |

A `TDateTime` with `Z` or an offset is converted to the local time of the
server; one without keeps the clock time it was sent with, so
`2026-10-18T14:30:00` arrives as 14:30 and goes back out with the local offset.
A `TDate` is written without its time of day and a `TTime` without its date.
A `TTime` carries no zone, so it is written without an offset, and a time with
`Z` or an offset is refused rather than read as something it is not. That is
why its schema has no `format: time`: JSON Schema defines that as RFC 3339
`full-time`, which requires seconds and a zone offset. The `pattern` accepts
exactly the text the server reads. A value of the wrong shape is refused with
the shape the parameter expects. `[SchemaDescription]` and `[SchemaPattern]`
on a `TTime` replace the generated description and pattern.

#### Records in a schema

A record is described exactly the way a class is: `type: object` with one
`properties` member per **public field**, and a `required` array holding the
fields that carry no `[Optional]`. Records nest, hold arrays, hold classes and
sit inside classes; the walk stops at the same depth guard the class walk uses,
so a record that reaches itself through a `TArray<T>` cannot recurse forever.
Every attribute that works on a class property works on a record field:
`[SchemaDescription]`, `[SchemaTitle]`, `[SchemaFormat]`, `[SchemaMinimum]`,
`[SchemaMaximum]`, `[SchemaMinLength]`, `[SchemaMaxLength]`, `[SchemaPattern]`,
`[SchemaDefault]`, `[SchemaName]` and `[Optional]`.

```pascal
type
  TMoney = record
    [SchemaDescription('Amount in the smallest unit')]
    [SchemaMinimum(0)]
    Amount: Double;

    [SchemaName('currency_code')]
    [SchemaPattern('^[A-Z]{3}$')]
    Currency: string;

    [Optional]
    Note: string;
  end;
```

```json
{
  "type": "object",
  "properties": {
    "amount": { "type": "number", "description": "Amount in the smallest unit", "minimum": 0 },
    "currency_code": { "type": "string", "pattern": "^[A-Z]{3}$" },
    "note": { "type": "string" }
  },
  "required": ["amount", "currency_code"]
}
```

The same shape crosses the wire in both directions: `MCPServer.Serializer`
builds the record from a JSON object and writes it back out, with enumerations
by name, `TDateTime`, `TDate` and `TTime` as ISO 8601, and an absent
`[Optional]` field left at the default of its type. A record is a value, so
nothing about it is freed after a call; an object a record holds is owned by
the call and freed with it.

**What a record needs from RTTI.** The generator reads a record's fields and
their attributes through extended RTTI, so the unit that declares the record
must publish field RTTI for the visibility the fields have. Delphi's default
(`FIELDS([vcPrivate, vcProtected, vcPublic])`) already does, so a record in an
ordinary unit needs nothing. A unit that narrows the setting must keep public
fields in it:

```pascal
{$RTTI EXPLICIT FIELDS([vcPublic])}
```

A record whose fields are invisible has nothing to describe. As a property of a
parameter class it keeps the `{"type": "string"}` every record was published as
before, so a tool that has always listed goes on listing. As a parameter of a
method tool it is refused instead, naming the record and this directive,
because a tool written against this version should not ship a schema that does
not match what the method takes.

The same split applies to a type with no JSON shape at all: a pointer, a
procedure or method reference, a class reference, an interface or a variant is
published as `string` on the class walk, the way it always was, and refused as
a method parameter, naming the parameter and its type. One property the
generator cannot describe therefore never costs a `tools/list` its other tools.
A field, property or array element whose type carries no RTTI at all is refused
wherever it appears, naming the member, because there is nothing left to fall
back on. Private fields are skipped silently, because a private field is not
part of the wire.

**`TGUID`.** A `TGUID` is a record, but its `D4` member is an anonymous array
that `System` publishes no type for, so a `TGUID` has no members to walk. It is
published as `{"type": "string", "format": "uuid"}` and travels as
`f81d4fae-7dec-11d0-a765-00a0c91e6bf6`, written in lower case without braces
and read with or without them.

A tool that returns more than text overrides `ExecuteWithContext` and builds
a `TMCPToolResult` (`MCPServer.Tool.Result`):

```pascal
function TChartTool.ExecuteWithContext(const AParams: TChartParams;
  const Context: IMCPRequestContext): TValue;
begin
  Result := TMCPToolResult.Create
    .AddText('Chart for ' + AParams.Series)
    .AddImage(RenderPng(AParams), 'image/png')
    .AddResourceLink('chart://' + AParams.Series, AParams.Series, '', 'image/png');
end;
```

The builder also has `AddAudio`, `AddEmbeddedText`, `AddEmbeddedBlob`,
`WithAnnotations` (for the last block), `SetStructuredContent`, `SetMeta` and
`SetError`. Raise `EMCPToolError` for a failure the model should see as an
`isError` result; the request context gives the protocol era and the
client's `_meta`. Tools that inherit from `TMCPToolBase<T, R>` return an
object that becomes `structuredContent` plus a text block with the same
JSON. Set `FAnnotations` or `FIcons` in the constructor to publish them in
`tools/list`; `MarkReadOnly` writes the `readOnlyHint` and `openWorldHint`
pair for a tool that only reads (pass `True` when it reaches outside the
server). `MCPServer.Tool.ContentSamples`
has one small example per content type.

### A tool from a method

`TMCPMethodTool` (`MCPServer.Tool.Method`) turns a method you already have into
a tool. The input schema comes from the parameter list, the arguments are
marshalled onto it, the method is invoked, and its result is converted back to
JSON:

```pascal
type
  TOrderService = class
  public
    function PlaceOrder([SchemaDescription('Customer code')] const Customer: string;
                        [Optional] const Quantity: Integer): string;
  end;

var
  Context: TRttiContext;
begin
  const Service = TOrderService.Create;
  const Method = Context.GetType(TOrderService).GetMethod('PlaceOrder');

  Host.AddTool(TMCPMethodTool.Create(TValue.From<TOrderService>(Service), Method,
                                     'place_order', 'Places an order'));
end;
```

A parameter is published under its lower-cased name, or under `[SchemaName]`
when it carries one, and is required unless it carries `[Optional]`; every
schema attribute that works on a class property works on a parameter. The
method needs RTTI, which a public method of a class compiled with the default
`{$RTTI}` settings has, and `MarkReadOnly` writes the `readOnlyHint` pair the
same way it does for `TMCPToolBase`.

The result of a procedure is `{"ok": true}` and the result of a function is
`{"result": <value>}`, which is what `GetOutputSchema` describes. A descendant
that overrides `ResultToJson` replaces that object wholesale, so its envelope is
the whole structured result and is not nested under `result`; such a descendant
overrides `GetOutputSchema` with it, or the two disagree.

**Who frees what.** Every object the tool marshalled from the arguments, and
every object the method returned, is freed after the call, along with the
elements of a returned dynamic array of objects. That is the wrong rule for a
method that keeps what it is handed, which is the ordinary `Add(Item)` shape in
Delphi, and for a method that hands back something it still owns. Both are
virtual, so a descendant says so:

```pascal
type
  TAdoptingTool = class(TMCPMethodTool)
  protected
    procedure ReleaseArguments(const Owned: TList<TObject>); override;
    procedure ReleaseResult(const Value: TValue; const ResultType: TRttiType); override;
  end;

procedure TAdoptingTool.ReleaseArguments(const Owned: TList<TObject>);
begin
end;

procedure TAdoptingTool.ReleaseResult(const Value: TValue; const ResultType: TRttiType);
begin
end;
```

An untyped parameter, and a `var` or `out` parameter, have no place in a schema:
a tool answers with its result, not through its arguments. Both are refused when
the tool is created, with an `EArgumentException` naming the parameter.

The three generator entry points are usable on their own:
`TMCPSchemaGenerator.GenerateSchemaFromMethod` builds the input schema of a
parameter list, `GenerateSchemaFromType` the schema of a single type, and
`GenerateSchemaFromMethodResult` the `{"result": ...}` wrapper of a return type
(`nil` for a procedure, and for a return type that has no JSON shape). `$schema`
from `[SchemaDialect]` belongs to a root schema only and is never copied into a
parameter or result member. The marshal underneath them is public too:
`TMCPSerializer.JsonToValue` builds a `TValue` of a given `TRttiType` from a
`TJSONValue` and appends every object it created to the list you pass, and
`TMCPSerializer.ValueToJson` writes one back out.

### Asking the client for input (multi round-trip requests)

MCP 2026-07-28 replaced server-initiated requests (`elicitation/create`,
`sampling/createMessage`, `roots/list`) with multi round-trip requests: the
server answers `tools/call`, `resources/read` or `prompts/get` with an
`InputRequiredResult` that lists what it needs, the client gathers the
answers and retries the same request with `inputResponses` (and the
server's opaque `requestState`). A tool, resource or prompt that needs input
raises `EMCPInputRequired` (`MCPServer.Mrtr`); the request context carries
the answers on the retry:

```pascal
function TGreetTool.ExecuteWithContext(const Params: TNoParams;
  const Context: IMCPRequestContext): TValue;
var
  Response: TJSONObject;
begin
  var Name := '';
  if Context.TryGetInputResponse('user_name', Response) then
    Name := TMCPInputResponse.ElicitationField(Response, 'name');
  if Name = '' then
    raise EMCPInputRequired.Create(TMCPInputRequests.Create
      .AddElicitation('user_name', 'What is your name?', TMCPInputRequests.FieldSchema('name')));

  Result := TMCPToolResult.Text(Format('Hello, %s!', [Name]));
end;
```

`TMCPInputRequests` builds the `inputRequests` map (`AddElicitation`,
`AddSampling`, `AddListRoots`); `TMCPInputResponse` reads the answers
(`ElicitationContent`, `ElicitationField`, `SamplingText`, `Roots`). The
processor only sends input requests the client declared a capability for
(`elicitation`, `sampling`, `roots`) and answers `-32021` otherwise, so a
tool can check `Context.HasClientCapability` first and ask for what the
client can deliver. Missing or wrong answers are handled by raising again:
the client gets a fresh `InputRequiredResult`.

State that must survive the round trip goes into the second constructor
argument: `EMCPInputRequired.Create(Requests, State)` with a `TJSONObject`.
The processor seals it into `requestState` (HMAC-SHA256 over the state, the
method, a digest of the request parameters, the principal and an expiry)
and opens it on the retry into `Context.RequestState`; a tampered, expired
or foreign token is `-32602`. `[Security] RequestStateKey` in `settings.ini`
is the signing secret (set the same value on every instance behind a load
balancer; empty means a random key per process) and
`RequestStateTtlSeconds` the token lifetime (600 by default).

Clients on the 2025 revisions cannot answer input requests, so a request
that raises `EMCPInputRequired` in the legacy era is answered with
`-32603`. `MCPServer.Tool.InputRequiredSamples` and
`test_input_required_result_prompt` are the examples the conformance suite
exercises.

### Creating Custom Resources

```pascal
unit YourProject.Resource.Custom;

interface

uses
  System.SysUtils,
  MCPServer.Resource.Base,
  MCPServer.Registration;

type
  TCustomData = class
  private
    FMessage: string;
    FTimestamp: TDateTime;
  public
    property Message: string read FMessage write FMessage;
    property Timestamp: TDateTime read FTimestamp write FTimestamp;
  end;

  TCustomResource = class(TMCPResourceBase<TCustomData>)
  protected
    function GetResourceData: TCustomData; override;
  public
    constructor Create; override;
  end;

implementation

constructor TCustomResource.Create;
begin
  inherited;
  FURI := 'custom://data';
  FName := 'Custom Data';
  FDescription := 'Custom resource data';
  FMimeType := 'application/json';
end;

function TCustomResource.GetResourceData: TCustomData;
begin
  Result := TCustomData.Create;
  Result.Message := 'Hello from custom resource';
  Result.Timestamp := Now;
end;

initialization
  TMCPRegistry.RegisterResource('custom://data',
    function: IMCPResource
    begin
      Result := TCustomResource.Create;
    end
  );

end.
```

`FTitle`, `FSize` and `FAnnotations` are published in `resources/list`;
`FTtlMs` and `FCacheScope` (`private` unless set) are the cache hints modern
clients get on `resources/read`. A binary resource implements
`IMCPBinaryResource.ReadBinary` and is delivered as a `blob`;
`MCPServer.Resource.Samples` shows a text and a binary example. A URI that is
not registered is answered with a JSON-RPC error (`-32002` for
initialize-based clients, `-32602` for modern clients), a read that raises
with `-32603`.

### Resource Templates

A template matches a family of URIs and resolves the actual resource from
the captured variables. It supports RFC 6570 level 1 (`{var}`, one path
segment) and a level 2 subset (`{+var}`, the rest of the URI including
`/`); `{/var}` and `{?var}` are not implemented.

```pascal
unit YourProject.Resource.CustomTemplate;

interface

uses
  MCPServer.Resource.Base,
  MCPServer.Registration;

type
  TCustomTemplate = class(TMCPResourceTemplateBase)
  public
    constructor Create; override;
    function CreateResource(const URI: string; Vars: TMCPTemplateVars): IMCPResource; override;
  end;

implementation

constructor TCustomTemplate.Create;
begin
  inherited;
  FUriTemplate := 'custom://{id}';
  FName := 'Custom item';
  FMimeType := 'application/json';
end;

function TCustomTemplate.CreateResource(const URI: string; Vars: TMCPTemplateVars): IMCPResource;
begin
  Result := TCustomResource.CreateForId(URI, Vars['id']);
end;

initialization
  TMCPRegistry.RegisterResourceTemplate('custom://{id}',
    function: IMCPResourceTemplate
    begin
      Result := TCustomTemplate.Create;
    end
  );

end.
```

`CreateResource` gets the actual requested URI (not the template) and the
captured variables, and returns an ordinary `IMCPResource` (typically a
`TMCPResourceBase<T>` with a constructor of your own choosing, since the
registry never constructs a template's resources itself); `resources/read`
tries an exact match first, then each registered template in order. A
captured variable is client input after percent-decoding: `{var}` stops at a
`/` in the URI, but its value holds a `/`, a `\` or `..` when the client
sends `%2F`, `%5C` or `..`. A template that turns a variable into a file
path resolves it against its base directory and checks the result with
`TPathBoundary.IsWithin` (`MCPServer.PathBoundary`) before it opens anything.
See
`MCPServer.Resource.Samples` (`test://template/{id}/data`) and
`MCPServer.Resource.Logs` (`logs://{level}`, reusing the existing log
filtering) for worked examples.

### Creating Custom Prompts

```pascal
unit YourProject.Prompt.Custom;

interface

uses
  MCPServer.Types,
  MCPServer.Prompt.Base,
  MCPServer.Registration;

type
  TCustomPromptParams = class
  private
    FTopic: string;
  public
    [SchemaDescription('What to write about')]
    property Topic: string read FTopic write FTopic;
  end;

  TCustomPrompt = class(TMCPPromptBase<TCustomPromptParams>)
  protected
    function ExecuteWithParams(const Params: TCustomPromptParams;
      Messages: TMCPPromptMessages): string; override;
  public
    constructor Create; override;
  end;

implementation

constructor TCustomPrompt.Create;
begin
  inherited;
  FName := 'custom_prompt';
  FDescription := 'Asks the model to write about a topic';
end;

function TCustomPrompt.ExecuteWithParams(const Params: TCustomPromptParams;
  Messages: TMCPPromptMessages): string;
begin
  Messages.AddText('user', 'Write a short paragraph about ' + Params.Topic + '.');
  Result := 'Writing prompt';
end;

initialization
  TMCPRegistry.RegisterPrompt('custom_prompt',
    function: IMCPPrompt
    begin
      Result := TCustomPrompt.Create;
    end
  );

end.
```

The argument list in `prompts/list` comes from `T`'s string properties, the
same `[SchemaDescription]`/`[Optional]` attributes tools use; a required
argument missing from `arguments` is `-32602`, since `prompts/get` has no
`isError` result to report it through instead. `TMCPPromptMessages` builds
the messages: `AddText`, `AddImage`, `AddAudio`, `AddResourceLink`,
`AddEmbeddedText`, `AddEmbeddedBlob`, `AddEmbeddedResource` (wraps an
existing `IMCPResource`) and `WithAnnotations` for the last message added.
For a prompt with no natural parameter class, derive from the non-generic
`TMCPPromptBase` instead and set `FArguments` directly. `MCPServer.Prompt.SummarizeLogs`
and `MCPServer.Prompt.ContentSamples` show both content and templates in use.

A prompt or resource template that wants to offer argument completion
implements `IMCPCompletable` (`function Complete(const ArgumentName, Value: string;
const Context: TArray<TPair<string, string>>): TMCPCompletion`); a target
that does not implement it answers `completion/complete` with an empty
`values` array rather than an error, since not offering completion is a
valid choice.

### Protocol extensions

Protocol version 2026-07-28 lets a server offer extensions next to the core
protocol, such as `io.modelcontextprotocol/tasks`. An extension is a capability
manager that also implements `IMCPExtensionProvider`:

```pascal
function GetExtensionId: string;          // 'com.example/my-extension'
function GetExtensionSettings: TJSONObject; // caller owns it; empty object for no settings
function GetResultTypes: TArray<string>;  // result types beyond complete/input_required
```

Register the manager like any other (`ManagerRegistry.RegisterManager`) and
`server/discover` lists it under `capabilities.extensions`. A client declares
the extensions it supports per request in
`_meta["io.modelcontextprotocol/clientCapabilities"].extensions`; check that
with `Context.HasClientExtension(Id)` and fall back to core behaviour when it
is missing, or call `Context.RequireClientExtension(Id)` to answer `-32021`
when the request cannot be served without it. A result with a `resultType`
the extension owns is only sent to a client that declared the extension on
that request; the processor turns anything else into `-32603`, so a client
never receives a result type it did not ask for.

### Long-running tool calls (tasks)

A tool call normally has to finish within the client's request timeout. With
the Tasks extension (`io.modelcontextprotocol/tasks`) a tool answers with a
task instead; the client polls it with `tasks/get`, answers questions with
`tasks/update` and stops it with `tasks/cancel`. The extension is off by
default; switch it on in `settings.ini`:

```ini
[Tasks]
Enabled=1
MaxRunningTasks=8      ; tool calls the server runs in the background at once
MaxTasks=1000          ; tasks the built-in store holds; one more is refused with 429
TtlMs=3600000          ; how long a task stays retrievable; 0 = unlimited
PollIntervalMs=1000    ; polling interval suggested to clients
```

or set `Host.Settings.TasksEnabled := True` before the host builds its
managers. A task only exists for a client that declares the extension on the
request; every other client keeps getting the synchronous result.

**A tool the server runs in the background.** Mark the tool class with
`[TaskExecution]` (`MCPServer.Task.Types`):

```pascal
[TaskExecution(TMCPTaskExecution.Optional)]
TBuildTool = class(TMCPToolBase<TBuildParams>)
```

`Optional` runs the tool as a task when the client supports tasks and
synchronously otherwise; `Required` answers `-32021` to a client without the
extension, and `-32603` while tasks are switched off. The server runs the tool on a thread pool of its own, limited to
`MaxRunningTasks`, so long calls do not occupy `TThreadPool.Default`. Inside
the tool nothing changes: `Context.CheckCancelled` raises once the client
cancels the task, and `EMCPInputRequired` puts the task in `input_required`
with the tool's input requests. When the client has answered all of them
with `tasks/update`, the server runs the tool again with every answer so
far, the same way a multi round-trip request is retried. A task that waits
for input holds no thread, so it does not count against `MaxRunningTasks`. Progress and log
notifications are not sent for a task. `Context.TaskId` holds the id of the
task the tool runs for, and is empty when the tool runs synchronously.

**Work that runs outside the request.** A tool that hands the work to the
host, such as a build queue, implements `IMCPTaskStarter`:

```pascal
procedure TBuildTool.StartTask(const Arguments: TJSONObject; const Task: IMCPTaskHandle);
begin
  FBuildQueue.Enqueue(Arguments.GetValue<string>('project'), Task);
end;
```

A starter without `[TaskExecution]` is `Required`. Mark it
`[TaskExecution(TMCPTaskExecution.Optional)]` to serve clients without the
extension as well: they get the result of the tool's normal `Execute`, as the
specification forbids a `CreateTaskResult` for a client that did not declare
the extension.

A starter that needs the request, such as the principal or the client's
declared capabilities, implements `IMCPContextTaskStarter` instead; its
`StartTask` also gets the `IMCPRequestContext` of the `tools/call`. A tool
implements one of the two interfaces.

`StartTask` runs on the request thread once the task exists; `Arguments` is
only valid during the call. Raise `EMCPInputRequired` there for input that is
needed before the task is created: the client then gets a normal
`input_required` result and no task is left behind. The host reports
progress from any thread through the handle: `SetStatusMessage`,
`RequestInput` and `WaitForInput`, `Complete` (a `TMCPToolResult` or its
JSON), `Fail` (a JSON-RPC error, which makes the task `failed`) and
`IsCancelled`. A task that is completed, failed or cancelled keeps that
status; later calls on its handle change nothing. `Host.Tasks.TryGetTask`
returns the handle of a task by id.

The server always generates the task id, with enough entropy that it cannot
be guessed, as the specification requires. To tie a task to a job of its own,
the host sets `Task.HostReference` (for example a job id) in `StartTask`. The
store keeps it with the task, so a durable store can look up the job when the
task is read, updated or cancelled; it is never sent to the client.

**Keeping tasks across restarts.** Tasks live in an `IMCPTaskStore`; the
default keeps them in memory. Implement the interface on your own database
and set `Host.TaskStore` before the host builds its managers. `TryUpdate`
must refuse to change a task that is already completed, failed or cancelled.
The store holds the result, the error and the input requests as JSON text,
and keeps `HostReference` as given.
After a restart nothing runs for a task that was still `working`; the host
decides what happens to it through `Host.Tasks.TryGetTask`. Stopping the
server tells the work it runs to stop (`IsCancelled` becomes true and the
request context of a running tool is cancelled), but leaves every task in the
store as it was: only a client's `tasks/cancel` makes a task `cancelled`, as
the specification reserves cancellation for the client.

A task is bound to the principal that created it: `tasks/get`, `tasks/update`
and `tasks/cancel` from any other caller answer `-32602`, the same as for an
unknown task id. Status notifications (`notifications/tasks`) are not sent
yet; clients poll.

## Integration with Claude Code

Configure using the Streamable HTTP transport:

```bash
# Basic configuration
claude mcp add --transport http delphi-mcp-server http://localhost:3000/mcp

# With authentication (if configured)
claude mcp add --transport http delphi-mcp-server http://localhost:3000/mcp --header "Authorization: Bearer your-token"
```

Make sure the server is running before connecting Claude Code.

## Integration with Codex

Configure Codex to use the STDIO transport. Edit your Codex configuration file (`~/.codex/config.toml`):

```toml
[mcp_servers.delphi-mcp-server]
command = 'C:\path\to\MCPServer.exe'
args = ["--stdio"]
```

Or on Linux/macOS:

```toml
[mcp_servers.delphi-mcp-server]
command = '/path/to/MCPServer'
args = ["--stdio"]
```

**Important**: The server must be compiled and the executable path must be absolute.

After configuration:
1. Restart Codex
2. Use `/mcp` command to verify the server is connected
3. Available tools will appear in the Codex interface

### HTTPS/SSL Configuration

The server supports HTTPS connections when configured with SSL certificates:

1. **Generate SSL Certificates**:
   ```bash
   # Generate self-signed certificates (for development)
   generate-ssl-cert.bat
   ```
   This creates certificates in the `certs` directory.

2. **Configure SSL in settings.ini**:
   ```ini
   [SSL]
   Enabled=1  ; Use 1 (true) or 0 (false)
   CertFile=C:\path\to\server.crt
   KeyFile=C:\path\to\server.key
   RootCertFile=C:\path\to\ca.crt  ; Optional
   ```

3. **Start the server**:
   The server will automatically use HTTPS when SSL is enabled.

**Note**: For production, use certificates from a trusted Certificate Authority (CA) instead of self-signed certificates.

## Testing with MCP Inspector

The easiest way to test and debug your MCP server is using the official MCP Inspector:

1. **Start the server**:
   ```bash
   # Build and run the server
   build.bat
   Win32\Debug\MCPServer.exe
   ```

2. **Run MCP Inspector**:
   ```bash
   # Install and run the MCP Inspector
   npx @modelcontextprotocol/inspector
   ```

3. **Connect to your server**:
   - **Transport**: HTTP
   - **URL**: `http://localhost:3000/mcp`
   - Click **Connect**

4. **Test functionality**:
   - Browse available tools and resources
   - Execute tools like `echo`, `get_time`, `calculate`
   - View resources like `project://info`, `server://status`
   - Monitor request/response JSON-RPC messages

The Inspector provides a web interface to interact with your MCP server, making it perfect for development and debugging.

## Available Example Tools

- **echo**: Echo a message back to the user
- **get_time**: Get the current server time
- **list_files**: List files in a directory
- **calculate**: Perform basic arithmetic calculations
- **test_simple_text**, **test_image_content**, **test_audio_content**,
  **test_embedded_resource**, **test_multiple_content_types**,
  **test_error_handling**, **test_tool_with_progress**, **test_logging_tool**:
  one small tool per content type, one that fails, one that reports progress
  and honours cancellation, and one that logs at every level, from
  `MCPServer.Tool.ContentSamples`; the conformance suite calls these by name
- **json_schema_2020_12_tool**: a hand-written schema exercising `$schema`,
  `$defs`, `$anchor`, `$ref`, `allOf`/`anyOf` and `if`/`then`/`else`, for the
  conformance suite's schema-preservation check
- **test_input_required_result_elicitation**, **..._sampling**,
  **..._list_roots**, **..._request_state**, **..._multiple_inputs**,
  **..._multi_round**, **..._tampered_state**, **..._capabilities**: multi
  round-trip requests, one per kind of client input plus signed request
  state across one or two round trips, from
  `MCPServer.Tool.InputRequiredSamples`; **test_missing_capability**
  requires the `sampling` client capability and answers `-32021` without it,
  **test_streaming_elicitation** logs to the response stream and then asks
  for a confirmation
- **test_trigger_tool_change**, **test_trigger_prompt_change**,
  **test_trigger_resource_change**: add or remove `test_dynamic_tool` and
  `test_dynamic_prompt`, or report `test://static-text` as updated, so that
  clients on `subscriptions/listen` receive the change notifications, from
  `MCPServer.Tool.SubscriptionSamples`
- **greet**, **slow_compute**, **failing_job**, **protocol_error_job**,
  **confirm_delete**, **multi_input**, **test_tool_with_task**: the fixtures
  of the conformance suite's tasks scenarios, from
  `MCPServer.Tool.TaskSamples`; they run as tasks when `[Tasks] Enabled=1`
  and the client supports the extension

## Available Example Prompts

- **summarize_logs**: summarizes the server's recent log entries, optionally
  filtered by level (argument completion suggests the levels actually
  present in the log buffer)
- **test_simple_prompt**, **test_prompt_with_arguments**,
  **test_prompt_with_embedded_resource**, **test_prompt_with_image**: one
  prompt per content type, from `MCPServer.Prompt.ContentSamples`; the
  conformance suite calls these by name
- **test_input_required_result_prompt**: asks the client for a context
  through an elicitation input request before it renders

## Available Example Resources

The server provides six resources and two resource templates, accessible via URIs:

- **server://status** - Current server status and health information (request and connection counters)
- **project://info** - Project information (JSON metadata with collections)
- **project://readme** - This README file (markdown content)
- **logs://recent** - Recent log entries from all categories (with thread safety)
- **logs://{level}** - Recent log entries at one level, e.g. `logs://WARNING`
- **test://template/{id}/data** - A template resource for the conformance suite
- **test://static-text** - A fixed text resource
- **test://static-binary** - A fixed PNG image, delivered as a `blob`

## Configuration

The server supports configuration through `settings.ini` files. A default `settings.ini.example` is provided in the repository.

### Authentication

The HTTP endpoint is open by default, which is fine for a loopback-only
server. A server that other machines can reach should require a token:

- `[Auth] BearerTokens`: comma-separated pre-shared tokens. With this set the
  executable installs `TMCPStaticBearerAuthorizer`; every request except
  `OPTIONS` and the protected resource metadata must carry
  `Authorization: Bearer <token>`. A missing token is `401` with a
  `WWW-Authenticate: Bearer` challenge, an unknown token `401` with
  `error="invalid_token"`, another scheme `400` with `error="invalid_request"`.
  Tokens are compared in constant time and never logged.
- `[Auth] AuthorizationServers`: issuer URLs of the OAuth 2.1 authorization servers, published in `GET /.well-known/oauth-protected-resource` and `/.well-known/oauth-protected-resource<Endpoint>` (RFC 9728) and referenced by the `resource_metadata` parameter of every challenge, so clients can discover where to obtain a token. `ResourceUri` is the canonical URI of this server that the tokens must name as their audience (default `<Protocol>://<Host>:<Port><Endpoint>`); when it is set, the `resource_metadata` URL is derived from it (`https://host/mcp` gives `https://host/.well-known/oauth-protected-resource/mcp`), so a server behind a reverse proxy points clients at its public address. `ResourceMetadataUrl` overrides that URL when the metadata is published elsewhere; the server sends it unchanged and does not serve that address itself. The server also answers that metadata path itself, so a `ResourceUri` whose path differs from `Endpoint` (for example `https://host/tenant/mcp` behind a proxy that forwards `/tenant/mcp` to `/mcp`) still resolves when the proxy forwards the well-known path unchanged. `ScopesSupported` lists the scopes clients may request (`offline_access` is never advertised).

A library that hosts `TMCPIdHTTPServer` assigns its own `Authorizer`
(`MCPServer.Authorization`):

- `TMCPStaticBearerAuthorizer.Create(Tokens, Scopes)`: the pre-shared tokens,
  optionally limited to a set of scopes (all scopes by default).
- `TMCPOAuthResourceServerAuthorizer`: the base for token validation against
  an authorization server. Override `ValidateToken(Token, out Claims)`; the
  base class then requires the `aud` claim to name `ExpectedAudience`, the
  `exp` claim to lie in the future, and the `RequiredScopes` to be present in
  `scope` or `scp`, answering `401 invalid_token` or `403 insufficient_scope`
  otherwise. `TMCPIntrospectionAuthorizer` implements `ValidateToken` with an
  RFC 7662 token introspection request (client credentials over HTTP basic
  authentication). Signed-JWT validation is not built in: the RTL has no JOSE
  library, so a deployment that validates JWTs locally supplies its own
  `ValidateToken` on top of its JWT library of choice.
- `[RequiresScope('name')]` on a tool class makes `tools/call` answer `403`
  with `WWW-Authenticate: Bearer error="insufficient_scope", scope="name"`
  unless the caller's token grants that scope. On an open server, and over
  stdio, nobody holds a scope, so such a tool is unusable there.

Tools see the authenticated caller as `Context.Principal` and
`Context.HasScope`. The inbound token is bound to this server: a tool that
calls an upstream API must obtain its own credentials and must never forward
the `Authorization` header it was called with. Authentication is an HTTP
concern; the stdio transport trusts the process that spawned it and never
consults an authorizer.

### Network and Security

- `[Server] BindAddress`: the interface to listen on. Empty (default) derives it from `Host`: a loopback `Host` binds `127.0.0.1` and `::1`, any other `Host` binds every interface. Set `0.0.0.0` to listen everywhere explicitly.
- `[Security] AllowedOrigins`: origins that pass the `Origin` check next to the loopback origins (`localhost`, `127.0.0.1`, `[::1]`, any port). Comma-separated `scheme://host[:port]`; `:*` allows any port; `*` allows everything. Falls back to `[CORS] AllowedOrigins`. A rejected origin gets `403` with a JSON-RPC error body, also when CORS is disabled.
- `[Security] AllowedHosts`: `Host` header values the server answers, comma-separated `host[:port]` (an entry without a port matches any port, `*` matches everything). Empty means any host. Set it when the server is reachable through a public name, so that a rebinding DNS name cannot reach it; a rejected host gets `403`.
- `[Security] TrustedProxies`: the reverse proxies in front of the server, comma-separated IP addresses or CIDR ranges (`127.0.0.1,10.0.0.0/8`). A tool reads the address of its caller from `TMCPRequestContext.Current.ClientAddress`. By default no proxy is trusted and that is the peer of the connection, so behind a proxy it is the address of the proxy. When the connection comes from a listed proxy, the address comes from `X-Forwarded-For`, read from the end: the first address that is not a listed proxy is the client, and anything before it, which the client may have made up, is ignored. The proxy has to add the address it sees to that header (nginx: `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;`). An entry that is no address or range stops the server at the start. Over stdio the address is empty.
- `[Server] ExposeDiagnosticsResources`: `1` (default) registers `logs://recent`, `logs://{level}` and `server://status`; set `0` on a server that strangers can reach, the log buffer and the status counters are diagnostics.
- `[CORS] Enabled`: adds the CORS response headers for browser clients; the `Origin` check runs regardless.
- `[Server] EndpointInfoPath`: optional GET path (for example `/info`) that answers a JSON document with the endpoint URL and the protocol versions. The MCP endpoint itself only accepts POST; GET and DELETE get `405`.
- `[Server] MaxRequestBodyBytes` (4 MB) and `MaxJsonDepth` (64): larger or deeper requests get `413` or `400`. The body limit holds for a body with a `Content-Length` and for a chunked one, and the server keeps no byte of a body that is over it. It reads at most twice the limit before it answers `413`; a body that continues past that closes the connection without a response. A request the server refuses on its headers (`Host`, `Origin`, a missing bearer token) gets its `403` or `401` when the body fits the limit, and a closed connection when it does not.
- `[Server] MaxConnections` (256): connections the server holds at the same time; one more is closed at once. `0` stands for the default of 256, `-1` (any negative value) for unlimited.
- `[Server] ReadTimeoutMs` (60000): how long a connection may stay silent while the server waits for a request or for the rest of one, then the connection is closed. It bounds each wait, not the request as a whole. `0` = no limit.
- `[Server] MaxSubscriptions` (64): `subscriptions/listen` streams open at the same time; a request past the limit gets `-32600` with HTTP status `429`. `0` = unlimited.
- `[Security] AllowUnauthenticatedNetwork` (0): the server refuses to start (`EMCPConfigurationError`) when it listens on an address beyond loopback without an authorizer. Set `[Auth] BearerTokens`, assign an authorizer, or set this key to `1` when something in front of the server authenticates the callers; the server then starts with a warning in the log.
- `[Security] ExposeExceptionMessages` (0): an exception the server did not expect (anything but `EMCPError`, `EMCPToolError` and `EArgumentException`) is answered with the text `internal error`, and its class and message go to the log. Set `1` to send the message to the client, for example while developing.

### SSL/TLS Configuration

The Delphi MCP Server supports two SSL/TLS implementations:

1. **Standard Indy SSL** - Uses OpenSSL 1.0.2 (default if TaurusTLS not available)
2. **TaurusTLS** - Uses OpenSSL 3.x or 4.x with modern cipher support (recommended)

#### Installing TaurusTLS

TaurusTLS provides OpenSSL 3.x and 4.x support with modern ECDHE cipher suites required by services like Cloudflare.

**Via a package manager (easiest):**
- **GetIt** (RAD Studio): Tools > GetIt Package Manager, search for "TaurusTLS", click Install
- **DPM**: `dpm install TaurusTLS_Developers.TaurusTLS`
- **TMS Smart Setup**: `tms install taurustls_developers.taurustls`

**Manual Installation:**
1. Clone from https://github.com/TaurusTLS-Developers/TaurusTLS
2. Open `TaurusTLS\Packages\d12\TaurusAll.groupproj`
3. Compile `TaurusTLS_RT`
4. Compile and install `TaurusTLS_DT`

All installation options are documented at https://taurustls.org/download.xhtml

#### Switching Between SSL Implementations

Edit `src\Server\MCPServer.IdHTTPServer.pas`:

```pascal
// To use TaurusTLS (OpenSSL 3.x/4.x):
{$DEFINE USE_TAURUS_TLS}  // Keep this line uncommented

// To use Standard Indy SSL (OpenSSL 1.0.2):
// {$DEFINE USE_TAURUS_TLS}  // Comment out this line
```

#### OpenSSL Requirements

**For TaurusTLS:**

TaurusTLS runs on OpenSSL 3.x and 4.x. Pre-compiled binaries for every supported platform, including Windows on ARM64, are published at https://github.com/TaurusTLS-Developers/OpenSSL-Distribution/releases. Full deployment instructions: https://taurustls.org/deployapps.xhtml

> **OpenSSL 4.x requires TaurusTLS 1.0.5.42 or newer.** Earlier releases only look for the 3.x, 1.1 and 1.0 library names, so a build linked against them fails at startup with `ETaurusTLSCouldNotLoadSSLLibrary: Could not load SSL library` when only 4.x libraries are present. Check `DefaultLibVersions` in `TaurusTLSConsts.pas` if you are unsure which version you have.

*Windows (dynamic linking):*

Ship the OpenSSL DLLs and `LICENSE.txt` alongside your executable:

| Target | OpenSSL 3.x | OpenSSL 4.x |
|--------|-------------|-------------|
| Win32 | `libcrypto-3.dll`, `libssl-3.dll` | `libcrypto-4.dll`, `libssl-4.dll` |
| Win64 | `libcrypto-3-x64.dll`, `libssl-3-x64.dll` | `libcrypto-4-x64.dll`, `libssl-4-x64.dll` |
| Windows ARM64EC | `libcrypto-3-arm64.dll`, `libssl-3-arm64.dll` | `libcrypto-4-arm64.dll`, `libssl-4-arm64.dll` |

Instead of copying DLLs by hand, the OpenSSL-Distribution releases also ship automated installers you can run yourself or chain from your own installer:

- **InnoSetup installer** (`openssl-<version>-Windows-installer.exe`) - one setup covering x86, x64 and ARM64EC, picking the matching runtime by CPU detection. Silent install:
  ```
  openssl-<version>-Windows-installer.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART
  ```
- **MSIX framework packages** (`openssl-<version>-Windows-x64.msix`, `-x86.msix`, `-arm64ec.msix`) - reference them from your own `AppxManifest.xml` as a `PackageDependency` on `TaurusTLS.OpenSSL`.

*Linux (dynamic linking):*
- OpenSSL is usually installed by default; document the dependency for your end users
- Update if needed: `sudo apt-get install libssl-dev` (Debian/Ubuntu) or `sudo yum install openssl-devel` (RHEL/CentOS)
- To pin a specific version, redistribute the Linux package from the OpenSSL-Distribution releases

*macOS, iOS and Android (static linking):*
- OpenSSL is compiled into the application binary; build against the `.a` files in the `lib\static` folder of the platform archive (for example `openssl-<version>-macOS-arm64.zip`)
- Nothing to redistribute besides your application package and `LICENSE.txt`

**For Standard Indy:**
- Requires OpenSSL 1.0.2 DLLs (`libeay32.dll`, `ssleay32.dll`)
- Limited cipher support, not recommended for modern clients

#### Known Issues & Solutions

- **Cloudflare Tunnel**: Standard Indy SSL lacks ECDHE cipher support. Use TaurusTLS or run Cloudflare Tunnel with HTTP: `cloudflared tunnel --url http://localhost:8080`
- **Self-Signed Certificates**: Claude Desktop doesn't accept self-signed certificates. Use Cloudflare Tunnel or a valid certificate from a trusted CA
- **"No shared cipher" error**: Install and enable TaurusTLS for modern cipher support
- **`Could not load SSL library`**: no OpenSSL library TaurusTLS recognises was found. Either the libraries are not where the platform looks for them, or your TaurusTLS version predates 4.x support (see above)
- **The wrong OpenSSL gets loaded**: TaurusTLS asks the OS for the libraries by name, trying the version suffixes newest first, and takes the first hit anywhere on the platform's library search path. Another OpenSSL installation can therefore win over the one you shipped, and your application runs on a version you never tested. Set the `OPENSSL_LIBRARY_PATH` environment variable to an absolute directory to pin the choice; it applies on every platform

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Contributing

We welcome contributions! Here's how to help:

### Reporting Issues
- Use [GitHub Issues](https://github.com/GDKsoftware/delphi-mcp-server/issues) for bugs and feature requests
- Include Delphi version, platform, and reproduction steps

### Pull Requests
1. Fork the repository
2. Create a feature branch: `git checkout -b feature/my-feature`
3. Follow the existing code style: inline variables, named constants instead of literals, typed exceptions, no comments in code
4. Test your changes
5. Submit a pull request

### Development Setup
- Requires Delphi 11 Alexandria or later; the project files target Delphi 12 Athens
- Open `MCPServer.dproj` or build with `build.bat`; on Alexandria use `MCPServer.D11.dproj`
- Test with `npx @modelcontextprotocol/inspector` or Claude Code or similar

### Automated tests

The `tests` folder holds a DUnitX project that drives the JSON-RPC layer, the HTTP transport and the stdio transport in-process and pins the wire behaviour with golden files (`tests\golden`, see the README there).

```bat
build-tests.bat Debug Win64
tests\Win64\Debug\MCPServerTests.exe
```

`build-tests.bat [Config] [Platform]` compiles `tests\MCPServerTests.dpr` for Win32 or Win64; the program takes the usual DUnitX switches (`-xml:<file>` for an NUnit report, `-run:<test>` for a selection). Set the environment variable `MCP_GOLDEN_RECORD=1` for one run to re-record the golden expectations, then review the diff.

### Conformance suite

`conformance.bat` runs the [MCP conformance suite](https://github.com/modelcontextprotocol/conformance) against a build of the server: it starts `MCPServer.exe` from a temporary folder with tasks enabled on a free port, runs the active server suite and the tasks scenarios, and stops the server again.

```bat
build.bat Release Win64
conformance.bat -ConformancePath C:\dev\conformance
```

`-Platform` and `-Config` pick the build (default `Win64` `Release`). `-ConformancePath` (or the environment variable `MCP_CONFORMANCE_PATH`) points to a clone of the conformance repository with `npm install` run in it; without it the published npm package runs, which may not know the newest scenarios yet. `conformance-baseline.yml` lists the failures the server is known to have, with the reason for each; the script fails on any other failure and on a baseline entry that starts to pass. Note that `build.bat` stops every running `MCPServer.exe`, so do not build while the suite runs.

## About GDK Software

[GDK Software](https://www.gdksoftware.com) is a Delphi specialist: we build, upgrade and maintain Delphi applications worldwide, and offer Delphi and AI consultancy and AI training.

## Support

- Create an issue on [GitHub](https://github.com/GDKsoftware/delphi-mcp-server/issues)
- Visit our website at [www.gdksoftware.com](https://www.gdksoftware.com)

## Commercial Support

This library is MIT licensed and free to use. For companies that depend on it commercially we offer support and maintenance agreements with guaranteed response times, and sponsored development of features you need, such as upcoming MCP specification revisions. Contact us at [gdksoftware.com/contact-us](https://gdksoftware.com/contact-us) or open an issue to get in touch.