unit MCPServer.Tests.PathBoundary;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TPathBoundaryTest = class
  private
    FBase: string;
    function BaseInOtherCase: string;
  public
    [Setup]
    procedure Setup;

    [Test]
    procedure IsWithin_BaseItself_ReturnsTrue;

    [Test]
    procedure IsWithin_BaseWithTrailingDelimiter_ReturnsTrue;

    [Test]
    procedure IsWithin_ChildDirectory_ReturnsTrue;

    [Test]
    procedure IsWithin_SiblingWithSamePrefix_ReturnsFalse;

    [Test]
    procedure IsWithin_ParentTraversal_ReturnsFalse;

    [Test]
    procedure IsWithin_UnrelatedDirectory_ReturnsFalse;

    {$IFDEF LINUX}
    [Test]
    procedure IsWithin_BaseInOtherCase_OnLinux_ReturnsFalse;

    [Test]
    procedure IsWithin_ChildOfBaseInOtherCase_OnLinux_ReturnsFalse;
    {$ENDIF}

    {$IFDEF MSWINDOWS}
    [Test]
    procedure IsWithin_BaseInOtherCase_OnWindows_ReturnsTrue;

    [Test]
    procedure IsWithin_ChildOfBaseInOtherCase_OnWindows_ReturnsTrue;
    {$ENDIF}
  end;

implementation

uses
  System.SysUtils,
  System.IOUtils,
  MCPServer.PathBoundary;

procedure TPathBoundaryTest.Setup;
begin
  FBase := TPath.Combine(TPath.GetTempPath, 'mcp-server');
end;

function TPathBoundaryTest.BaseInOtherCase: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'MCP-Server');
end;

procedure TPathBoundaryTest.IsWithin_BaseItself_ReturnsTrue;
begin
  Assert.IsTrue(TPathBoundary.IsWithin(FBase, FBase));
end;

procedure TPathBoundaryTest.IsWithin_BaseWithTrailingDelimiter_ReturnsTrue;
begin
  const PathWithDelimiter = IncludeTrailingPathDelimiter(FBase);

  Assert.IsTrue(TPathBoundary.IsWithin(PathWithDelimiter, FBase));
end;

procedure TPathBoundaryTest.IsWithin_ChildDirectory_ReturnsTrue;
begin
  const Child = TPath.Combine(FBase, 'data');

  Assert.IsTrue(TPathBoundary.IsWithin(Child, FBase));
end;

procedure TPathBoundaryTest.IsWithin_SiblingWithSamePrefix_ReturnsFalse;
begin
  const Sibling = FBase + '-secrets';

  Assert.IsFalse(TPathBoundary.IsWithin(Sibling, FBase), 'A sibling directory that shares the name prefix is outside the base');
end;

procedure TPathBoundaryTest.IsWithin_ParentTraversal_ReturnsFalse;
begin
  const SiblingOfBase = TPath.Combine('..', 'other');
  const Traversal = TPath.Combine(FBase, SiblingOfBase);

  Assert.IsFalse(TPathBoundary.IsWithin(Traversal, FBase));
end;

procedure TPathBoundaryTest.IsWithin_UnrelatedDirectory_ReturnsFalse;
begin
  const Unrelated = TPath.Combine(TPath.GetTempPath, 'elsewhere');

  Assert.IsFalse(TPathBoundary.IsWithin(Unrelated, FBase));
end;

{$IFDEF LINUX}
procedure TPathBoundaryTest.IsWithin_BaseInOtherCase_OnLinux_ReturnsFalse;
begin
  const OtherDirectory = BaseInOtherCase;

  Assert.IsFalse(TPathBoundary.IsWithin(OtherDirectory, FBase), 'On Linux a name in another case is another directory');
end;

procedure TPathBoundaryTest.IsWithin_ChildOfBaseInOtherCase_OnLinux_ReturnsFalse;
begin
  const Child = TPath.Combine(BaseInOtherCase, 'data');

  Assert.IsFalse(TPathBoundary.IsWithin(Child, FBase));
end;
{$ENDIF}

{$IFDEF MSWINDOWS}
procedure TPathBoundaryTest.IsWithin_BaseInOtherCase_OnWindows_ReturnsTrue;
begin
  const SameDirectory = BaseInOtherCase;

  Assert.IsTrue(TPathBoundary.IsWithin(SameDirectory, FBase), 'On Windows a name in another case is the same directory');
end;

procedure TPathBoundaryTest.IsWithin_ChildOfBaseInOtherCase_OnWindows_ReturnsTrue;
begin
  const Child = TPath.Combine(BaseInOtherCase, 'data');

  Assert.IsTrue(TPathBoundary.IsWithin(Child, FBase));
end;
{$ENDIF}

end.
