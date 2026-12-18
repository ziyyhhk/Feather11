using Tiny11Builder.Core;
using Xunit;

namespace Tiny11Builder.Core.Tests;

public sealed class FeatherServicingCompatibilityTests
{
    private static WindowsImage Image(int build) =>
        new(1, "Windows 11 Pro", "", "x64", new(10, 0, build, 9457), "Professional", "Client", 1);

    [Theory]
    [InlineData(26100, 26300)]
    [InlineData(26100, 26200)]
    [InlineData(26100, 22621)]
    [InlineData(22621, 22631)]
    public void Legacy_file_version_scheme_still_services_shared_families(int tool, int image)
    {
        // dismcore.dll on Windows Server 2025 reports 6.2.26100.x while the image reports 10.0.26300.x.
        ToolLocator.EnsureServicingVersion(new Version(6, 2, tool, 7019), Image(image));
    }

    [Theory]
    [InlineData(22621, 26100)]
    [InlineData(26100, 27695)]
    [InlineData(19041, 26300)]
    public void Legacy_file_version_scheme_does_not_cross_servicing_families(int tool, int image) =>
        Assert.Throws<ServicingToolsRequiredException>(() =>
            ToolLocator.EnsureServicingVersion(new Version(6, 2, tool, 7019), Image(image)));

    [Fact]
    public void Implausible_build_numbers_are_still_rejected() =>
        Assert.Throws<ServicingToolsRequiredException>(() =>
            ToolLocator.EnsureServicingVersion(new Version(6, 3, 99999), Image(26300)));
}
