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

  @linked_todo ~r/#\s*TODO\(#\d+\)/i

  @doc false
  @impl true
  def run(%SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> TagHelper.tags("TODO", false)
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
end
