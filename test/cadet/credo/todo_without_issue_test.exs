Code.require_file("../../../.credo/checks/todo_without_issue.ex", __DIR__)

defmodule Cadet.Credo.TodoWithoutIssueTest do
  use ExUnit.Case, async: true

  alias Cadet.Credo.TodoWithoutIssue
  alias Credo.SourceFile

  setup_all do
    {:ok, _} = Application.ensure_all_started(:credo)
    :ok
  end

  test "reports unlinked comments and documentation, including standalone tags" do
    for source <- [
          "# TODO\n",
          "# TODO: investigate\n",
          "defmodule Example do\n  @moduledoc \"TODO\"\nend\n",
          "defmodule Example do\n  @moduledoc \"Intro\\nTODO: investigate\"\nend\n",
          "defmodule Example do\n  @doc \"TODO: investigate\"\n  def run, do: :ok\nend\n"
        ] do
      assert [_] = source |> SourceFile.parse("probe.ex") |> TodoWithoutIssue.run([])
    end
  end

  test "accepts linked tags and ignores TODO text in ordinary strings" do
    for source <- [
          "# TODO(#123): tracked\n",
          "defmodule Example do\n  @moduledoc \"TODO(#123): tracked\"\nend\n",
          "defmodule Example do\n  def run, do: \"# TODO\"\nend\n"
        ] do
      assert [] = source |> SourceFile.parse("probe.ex") |> TodoWithoutIssue.run([])
    end
  end
end
