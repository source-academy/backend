defmodule CadetWeb.AICodeAnalysisController do
  use CadetWeb, :controller
  use PhoenixSwagger
  require HTTPoison
  require Logger

  alias Cadet.{AIComments, Assessments, Courses, LLMStats}
  alias CadetWeb.AICommentsHelpers

  # For logging outputs to both database and file
  defp save_comment(answer_id, raw_prompt, answers_json, response, error \\ nil) do
    # Log to database
    attrs = %{
      answer_id: answer_id,
      raw_prompt: raw_prompt,
      answers_json: answers_json,
      response: response,
      error: error
    }

    # Check if a comment already exists for the given answer_id
    case AIComments.get_latest_ai_comment(answer_id) do
      nil ->
        # If no existing comment, create a new one
        case AIComments.create_ai_comment(attrs) do
          {:ok, comment} ->
            {:ok, comment}

          {:error, changeset} ->
            Logger.error("Failed to log AI comment to database: #{inspect(changeset.errors)}")
            {:error, changeset}
        end

      existing_comment ->
        update_result =
          if is_nil(error) and is_binary(response) do
            AIComments.replace_ai_comment(existing_comment.id, attrs)
          else
            # Preserve existing generated comments, selections, and edits on failure
            AIComments.update_ai_comment(existing_comment.id, %{error: error})
          end

        case update_result do
          {:error, :not_found} ->
            Logger.error("AI comment to update not found in database")
            {:error, :not_found}

          {:ok, updated_comment} ->
            {:ok, updated_comment}

          {:error, changeset} ->
            Logger.error("Failed to update AI comment in database: #{inspect(changeset.errors)}")
            {:error, changeset}
        end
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
      {:ok, response} ->
        # Handle cases where API may or may not return usage field
        case response do
          %{choices: [%{"message" => %{"content" => content}} | _]} when is_binary(content) ->
            filtered_comments = AIComments.split_comments(content)

            save_comment(
              answer.id,
              Enum.at(final_messages, 0).content,
              Enum.at(final_messages, 1).content,
              Enum.join(filtered_comments, "|||")
            )

            # Optionally update cost tracking if usage data is available
            case Map.get(response, :usage) do
              nil ->
                Logger.warning("LLM API response missing usage field for answer_id=#{answer.id}")

              usage ->
                # get the tokens consumed and calc cost
                Cadet.Assessments.update_llm_usage_and_cost(
                  answer.question.assessment_id,
                  usage
                )
            end

            usage_attrs = %{
              course_id: course_id,
              assessment_id: answer.question.assessment_id,
              question_id: answer.question_id,
              answer_id: answer.id,
              submission_id: answer.submission_id,
              user_id: conn.assigns.course_reg.user_id
            }

            # Log LLM usage for statistics (non-blocking for response generation)
            case LLMStats.log_usage(usage_attrs) do
              {:ok, _usage_log} ->
                :ok

              {:error, changeset} ->
                Logger.error(
                  "Failed to log LLM usage to database: #{inspect(changeset.errors)} attrs=#{inspect(usage_attrs)}"
                )
            end

            json(conn, %{"comments" => filtered_comments})

          _ ->
            Logger.error("Unexpected LLM response format: #{Jason.encode!(response)}")

            save_comment(
              answer.id,
              Enum.at(final_messages, 0).content,
              Enum.at(final_messages, 1).content,
              nil,
              "Unexpected JSON shape"
            )

            conn
            |> put_status(:bad_gateway)
            |> text("Unexpected response format from LLM")
        end

      {:error, reason} ->
        save_comment(
          answer.id,
          Enum.at(final_messages, 0).content,
          Enum.at(final_messages, 1).content,
          nil,
          inspect(reason)
        )

        conn
        |> put_status(:internal_server_error)
        |> text("LLM request error: #{inspect(reason)}")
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
  end

  def swagger_definitions do
    %{
      GenerateAIComments:
        swagger_schema do
          properties do
            comments(:string, "AI-generated comments on the submission answers")
          end
        end
    }
  end
end
