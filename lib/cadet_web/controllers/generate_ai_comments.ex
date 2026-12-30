defmodule CadetWeb.AICodeAnalysisController do
  use CadetWeb, :controller
  use PhoenixSwagger
  require Logger

  alias Cadet.{AIComments, Assessments, Courses, LLMStats}
  alias CadetWeb.AICommentsHelpers

  defp save_generation(answer, [system_message, user_message], result) do
    attrs =
      Map.merge(
        %{
          answer_id: answer.id,
          raw_prompt: system_message.content,
          answers_json: user_message.content,
          response: nil,
          error: nil
        },
        result
      )

    case AIComments.save_generation(answer, attrs) do
      {:ok, comment} ->
        {:ok, comment}

      {:error, reason} ->
        Logger.error("Failed to save AI comments for answer_id=#{answer.id}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp check_llm_grading_parameters(llm_model, llm_api_url, llm_course_level_prompt) do
    cond do
      is_nil(llm_model) or llm_model == "" ->
        {:parameter_error, "LLM model is not configured for this course"}

      is_nil(llm_api_url) or llm_api_url == "" ->
        {:parameter_error, "LLM API URL is not configured for this course"}

      is_nil(llm_course_level_prompt) or llm_course_level_prompt == "" ->
        {:parameter_error, "LLM course-level prompt is not configured for this course"}

      true ->
        {:ok}
    end
  end

  defp ensure_llm_enabled(course) do
    if course.enable_llm_grading do
      {:ok}
    else
      {:error, {:forbidden, "LLM grading is not enabled for this course"}}
    end
  end

  @doc """
  Fetches the question details and answers based on answer_id and generates AI-generated comments.
  """
  def generate_ai_comments(conn, %{
        "answer_id" => answer_id,
        "course_id" => course_id
      })
      when is_ecto_id(answer_id) do
    with {:ok, answer_id_parsed} <- parse_answer_id(answer_id),
         {:ok, course_id_parsed} <- parse_course_id(course_id),
         {:ok, course} <- Courses.get_course_config(course_id_parsed),
         {:ok} <- ensure_llm_enabled(course),
         {:ok, key} <- AICommentsHelpers.decrypt_llm_api_key(course.llm_api_key),
         {:ok} <-
           check_llm_grading_parameters(
             course.llm_model,
             course.llm_api_url,
             course.llm_course_level_prompt
           ),
         {:ok, answer} <- Assessments.get_answer(answer_id_parsed) do
      # Get head of answers (should only be one answer for given submission
      # and question since we filter to only 1 question)
      analyze_code(
        conn,
        %{
          answer: answer,
          api_key: key,
          llm_model: course.llm_model,
          llm_api_url: course.llm_api_url,
          course_prompt: course.llm_course_level_prompt,
          assessment_prompt: Assessments.get_llm_assessment_prompt(answer.question_id),
          course_id: course_id_parsed
        }
      )
    else
      {:error, :invalid_answer_id} ->
        conn
        |> put_status(:bad_request)
        |> text("Invalid question ID format")

      {:error, :invalid_course_id} ->
        conn
        |> put_status(:bad_request)
        |> text("Invalid course ID format")

      {:decrypt_error, _err} ->
        conn
        |> put_status(:internal_server_error)
        |> text("Failed to decrypt LLM API key")

      # Errors for check_llm_grading_parameters
      {:parameter_error, error_msg} ->
        conn
        |> put_status(:bad_request)
        |> text(error_msg)

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  defp format_student_answer(answer) do
    """
    **Student Answer:**
    ```
    #{answer.answer["code"] || "N/A"}
    ```
    """
  end

  defp format_system_prompt(course_prompt, assessment_prompt, answer) do
    "**Course Level Prompt:**\n\n" <>
      (course_prompt || "") <>
      "\n\n**Assessment Level Prompt:**" <>
      (assessment_prompt || "") <>
      "\n\n" <>
      """
      **Additional Instructions for this Question:**
      #{answer.question.question["llm_prompt"] || "N/A"}

      **Question:**
      ```
      #{answer.question.question["content"] || "N/A"}
      ```

      **Model Solution:**
      ```
      #{answer.question.question["solution"] || "N/A"}
      ```

      **Autograding Status:** #{answer.autograding_status || "N/A"}
      **Autograding Results:** #{format_autograding_results(answer.autograding_results)}

      The student answer will be given below as part of the User Prompt.
      """
  end

  def create_final_messages(
        course_prompt,
        assessment_prompt,
        answer
      ) do
    formatted_answer =
      answer
      |> format_student_answer()
      |> Jason.encode!()

    [
      %{role: "system", content: format_system_prompt(course_prompt, assessment_prompt, answer)},
      %{role: "user", content: formatted_answer}
    ]
  end

  defp format_autograding_results(nil), do: "N/A"

  defp format_autograding_results(results) when is_list(results) do
    Enum.map_join(results, "; ", fn result ->
      "Error: #{result["errorMessage"] || "N/A"}, Type: #{result["errorType"] || "N/A"}"
    end)
  end

  defp format_autograding_results(results), do: inspect(results)

  defp analyze_code(
         conn,
         %{
           answer: answer,
           api_key: api_key,
           llm_model: llm_model,
           llm_api_url: llm_api_url,
           course_prompt: course_prompt,
           assessment_prompt: assessment_prompt,
           course_id: course_id
         }
       ) do
    # Combine prompts if llm_prompt exists
    final_messages =
      create_final_messages(
        course_prompt,
        assessment_prompt,
        answer
      )

    input =
      [
        model: llm_model,
        messages: final_messages
      ]

    case OpenAI.chat_completion(input, %OpenAI.Config{
           api_url: llm_api_url,
           api_key: api_key,
           http_options: [
             # connect timeout
             timeout: 60_000,
             # response timeout
             recv_timeout: 60_000
           ]
         }) do
      {:ok, response = %{choices: [%{"message" => %{"content" => content}} | _]}}
      when is_binary(content) ->
        record_token_cost(answer, Map.get(response, :usage))

        send_generated_comments(
          conn,
          answer,
          course_id,
          final_messages,
          AIComments.split_comments(content)
        )

      {:ok, response} ->
        Logger.error("Unexpected LLM response format: #{inspect(response)}")
        save_generation(answer, final_messages, %{error: "Unexpected JSON shape"})

        conn
        |> put_status(:bad_gateway)
        |> text("Unexpected response format from LLM")

      {:error, reason} ->
        save_generation(answer, final_messages, %{error: inspect(reason)})

        conn
        |> put_status(:internal_server_error)
        |> text("LLM request error: #{inspect(reason)}")
    end
  end

  defp send_generated_comments(conn, answer, _course_id, final_messages, []) do
    save_generation(answer, final_messages, %{error: "Empty response"})

    conn
    |> put_status(:bad_gateway)
    |> text("LLM returned no comments")
  end

  defp send_generated_comments(conn, answer, course_id, final_messages, comments) do
    case save_generation(answer, final_messages, %{response: Enum.join(comments, "|||")}) do
      {:ok, saved} ->
        log_usage(conn, answer, course_id)

        json(conn, %{
          "comments" => comments,
          "responseRevision" => AIComments.response_revision(saved.response)
        })

      {:error, :submission_changed} ->
        conn
        |> put_status(:conflict)
        |> text("Submission was unsubmitted while comments were being generated")

      {:error, _reason} ->
        conn
        |> put_status(:internal_server_error)
        |> text("Failed to save generated comments")
    end
  end

  # A failure to record usage must not stop the grader from getting the comments.
  defp record_token_cost(answer, usage) do
    if is_nil(usage) do
      Logger.warning("LLM API response missing usage field for answer_id=#{answer.id}")
    else
      Assessments.update_llm_usage_and_cost(answer.question.assessment_id, usage)
    end
  end

  defp log_usage(conn, answer, course_id) do
    usage_attrs = %{
      course_id: course_id,
      assessment_id: answer.question.assessment_id,
      question_id: answer.question_id,
      answer_id: answer.id,
      submission_id: answer.submission_id,
      user_id: conn.assigns.course_reg.user_id
    }

    case LLMStats.log_usage(usage_attrs) do
      {:ok, _usage_log} ->
        :ok

      {:error, changeset} ->
        Logger.error(
          "Failed to log LLM usage to database: #{inspect(changeset.errors)} attrs=#{inspect(usage_attrs)}"
        )
    end
  end

  defp parse_answer_id(answer_id) when is_integer(answer_id), do: {:ok, answer_id}

  defp parse_answer_id(answer_id) when is_binary(answer_id) do
    case Integer.parse(answer_id) do
      {parsed, ""} -> {:ok, parsed}
      _ -> {:error, :invalid_answer_id}
    end
  end

  defp parse_course_id(course_id) when is_integer(course_id), do: {:ok, course_id}

  defp parse_course_id(course_id) when is_binary(course_id) do
    case Integer.parse(course_id) do
      {parsed, ""} -> {:ok, parsed}
      _ -> {:error, :invalid_course_id}
    end
  end

  swagger_path :generate_ai_comments do
    post("/courses/{course_id}/admin/generate-comments/{answer_id}")

    summary("Generate AI comments for a given submission.")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "course id", required: true)
      answer_id(:path, :integer, "answer id", required: true)
    end

    response(200, "OK", Schema.ref(:GenerateAIComments))
    response(400, "Invalid or missing parameter(s) or submission and/or question not found")
    response(401, "Unauthorized")
    response(403, "Forbidden")
    response(403, "LLM grading is not enabled for this course")
    response(409, "Submission was unsubmitted while comments were being generated")
    response(502, "Unexpected or empty response from LLM")
  end

  def swagger_definitions do
    %{
      GenerateAIComments:
        swagger_schema do
          properties do
            comments(schema_array(:string), "AI-generated comments on the submission answers")
            responseRevision(:string, "Identifies the generated response when saving a selection")
          end
        end
    }
  end
end
