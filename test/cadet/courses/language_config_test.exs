defmodule Cadet.Courses.LanguageConfigTest do
  use ExUnit.Case, async: true

  alias Cadet.Courses.LanguageConfig

  @language %{
    "id" => "python4",
    "name" => "Python §4",
    "textbook" => true,
    "evaluators" => [%{"id" => "python4Py2js", "name" => "Default"}],
    "tools" => [%{"plugin" => "cse-machine", "name" => "CSE Machine"}]
  }
  @group %{"id" => "g_1", "name" => "Python", "languages" => ["python4"]}
  @config %{"version" => 1, "languages" => [@language], "groups" => [@group]}

  defp with_group(changes), do: %{@config | "groups" => [Map.merge(@group, changes)]}

  defp with_language(changes), do: %{@config | "languages" => [Map.merge(@language, changes)]}

  defp assert_invalid(config, fragment) do
    assert {:error, reason} = LanguageConfig.validate(config)
    assert reason =~ fragment
  end

  test "accepts a valid configuration, with or without tools" do
    assert LanguageConfig.validate(@config) == :ok
    assert LanguageConfig.validate(with_language(%{"tools" => []})) == :ok
  end

  test "accepts a configuration that offers no language" do
    assert LanguageConfig.validate(LanguageConfig.empty()) == :ok
  end

  test "accepts a language in several groups" do
    groups = [@group, %{@group | "id" => "g_2", "name" => "Typed"}]
    assert LanguageConfig.validate(%{@config | "groups" => groups}) == :ok
  end

  test "rejects missing and unknown keys" do
    assert_invalid(Map.delete(@config, "languages"), "exactly the keys")
    assert_invalid(Map.put(@config, "extra", 1), "exactly the keys")
    assert_invalid(with_group(%{"extra" => 1}), "a menu group")
    assert_invalid(with_language(%{"path" => "https://example.com/e.js"}), "a language")

    assert_invalid(
      with_language(%{"evaluators" => [%{"id" => "a", "name" => "A", "path" => "x"}]}),
      "an evaluator"
    )

    assert_invalid(with_language(%{"tools" => ["stepper"]}), "a tool")
  end

  test "rejects another version" do
    assert_invalid(%{@config | "version" => 2}, "version")
    assert_invalid(%{@config | "version" => 1.0}, "version")
  end

  test "rejects a group without languages and a language without evaluators" do
    assert_invalid(with_group(%{"languages" => []}), "languages of a menu group")
    assert_invalid(with_language(%{"evaluators" => []}), "evaluators")
  end

  test "rejects wrong types" do
    assert_invalid(%{@config | "groups" => %{}}, "groups")
    assert_invalid(%{@config | "languages" => "python4"}, "languages")
    assert_invalid(with_group(%{"languages" => [@language]}), "ids")
    assert_invalid(with_language(%{"textbook" => "yes"}), "textbook")
    assert_invalid(with_language(%{"id" => 4}), "ids")
    assert_invalid(with_language(%{"name" => nil}), "names")
  end

  test "rejects badly formed ids and names" do
    assert_invalid(with_group(%{"id" => "a b"}), "ids")
    assert_invalid(with_language(%{"id" => String.duplicate("a", 65)}), "ids")
    assert_invalid(with_group(%{"name" => "  "}), "names")
    assert_invalid(with_language(%{"name" => "A\0B"}), "without NUL")
    assert_invalid(with_language(%{"name" => String.duplicate("a", 101)}), "names")
  end

  test "rejects duplicates" do
    assert_invalid(%{@config | "groups" => [@group, @group]}, "menu group ids")
    assert_invalid(%{@config | "languages" => [@language, @language]}, "language ids")
    assert_invalid(with_group(%{"languages" => ["python4", "python4"]}), "only once")

    [evaluator] = @language["evaluators"]
    [tool] = @language["tools"]
    assert_invalid(with_language(%{"evaluators" => [evaluator, evaluator]}), "evaluator ids")
    assert_invalid(with_language(%{"tools" => [tool, tool]}), "tools must be unique")
  end

  test "rejects a language in no group, and a group with a language that is not offered" do
    assert_invalid(%{@config | "groups" => []}, "every language")
    assert_invalid(with_group(%{"languages" => ["python4", "scheme"]}), "offered languages")
  end

  test "limits the number of languages and groups, and the total size" do
    languages = fn count -> for l <- 1..count, do: %{@language | "id" => "l#{l}"} end

    assert_invalid(%{@config | "languages" => languages.(101)}, "languages must be a list")

    groups = for g <- 1..51, do: %{@group | "id" => "g#{g}"}
    assert_invalid(%{@config | "groups" => groups}, "groups must be a list")

    evaluators = for i <- 1..50, do: %{"id" => "e#{i}", "name" => String.duplicate("a", 100)}
    big = Enum.map(languages.(20), &%{&1 | "evaluators" => evaluators})
    group = %{@group | "languages" => Enum.map(big, & &1["id"])}
    assert_invalid(%{@config | "languages" => big, "groups" => [group]}, "too large")
  end
end
