using Feather11.Cli;
using Xunit;

namespace Feather11.Tests;

public sealed class CommandLineTests
{
    [Fact]
    public void Parses_values_flags_and_the_equals_form()
    {
        var options = CommandOptions.Parse(["--recipe", "feather.json", "--turbo", "--index=6"]);
        Assert.Equal("feather.json", options.Get("recipe"));
        Assert.True(options.Has("turbo"));
        Assert.Null(options.Get("turbo"));
        Assert.Equal(6, options.GetInt("index"));
    }

    [Fact]
    public void Rejects_a_value_option_without_a_value() =>
        Assert.Throws<UsageException>(() => CommandOptions.Parse(["--recipe"]));

    [Fact]
    public void Rejects_a_non_integer_value() =>
        Assert.Throws<UsageException>(() => CommandOptions.Parse(["--index", "six"]).GetInt("index"));

    [Fact]
    public void Rejects_positional_arguments() =>
        Assert.Throws<UsageException>(() => CommandOptions.Parse(["nope"]));

    [Fact]
    public void Require_fails_for_a_missing_option() =>
        Assert.Throws<UsageException>(() => CommandOptions.Parse([]).Require("source"));

    [Fact]
    public void The_last_repeated_option_wins()
    {
        var options = CommandOptions.Parse(["--index", "1", "--index", "6"]);
        Assert.Equal(6, options.GetInt("index"));
    }

    [Fact]
    public void An_empty_equals_value_is_not_a_valid_required_value() =>
        Assert.Throws<UsageException>(() => CommandOptions.Parse(["--source="]).Require("source"));
}
