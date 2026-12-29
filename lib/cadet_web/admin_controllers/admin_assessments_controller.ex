defmodule CadetWeb.AdminAssessmentsController do
  use CadetWeb, :controller

  use PhoenixSwagger

  import Ecto.Query, only: [where: 2]
  import Cadet.Updater.XMLParser, only: [parse_xml: 4]

  alias Cadet.Assessments.{Question, Assessment}
  alias Cadet.{Assessments, Repo}
  alias Cadet.Accounts.CourseRegistration

  def index(conn, %{"course_reg_id" => course_reg_id}) do
    course_reg = get_course_reg_in_course(conn, course_reg_id)
    {:ok, assessments} = Assessments.all_assessments(course_reg)
    assessments = Assessments.format_all_assessments(assessments)
    render(conn, "index.json", assessments: assessments)
  end

  def get_assessment(conn, %{"course_reg_id" => course_reg_id, "assessmentid" => assessment_id})
      when is_ecto_id(assessment_id) do
    course_reg = get_course_reg_in_course(conn, course_reg_id)

    case Assessments.assessment_with_questions_and_answers(assessment_id, course_reg) do
      {:ok, assessment} -> render(conn, "show.json", assessment: assessment)
      {:error, {status, message}} -> send_resp(conn, status, message)
    end
  end

  # Only a registration in the caller's own course can be looked up here.
  defp get_course_reg_in_course(conn, course_reg_id) do
    Repo.get_by(CourseRegistration,
      id: course_reg_id,
      course_id: conn.assigns.course_reg.course_id
    )
  end

  def create(conn, %{
        "course_id" => course_id,
        "assessment" => assessment,
        "forceUpdate" => force_update,
        "assessmentConfigId" => assessment_config_id
      }) do
    file =
      assessment["file"].path
      |> File.read!()

    result =
      case force_update do
        "true" -> parse_xml(file, course_id, assessment_config_id, true)
        "false" -> parse_xml(file, course_id, assessment_config_id, false)
      end

    case result do
      :ok ->
        if force_update == "true" do
          text(conn, "Force update OK")
        else
          text(conn, "OK")
        end

      {:ok, warning_message} ->
        text(conn, warning_message)

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def delete(conn, %{"course_id" => course_id, "assessmentid" => assessment_id}) do
    with {:same_course, true} <- {:same_course, is_same_course(course_id, assessment_id)},
         {:ok, _} <- Assessments.delete_assessment(assessment_id) do
      text(conn, "OK")
    else
      {:same_course, false} ->
        conn
        |> put_status(403)
        |> text("User not allow to delete assessments from another course")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def update(conn, params = %{"assessmentid" => assessment_id}) when is_ecto_id(assessment_id) do
    open_at = params |> Map.get("openAt")
    close_at = params |> Map.get("closeAt")
    is_published = params |> Map.get("isPublished")
    max_team_size = params |> Map.get("maxTeamSize")
    has_token_counter = params |> Map.get("hasTokenCounter")
    has_voting_features = params |> Map.get("hasVotingFeatures")
    is_autosave_enabled = params |> Map.get("isAutosaveEnabled")
    assign_entries_for_voting = params |> Map.get("assignEntriesForVoting")

    updated_assessment =
      if is_nil(is_published) do
        %{}
      else
        %{:is_published => is_published}
      end

    updated_assessment =
      if is_nil(max_team_size) do
        updated_assessment
      else
        Map.put(updated_assessment, :max_team_size, max_team_size)
      end

    updated_assessment =
      if is_nil(has_token_counter) do
        updated_assessment
      else
        Map.put(updated_assessment, :has_token_counter, has_token_counter)
      end

    updated_assessment =
      if is_nil(has_voting_features) do
        updated_assessment
      else
        Map.put(updated_assessment, :has_voting_features, has_voting_features)
      end

    updated_assessment =
      if is_nil(is_autosave_enabled) do
        updated_assessment
      else
        Map.put(updated_assessment, :is_autosave_enabled, is_autosave_enabled)
      end

    is_reassigning_voting =
      if is_nil(assign_entries_for_voting) do
        false
      else
        assign_entries_for_voting
      end

    with {:ok, assessment} <- check_dates(open_at, close_at, updated_assessment),
         {:ok, _nil} <- Assessments.update_assessment(assessment_id, assessment),
         {:ok, _nil} <- Assessments.reassign_voting(assessment_id, is_reassigning_voting) do
      text(conn, "OK")
    else
      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def calculate_contest_score(conn, %{"assessmentid" => assessment_id, "course_id" => course_id}) do
    with_contest_voting_question(conn, course_id, assessment_id, fn voting_question ->
      Assessments.compute_relative_score(voting_question.id)
      text(conn, "Contest scores calculated")
    end)
  end

  def dispatch_contest_xp(conn, %{"assessmentid" => assessment_id, "course_id" => course_id}) do
    with_contest_voting_question(conn, course_id, assessment_id, fn voting_question ->
      Assessments.assign_winning_contest_entries_xp(voting_question.id)
      text(conn, "XP Dispatched")
    end)
  end

  # Verifies the assessment belongs to `course_id` (guarding against cross-course
  # access) then looks up its voting question, invoking `on_voting_question` with
  # the question when one is found.
  defp with_contest_voting_question(conn, course_id, assessment_id, on_voting_question) do
    if is_same_course(course_id, assessment_id) do
      voting_question =
        Question
        |> where(type: :voting)
        |> where(assessment_id: ^assessment_id)
        |> Repo.one()

      if voting_question do
        on_voting_question.(voting_question)
      else
        text(conn, "No voting questions found for the given assessment")
      end
    else
      conn
      |> put_status(403)
      |> text("User not allowed to modify contest assessments from another course")
    end
  end

  defp check_dates(open_at, close_at, assessment) do
    if is_nil(open_at) and is_nil(close_at) do
      {:ok, assessment}
    else
      formatted_open_date = elem(DateTime.from_iso8601(open_at), 1)
      formatted_close_date = elem(DateTime.from_iso8601(close_at), 1)

      if DateTime.compare(formatted_close_date, formatted_open_date) == :lt do
        {:error, {:bad_request, "New end date should occur after new opening date"}}
      else
        assessment = Map.put(assessment, :open_at, formatted_open_date)
        assessment = Map.put(assessment, :close_at, formatted_close_date)
        {:ok, assessment}
      end
    end
  end

  defp is_same_course(course_id, assessment_id) do
    Assessment
    |> where(id: ^assessment_id)
    |> where(course_id: ^course_id)
    |> Repo.exists?()
  end

  swagger_path :index do
    get("/courses/{course_id}/admin/users/{courseRegId}/assessments")

    summary("Fetches assessment overviews of a user")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      courseRegId(:path, :integer, "Course Reg ID", required: true)
    end

    response(200, "OK", Schema.ref(:AssessmentsList))
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :create do
    post("/courses/{course_id}/admin/assessments")

    summary("Creates a new assessment or updates an existing assessment")

    security([%{JWT: []}])

    consumes("multipart/form-data")

    parameter("assessment[file]", :formData, :file, "Assessment XML file to create or update",
      required: true
    )

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentConfigId(:formData, :integer, "Assessment configuration ID", required: true)
      forceUpdate(:formData, :boolean, "Force update", required: true)
    end

    response(200, "OK")
    response(400, "XML parse error")
    response(403, "Forbidden")
  end

  swagger_path :delete do
    PhoenixSwagger.Path.delete("/courses/{course_id}/admin/assessments/{assessmentId}")

    summary("Deletes an assessment")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentId(:path, :integer, "Assessment ID", required: true)
    end

    response(200, "OK")
    response(403, "Forbidden")
  end

  swagger_path :update do
    post("/courses/{course_id}/admin/assessments/{assessmentId}")

    summary("Updates an assessment")

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentId(:path, :integer, "Assessment ID", required: true)

      assessment(:body, Schema.ref(:AdminUpdateAssessmentPayload), "Updated assessment details",
        required: true
      )
    end

    response(200, "OK")
    response(401, "Assessment is already opened")
    response(403, "Forbidden")
  end

  swagger_path :get_assessment do
    get("/courses/{course_id}/admin/users/{course_reg_id}/assessments/{assessmentid}")

    summary("Get an assessment with the answers of a user")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      course_reg_id(:path, :integer, "Course registration ID", required: true)
      assessmentid(:path, :integer, "Assessment ID", required: true)
    end

    response(200, "OK", Schema.ref(:Assessment))
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Assessment not found")
  end

  swagger_path :calculate_contest_score do
    post("/courses/{course_id}/admin/assessments/{assessmentId}/contest_calculate_score")

    summary("Calculate the scores of the entries of a contest")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentId(:path, :integer, "Assessment ID", required: true)
    end

    response(200, "OK")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :dispatch_contest_xp do
    post("/courses/{course_id}/admin/assessments/{assessmentId}/contest_dispatch_xp")

    summary("Give XP to the winning entries of a contest")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentId(:path, :integer, "Assessment ID", required: true)
    end

    response(200, "OK")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  def swagger_definitions do
    %{
      # Schemas for payloads to modify data
      AdminUpdateAssessmentPayload:
        swagger_schema do
          properties do
            closeAt(:string, "Close date", required: false)
            openAt(:string, "Open date", required: false)
            isPublished(:boolean, "Whether the assessment is published", required: false)
            maxTeamSize(:number, "Max team size of the assessment", required: false)
            hasTokenCounter(:boolean, "Has a token counter", required: false)
            hasVotingFeatures(:boolean, "Has voting features", required: false)
            isAutosaveEnabled(:boolean, "Autosave is enabled", required: false)
            assignEntriesForVoting(:boolean, "Assign entries for voting again", required: false)
          end
        end
    }
  end
end
