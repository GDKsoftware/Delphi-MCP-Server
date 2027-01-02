# Changelog

All notable changes to this project are documented in this file. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [1.0.0] - 2027-01-02

### Added

- Limits on what one client can hold open, each with a settings key:
  `[Server] ReadTimeoutMs` (60000) closes a connection that stays silent
  while the server waits for a request or the rest of one,
  `[Server] MaxSubscriptions` (64) bounds the open `subscriptions/listen`
  streams and `[Tasks] MaxTasks` (1000) bounds the tasks in
  `TMCPInMemoryTaskStore`; a request past either of the last two is
  `-32600` with HTTP status `429` (`EMCPError.LimitReached`). `0` switches a
  limit off. `TMCPSubscriptionsManager.MaxSubscriptions` and
  `TMCPInMemoryTaskStore.Create(MaxTasks)` are the same limits in code.
- `[Security] AllowUnauthenticatedNetwork` (0) and
  `[Security] ExposeExceptionMessages` (0), see Changed.
- `TMCPSchemaValidator.RequireValid` raises `EArgumentException` with every
  validation error of an instance; the tool base classes share it.
- `IMCPRequestContext.ClientAddress` gives a tool the IP address of the HTTP
  client. `[Security] TrustedProxies` lists the proxies whose
  `X-Forwarded-For` header counts for it; by default none does and the address
  is the peer of the connection. `TMCPTransportHints.RemoteAddress`, which
  nothing read, is now `ClientAddress`.
- `[Auth] ResourceMetadataUrl` sets the `resource_metadata` URL of the
  `WWW-Authenticate` challenge explicitly, for metadata published at another
  address than the one derived from `ResourceUri`. Empty keeps the derived
  URL.
- `conformance.bat` / `conformance.ps1` run the MCP conformance suite against
  a build of the server (active suite plus the tasks scenarios), with
  `conformance-baseline.yml` listing the known failures: `logging/setLevel`,
  `resources/subscribe` and server-to-client requests for 2025-11-25 clients,
  which the server does not offer, and the missing `Mcp-Session-Id` of a
  stateless server. The README states what legacy clients do not get.
- Tasks extension (`io.modelcontextprotocol/tasks`) for long-running tool
  calls, off by default (`[Tasks] Enabled`, `MaxRunningTasks`, `TtlMs`,
  `PollIntervalMs`). `MCPServer.TasksManager` advertises the extension and
  serves `tasks/get`, `tasks/update` and `tasks/cancel` (`-32021` without the
  extension, `-32602` for an unknown task or one created by another
  principal, `Mcp-Name` must equal the task id). A tool marked
  `[TaskExecution(Optional|Required)]` answers a declaring client with a
  `CreateTaskResult` and runs on a thread pool limited to `MaxRunningTasks`;
  `EMCPInputRequired` inside it moves the task to `input_required` and the
  tool runs again once `tasks/update` answered every request; a waiting task
  holds no thread. A tool that
  implements `IMCPTaskStarter` hands an `IMCPTaskHandle` to the host, which
  completes, fails or asks for input from its own threads. A starter is
  `Required` unless it carries `[TaskExecution(Optional)]`; then a client
  without the extension gets the result of its `Execute`.
  `IMCPContextTaskStarter` is the same with the `IMCPRequestContext` of the
  `tools/call` passed to `StartTask`. Shutting the tasks manager down stops
  the work it runs but leaves the stored tasks as they are; only
  `tasks/cancel` makes a task `cancelled`.
  `IMCPTaskHandle.HostReference` ties a task to a job of the host; the store
  keeps it and it is never sent to the client. `IMCPRequestContext.TaskId`
  holds the id of the task a tool runs for. `IMCPTaskStore`
  with `TMCPInMemoryTaskStore` as the default; `TMCPServerHost.TaskStore`
  plugs in a durable one and `TMCPServerHost.Tasks` gives the host the
  handles. `MCPServer.Tool.TaskSamples` holds the conformance fixtures
  (`greet`, `slow_compute`, `failing_job`, `protocol_error_job`,
  `confirm_delete`, `multi_input`, `test_tool_with_task`).
- Protocol extensions: a capability manager that also implements
  `IMCPExtensionProvider` (extension id, settings object, the result types it
  owns) is advertised in `server/discover` under `capabilities.extensions`;
  the legacy `initialize` result never lists extensions. An id that is not a
  valid `{vendor-prefix}/{extension-name}` identifier, or one provided twice,
  is an `EMCPConfigurationError`. `IMCPRequestContext.HasClientExtension` and
  `RequireClientExtension` (`-32021` with
  `requiredCapabilities.extensions`) read the extensions a client declares in
  the request's `_meta`. A modern result whose `resultType` is not `complete`
  or `input_required` is only sent when an advertised extension owns that
  type and the client declared it on the request; otherwise the request
  fails with `-32603`.
- Prompts: `MCPServer.Prompt.Base` (`IMCPPrompt`, `TMCPPromptBase`,
  `TMCPPromptBase<T>` with RTTI-derived arguments, `TMCPPromptMessages` for
  text/image/audio/resource-link/embedded-resource content) and
  `MCPServer.PromptsManager` (`prompts/list` with pagination and modern cache
  hints, `prompts/get` with `-32602` for an unknown prompt or a missing
  required argument). `MCPServer.Prompt.SummarizeLogs` (an example that
  embeds `logs://recent` and offers level completion) and
  `MCPServer.Prompt.ContentSamples` (`test_simple_prompt` and friends, the
  conformance fixtures for prompts).
- Resource templates: `IMCPResourceTemplate`, `TMCPResourceTemplateBase`
  (RFC 6570 level 1 and a level 2 subset, `{var}` and `{+var}`),
  `TMCPRegistry.RegisterResourceTemplate`; `resources/templates/list` lists
  them and `resources/read` resolves a URI against them when no exact
  resource matches. `logs://{level}` (`MCPServer.Resource.Logs`) and
  `test://template/{id}/data` (`MCPServer.Resource.Samples`, the conformance
  fixture) are the examples.
- Completion: `MCPServer.CompletionManager` (`completion/complete` for
  `ref/prompt` and `ref/resource`, capped at 100 values with `hasMore`),
  `IMCPCompletable` and `TMCPCompletion`, implemented optionally by a prompt
  or resource template; a target without it answers an empty `values` array.
- `MCPServer.Schema.Validator`: a JSON Schema 2020-12 subset validator (type,
  enum, const, required, properties, items, additionalProperties, minimum,
  maximum, minLength, maxLength, pattern, a same-document `$ref`, a depth
  cap) used by `TMCPToolBase`'s own argument validation and, in DEBUG builds,
  to warn when a tool's `structuredContent` does not match its
  `outputSchema`.
- Schema attributes `SchemaMinLength`, `SchemaMaxLength`, `SchemaPattern`,
  `SchemaDefault`, `SchemaName` (overrides the wire name, honoured by the
  serializer too) and the class-level `SchemaAdditionalProperties` and
  `SchemaDialect` (root schema only).
- `json_schema_2020_12_tool`: a hand-written schema exercising `$schema`,
  `$defs`, `$anchor`, `$ref`, `allOf`/`anyOf` and `if`/`then`/`else`, the
  conformance fixture for schema-keyword preservation.
- `MCPServer.ContentBlocks`: the text/image/audio/resource-link/embedded-
  resource block builders shared by `TMCPToolResult` and
  `TMCPPromptMessages`, so both produce byte-identical content blocks.
- Rewritten stdio transport (`MCPServer.StdioTransport`, `MCPServer.StdioChannel`):
  UTF-8 byte framing on the standard handles instead of Text I/O (`é` and
  other non-ASCII input used to come back mangled), a reader thread that
  answers notifications, client responses and legacy `ping` inline, and
  `[Server] MaxConcurrentRequests` (default 1) worker threads for everything
  else, so responses keep arriving in request order by default.
- `notifications/cancelled` over stdio: the named request stops and gets no
  response (`IMCPRequestContext.IsCancelled`, `CheckCancelled`, `Cancel`,
  `IMCPRequestTracker`). `_meta.progressToken` on a request gets
  `notifications/progress` before its response
  (`IMCPRequestContext.ReportProgress`, monotonic and throttled to one every
  50 ms except the notification that reaches the total).
  `test_tool_with_progress` (`MCPServer.Tool.ContentSamples`) exercises both.
- On EOF, stdin closing drains in-flight work for `ShutdownDrainMs` (2 s
  default) before cancelling what is left; the process no longer waits on a
  request that never finishes.
- A stdio server never writes `settings.ini` next to the executable; the
  Windows console-control handler and the POSIX `SIGINT`/`SIGTERM` handlers,
  and the debug memory-leak report, are skipped in stdio mode.
- Streamable HTTP for both eras in `MCPServer.IdHTTPServer`: the processor's
  HTTP status is answered (400 for modern protocol errors, 404 for an unknown
  method in the modern era, 200 for every legacy JSON-RPC error); `Mcp-Method`
  and `Mcp-Name` are validated against the body for modern requests
  (`MCPServer.HttpHeaders`: strict Base64 sentinel decoding, Accept parsing,
  Origin policy, JSON depth scanner); every 4xx carries a JSON-RPC error body.
- `settings.ini`: `[Server] BindAddress`, `EndpointInfoPath`,
  `MaxRequestBodyBytes`, `MaxJsonDepth`, `MaxConnections`;
  `[Security] AllowedOrigins`.
- `TMCPIdHTTPServer.BoundAddresses`; a `Port` of 0 lets the system choose.
- `TLogger.RedactJson`; request and response bodies are logged at Debug level
  with `_meta`, `requestState`, `inputResponses` and token-like members
  redacted.
- `MIGRATION.md` with the behaviour changes and how to configure them.
- In-process HTTP transport tests (`TIdHTTP` against an ephemeral port) and
  header tests; HTTP golden cases for the modern requests.

- MCP 2026-07-28 at the JSON-RPC layer, on both transports, next to the
  initialize-based revisions 2025-06-18 and 2025-11-25. The era is decided per
  request in `TMCPJsonRpcProcessor.BuildRequestContext`: `initialize` is always
  legacy, a `params._meta` with `io.modelcontextprotocol/protocolVersion` is
  modern, everything else is legacy.
- `server/discover` (`MCPServer.CoreManager`): supported versions,
  capabilities, `_meta.serverInfo`, optional `instructions`, `ttlMs` and
  `cacheScope: "public"`.
- Modern requests: `_meta` validation (`clientCapabilities` required,
  `logLevel` checked, `-32602`), `-32022` with `data.supported` and
  `data.requested` for an unknown revision, `-32020` when the HTTP header and
  the body disagree, `-32601` for the legacy-only methods `ping`,
  `logging/setLevel`, `resources/subscribe` and `resources/unsubscribe`.
- Modern results carry `resultType: "complete"`,
  `_meta.io.modelcontextprotocol/serverInfo` and, for the cacheable methods,
  `ttlMs` and `cacheScope` when the handler did not set them.
- `MCPServer.Errors` (`EMCPError` with code, data and HTTP status, plus
  factories), `MCPServer.RequestContext` (`IMCPRequestContext`, thread-local
  `TMCPRequestContext.Current`, `TMCPTransportHints`), `MCPServer.Capabilities`
  (`TMCPCapabilityBuilder` derives the capabilities from the registered
  managers), and the interfaces `IMCPCapabilityManagerEx`,
  `IMCPCapabilityProvider`, `IMCPManagerEnumerator` and `IMCPRegistryAware` in
  `MCPServer.Types`.
- `TMCPJsonRpcProcessor.ProcessRequestEx` returns body, HTTP status and era;
  `Create(Registry, Settings)` overload; `TMCPStdioTransport.Settings`.
- `settings.ini`: `[Server] Title`, `Description`, `WebsiteUrl`,
  `Instructions`; `[Protocol] LenientModernPing`,
  `DiscoverListsLegacyVersions`, `DiscoverTtlMs`.
- DUnitX test project `tests\MCPServerTests.dpr` (Win32 and Win64) with an
  in-process harness that builds the same registry as `MCPServer.dpr` and
  drives the JSON-RPC processor; era-detection, processor, capability-builder
  and concurrency tests.
- Golden files that pin the wire behaviour: JSON-RPC cases for the legacy and
  the modern era in `tests\golden\legacy` and `tests\golden\modern`, re-recorded
  with `MCP_GOLDEN_RECORD=1`.
- `build-tests.bat` compiles the test project.
- Protocol constants in `MCPServer.Types`: revision names and sets
  (`MCP_PROTOCOL_VERSION_*`, `MCP_LATEST_PROTOCOL_VERSION`,
  `MCP_LEGACY_PROTOCOL_VERSIONS`, `MCP_MODERN_PROTOCOL_VERSIONS`), the MCP
  error codes `MCP_ERROR_HEADER_MISMATCH` (-32020),
  `MCP_ERROR_MISSING_REQUIRED_CLIENT_CAPABILITY` (-32021),
  `MCP_ERROR_UNSUPPORTED_PROTOCOL_VERSION` (-32022) and
  `MCP_ERROR_RESOURCE_NOT_FOUND_LEGACY` (-32002), the reserved `_meta` keys
  (`MCP_META_*`) and `MCP_CACHEABLE_METHODS`.
- `TLogger.StdoutReserved`: while set, console logging always goes to stderr
  and `UseStdErr := False` is refused with a one-time warning.
- README sections "Protocol Versions and Dual-Era Behaviour", the library
  checklist and "Automated tests".
- `TMCPToolResult` (`MCPServer.Tool.Result`): a builder for tool results with
  text, image, audio, embedded resource and resource link content blocks,
  `structuredContent`, `_meta`, per-block annotations and `isError`;
  `EncodeBase64Blob` encodes without line breaks.
- `TMCPToolBase<T>.ExecuteWithContext(Params, Context)` returning a `TValue`
  (a string, a `TMCPToolResult`, a `TJSONObject` for structured content or a
  ready-made `TJSONArray` of content blocks) next to `ExecuteWithParams`;
  `EMCPToolError` for a failure the tool wants reported as an `isError` result.
- Tool metadata through `IMCPToolMetadata` (`annotations`, `icons`) on every
  tool base, with `MarkReadOnly(OpenWorld)` on the tool bases for the two
  hints a client uses to decide about parallel or auto-approved calls
  (`test_simple_text` publishes `readOnlyHint: true, openWorldHint: false`); resource metadata through `IMCPResourceMetadata` (`title`, `size`,
  `annotations`), `IMCPBinaryResource` (`blob` contents) and
  `IMCPCacheableResource` (`ttlMs`, `cacheScope`) on `TMCPResourceBase<T>`.
- `TMCPToolsManager` and `TMCPResourcesManager`: `AddTool` / `AddResource`
  for instances outside `TMCPRegistry`, `ListTtlMs` and `ListCacheScope` for
  the modern list results.
- Schema attributes `SchemaTitle`, `SchemaFormat`, `SchemaMinimum` and
  `SchemaMaximum`.
- Example tools `test_simple_text`, `test_image_content`, `test_audio_content`,
  `test_embedded_resource`, `test_multiple_content_types` and
  `test_error_handling` (`MCPServer.Tool.ContentSamples`) and the resources
  `test://static-text` and `test://static-binary`
  (`MCPServer.Resource.Samples`): one example per content type, and the
  fixtures the conformance suite calls.
- `EMCPError.UnknownTool` and `EMCPError.ResourceNotFound(Uri, Era)`;
  `MCP_CACHE_SCOPE_PUBLIC` and `MCP_CACHE_SCOPE_PRIVATE`.
- Tests for the tool result builder, the serializer, the schema generator and
  the tools and resources managers in both eras.
- Multi round-trip requests (MCP 2026-07-28): `EMCPInputRequired`,
  `TMCPInputRequests` and `TMCPInputResponse` in `MCPServer.Mrtr`; the
  processor answers `tools/call`, `resources/read` and `prompts/get` with an
  `InputRequiredResult` (`resultType: input_required`, `inputRequests`,
  `requestState`), validates `inputResponses` on the retry (`-32602` when
  not an object of objects), only sends input requests the client declared
  a capability for (`-32021` otherwise) and answers `-32603` to legacy
  clients. `IMCPRequestContext` gains `InputResponses`, `RequestState` and
  `TryGetInputResponse`.
- `TMCPRequestStateSealer` (`MCPServer.RequestState`): HMAC-SHA256 sealed
  `requestState` tokens bound to the method, a digest of the request
  parameters, the principal and an expiry; `[Security] RequestStateKey` and
  `RequestStateTtlSeconds` in `settings.ini`.
- Streaming HTTP responses (`MCPServer.HttpStream`): when a request accepts
  `text/event-stream` and its handler sends a notification, the response is a
  chunked SSE stream (`X-Accel-Buffering: no`) with the notifications before
  the final JSON-RPC response; a client that disconnects cancels the request,
  which is the only cancellation over HTTP: a `notifications/cancelled`
  arrives on a connection of its own and is answered `202` and dropped.
  `notifications/progress` therefore reaches HTTP clients in both eras.
- `IMCPRequestContext.Log` and `LogJson`: `notifications/message` on the
  request's own stream, only when the request carries
  `_meta.io.modelcontextprotocol/logLevel` and the level is at or above it;
  `TMCPLogLevel` and `MCP_LOG_LEVELS` in `MCPServer.Types`.
- `[Security] AllowedHosts` (`TMCPHostPolicy`): `Host` header allow-list,
  `403` for other hosts; `[Server] ExposeDiagnosticsResources` to keep
  `logs://recent`, `logs://{level}` and `server://status` off a server that
  strangers can reach; `TMCPResourcesManager.RemoveResourceTemplate`.
- Authentication (`MCPServer.Authorization`): `IMCPAuthorizer` on
  `TMCPIdHTTPServer.Authorizer`, `TMCPStaticBearerAuthorizer` (constant-time
  comparison), the abstract `TMCPOAuthResourceServerAuthorizer` (mandatory
  audience and expiry checks, `RequiredScopes`) and
  `TMCPIntrospectionAuthorizer` (RFC 7662). `401`/`403`/`400` with
  `WWW-Authenticate: Bearer` challenges (`resource_metadata`, `error`,
  `scope`), the RFC 9728 protected resource metadata document at
  `/.well-known/oauth-protected-resource[<Endpoint>]`, `[RequiresScope]` on
  tool classes, `Principal`, `Scopes` and `HasScope` on the request context,
  and `[Auth] BearerTokens`, `AuthorizationServers`, `ResourceUri` and
  `ScopesSupported` in `settings.ini`. The stdio transport never
  authenticates.
- `subscriptions/listen` (`MCPServer.SubscriptionsManager`): long-lived
  change notification streams with the acknowledgement first, the honoured
  filter, `_meta.io.modelcontextprotocol/subscriptionId` on every message,
  SSE keep-alive comments over HTTP, a dedicated thread over stdio,
  cancellation by closing the stream or `notifications/cancelled`, and a
  completion response when the server closes the subscription.
  `IMCPSubscriptionHub` and `IMCPKeepAlive` in `MCPServer.Types`.
- `ChangeNotifier` on `TMCPToolsManager`, `TMCPPromptsManager` and
  `TMCPResourcesManager`: with a hub assigned the modern capabilities announce
  `listChanged` and `resources.subscribe`, and `AddTool`, `RemoveTool`,
  `AddPrompt`, `RemovePrompt`, `AddResource`, `RemoveResource`,
  `AddResourceTemplate` and `ResourceUpdated` notify the subscribed clients.
  `HasTool` and `HasPrompt`. The managers' lists are lock-guarded.
- Example tools `test_trigger_tool_change`, `test_trigger_prompt_change` and
  `test_trigger_resource_change` (`MCPServer.Tool.SubscriptionSamples`), the
  diagnostic hooks of the conformance suite's subscription checks.
- Example tools `test_logging_tool` (`MCPServer.Tool.ContentSamples`) and
  `test_streaming_elicitation` (`MCPServer.Tool.InputRequiredSamples`), the
  diagnostic tools of the conformance suite's stateless scenario.
- Example tools `test_input_required_result_elicitation`, `_sampling`,
  `_list_roots`, `_request_state`, `_multiple_inputs`, `_multi_round`,
  `_tampered_state`, `_capabilities` and `test_missing_capability`
  (`MCPServer.Tool.InputRequiredSamples`) and the prompt
  `test_input_required_result_prompt`: the multi round-trip fixtures of the
  conformance suite.
- `MCPServer.Host` (`TMCPServerHost`): the manager composition behind one
  class, for an application that embeds the server. `StartHttp` returns as soon
  as the server listens, `Stop` and `StartHttp` are idempotent, and `AddTool`,
  `RemoveTool`, `HasTool`, `AddResource` and `AddPrompt` fill the managers
  directly. A host publishes only what it was given; `SeedFromGlobalRegistry`,
  set before the managers are built, takes `TMCPRegistry` instead, so two hosts
  in one process publish exactly what each of them was handed.
  `[Server] ExposeDiagnosticsResources` is honoured either way. `Create` reads
  no settings file, `Create(SettingsFile)` reads the file it is named and
  writes none, and `Create(Settings)` takes a `TMCPSettings` the caller keeps
  owning; only the standalone server reads `settings.ini` from the executable's
  directory. `RunStdio` is the blocking console entry point and
  `RunStdioWith(Input, Output)` runs the same dispatch over two streams.
  `TMCPServerApplication` is built on the host, so the composition exists once.
- `TMCPToolsManager.Create(SeedFromRegistry)`, and the same overload on
  `TMCPResourcesManager` and `TMCPPromptsManager`: a manager that starts empty
  instead of reading `TMCPRegistry`. The parameterless constructor still seeds.
- `TMCPIdHTTPServer.BoundPort`: the port the listener took, which is the one to
  dial after `Port = 0`. A loopback or all-interfaces server on port 0 now
  claims one ephemeral port and gives it to both the IPv4 and the IPv6 binding,
  so the bound port is the same one whichever family a client resolves first.
- `MCPServer.Tool.Method` (`TMCPMethodTool`): a tool whose shape comes from a
  method. The input schema is generated from the parameter list, the arguments
  are marshalled onto it, the method is invoked and its result is converted
  back to JSON: `{"ok": true}` for a procedure, `{"result": ...}` for a
  function. `MarshalArgument`, `ResultToJson`, `ReleaseResult` and
  `ReleaseArguments` are virtual. By default the tool frees every object it
  marshalled from the arguments and every object the method returned; a method
  that keeps what it is handed, or hands back something it still owns,
  overrides the matching release to do nothing.
- `TMCPSchemaGenerator.GenerateSchemaFromMethod`, `GenerateSchemaFromType` and
  `GenerateSchemaFromMethodResult`: the input schema of a parameter list, the
  schema of a single type, and the `{"result": ...}` wrapper of a return type.
  An untyped parameter, and a `var` or `out` parameter, are refused with an
  `EArgumentException` naming the parameter, because a tool answers with its
  result and not through its arguments. `$schema` from `[SchemaDialect]` stays
  on the root schema and is never copied into a parameter or result member.
- `TMCPSerializer.JsonToValue` and `ValueToJson`: the runtime marshal on a
  `TRttiType` rather than a class. `JsonToValue` appends every object it
  created to the list the caller passes, so the caller can free them.
- `TMCPHeaderValue.Encode`: the counterpart of `TryDecode`, passing a
  header-safe value through and wrapping anything else in the `=?base64?...?=`
  sentinel. `MCP_HEADER_SESSION_ID`, `MCP_HEADER_PROTOCOL_VERSION`,
  `MCP_HEADER_METHOD` and `MCP_HEADER_NAME` in `MCPServer.Types` are the one
  place the four MCP header names are spelled; the HTTP server and the JSON-RPC
  processor read them from there.
- Records are first-class in a schema and on the wire.
  `MCPServer.Schema.Generator` describes a record as the `type: object` a class
  produces, with one property per public field, `required` for the fields
  without `[Optional]`, and the same depth guard, so records nest, hold arrays,
  hold classes, sit inside classes and cannot recurse forever. Every schema
  attribute that works on a class property works on a record field.
  `MCPServer.Serializer` builds a record from a JSON object and writes one back
  out; a record is a value and is never put up for freeing, while an object it
  holds is. `TMCPMethodTool` therefore takes a record parameter and returns a
  record result with no special case of its own. A `TGUID` is described as a
  `string` with `format: uuid` and travels as
  `f81d4fae-7dec-11d0-a765-00a0c91e6bf6`, read with or without braces, because
  its `D4` member is an anonymous array `System` publishes no type for. A
  record whose unit publishes no field RTTI has no fields to describe and keeps
  the `string` every record was published as; a method tool refuses such a
  record as a parameter, naming the record and the
  `{$RTTI EXPLICIT FIELDS([vcPublic])}` that fixes it, and publishes no output
  schema for it as a result.
- `TMCPSchemaGenerator` refuses a field, property or array element whose type
  carries no RTTI at all, with an `EArgumentException` naming the member.
  Reading the type kind off a member that has none was an access violation, and
  a `TGUID` was the way into it.
- Delphi 11 Alexandria project files `src/MCPServer.D11.dproj` and
  `tests/MCPServerTests.D11.dproj`, which build the same units into a separate
  `D11` output directory. The source itself needs nothing newer than
  Alexandria; only the Athens project files (`ProjectVersion 20.3`) did.

### Changed

- The `calculate` tool writes its numbers with a decimal point whatever the
  regional settings of the server are. It followed those settings, so a
  server with a decimal comma answered `2 add 3,5 = 5,5`.
- `[Server] MaxRequestBodyBytes` holds for every request body, chunked ones
  included, and is applied while the body arrives: the server keeps nothing
  of a body that is over the limit (`MCPServer.HttpRequestBody`), reads at
  most twice the limit before it answers `413`, and closes the connection
  when the body continues past that. The `Host`, `Origin` and bearer-token
  headers are checked before the body is read; a request they refuse is
  answered `403` or `401` when its body fits the limit and gets a closed
  connection otherwise.
- The HTTP server does not start on an address beyond loopback without an
  authorizer; `Start` raises `EMCPConfigurationError`.
  `[Security] AllowUnauthenticatedNetwork=1` starts it with a warning.
- `[Server] MaxConnections` defaults to 256, and `0` stands for that default
  (it was unlimited); `-1` is unlimited. `TMCPSettings.TryGetConnectionLimit`
  gives the limit in effect.
- The message of an exception the server did not expect stays on the
  server: a tool result, a resource read, a failed task and a JSON-RPC
  internal error carry the text `internal error`, and the log gets the
  exception class and message. `EMCPError`, `EMCPToolError` and
  `EArgumentException` texts are sent as before.
  `[Security] ExposeExceptionMessages=1` restores the old texts.
- `TMCPToolBase<T>` and `TMCPToolBase<T, R>` validate the arguments against
  the generated schema, as `TMCPToolBase` and method tools do, so
  `[SchemaMinimum]`, `[SchemaMaximum]`, `[SchemaMinLength]`,
  `[SchemaMaxLength]`, `[SchemaPattern]` and `[SchemaEnum]` are enforced
  before the tool runs.
- A request the server rejects because of the request itself is logged as a warning, `Request rejected (<code>): <message>`, instead of as an error: parse error (`-32700`), invalid request (`-32600`), method not found (`-32601`), invalid params (`-32602`), `HeaderMismatch` (`-32020`), `MissingRequiredClientCapability` (`-32021`), `UnsupportedProtocolVersion` (`-32022`) and the legacy resource not found (`-32002`). An internal error (`-32603`) and any other code are still logged as `[ERROR] Error processing request`. `EMCPError.IsClientError` makes that decision.
- `tests\golden\legacy\tools-list.json` and `tests\golden\modern\tools-list.json`
  list the seven task example tools.
- The random bytes that sign `requestState` come from `MCPServer.SecureRandom`,
  shared with the task ids, and `requestState` uses `TNetEncoding.Base64URL`
  instead of its own base64url code; when the operating system provides no
  random bytes the error is `EMCPSecureRandom` instead of `EMCPRequestStateKey`,
  which is gone.
- `IMCPRequestContext` has two new methods, `HasClientExtension` and
  `RequireClientExtension`; a class of your own that implements the
  interface needs them too.
- `build.bat` and `build-tests.bat` keep a `DELPHI_PATH` set in the
  environment instead of overwriting it, so another Delphi installation can be
  used without editing the scripts.

- `MCPServer.Application` holds the wiring the executable used to repeat for
  each transport: `TMCPServerApplication` builds a `TMCPServerHost` seeded from
  the global registry, `RunHttp` and `RunStdio` drive it, and the program file
  is the command-line entry point only.
- The content block helpers, the protocol version helpers and the redaction
  helpers are class functions on `TMCPContentBlock`, `TMCPProtocolVersion` and
  `TLogger`; `MCPServer.Schema.Generator` keeps its RTTI context in a class
  variable instead of an `initialization` section.
- A type the schema generator cannot describe is refused instead of published
  as a string. A parameter, property or field whose type is a pointer,
  procedure or method reference, class reference, interface or variant raises
  `EArgumentException` naming the member and its type, and so does a record
  whose unit publishes no field RTTI, which would otherwise be published as an
  object with no members.
- `IMCPAuthorizer.Authorize` returns a `TMCPAuthResult`, a custom authorizer
  overrides `TryValidateToken`, `TMCPLineReader.TryReadLine` returns a
  `TMCPLine`, `TMCPSchemaValidator.TryValidate` replaces `Validate`, and
  `TMCPResourceTemplateBase.CompilePattern` returns a `TMCPCompiledTemplate`.
- `TMCPRegistry` raises `EMCPRegistryNotFound`, the managers raise
  `EMCPError.MethodNotFound` for a method they do not handle, and
  `TMCPIdHTTPServer` raises `EMCPConfigurationError`; no code path raises the
  base `Exception` any more.

- `TMCPToolBase` (the non-generic, hand-written-schema base) now validates
  its arguments against `BuildSchema` before calling the tool: the abstract
  method a descendant overrides is `DoExecute`, not `Execute`, which is now
  a concrete template method. Tools deriving from `TMCPToolBase` previously
  got no argument validation at all; `TMCPToolBase<T>` and
  `TMCPToolBase<T, R>` are unaffected (their arguments already go through
  `TMCPSerializer`).
- The property name a tool or prompt parameter class publishes on the wire
  is looked up the same way in both directions: `TMCPSerializer` honours
  `[SchemaName]` for deserializing and serializing, not only the schema
  generator.
- Non-ASCII input over stdio is decoded and echoed back unchanged; Text I/O
  decoded stdin with the console code page, corrupting characters outside it
  (a Windows console defaults to an ANSI code page, not UTF-8).
- A duplicate request id on stdio while the first is still in flight is
  `-32600`, answered at once, instead of being queued behind it.
- `settings.ini`: `[Server] MaxConcurrentRequests` (default 1).
- The server binds to loopback (`127.0.0.1` and `::1`) when `Host` is
  `localhost`; it listened on every interface. A non-loopback `Host` or an
  explicit `BindAddress` binds elsewhere.
- The `Origin` header is validated on every request, also with CORS disabled
  (it was only checked when CORS was on): loopback origins on any port pass,
  other origins must be in `[Security] AllowedOrigins` or `[CORS]
  AllowedOrigins`, `null` is refused; a rejected origin gets `403` with a
  JSON-RPC error body and `Vary: Origin`.
- GET and DELETE on the MCP endpoint answer `405` with `Allow: POST, OPTIONS`
  (GET answered an endpoint document or an immediately closed stream);
  OPTIONS answers `204`; an unknown path `404` without a body.
- Notifications and client responses get `202` with an empty body instead of
  Indy's HTML body; SSE responses lose the `id:` line and the duplicate
  `Connection` header; the CORS headers list `POST, OPTIONS`, the modern
  request headers and `WWW-Authenticate`, and reflect a preflight's
  `Access-Control-Request-Headers`.
- A legacy request whose `MCP-Protocol-Version` header names an unknown
  revision gets `400` (it got `200`).
- TLS 1.0 and 1.1 are no longer offered on the OpenSSL 1.0.2 handler.
- `USE_TAURUS_TLS` is defined in `src\MCPServer.inc`; the build scripts pass
  `-Isrc`. The test program is `tests\MCPServerTests.dpr`.
- An `initialize` request that carries modern `_meta` is a modern request and
  therefore an unknown method (`-32601`, HTTP 404), as a modern client probing
  the server expects; only an `initialize` without modern `_meta` is legacy.
- `initialize` answers the requested revision when it is `2025-06-18` or
  `2025-11-25`, otherwise `2025-11-25` (it always answered `2025-06-18`). The
  result no longer contains the non-standard `sessionId` and the
  `tools.supportsProgress` / `tools.supportsCancellation` keys;
  `tools.listChanged: false` is added. No `Mcp-Session-Id` header is minted;
  `TMCPCoreManager.SessionID` returns an empty string.
- Message-shape errors use the JSON-RPC codes: `-32600` for batch arrays,
  `id: null`, a missing or non-string `method` and a missing `jsonrpc`
  (batch arrays were `-32700`, `id: null` was treated as a notification and
  a missing `jsonrpc` was accepted); `-32602` for a `params` that is not an
  object. Client responses (`result` or `error` without `method`) are ignored.
- The `initialize` capabilities come from the registered managers
  (`IMCPCapabilityProvider`); a registry with only a tools manager no longer
  advertises resources.
- The `JSONRPC_*` error-code constants are defined once in `MCPServer.Types`.
  `MCPServer.JsonRpcProcessor` keeps them as aliases, so existing consumer
  code compiles unchanged; the unused duplicate block in
  `MCPServer.IdHTTPServer` is gone.
- `TMCPRegistry` creates its dictionaries in a class constructor. Registration
  must complete before the managers are created (before
  `TMCPIdHTTPServer.Start` or `TMCPStdioTransport.Run`); this was already the
  case and is now documented, also for `TServerStatusResource.SetNamePrefix`.
- `TMCPStdioTransport.Create` forces `TLogger.UseStdErr := True` and sets
  `TLogger.StdoutReserved`. Library consumers that create the transport with
  console logging enabled and never set `UseStdErr` now get their log lines on
  stderr instead of corrupting the MCP channel on stdout.
- `tools/call` with an unknown tool answers `-32602` with `data.name` (it
  answered an `isError` result "Tool not found"); a missing or empty `name`
  and an `arguments` that is not an object are `-32602` as well (they were an
  `isError` result "Invalid tool parameters").
- `resources/read` for an unknown URI answers `-32002` with `data.uri` for
  initialize-based clients and `-32602` with `data.uri` for modern clients (it
  answered a text content "Error: Resource not found"); a missing `uri` is
  `-32602`, a read that raises is `-32603`.
- Tool arguments are checked against the schema before the tool runs: a
  missing required parameter, a value of the wrong JSON type, a fraction for an
  integer or an unknown enumeration name is an `isError` result that names the
  parameter. Missing parameters were silently defaulted and wrong types
  coerced.
- Every `tools/call` result has a `content` array; a typed result
  (`TMCPToolBase<T, R>`) gets a text block with the compact JSON next to
  `structuredContent`, so clients without structured-content support see it.
- Tools and resources are listed in registration order (they were listed in
  dictionary order).
- Generated schemas: integer properties are `integer` (they were `number`),
  `TDateTime` is a `string` with `format: date-time`, enumerations, sets,
  dynamic arrays, `TList<T>` and nested classes get typed schemas, and a tool
  without parameters gets `additionalProperties: false`.
- Serialisation of results and resource data: enumerations by name (they were
  written as booleans), sets and dynamic arrays as arrays, `nil` objects as
  `null`, `TDateTime` as an ISO 8601 string (the `logs://recent` timestamps and
  the `server://status` times were floating-point day numbers).
- `resources/list` carries `title`, `size` and `annotations` when the resource
  provides them and omits an empty `description` or `mimeType`. Modern
  `tools/list`, `resources/list`, `resources/templates/list` and
  `resources/read` results carry `ttlMs` and `cacheScope` from the manager or
  the resource.
- `logs://recent` no longer writes an access-log entry on every read;
  `project://info` reports `MCP 2026-07-28 (initialize-based: 2025-11-25,
  2025-06-18)` and is cacheable for an hour (`cacheScope: public`).
- A record-typed property of a tool's parameter class is published as the
  `type: object` its public fields describe and filled from that object. It
  used to be published as a `string` and dropped when the arguments were
  unmarshalled. Every other property the generator cannot describe, a variant,
  an interface, a method pointer or a class reference, keeps that `string`, so
  a tool that listed before lists now. MIGRATION.md carries the detail.

### Fixed

- `TPathBoundary.IsWithin` compares paths with the case sensitivity of the
  platform: case-sensitive on Linux, case-insensitive on Windows.
- The digest of `params` that binds a `requestState` to its request is the
  same whichever Delphi version built the server. It took the escapes of a
  string from `System.JSON`, which writes `/` as `\/` up to Delphi 11 and as
  `/` from Delphi 12 on, so among instances that share a `RequestStateKey` one
  built with Delphi 11 rejected the retry of a request with a `/` in a name or
  string value when the token came from one built with Delphi 12 or later, and
  the other way round. `TMCPRequestStateSealer` writes those escapes itself;
  the digest of a given `params` on Delphi 12 and later stays what it was.
- The test suite passes on Linux64 and when built with Delphi 11. It compared
  raw response text that held a `/`, a Windows path separator, the line break
  of Windows and a decimal comma. Golden case files take `lineBreaks` and
  `document` for text that differs per platform or compiler (see
  `tests/golden/README.md`).
- `TLogger.ExternalText` also replaces C1 control characters (NEL included), the line and paragraph separators U+2028 and U+2029, format characters such as the bidi embeddings, overrides and isolates and the zero-width characters, the other Unicode default-ignorable code points (variation selectors, Hangul fillers, tag characters) and an unpaired surrogate. A client could otherwise start a new line in a log viewer that breaks on U+2028, or reorder or hide part of a logged value. The error message of a failed task and of a failed stdio subscription goes through `ExternalText` as well.
- The signature of a `requestState` is checked before the digest of `params` is computed, so a token that does not verify costs no work on `params`, and the digest sorts the members of an object once instead of looking every name up again, which took time quadratic in the number of members. The digest of a given `params` is the same as before. `TMCPRequestStateSealer.Open` has an overload that takes the digest as a function.
- A request method that arrives without an `id` (`tools/list`, `tools/call`, `resources/read`, `initialize`, `ping`, ...) is not run. The processor handed every message without an `id` to the manager of its method and dropped what came back, so the `TJSONObject` with the result was never freed. Only a method that starts with `notifications/` runs as a notification; the answer to both is still `202` with an empty body, and an object a notification handler returns is freed.
- Text taken from a request reaches the log on one line and at most 200 characters long: `TLogger.ExternalText` replaces control characters with a space and ends a value it cut with its original length. It is applied to the method, tool, prompt and completion argument names, the resource URI, the request id, the cancellation reason, the client name and version, the `Origin` and `Host` headers and the error message of a failed request, which used to be logged as they came in, line breaks included. An HTTP request body that is too large or nested too deep is rejected before it is logged instead of after, and `TLogger.DebugJson` parses and redacts a message only when the log level is DEBUG.
- A `TDateTime` without a zone offset was read as UTC and written back as local time, so `2026-10-18T14:30:00` reached a handler as 16:30 on a server two hours east of UTC and went back as `16:30:00.000+02:00`. A date-time without an offset is local time and keeps its clock time; one with `Z` or an offset is converted to local time.
- The "RequestStateKey is not set" warning appeared twice when a stdio server started without a key, and once when it had one: the transport builds its processor on default settings and then hands it the real ones, and every sealer it built logged. The processor warns when it is handed settings without a key, so a stdio server and an HTTP server each warn once, and only when the key is not set.
- A `TDate` or `TTime` parameter, property or record field could not be filled: the schema announces a `string` with `format: date` or `format: time`, but `TMCPSerializer` read only a number, so every call failed with "expected a number", and a `TDate` or `TTime` result went out as a number. Both travel as ISO 8601 strings: a `TDate` as `yyyy-mm-dd`, a `TTime` as `hh:mm:ss` (with milliseconds when there are any, read from `hh:mm` as well). A `TTime` has no zone, so a time with `Z` or an offset is refused. The schema of a `TTime` says so: it carries a `pattern` and a description of exactly that text instead of `format: time`, which JSON Schema defines as RFC 3339 `full-time`, with seconds and a zone offset. `[SchemaDescription]` and `[SchemaPattern]` replace the generated description and pattern rather than adding a second key.
- `TMCPIntrospectionAuthorizer` sends the client credentials for the introspection endpoint as a single-line `Authorization: Basic` header. It encoded them with `TNetEncoding.Base64`, which inserts a line break after every 76 characters, so a `client_id:client_secret` of 57 bytes or more broke the request and every token was rejected; it now uses `TNetEncoding.Base64String`.
- The `resource_metadata` URL in the `WWW-Authenticate` challenge is derived from `[Auth] ResourceUri` when it is set (RFC 9728: origin of the resource, `/.well-known/oauth-protected-resource`, then the path of the resource). It used to be built from `Protocol`, `Host` and the listening port, so a server behind a reverse proxy sent clients to `http://localhost:8080/...` instead of its public address. `TMCPProtectedResourceMetadata.UrlFor` does the derivation and `PathFor` gives the matching path, which the server now also serves without a token when it differs from `/.well-known/oauth-protected-resource<Endpoint>`. `TMCPResourceLocation.TryParse` splits a resource URI into scheme, authority and path.
- A record that failed to convert halfway leaked the objects it already held:
  `TMCPSerializer.JsonToValue` adds them to the caller's list only once the
  whole record is built, so `{"line": {"sku": "a"}, "count": "x"}` created an
  object and destroyed none. The half-built record is emptied on the way out,
  the way a nested class already was.
- Enumeration sets with more than 64 elements were truncated when serialised,
  and a JSON number outside the range of its target integer type was silently
  wrapped instead of rejected.
- `TServerStatusResource.SetNamePrefix` removed the old registration before
  adding the new one, so a failure left the server without a status resource.
- `logs://recent` and `logs://{level}` leaked their result when reading the
  log buffer failed.
- A rejected `Origin` or `Host` now answers `403` with the CORS headers, so a
  browser can read the error instead of seeing an opaque failure.
- `TServerStatusResource` request and connection counters and the SSE event-id
  counter are updated atomically; they were plain increments shared by all
  Indy connection threads.
- `logs://recent` answered "Error reading resource: Invalid pointer operation":
  the copied log entries were owned by two lists and freed twice.
- `TMCPSerializer` serialised `TList<T>` and `TObjectList<T>` properties as an
  object with `count` and `capacity` members. They are JSON arrays now, so
  `project://info` lists its features and `logs://recent` its entries.
- `server://status` was declared but never registered by the executable; the
  unit registers it by default now, and `SetNamePrefix` replaces that
  registration instead of adding a second URI (`TMCPRegistry.UnregisterResource`
  is new).
- `resources/read` without `params` raised an access violation (returned as
  `-32603`); it is now handled like a missing `uri`.
- `tools/call` without `arguments` raised an access violation inside the tool
  (returned as an `isError` result); the tool now receives an empty object.
- The result object of a `TMCPToolBase<T, R>` tool was cloned into
  `structuredContent` and never freed; every call leaked it.
- Enumeration properties of a result were serialised as booleans.
- Resource templates compiled their pattern into one shared `TRegEx` and
  matched on it from every Indy thread at once; matching is thread-safe now.
  Template variables are percent-decoded only: a `+` in a URI stays a `+`.
- The stdio worker threads could still be running when the transport was
  freed after the drain timeout; the transport now leaves the shared objects
  in place for them instead of freeing them under a running thread.
- The stdio line reader read a line longer than the limit into memory before
  rejecting it; it now discards such a line chunk by chunk up to its newline.
- `TMCPLegacySession` was read and written by several threads without a
  lock.
- Origin allow-list entries without a port did not match an `Origin` header
  that spelled out the default port (`https://app.example:443`), and the
  other way round.
- `jsonrpc`, `method`, `protocolVersion`, `MCP-Name` and the cancel `reason`
  were accepted when they were numbers, because `TJSONNumber` descends from
  `TJSONString`; `IsJsonString` in `MCPServer.Types` tells them apart.
- `completion/complete` for an unknown `ref/resource` answers `-32002` to a
  legacy client (`-32602` stays for a modern one).
- `TMCPCompletionManager` did not hold a reference to the prompts and
  resources managers it was given as interfaces.
- The `/info` endpoint listed the protocol versions in a fixed string; it
  now derives them from the supported version lists, newest first.
- An invalid JSON literal in a `[SchemaDefault]` attribute raises
  `EArgumentException` instead of being silently dropped.
- A tool result that fails to serialise no longer leaks the partial JSON
  object; the DEBUG `outputSchema` check no longer leaks the schema.
- `build.bat` and `build-tests.bat` quote the TaurusTLS path they pass to the
  compiler, so a path with a space no longer splits the `-I` and `-R`
  arguments, and a build without TaurusTLS no longer passes a bare `-R`.
