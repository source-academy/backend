defmodule CadetWeb.AdminLLMStatsController do
  @moduledoc """
  Controller for per-assessment and per-question LLM usage statistics and feedback.
  """

  use CadetWeb, :controller
  use PhoenixSwagger
  require Logger

  alias Cadet.LLMStats

  @max_id 9_223_372_036_854_775_807

  @doc """
  GET /admin/llm-stats
  Returns course-level LLM usage statistics with per-assessment breakdown.
  """
  def course_stats(conn, %{"course_id" => course_id}) do
    case parse_id(course_id) do
      {:ok, course_id} ->
        stats = LLMStats.get_course_statistics(course_id)
        json(conn, stats)

      :error ->
        conn |> put_status(:bad_request) |> text("Invalid course_id")
    end
  end

  @doc """
  GET /admin/llm-stats/:assessmentid
  Returns assessment-level LLM usage statistics with per-question breakdown.
  """
  def assessment_stats(conn, %{"course_id" => course_id, "assessmentid" => assessment_id}) do
    with {:ok, course_id} <- parse_id(course_id),
         {:ok, assessment_id} <- parse_id(assessment_id) do
      stats = LLMStats.get_assessment_statistics(course_id, assessment_id)
      json(conn, stats)
    else
      :error -> conn |> put_status(:bad_request) |> text("Invalid course_id or assessment_id")
    end
  end

  @doc """
  GET /admin/llm-stats/:assessmentid/:questionid
  Returns question-level LLM usage statistics.
  """
  def question_stats(conn, %{
        "course_id" => course_id,
        "assessmentid" => assessment_id,
        "questionid" => question_id
      }) do
    with {:ok, course_id} <- parse_id(course_id),
         {:ok, assessment_id} <- parse_id(assessment_id),
         {:ok, question_id} <- parse_id(question_id) do
      stats = LLMStats.get_question_statistics(course_id, assessment_id, question_id)
      json(conn, stats)
    else
      :error ->
        conn
        |> put_status(:bad_request)
        |> text("Invalid course_id, assessment_id, or question_id")
    end
  end

  @doc """
  GET /admin/llm-stats/:assessmentid/feedback
  Returns feedback for an assessment, optionally filtered by question_id query param.
  """
  def get_feedback(conn, params = %{"course_id" => course_id, "assessmentid" => assessment_id}) do
    with {:ok, course_id} <- parse_id(course_id),
         {:ok, assessment_id} <- parse_id(assessment_id),
         {:ok, question_id} <- parse_optional_id(Map.get(params, "question_id")) do
      feedback = LLMStats.get_feedback(course_id, assessment_id, question_id)
      json(conn, feedback)
    else
      :error ->
        conn
        |> put_status(:bad_request)
        |> text("Invalid course_id, assessment_id, or question_id")
    end
  end

  @doc """
  POST /admin/llm-stats/:assessmentid/feedback
  Submits new feedback for the LLM feature on an assessment (optionally for a specific question).
  """
  def submit_feedback(
        conn,
        params = %{"course_id" => course_id, "assessmentid" => assessment_id}
      ) do
    with {:ok, course_id} <- parse_id(course_id),
         {:ok, assessment_id} <- parse_id(assessment_id),
         {:ok, question_id} <- parse_optional_id(Map.get(params, "question_id")),
         true <- LLMStats.valid_feedback_target?(course_id, assessment_id, question_id) do
      user = conn.assigns[:current_user]

      attrs = %{
        course_id: course_id,
        user_id: user.id,
        assessment_id: assessment_id,
        question_id: question_id,
        rating: Map.get(params, "rating"),
        body: Map.get(params, "body")
      }

      case LLMStats.submit_feedback(attrs) do
        {:ok, _feedback} ->
          conn
          |> put_status(:created)
          |> json(%{message: "Feedback submitted successfully"})

        {:error, changeset} ->
          Logger.error("Failed to submit LLM feedback: #{inspect(changeset.errors)}")

          conn
          |> put_status(:bad_request)
          |> json(%{error: "Failed to submit feedback"})
      end
    else
      false ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "Assessment or question not found in this course"})

      :error ->
        conn
        |> put_status(:bad_request)
        |> text("Invalid course_id, assessment_id, or question_id")
    end
  end

  defp parse_id(id) when is_integer(id) and id > 0 and id <= @max_id, do: {:ok, id}

  defp parse_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {parsed, ""} -> parse_id(parsed)
      _ -> :error
    end
  end

  defp parse_id(_), do: :error

  defp parse_optional_id(nil), do: {:ok, nil}
  defp parse_optional_id(id), do: parse_id(id)

  swagger_path :course_stats do
    get("/courses/{course_id}/admin/llm-stats")

    summary("Get course-level LLM usage statistics with per-assessment breakdown")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.ref(:CourseLLMStats))
    response(400, "Invalid course_id")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :assessment_stats do
    get("/courses/{course_id}/admin/llm-stats/{assessmentid}")

    summary("Get assessment-level LLM usage statistics with per-question breakdown")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentid(:path, :integer, "Assessment ID", required: true)
    end

    response(200, "OK", Schema.ref(:AssessmentLLMStats))
    response(400, "Invalid course_id or assessment_id")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :question_stats do
    get("/courses/{course_id}/admin/llm-stats/{assessmentid}/{questionid}")

    summary("Get question-level LLM usage statistics")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentid(:path, :integer, "Assessment ID", required: true)
      questionid(:path, :integer, "Question ID", required: true)
    end

    response(200, "OK", Schema.ref(:QuestionLLMStats))
    response(400, "Invalid course_id, assessment_id, or question_id")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :get_feedback do
    get("/courses/{course_id}/admin/llm-stats/{assessmentid}/feedback")

    summary("Get LLM feedback for an assessment, optionally filtered by question")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentid(:path, :integer, "Assessment ID", required: true)
      question_id(:query, :integer, "Optional question ID filter")
    end

    response(200, "OK", Schema.array(:LLMFeedbackEntry))
    response(400, "Invalid course_id, assessment_id, or question_id")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :submit_feedback do
    post("/courses/{course_id}/admin/llm-stats/{assessmentid}/feedback")

    summary("Submit feedback for the LLM feature on an assessment")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentid(:path, :integer, "Assessment ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            question_id(:integer, "Optional question ID", "x-nullable": true)
            rating(:integer, "Optional rating from 1 to 5", "x-nullable": true)
            body(:string, "Feedback text", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    response(201, "Created", Schema.ref(:LLMFeedbackSubmitted))
    response(400, "Invalid parameter(s) or failed to submit feedback")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Assessment or question not found in this course")
  end

  def swagger_definitions do
    %{
      CourseLLMStats:
        swagger_schema do
          properties do
            course_total_input_tokens(:integer, "Total input tokens across assessments",
              required: true
            )

            course_total_output_tokens(:integer, "Total output tokens across assessments",
              required: true
            )

            course_total_cost(:string, "Total LLM cost in SGD across assessments", required: true)

            assessments(
              Schema.array(:CourseAssessmentLLMStats),
              "Per-assessment LLM statistics",
              required: true
            )
          end
        end,
      CourseAssessmentLLMStats:
        swagger_schema do
          properties do
            assessment_id(:integer, "Assessment ID", required: true)
            title(:string, "Assessment title", required: true)
            category(:string, "Assessment category", required: true)
            total_uses(:integer, "Total LLM comment generations", required: true)
            avg_rating(:number, "Average feedback rating", "x-nullable": true)
            llm_total_input_tokens(:integer, "Total input tokens", required: true)
            llm_total_output_tokens(:integer, "Total output tokens", required: true)
            llm_total_cost(:string, "Total LLM cost in SGD", required: true)

            questions(
              Schema.array(:CourseQuestionLLMStats),
              "Per-question LLM statistics",
              required: true
            )
          end
        end,
      CourseQuestionLLMStats:
        swagger_schema do
          properties do
            question_id(:integer, "Question ID", required: true)
            display_order(:integer, "Question display order", required: true)
            total_uses(:integer, "Total LLM comment generations", required: true)
            avg_rating(:number, "Average feedback rating", "x-nullable": true)
            llm_total_input_tokens(:integer, "Estimated input tokens", required: true)
            llm_total_output_tokens(:integer, "Estimated output tokens", required: true)
            llm_total_cost(:string, "Estimated LLM cost in SGD", required: true)
          end
        end,
      AssessmentLLMStats:
        swagger_schema do
          properties do
            total_uses(:integer, "Total LLM comment generations", required: true)
            unique_submissions(:integer, "Unique submissions with LLM usage", required: true)
            unique_users(:integer, "Unique users who used LLM generation", required: true)

            questions(
              Schema.array(:AssessmentQuestionLLMStats),
              "Per-question LLM usage breakdown",
              required: true
            )

            llm_total_cost(:string, "Total LLM cost in SGD", required: true)
            llm_total_input_tokens(:integer, "Total input tokens", required: true)
            llm_total_output_tokens(:integer, "Total output tokens", required: true)
            llm_total_cached_tokens(:integer, "Total cached input tokens", required: true)
          end
        end,
      AssessmentQuestionLLMStats:
        swagger_schema do
          properties do
            question_id(:integer, "Question ID", required: true)
            display_order(:integer, "Question display order", required: true)
            total_uses(:integer, "Total LLM comment generations", required: true)
            unique_submissions(:integer, "Unique submissions with LLM usage", required: true)
            unique_users(:integer, "Unique users who used LLM generation", required: true)
          end
        end,
      QuestionLLMStats:
        swagger_schema do
          properties do
            total_uses(:integer, "Total LLM comment generations", required: true)
            unique_submissions(:integer, "Unique submissions with LLM usage", required: true)
            unique_users(:integer, "Unique users who used LLM generation", required: true)
          end
        end,
      LLMFeedbackEntry:
        swagger_schema do
          properties do
            id(:integer, "Feedback ID", required: true)
            rating(:integer, "Rating from 1 to 5", "x-nullable": true)
            body(:string, "Feedback text", required: true)
            user_name(:string, "Name of the user who submitted feedback", "x-nullable": true)
            question_id(:integer, "Question ID", "x-nullable": true)
            inserted_at(:string, "Creation timestamp", format: "date-time", required: true)
          end
        end,
      LLMFeedbackSubmitted:
        swagger_schema do
          properties do
            message(:string, "Confirmation message", required: true)
          end
        end
    }
  end
end
