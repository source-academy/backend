defmodule CadetWeb.CoursesController do
  use CadetWeb, :controller

  use PhoenixSwagger
  require Logger

  alias Cadet.Courses
  alias Cadet.Accounts.CourseRegistrations

  def index(conn, %{"course_id" => course_id}) when is_ecto_id(course_id) do
    user = conn.assigns.current_user
    Logger.info("Fetching course configuration for user #{user.id} and course #{course_id}")

    case Courses.get_course_config(course_id) do
      {:ok, config} ->
        Logger.info(
          "Successfully retrieved course configuration for user #{user.id} and course #{course_id}."
        )

        render(conn, "config.json", config: config)

      # coveralls-ignore-start
      # no course error will not happen here
      {:error, {status, message}} ->
        Logger.error(
          "Failed to fetch course configuration for user #{user.id} and course #{course_id}. Status: #{status}."
        )

        send_resp(conn, status, message)
        # coveralls-ignore-stop
    end
  end

  def create(conn, params) do
    user = conn.assigns.current_user
    Logger.info("Creating a new course for user #{user.id}. Super admin: #{user.super_admin}.")

    params = params |> to_snake_case_atom_keys() |> put_default_language()

    admin_courses = CourseRegistrations.get_admin_courses_count(user)

    cond do
      Cadet.Env.restrict_course_creation?() and not user.super_admin ->
        Logger.error(
          "Rejected course creation by user #{user.id}: course creation is restricted to super admins."
        )

        # Opaque 403 — generic "Forbidden" body, does not disclose the restriction.
        conn
        |> put_status(:forbidden)
        |> text("Forbidden")

      # Without the restriction, course admins can create courses too, but not students or
      # staff who are not admin of any course. Same opaque 403 as above.
      not user.super_admin and admin_courses == 0 ->
        Logger.error("Rejected course creation by user #{user.id}: not an admin of any course.")

        conn
        |> put_status(:forbidden)
        |> text("Forbidden")

      user.super_admin or admin_courses < 5 ->
        case Courses.create_course_config(params, user) do
          {:ok, %{course: course}} ->
            Logger.info("Successfully created course #{course.id} for user #{user.id}.")
            text(conn, "OK")

          {:error, _, _, _} ->
            Logger.error(
              "Invalid parameters provided by user #{user.id} while creating a course."
            )

            conn
            |> put_status(:bad_request)
            |> text("Invalid parameter(s)")
        end

      true ->
        Logger.error("User #{user.id} has exceeded the limit of 5 admin courses.")

        conn
        |> put_status(:forbidden)
        |> text("User not allowed to be admin of more than 5 courses.")
    end
  end

  # A course may be created without a language, and the frontend sends no variant, but the
  # columns for the default language are not nullable.
  defp put_default_language(params) do
    params
    |> Map.update(:source_chapter, 1, &if(is_nil(&1), do: 1, else: &1))
    |> Map.update(:source_variant, "default", &if(&1 in [nil, ""], do: "default", else: &1))
  end

  swagger_path :create do
    post("/config/create")

    summary("Creates a new course")

    security([%{JWT: []}])
    consumes("application/json")

    parameters do
      body(
        :body,
        Schema.new do
          properties do
            courseName(:string, "Course name", required: true)
            courseShortName(:string, "Course module code", required: true)
            viewable(:boolean, "Course viewability", required: true)
            enableGame(:boolean, "Enable game", required: true)
            enableAchievements(:boolean, "Enable achievements", required: true)
            enableOverallLeaderboard(:boolean, "Enable overall leaderboard", required: true)
            enableContestLeaderboard(:boolean, "Enable contest leaderboard", required: true)
            topLeaderboardDisplay(:integer, "Top leaderboard display", required: true)

            topContestLeaderboardDisplay(:integer, "Top contest leaderboard display",
              required: true
            )

            enableStories(:boolean, "Enable stories", required: true)
            enableLlmGrading(:boolean, "Enable LLM grading")
            enablePixelbot(:boolean, "Enable the Pixel chatbot")
            llmApiKey(:string, "OpenAI API key for this course")
            llmModel(:string, "LLM model for this course")
            llmApiUrl(:string, "LLM API URL for this course")
            llmCourseLevelPrompt(:string, "LLM course level prompt")
            pixelbotRoutingPrompt(:string, "Routing prompt of Pixel")
            pixelbotAnswerPrompt(:string, "Answer prompt of Pixel")
            feedbackUrl(:string, "Feedback URL")
            sourceChapter(:integer, "Default chapter")
            sourceVariant(Schema.ref(:SourceVariant), "Default variant")
            moduleHelpText(:string, "Module help text", required: true)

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

  swagger_path :index do
    get("/courses/{course_id}/config")

    summary("Retrieves the course configuration of the specified course")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.ref(:Config))
    response(400, "Invalid course_id")
  end

  def swagger_definitions do
    %{
      Config:
        swagger_schema do
          title("Course Configuration Response")

          properties do
            config(Schema.ref(:ConfigDetails), "The course configuration", required: true)
          end
        end,
      ConfigDetails:
        swagger_schema do
          title("Course Configuration Details")

          properties do
            courseName(:string, "Course name", required: true)
            courseShortName(:string, "Course module code", required: true)
            viewable(:boolean, "Course viewability", required: true)
            enableGame(:boolean, "Enable game", required: true)
            enableAchievements(:boolean, "Enable achievements", required: true)
            enableOverallLeaderboard(:boolean, "Enable overall leaderboard", required: true)
            enableContestLeaderboard(:boolean, "Enable contest leaderboard", required: true)
            topLeaderboardDisplay(:integer, "Top leaderboard display", required: true)

            topContestLeaderboardDisplay(:integer, "Top contest leaderboard display",
              required: true
            )

            enableStories(:boolean, "Enable stories", required: true)
            sourceChapter(:integer, "Default chapter", required: true)
            sourceVariant(Schema.ref(:SourceVariant), "Default variant", required: true)
            moduleHelpText(:string, "Module help text")

            languageConfig(
              :object,
              "Languages and menu groups of the course; null offers everything"
            )

            assetsPrefix(:string, "Assets prefix, used by the game")
            enableLlmGrading(:boolean, "Enable LLM grading")
            enablePixelbot(:boolean, "Enable the Pixel chatbot")
            llmModel(:string, "LLM model used for this course")
            llmApiUrl(:string, "LLM API URL used for this course")
            llmCourseLevelPrompt(:string, "LLM course level prompt")
            pixelbotRoutingPrompt(:string, "Routing prompt of Pixel")
            pixelbotAnswerPrompt(:string, "Answer prompt of Pixel")
            feedbackUrl(:string, "Feedback URL")
            assessmentTypes(Schema.array(:AssessmentConfiguration), "Assessment configurations")
          end
        end,
      AssessmentConfiguration:
        swagger_schema do
          properties do
            assessmentConfigId(:integer, "ID", required: true)
            type(:string, "Name of the type", required: true)
            displayInDashboard(:boolean, "Shown in the grading summary")
            isMinigame(:boolean, "Is a minigame")
            isManuallyGraded(:boolean, "Is graded by staff")
            hasVotingFeatures(:boolean, "Has voting features")
            hasTokenCounter(:boolean, "Has a token counter")
            earlySubmissionXp(:integer, "XP bonus for early submission")
            hoursBeforeEarlyXpDecay(:integer, "Hours before the bonus decays")
            isGradingAutoPublished(:boolean, "Grading is published automatically")
            isAutosaveEnabled(:boolean, "Autosave is enabled")
          end
        end,
      SourceVariant:
        swagger_schema do
          type(:string)
          enum([:default, :concurrent, :gpu, :lazy, "non-det", :wasm])
        end
    }
  end
end
