defmodule Cadet.Credo.TodoWithoutIssue do
  use Credo.Check,
    base_priority: :high,
    category: :design,
    explanations: [
      check: """
      Every TODO comment links an issue, so it is tracked rather than forgotten:

          # TODO(#123): what is left to do

      Open an issue for the TODO and put its number in brackets, or delete the
      TODO if it is no longer true.
      """
    ]

  alias Credo.Check.Design.TagHelper

  @linked_todo ~r/\bTODO\(#\d+\)/i
  @standalone_comment ~r/(?:\A|[^?])#\s*TODO\s*\z/i
  @unlinked_doc_todo ~r/^\s*\*?\s*TODO\b(?!\(#\d+\))/i

  @doc false
  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    (TagHelper.tags(source_file, "TODO", false) ++
       standalone_comments(source_file) ++
       documentation_todos(source_file))
    |> Enum.reject(fn {_line_no, _line, trigger} -> linked?(trigger) end)
    |> Enum.map(fn {line_no, _line, trigger} ->
      format_issue(issue_meta,
        message: "TODO without an issue number; write it as TODO(#123): ...",
        line_no: line_no,
        trigger: trigger
      )
    end)
  end

  defp linked?(trigger), do: String.match?(trigger, @linked_todo)

  # TagHelper requires text after the tag, so it misses a bare TODO.
  defp standalone_comments(source_file) do
    source_file
    |> SourceFile.source()
    |> Credo.Code.clean_charlists_strings_and_sigils()
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {line, line_no} ->
      if Regex.match?(@standalone_comment, line), do: [{line_no, line, "TODO"}], else: []
    end)
  end

  defp documentation_todos(source_file) do
    Credo.Code.prewalk(source_file, fn
      {:@, _, [{name, meta, [text]} | _]} = ast, issues
      when name in [:doc, :moduledoc, :shortdoc] and is_binary(text) ->
        found =
          text
          |> String.split("\n")
          |> Enum.with_index()
          |> Enum.flat_map(fn {line, offset} ->
            if Regex.match?(@unlinked_doc_todo, line),
              do: [{meta[:line] + offset, line, "TODO"}],
              else: []
          end)

        {ast, issues ++ found}

      ast, issues ->
        {ast, issues}
    end)
  end
end
