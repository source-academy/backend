defmodule Cadet.Courses.LanguageConfig do
  @moduledoc """
  Structural validation of a course's language configuration: the languages a course offers,
  each with its evaluators, textbook and tools, and the groups that arrange them in the menu.
  A language may be in several groups.

  The ids of languages, evaluators and plugins refer to entries of the language directory,
  which the frontend reads and the backend does not, so only their format is checked here.

      %{
        "version" => 1,
        "languages" => [
          %{
            "id" => "python4",
            "name" => "Python §4",
            "textbook" => true,
            "evaluators" => [%{"id" => "python4Py2js", "name" => "Default"}],
            "tools" => [%{"plugin" => "cse-machine", "name" => "CSE Machine"}]
          }
        ],
        "groups" => [%{"id" => "g_k3x9", "name" => "Python", "languages" => ["python4"]}]
      }
  """

  @version 1
  @max_groups 50
  @max_languages 100
  @max_evaluators 50
  @max_tools 20
  @max_id_length 64
  @max_name_length 100
  @max_bytes 65_536

  @id_format ~r/\A[A-Za-z0-9_-]+\z/

  @doc """
  The configuration of a course that offers no language, which every new course starts with.
  """
  @spec empty() :: map()
  def empty, do: %{"version" => @version, "languages" => [], "groups" => []}

  @doc """
  Returns `:ok`, or `{:error, reason}` naming the first rule that `config` breaks.
  """
  @spec validate(map()) :: :ok | {:error, String.t()}
  def validate(config) do
    with :ok <- check_keys(config, ~w(version languages groups), "the configuration"),
         :ok <- check(config["version"] === @version, "version must be #{@version}"),
         :ok <- check_list(config["languages"], 0..@max_languages, "languages"),
         :ok <- check_each(config["languages"], &validate_language/1),
         :ok <- check_unique(config["languages"], "id", "language ids"),
         :ok <- check_list(config["groups"], 0..@max_groups, "groups"),
         :ok <- check_each(config["groups"], &validate_group/1),
         :ok <- check_unique(config["groups"], "id", "menu group ids"),
         :ok <- check_membership(config["languages"], config["groups"]) do
      check(byte_size(Jason.encode!(config)) <= @max_bytes, "the configuration is too large")
    end
  end

  defp validate_group(group) do
    with :ok <- check_keys(group, ~w(id name languages), "a menu group"),
         :ok <- check_id(group["id"]),
         :ok <- check_name(group["name"]),
         :ok <- check_list(group["languages"], 1..@max_languages, "the languages of a menu group"),
         :ok <- check_each(group["languages"], &check_id/1) do
      check(
        group["languages"] == Enum.uniq(group["languages"]),
        "a language may be in a menu group only once"
      )
    end
  end

  defp check_membership(languages, groups) do
    offered = MapSet.new(languages, & &1["id"])
    grouped = groups |> Enum.flat_map(& &1["languages"]) |> MapSet.new()

    with :ok <-
           check(MapSet.subset?(grouped, offered), "menu groups may only list offered languages") do
      check(MapSet.subset?(offered, grouped), "every language must be in a menu group")
    end
  end

  defp validate_language(language) do
    with :ok <- check_keys(language, ~w(id name textbook evaluators tools), "a language"),
         :ok <- check_id(language["id"]),
         :ok <- check_name(language["name"]),
         :ok <- check(is_boolean(language["textbook"]), "textbook must be true or false"),
         :ok <- check_list(language["evaluators"], 1..@max_evaluators, "evaluators"),
         :ok <- check_each(language["evaluators"], &validate_entry(&1, "id", "an evaluator")),
         :ok <- check_unique(language["evaluators"], "id", "evaluator ids"),
         :ok <- check_list(language["tools"], 0..@max_tools, "tools"),
         :ok <- check_each(language["tools"], &validate_entry(&1, "plugin", "a tool")) do
      check_unique(language["tools"], "plugin", "tools")
    end
  end

  defp validate_entry(entry, id_key, label) do
    with :ok <- check_keys(entry, [id_key, "name"], label),
         :ok <- check_id(entry[id_key]) do
      check_name(entry["name"])
    end
  end

  defp check(true, _reason), do: :ok
  defp check(false, reason), do: {:error, reason}

  defp check_keys(map, keys, label) do
    check(
      is_map(map) and Enum.sort(Map.keys(map)) == Enum.sort(keys),
      "#{label} must have exactly the keys #{Enum.join(keys, ", ")}"
    )
  end

  defp check_list(list, min..max//1, label) do
    check(
      is_list(list) and length(list) >= min and length(list) <= max,
      "#{label} must be a list of #{min} to #{max} entries"
    )
  end

  defp check_each(list, validator) do
    Enum.reduce_while(list, :ok, fn item, :ok ->
      case validator.(item) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp check_unique(list, key, label) do
    values = Enum.map(list, & &1[key])
    check(values == Enum.uniq(values), "#{label} must be unique")
  end

  defp check_id(id) do
    check(
      is_binary(id) and byte_size(id) <= @max_id_length and Regex.match?(@id_format, id),
      "ids must be 1 to #{@max_id_length} letters, digits, _ or -"
    )
  end

  defp check_name(name) do
    # PostgreSQL cannot store a NUL character in jsonb.
    check(
      is_binary(name) and String.trim(name) != "" and String.length(name) <= @max_name_length and
        not String.contains?(name, <<0>>),
      "names must be 1 to #{@max_name_length} characters, without NUL"
    )
  end
end
