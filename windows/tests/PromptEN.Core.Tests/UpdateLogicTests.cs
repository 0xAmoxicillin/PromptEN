using PromptEN.Core;

namespace PromptEN.Core.Tests;

public class UpdateLogicTests
{
    [Fact]
    public void NormalizesTags()
    {
        Assert.Equal("1.2.2", UpdateLogic.NormalizeVersion("v1.2.2"));
        Assert.Equal("1.2.2", UpdateLogic.NormalizeVersion("  V1.2.2 "));
        Assert.Equal("1.2.2", UpdateLogic.NormalizeVersion("1.2.2"));
    }

    [Fact]
    public void ComparesVersionsNumerically()
    {
        Assert.True(UpdateLogic.IsNewer("1.2.1", "v1.2.2"));
        Assert.False(UpdateLogic.IsNewer("1.2.1", "1.2.1"));
        Assert.False(UpdateLogic.IsNewer("1.2.10", "1.2.9"));
        Assert.Equal(-1, UpdateLogic.CompareVersions("1.2.9", "1.2.10"));
        Assert.Equal(0, UpdateLogic.CompareVersions("v1.2.1", "1.2.1"));
        Assert.True(UpdateLogic.IsNewer("1.2.1", "1.3.0"));
        Assert.True(UpdateLogic.IsNewer("1.2.1", "1.2.1.1"));
    }

    [Fact]
    public void PicksTheRightWindowsAssetName()
    {
        Assert.Equal("PromptEN-1.2.2-Windows-x64.zip", UpdateLogic.AssetNameFor("v1.2.2", "x64"));
        Assert.Equal("PromptEN-1.2.2-Windows-arm64.zip", UpdateLogic.AssetNameFor("1.2.2", "arm64"));
    }

    [Fact]
    public void ParsesChecksumLines()
    {
        const string sums = "aaa111  PromptEN-1.2.2-Windows-x64.zip\r\nbbb222 *PromptEN-1.2.2-Windows-arm64.zip\nccc333  SHA256SUMS.txt\n";
        Assert.Equal("aaa111", UpdateLogic.ChecksumFor(sums, "PromptEN-1.2.2-Windows-x64.zip"));
        Assert.Equal("bbb222", UpdateLogic.ChecksumFor(sums, "PromptEN-1.2.2-Windows-arm64.zip"));
        Assert.Null(UpdateLogic.ChecksumFor(sums, "missing.zip"));
    }
}
