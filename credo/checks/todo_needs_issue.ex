defmodule Cadet.Credo.TodoNeedsIssue do
  @moduledoc false

  use Credo.Check,
    base_priority: :normal,
    category: :design,
    explanations: [
      check: """
      A TODO or FIXME in a comment links an issue: `# TODO(#123): ...`.
      Without the issue the comment is never found again. Open an issue, or delete the comment.
      """
    ]

  @pattern ~r/#\s*:?(TODO|FIXME)\b(?!\(#\d+\))/

  @impl true
  def run(%Credo.SourceFile{} = source_file, params) do
    issue_meta = IssueMeta.for(source_file, params)

    source_file
    |> Credo.SourceFile.lines()
    |> Enum.flat_map(fn {line_no, line} ->
      case Regex.run(@pattern, line) do
        [_, tag] ->
          [
            format_issue(issue_meta,
              message: "#{tag} without an issue number; write it as #{tag}(#123): ...",
              line_no: line_no,
              trigger: tag
            )
          ]

        nil ->
          []
      end
    end)
  end
end
