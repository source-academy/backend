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
  @group %{"id" => "g_1", "name" => "Python", "languages" => [@language]}
  @config %{"version" => 1, "groups" => [@group]}

  defp with_group(changes), do: %{@config | "groups" => [Map.merge(@group, changes)]}

  defp with_language(changes), do: with_group(%{"languages" => [Map.merge(@language, changes)]})

  defp assert_invalid(config, fragment) do
    assert {:error, reason} = LanguageConfig.validate(config)
    assert reason =~ fragment
  end

  test "accepts a valid configuration, with or without tools" do
    assert LanguageConfig.validate(@config) == :ok
    assert LanguageConfig.validate(with_language(%{"tools" => []})) == :ok
  end

  test "rejects missing and unknown keys" do
    assert_invalid(%{"groups" => [@group]}, "exactly the keys")
    assert_invalid(Map.put(@config, "extra", 1), "exactly the keys")
    assert_invalid(with_group(%{"extra" => 1}), "a group")
    assert_invalid(with_language(%{"path" => "https://example.com/e.js"}), "a language")

    assert_invalid(
      with_language(%{"evaluators" => [%{"id" => "a", "name" => "A", "path" => "x"}]}),
      "an evaluator"
    )

    assert_invalid(with_language(%{"tools" => ["stepper"]}), "a tool")
  end

  test "rejects another version" do
    assert_invalid(%{@config | "version" => 2}, "version")
  end

  test "rejects empty groups, languages and evaluators" do
    assert_invalid(%{@config | "groups" => []}, "groups")
    assert_invalid(with_group(%{"languages" => []}), "languages")
    assert_invalid(with_language(%{"evaluators" => []}), "evaluators")
  end

  test "rejects wrong types" do
    assert_invalid(%{@config | "groups" => %{}}, "groups")
    assert_invalid(with_language(%{"textbook" => "yes"}), "textbook")
    assert_invalid(with_language(%{"id" => 4}), "ids")
    assert_invalid(with_language(%{"name" => nil}), "names")
  end

  test "rejects badly formed ids and names" do
    assert_invalid(with_group(%{"id" => "a b"}), "ids")
    assert_invalid(with_language(%{"id" => String.duplicate("a", 65)}), "ids")
    assert_invalid(with_group(%{"name" => "  "}), "names")
    assert_invalid(with_language(%{"name" => String.duplicate("a", 101)}), "names")
  end

  test "rejects duplicates" do
    assert_invalid(%{@config | "groups" => [@group, @group]}, "group ids")

    assert_invalid(
      %{@config | "groups" => [@group, %{@group | "id" => "g_2"}]},
      "language ids"
    )

    [evaluator] = @language["evaluators"]
    [tool] = @language["tools"]
    assert_invalid(with_language(%{"evaluators" => [evaluator, evaluator]}), "evaluator ids")
    assert_invalid(with_language(%{"tools" => [tool, tool]}), "tools must be unique")
  end

  test "limits the number of languages over all groups and the total size" do
    groups = fn count, languages ->
      for g <- 1..count do
        %{
          "id" => "g#{g}",
          "name" => "G",
          "languages" => for(l <- 1..languages, do: %{@language | "id" => "l#{g}_#{l}"})
        }
      end
    end

    assert_invalid(%{@config | "groups" => groups.(2, 51)}, "too many languages")

    evaluators = for i <- 1..50, do: %{"id" => "e#{i}", "name" => String.duplicate("a", 100)}

    big = for l <- 1..20, do: %{@language | "id" => "l#{l}", "evaluators" => evaluators}
    assert_invalid(with_group(%{"languages" => big}), "too large")
  end
end
