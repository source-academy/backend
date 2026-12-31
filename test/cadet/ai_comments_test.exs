defmodule Cadet.AICommentsTest do
  use Cadet.DataCase

  alias Cadet.{AIComments, Repo}
  alias Cadet.AIComments.AICommentVersion
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    course = insert(:course)
    assessment = insert(:assessment, course: course)
    submission = insert(:submission, assessment: assessment)
    question = insert(:programming_question, assessment: assessment)
    answer = insert(:answer, submission: submission, question: question)
    editor = insert(:user)

    {:ok, ai_comment} =
      AIComments.create_ai_comment(%{
        answer_id: answer.id,
        raw_prompt: "prompt",
        answers_json: "[]",
        response: "Original 0|||Original 1|||Original 2"
      })

    {:ok, answer: answer, ai_comment: ai_comment, editor: editor}
  end

  describe "get_ai_comment/1" do
    test "returns the comment", %{ai_comment: ai_comment} do
      assert {:ok, %{id: id}} = AIComments.get_ai_comment(ai_comment.id)
      assert id == ai_comment.id
    end

    test "returns :not_found for an unknown id" do
      assert {:error, :not_found} = AIComments.get_ai_comment(0)
    end
  end

  describe "get_latest_ai_comment/1" do
    test "returns nil when the answer has no comment log" do
      course = insert(:course)
      assessment = insert(:assessment, course: course)
      submission = insert(:submission, assessment: assessment)
      question = insert(:programming_question, assessment: assessment)
      other_answer = insert(:answer, submission: submission, question: question)

      assert AIComments.get_latest_ai_comment(other_answer.id) == nil
    end
  end

  describe "update_ai_comment/2" do
    test "updates the log entry", %{ai_comment: ai_comment} do
      assert {:ok, updated} =
               AIComments.update_ai_comment(ai_comment.id, %{response: "A response"})

      assert updated.response == "A response"
    end

    test "returns :not_found for an unknown id" do
      assert {:error, :not_found} = AIComments.update_ai_comment(0, %{response: "A response"})
    end
  end

  test "creates distinct version numbers for concurrent edits", %{
    ai_comment: ai_comment,
    editor: editor
  } do
    parent = self()

    create_version = fn content ->
      Sandbox.allow(Repo, parent, self())
      AIComments.create_comment_version(ai_comment.id, 0, content, editor.id)
    end

    task_1 = Task.async(fn -> create_version.("first edit") end)
    task_2 = Task.async(fn -> create_version.("second edit") end)

    assert {:ok, _} = Task.await(task_1, 5_000)
    assert {:ok, _} = Task.await(task_2, 5_000)

    versions =
      Repo.all(
        from(v in AICommentVersion,
          where: v.ai_comment_id == ^ai_comment.id and v.comment_index == 0,
          order_by: [asc: v.version_number]
        )
      )

    assert Enum.map(versions, & &1.version_number) == [1, 2]
    assert Enum.sort(Enum.map(versions, & &1.content)) == ["first edit", "second edit"]
  end

  test "save_chosen_comments skips duplicate versions and records reverts to original text", %{
    answer: answer,
    ai_comment: ai_comment,
    editor: editor
  } do
    assert {:ok, saved} =
             AIComments.save_chosen_comments(
               answer.id,
               %{"selectedIndices" => [2, 0, 0], "edits" => %{"0" => "Edited 0"}},
               editor.id
             )

    assert saved.selected_indices == [0, 2]
    assert saved.finalized_by_id == editor.id
    assert length(AIComments.get_comment_versions(ai_comment.id)) == 1

    # Saving identical edits again does not insert duplicate versions
    assert {:ok, _} =
             AIComments.save_chosen_comments(
               answer.id,
               %{"selectedIndices" => [0, 2], "edits" => %{"0" => "Edited 0"}},
               editor.id
             )

    assert length(AIComments.get_comment_versions(ai_comment.id)) == 1

    # Reverting index 0 back to original text (omitting it from edits) records a new version
    assert {:ok, _} =
             AIComments.save_chosen_comments(
               answer.id,
               %{"selectedIndices" => [0, 2], "edits" => %{}},
               editor.id
             )

    latest = AIComments.get_latest_version(ai_comment.id, 0)
    assert latest.version_number == 2
    assert latest.content == "Original 0"
    assert AIComments.get_latest_versions(ai_comment.id, [0, 2]) == %{0 => "Original 0"}
    assert AIComments.get_latest_versions(ai_comment.id, []) == %{}
  end

  test "replace_ai_comment clears stale selected_indices and edit versions", %{
    answer: answer,
    ai_comment: ai_comment,
    editor: editor
  } do
    assert {:ok, _} =
             AIComments.save_chosen_comments(
               answer.id,
               %{"selected_indices" => [0], "edits" => %{"0" => "Edited 0"}},
               editor.id
             )

    assert {:ok, replaced} =
             AIComments.replace_ai_comment(ai_comment.id, %{
               raw_prompt: "prompt2",
               answers_json: "[]",
               response: "New 0|||New 1"
             })

    assert replaced.response == "New 0|||New 1"
    assert replaced.selected_indices == []
    assert replaced.finalized_by_id == nil
    assert replaced.finalized_at == nil
    assert AIComments.get_comment_versions(ai_comment.id) == []
  end
end
