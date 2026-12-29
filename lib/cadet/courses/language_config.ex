defmodule Cadet.Courses.LanguageConfig do
  @moduledoc """
  Structural validation of a course's language configuration: the language groups a course
  offers, and the evaluators, textbook and tools of each language.

  The ids refer to entries of the language directory, which the frontend reads and the backend
  does not, so only their format is checked here.

      %{
        "version" => 1,
        "groups" => [
          %{
            "id" => "g_k3x9",
            "name" => "Python",
            "languages" => [
              %{
                "id" => "python4",
                "name" => "Python §4",
                "textbook" => true,
                "evaluators" => [%{"id" => "python4Py2js", "name" => "Default"}],
                "tools" => [%{"plugin" => "cse-machine", "name" => "CSE Machine"}]
              }
            ]
          }
        ]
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
  Returns `:ok`, or `{:error, reason}` naming the first rule that `config` breaks.
  """
  @spec validate(map()) :: :ok | {:error, String.t()}
  def validate(config) do
    with :ok <- check_keys(config, ~w(version groups), "the configuration"),
         :ok <- check(config["version"] == @version, "version must be #{@version}"),
         :ok <- check_list(config["groups"], 1..@max_groups, "groups"),
         :ok <- check_each(config["groups"], &validate_group/1),
         :ok <- check_unique(config["groups"], "id", "group ids"),
         languages = Enum.flat_map(config["groups"], & &1["languages"]),
         :ok <- check(length(languages) <= @max_languages, "too many languages"),
         :ok <- check_unique(languages, "id", "language ids") do
      check(byte_size(Jason.encode!(config)) <= @max_bytes, "the configuration is too large")
    end
  end

  defp validate_group(group) do
    with :ok <- check_keys(group, ~w(id name languages), "a group"),
         :ok <- check_id(group["id"]),
         :ok <- check_name(group["name"]),
         :ok <- check_list(group["languages"], 1..@max_languages, "languages") do
      check_each(group["languages"], &validate_language/1)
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
    check(
      is_binary(name) and String.trim(name) != "" and String.length(name) <= @max_name_length,
      "names must be 1 to #{@max_name_length} characters"
    )
  end
end
