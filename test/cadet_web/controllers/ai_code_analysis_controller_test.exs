import Mock

defmodule CadetWeb.AICodeAnalysisControllerTest do
  use CadetWeb.ConnCase
  alias Cadet.{AIComments, Repo}
  alias Cadet.AIComments.AIComment
  alias Cadet.LLMStats.LLMUsageLog
  alias CadetWeb.AICommentsHelpers

  setup do
    course_with_llm =
      insert(:course, %{
        enable_llm_grading: true,
        llm_api_key: AICommentsHelpers.encrypt_llm_api_key("test_key"),
        llm_model: "gpt-5-mini",
        llm_api_url: "http://testapi.com",
        llm_course_level_prompt: "Example Prompt"
      })

    example_assessment = insert(:assessment, %{course: course_with_llm})
    new_submission = insert(:submission, %{assessment: example_assessment})
    question = insert(:programming_question, %{assessment: example_assessment})
    answer = insert(:answer, %{submission: new_submission, question: question})
    admin_user = insert(:course_registration, %{role: :admin, course: course_with_llm})
    staff_user = insert(:course_registration, %{role: :staff, course: course_with_llm})

    {:ok,
     %{
       admin_user: admin_user,
       staff_user: staff_user,
       course_with_llm: course_with_llm,
       example_assessment: example_assessment,
       new_submission: new_submission,
       question: question,
       answer: answer
     }}
  end

  describe "GET /v2/courses/:course_id/admin/generate-comments/:answer_id" do
    test "success with happy path, admin and staff", %{
      conn: conn,
      admin_user: admin_user,
      staff_user: staff_user,
      course_with_llm: course_with_llm,
      example_assessment: _example_assessment,
      new_submission: _new_submission,
      question: _question,
      answer: answer
    } do
      # Make the API call
      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:ok, %{:choices => [%{"message" => %{"content" => "Comment1|||Comment2"}}]}}
        end do
        conn
        |> sign_in(staff_user.user)
        |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))
        |> json_response(200)
      end

      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:ok, %{:choices => [%{"message" => %{"content" => "Comment1|||Comment2"}}]}}
        end do
        response =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))
          |> json_response(200)

        # Verify response
        assert response["comments"] == ["Comment1", "Comment2"]
      end

      # Verify database entry
      comments = Repo.all(AIComment)
      assert length(comments) > 0
      latest_comment = List.first(comments)
      assert latest_comment.answer_id == answer.id
      assert latest_comment.raw_prompt != nil
      assert latest_comment.answers_json != nil
      assert latest_comment.selected_indices == []
    end

    test "regenerating comments clears prior selected_indices and normalizes empty segments", %{
      conn: conn,
      admin_user: admin_user,
      course_with_llm: course_with_llm,
      answer: answer
    } do
      {:ok, existing} =
        AIComments.create_ai_comment(%{
          answer_id: answer.id,
          raw_prompt: "old prompt",
          answers_json: "[]",
          response: "Old1|||Old2"
        })

      {:ok, _} =
        AIComments.save_chosen_comments(
          answer.id,
          %{"selected_indices" => [0], "edits" => %{"0" => "Old edit"}},
          admin_user.user_id
        )

      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:ok, %{:choices => [%{"message" => %{"content" => "|||New1|||  |||New2|||"}}]}}
        end do
        response =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))
          |> json_response(200)

        assert response["comments"] == ["New1", "New2"]
      end

      reloaded = Repo.get!(AIComment, existing.id)
      assert reloaded.response == "New1|||New2"
      assert reloaded.selected_indices == []
      assert AIComments.get_comment_versions(existing.id) == []
    end

    test "failed regeneration preserves existing response, selections, and edit versions", %{
      conn: conn,
      admin_user: admin_user,
      course_with_llm: course_with_llm,
      answer: answer
    } do
      {:ok, existing} =
        AIComments.create_ai_comment(%{
          answer_id: answer.id,
          raw_prompt: "old prompt",
          answers_json: "[]",
          response: "Keep1|||Keep2"
        })

      {:ok, _} =
        AIComments.save_chosen_comments(
          answer.id,
          %{"selected_indices" => [0], "edits" => %{"0" => "Keep edit"}},
          admin_user.user_id
        )

      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:error, :timeout}
        end do
        conn =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))

        assert response(conn, 500) =~ "LLM request error"
      end

      reloaded = Repo.get!(AIComment, existing.id)
      assert reloaded.response == "Keep1|||Keep2"
      assert reloaded.selected_indices == [0]
      assert reloaded.error =~ "timeout"
      assert AIComments.get_latest_version(existing.id, 0).content == "Keep edit"

      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:ok, %{"unexpected" => "shape"}}
        end do
        conn =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))

        assert response(conn, 502) =~ "Unexpected response format"
      end

      reloaded_after_bad_json = Repo.get!(AIComment, existing.id)
      assert reloaded_after_bad_json.response == "Keep1|||Keep2"
      assert reloaded_after_bad_json.selected_indices == [0]
      assert reloaded_after_bad_json.error == "Unexpected JSON shape"
      assert AIComments.get_latest_version(existing.id, 0).content == "Keep edit"

      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:ok, %{choices: [%{"message" => %{"content" => nil}}]}}
        end do
        conn =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))

        assert response(conn, 502) =~ "Unexpected response format"
      end

      reloaded_after_null_content = Repo.get!(AIComment, existing.id)
      assert reloaded_after_null_content.response == "Keep1|||Keep2"
      assert reloaded_after_null_content.selected_indices == [0]
      assert reloaded_after_null_content.error == "Unexpected JSON shape"
      assert AIComments.get_latest_version(existing.id, 0).content == "Keep edit"
    end

    test "errors out when given an invalid answer id", %{
      conn: conn,
      admin_user: admin_user,
      staff_user: _staff_user,
      course_with_llm: course_with_llm,
      example_assessment: _example_assessment,
      new_submission: _new_submission,
      question: _question,
      answer: _answer
    } do
      random_answer_id = 324_324

      # Make the API call that should fail
      with_mock OpenAI, [:passthrough],
        chat_completion: fn _input, _overrides ->
          {:ok, %{:choices => [%{"message" => %{"content" => "Comment1|||Comment2"}}]}}
        end do
        conn
        |> sign_in(admin_user.user)
        |> post(build_url_generate_ai_comments(course_with_llm.id, random_answer_id))
        |> text_response(400)
      end
    end

    test "errors out when given an invalid course id", %{
      conn: conn,
      admin_user: admin_user,
      answer: answer
    } do
      conn =
        conn
        |> sign_in(admin_user.user)
        |> post(build_url_generate_ai_comments("invalid-course-id", answer.id))

      assert response(conn, 403) == "Forbidden"
    end

    test "errors out when LLM API key is missing", %{conn: conn} do
      course_without_key =
        insert(:course, %{
          enable_llm_grading: true,
          llm_api_key: nil,
          llm_model: "gpt-5-mini",
          llm_api_url: "http://testapi.com",
          llm_course_level_prompt: "Example Prompt"
        })

      assessment = insert(:assessment, %{course: course_without_key})
      submission = insert(:submission, %{assessment: assessment})
      question = insert(:programming_question, %{assessment: assessment})
      answer = insert(:answer, %{submission: submission, question: question})
      admin_user = insert(:course_registration, %{role: :admin, course: course_without_key})

      conn =
        conn
        |> sign_in(admin_user.user)
        |> post(build_url_generate_ai_comments(course_without_key.id, answer.id))

      assert response(conn, 500) == "Failed to decrypt LLM API key"
    end

    test "LLM endpoint returns an invalid response - should log errors in database", %{
      conn: conn,
      admin_user: admin_user,
      staff_user: _staff_user,
      course_with_llm: course_with_llm,
      example_assessment: _example_assessment,
      new_submission: _new_submission,
      question: _question,
      answer: answer
    } do
      # Make the API call that should fail
      with_mock OpenAI, [:passthrough],
        chat_completion: fn _input, _overrides ->
          {:ok, %{"body" => "Some unexpected response"}}
        end do
        conn
        |> sign_in(admin_user.user)
        |> post(build_url_generate_ai_comments(course_with_llm.id, answer.id))
        |> text_response(502)
      end

      # Verify database entry even with error
      comments = Repo.all(AIComment)
      assert length(comments) > 0
      latest_comment = List.first(comments)
      assert latest_comment.answer_id == answer.id
      assert latest_comment.raw_prompt != nil
      assert latest_comment.answers_json != nil
    end
  end

  describe "POST generate-comments, saving the result" do
    setup %{answer: answer, admin_user: admin_user} do
      {:ok, existing} =
        AIComments.create_ai_comment(%{
          answer_id: answer.id,
          raw_prompt: "old prompt",
          answers_json: "[]",
          response: "Keep1|||Keep2"
        })

      {:ok, _} =
        AIComments.save_chosen_comments(
          answer.id,
          %{"selected_indices" => [0], "edits" => %{"0" => "Keep edit"}},
          admin_user.user_id
        )

      {:ok, existing: existing}
    end

    for content <- ["", "  ", "|||", " ||| "] do
      test "keeps existing comments when the LLM returns #{inspect(content)}", %{
        conn: conn,
        admin_user: admin_user,
        course_with_llm: course,
        answer: answer,
        existing: existing
      } do
        with_mock OpenAI,
          chat_completion: fn _input, _overrides ->
            {:ok, %{choices: [%{"message" => %{"content" => unquote(content)}}]}}
          end do
          conn =
            conn
            |> sign_in(admin_user.user)
            |> post(build_url_generate_ai_comments(course.id, answer.id))

          assert response(conn, 502) =~ "LLM returned no comments"
        end

        reloaded = Repo.get!(AIComment, existing.id)
        assert reloaded.response == "Keep1|||Keep2"
        assert reloaded.selected_indices == [0]
        assert reloaded.error == "Empty response"
        assert AIComments.get_latest_version(existing.id, 0).content == "Keep edit"
        assert Repo.all(LLMUsageLog) == []
      end
    end

    test "returns the revision of the saved response", %{
      conn: conn,
      admin_user: admin_user,
      course_with_llm: course,
      answer: answer
    } do
      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          {:ok, %{choices: [%{"message" => %{"content" => "New1|||New2"}}]}}
        end do
        body =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course.id, answer.id))
          |> json_response(200)

        assert body["responseRevision"] == AIComments.response_revision("New1|||New2")
      end

      assert [%LLMUsageLog{answer_id: answer_id}] = Repo.all(LLMUsageLog)
      assert answer_id == answer.id
    end

    test "does not recreate comments when the submission is unsubmitted meanwhile", %{
      conn: conn,
      admin_user: admin_user,
      course_with_llm: course,
      answer: answer,
      new_submission: submission,
      existing: existing
    } do
      with_mock OpenAI,
        chat_completion: fn _input, _overrides ->
          submission
          |> Ecto.Changeset.change(status: :attempted, unsubmitted_at: DateTime.utc_now())
          |> Repo.update!()

          Repo.delete!(existing)
          {:ok, %{choices: [%{"message" => %{"content" => "Late"}}]}}
        end do
        conn =
          conn
          |> sign_in(admin_user.user)
          |> post(build_url_generate_ai_comments(course.id, answer.id))

        assert response(conn, 409) =~ "unsubmitted"
      end

      assert AIComments.get_latest_ai_comment(answer.id) == nil
      assert Repo.all(LLMUsageLog) == []
    end
  end

  defp build_url_generate_ai_comments(course_id, answer_id) do
    "/v2/courses/#{course_id}/admin/generate-comments/#{answer_id}"
  end
end
