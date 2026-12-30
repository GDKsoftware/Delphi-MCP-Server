unit MCPServer.PathBoundary;

interface

type
  TPathBoundary = class
  public
    class function IsWithin(const Path: string; const BasePath: string): Boolean; static;
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils;

class function TPathBoundary.IsWithin(const Path: string; const BasePath: string): Boolean;
begin
  const NormalizedPath = ExcludeTrailingPathDelimiter(TPath.GetFullPath(Path));
  const NormalizedBase = ExcludeTrailingPathDelimiter(TPath.GetFullPath(BasePath));

  const BaseWithDelimiter = IncludeTrailingPathDelimiter(NormalizedBase);
  const LeadingPart = NormalizedPath.Substring(0, BaseWithDelimiter.Length);

  const IsBaseItself = SameFileName(NormalizedPath, NormalizedBase);
  const IsInsideBase = SameFileName(LeadingPart, BaseWithDelimiter);
  Result := (IsBaseItself or IsInsideBase);
end;

end.
