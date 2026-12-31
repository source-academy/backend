defmodule CadetWeb.AdminCoursesController do
  use CadetWeb, :controller

  use PhoenixSwagger

  alias Cadet.Courses

  def update_course_config(conn, params = %{"course_id" => course_id})
      when is_ecto_id(course_id) do
    params = params |> to_snake_case_atom_keys() |> put_default_variant()

    case Courses.update_course_config(course_id, params) do
      {:ok, _} ->
        text(conn, "OK")

      # coveralls-ignore-start
      # case of invalid course_id will not happen here
      {:error, {status, message}} ->
        send_resp(conn, status, message)

      # coveralls-ignore-stop

      {:error, _} ->
        conn
        |> put_status(:bad_request)
        |> text("Invalid parameter(s)")
    end
  end

  # The frontend saves only the chapter. The variant is legacy, but the two are validated as a pair,
  # and an old variant must not stay with a new chapter.
  defp put_default_variant(params = %{source_chapter: _}),
    do: Map.put_new(params, :source_variant, "default")

  defp put_default_variant(params), do: params

  def get_assessment_configs(conn, %{"course_id" => course_id}) when is_ecto_id(course_id) do
    assessment_configs = Courses.get_assessment_configs(course_id)
    render(conn, "assessment_configs.json", %{configs: assessment_configs})
  end

  def update_assessment_configs(conn, %{
        "course_id" => course_id,
        "assessmentConfigs" => assessment_configs
      })
      when is_ecto_id(course_id) and is_list(assessment_configs) do
    if Enum.all?(assessment_configs, &is_map/1) do
      # coveralls-ignore-start
      configs =
        assessment_configs
        |> Enum.map(&to_snake_case_atom_keys/1)
        |> update_in(
          [Access.all()],
          &with(
            {v, m} <- Map.pop(&1, :display_in_dashboard),
            do: Map.put(m, :show_grading_summary, v)
          )
        )

      # coveralls-ignore-stop

      case Courses.mass_upsert_and_reorder_assessment_configs(course_id, configs) do
        {:ok, _} ->
          text(conn, "OK")

        {:error, {status, message}} ->
          conn
          |> put_status(status)
          |> text(message)
      end
    else
      send_resp(
        conn,
        :bad_request,
        "assessmentConfigs should be a list of assessment configuration objects"
      )
    end
  end

  def update_assessment_configs(conn, _) do
    send_resp(conn, :bad_request, "missing assessmentConfig")
  end

  def delete_assessment_config(conn, %{
        "course_id" => course_id,
        "assessment_config_id" => assessment_config_id
      })
      when is_ecto_id(course_id) and is_ecto_id(assessment_config_id) do
    case Courses.delete_assessment_config(course_id, assessment_config_id) do
      {:ok, _} ->
        text(conn, "OK")

      {:error, message} ->
        conn
        |> put_status(:bad_request)
        |> text(message)
    end
  end

  swagger_path :update_course_config do
    put("/courses/{course_id}/admin/config")

    summary("Updates the course configuration for the specified course")

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            courseName(:string, "Course name")
            courseShortName(:string, "Course module code")
            viewable(:boolean, "Course viewability")
            enableGame(:boolean, "Enable game")
            enableAchievements(:boolean, "Enable achievements")
            enableOverallLeaderboard(:boolean, "Enable overall leaderboard")
            enableContestLeaderboard(:boolean, "Enable contest leaderboard")
            topLeaderboardDisplay(:integer, "Top leaderboard display")
            topContestLeaderboardDisplay(:integer, "Top contest leaderboard display")
            enableStories(:boolean, "Enable stories")
            enableLlmGrading(:boolean, "Enable LLM grading")
            enablePixelbot(:boolean, "Enable the Pixel chatbot")
            llmApiKey(:string, "OpenAI API key for this course")
            llmModel(:string, "LLM model for this course")
            llmApiUrl(:string, "LLM API URL for this course")

            llmInputCost(:number, "LLM input token cost per 1M tokens in SGD", "x-nullable": true)

            llmOutputCost(:number, "LLM output token cost per 1M tokens in SGD",
              "x-nullable": true
            )

            llmCourseLevelPrompt(:string, "LLM course level prompt")
            pixelbotRoutingPrompt(:string, "Routing prompt of Pixel")
            pixelbotAnswerPrompt(:string, "Answer prompt of Pixel")
            feedbackUrl(:string, "Feedback URL")
            sourceChapter(:integer, "Default chapter")
            sourceVariant(Schema.ref(:SourceVariant), "Default variant")
            moduleHelpText(:string, "Module help text")

            languageConfig(
              :object,
              "Languages and menu groups offered by the course (see Cadet.Courses.LanguageConfig), or null to offer everything"
            )
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK")
    response(400, "Missing or invalid parameter(s)")
    response(403, "Forbidden")
  end

  swagger_path :update_assessment_configs do
    put("/courses/{course_id}/admin/config/assessment_configs")

    summary("Updates the assessment configuration for the specified course")

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            assessmentConfigs(:array, "Assessment configurations, in their order",
              required: true,
              items: %{type: :object}
            )
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK")
    response(400, "Missing or invalid parameter(s)")
    response(403, "Forbidden")
  end

  swagger_path :get_assessment_configs do
    get("/courses/{course_id}/admin/config/assessment_configs")

    summary("Get the assessment configurations of the course")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.array(:AssessmentConfiguration))
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :delete_assessment_config do
    PhoenixSwagger.Path.delete(
      "/courses/{course_id}/admin/config/assessment_config/{assessment_config_id}"
    )

    summary("Delete an assessment configuration")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessment_config_id(:path, :integer, "Assessment configuration ID", required: true)
    end

    response(200, "OK")
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end
end
