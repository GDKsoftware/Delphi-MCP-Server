program MCPServer;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.SyncObjs,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ENDIF}
  {$IFDEF POSIX}
  Posix.Signal,
  {$ENDIF}
  MCPServer.Types in 'Protocol\MCPServer.Types.pas',
  MCPServer.Errors in 'Protocol\MCPServer.Errors.pas',
  MCPServer.RequestContext in 'Protocol\MCPServer.RequestContext.pas',
  MCPServer.Capabilities in 'Protocol\MCPServer.Capabilities.pas',
  MCPServer.Extensions in 'Protocol\MCPServer.Extensions.pas',
  MCPServer.SecureRandom in 'Protocol\MCPServer.SecureRandom.pas',
  MCPServer.HttpHeaders in 'Server\MCPServer.HttpHeaders.pas',
  MCPServer.HttpStream in 'Server\MCPServer.HttpStream.pas',
  MCPServer.HttpRequestBody in 'Server\MCPServer.HttpRequestBody.pas',
  MCPServer.Serializer in 'Protocol\MCPServer.Serializer.pas',
  MCPServer.Schema.Generator in 'Protocol\MCPServer.Schema.Generator.pas',
  MCPServer.Schema.Validator in 'Protocol\MCPServer.Schema.Validator.pas',
  MCPServer.ContentBlocks in 'Protocol\MCPServer.ContentBlocks.pas',
  MCPServer.Logger in 'Core\MCPServer.Logger.pas',
  MCPServer.PathBoundary in 'Core\MCPServer.PathBoundary.pas',
  MCPServer.Settings in 'Core\MCPServer.Settings.pas',
  MCPServer.Task.Types in 'Core\MCPServer.Task.Types.pas',
  MCPServer.TaskHandle in 'Core\MCPServer.TaskHandle.pas',
  MCPServer.TaskStore.Memory in 'Core\MCPServer.TaskStore.Memory.pas',
  MCPServer.Application in 'Core\MCPServer.Application.pas',
  MCPServer.Authorization in 'Core\MCPServer.Authorization.pas',
  MCPServer.IpNetwork in 'Core\MCPServer.IpNetwork.pas',
  MCPServer.Registration in 'Core\MCPServer.Registration.pas',
  MCPServer.ManagerRegistry in 'Core\MCPServer.ManagerRegistry.pas',
  MCPServer.Tool.Base in 'Tools\MCPServer.Tool.Base.pas',
  MCPServer.Tool.Result in 'Tools\MCPServer.Tool.Result.pas',
  MCPServer.Resource.Base in 'Resources\MCPServer.Resource.Base.pas',
  MCPServer.Prompt.Base in 'Prompts\MCPServer.Prompt.Base.pas',
  MCPServer.IdHTTPServer in 'Server\MCPServer.IdHTTPServer.pas',
  MCPServer.ClientAddress in 'Server\MCPServer.ClientAddress.pas',
  MCPServer.StdioTransport in 'Server\MCPServer.StdioTransport.pas',
  MCPServer.StdioChannel in 'Server\MCPServer.StdioChannel.pas',
  MCPServer.Host in 'Server\MCPServer.Host.pas',
  MCPServer.JsonRpcProcessor in 'Protocol\MCPServer.JsonRpcProcessor.pas',
  MCPServer.CoreManager in 'Managers\MCPServer.CoreManager.pas',
  MCPServer.ToolsManager in 'Managers\MCPServer.ToolsManager.pas',
  MCPServer.TasksManager in 'Managers\MCPServer.TasksManager.pas',
  MCPServer.ToolTaskRun in 'Managers\MCPServer.ToolTaskRun.pas',
  MCPServer.ResourcesManager in 'Managers\MCPServer.ResourcesManager.pas',
  MCPServer.PromptsManager in 'Managers\MCPServer.PromptsManager.pas',
  MCPServer.CompletionManager in 'Managers\MCPServer.CompletionManager.pas',
  MCPServer.SubscriptionsManager in 'Managers\MCPServer.SubscriptionsManager.pas',
  MCPServer.Resource.Server in 'Resources\MCPServer.Resource.Server.pas',
  MCPServer.Tool.Echo in 'Tools\MCPServer.Tool.Echo.pas',
  MCPServer.Tool.GetTime in 'Tools\MCPServer.Tool.GetTime.pas',
  MCPServer.Tool.ListFiles in 'Tools\MCPServer.Tool.ListFiles.pas',
  MCPServer.Tool.Calculate in 'Tools\MCPServer.Tool.Calculate.pas',
  MCPServer.Resource.Logs in 'Resources\MCPServer.Resource.Logs.pas',
  MCPServer.Resource.Project in 'Resources\MCPServer.Resource.Project.pas',
  MCPServer.Tool.ContentSamples in 'Tools\MCPServer.Tool.ContentSamples.pas',
  MCPServer.Tool.InputRequiredSamples in 'Tools\MCPServer.Tool.InputRequiredSamples.pas',
  MCPServer.Tool.TaskSamples in 'Tools\MCPServer.Tool.TaskSamples.pas',
  MCPServer.Tool.SubscriptionSamples in 'Tools\MCPServer.Tool.SubscriptionSamples.pas',
  MCPServer.Resource.Samples in 'Resources\MCPServer.Resource.Samples.pas',
  MCPServer.Prompt.SummarizeLogs in 'Prompts\MCPServer.Prompt.SummarizeLogs.pas',
  MCPServer.Prompt.ContentSamples in 'Prompts\MCPServer.Prompt.ContentSamples.pas';

var
  ShutdownEvent: TEvent;

{$IFDEF MSWINDOWS}
function ConsoleCtrlHandler(dwCtrlType: DWORD): BOOL; stdcall;
begin
  Result := True;
  case dwCtrlType of
    CTRL_C_EVENT,
    CTRL_BREAK_EVENT,
    CTRL_CLOSE_EVENT,
    CTRL_LOGOFF_EVENT,
    CTRL_SHUTDOWN_EVENT:
    begin
      TLogger.Info('Shutdown signal received');
      if Assigned(ShutdownEvent) then
        ShutdownEvent.SetEvent;
    end;
  end;
end;
{$ENDIF}

{$IFDEF POSIX}
procedure SignalHandler(SigNum: Integer); cdecl;
begin
  TLogger.Info('Signal ' + IntToStr(SigNum) + ' received');
  if Assigned(ShutdownEvent) then
    ShutdownEvent.SetEvent;
end;
{$ENDIF}
  
procedure RunServer(const UseStdio: Boolean);
begin
  const Application = TMCPServerApplication.Create(not UseStdio);
  try
    if UseStdio then
      Application.RunStdio
    else
      Application.RunHttp(ShutdownEvent);
  finally
    Application.Free;
  end;
end;

function HasStdioFlag: Boolean;
var
  I: Integer;
  Param: string;
begin
  Result := False;
  for I := 1 to ParamCount do
  begin
    Param := ParamStr(I).ToLower;
    if (Param = '--stdio') or (Param = '-stdio') or (Param = '/stdio') then
    begin
      Result := True;
      Break;
    end;
  end;
end;

begin
  if HasStdioFlag then
    TLogger.UseStdErr := True;
  TLogger.LogToConsole := True;
  TLogger.MinLogLevel := TLogLevel.Info;

  {$IFDEF DEBUG}
  ReportMemoryLeaksOnShutdown := not HasStdioFlag;
  {$ENDIF}
  IsMultiThread := True;
  ShutdownEvent := TEvent.Create(nil, True, False, '');
  try
    {$IFDEF MSWINDOWS}
    if not HasStdioFlag then
      SetConsoleCtrlHandler(@ConsoleCtrlHandler, True);
    {$ENDIF}
    
    {$IFDEF POSIX}
    if not HasStdioFlag then
    begin
      signal(SIGINT, @SignalHandler);
      signal(SIGTERM, @SignalHandler);
    end;
    {$ENDIF}
    
    try
    
      RunServer(HasStdioFlag);

    except
      on E: Exception do
        TLogger.Error(E);
    end;
    
    {$IFDEF MSWINDOWS}
    if not HasStdioFlag then
      SetConsoleCtrlHandler(@ConsoleCtrlHandler, False);
    {$ENDIF}
  finally
    ShutdownEvent.Free;
  end;
end.