defmodule CadetWeb.AdminTeamsController do
  use CadetWeb, :controller
  use PhoenixSwagger
  alias Cadet.{CourseScope, Repo}

  alias Cadet.Accounts.{Teams, Team}

  def index(conn, %{"course_id" => course_id}) do
    teams = Teams.all_teams_for_course(course_id)

    team_formation_overviews =
      teams
      |> Enum.map(&team_to_team_formation_overview/1)

    conn
    |> put_status(:ok)
    |> put_resp_content_type("application/json")
    |> render("index.json", team_formation_overviews: team_formation_overviews)
  end

  defp team_to_team_formation_overview(team) do
    assessment = team.assessment

    team_formation_overview = %{
      teamId: team.id,
      assessmentId: assessment.id,
      assessmentName: assessment.title,
      assessmentType: assessment.config.type,
      studentIds: team.team_members |> Enum.map(& &1.student.user.id),
      studentNames: team.team_members |> Enum.map(& &1.student.user.name)
    }

    team_formation_overview
  end

  def create(conn, %{"team" => team_params}) do
    course_id = conn.assigns.course_reg.course_id

    result =
      if Teams.assessment_in_course?(team_params["assessment_id"], course_id) do
        Teams.create_team(team_params)
      else
        {:error, {:bad_request, "Assessment not found in this course!"}}
      end

    case result do
      {:ok, _team} ->
        conn
        |> put_status(:created)
        |> text("Teams created successfully.")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  # The team is identified by the path parameter only. The router checks that it
  # belongs to the course in the URL; a team id in the body is ignored.
  def update(conn, %{
        "teamid" => team_id,
        "assessmentId" => assessment_id,
        "student_ids" => student_ids
      }) do
    course_id = conn.assigns.course_reg.course_id

    team =
      Team
      |> Repo.get!(team_id)
      |> Repo.preload(assessment: [:config], team_members: [student: [:user]])

    case Teams.update_team(team, assessment_id, student_ids, course_id) do
      {:ok, _updated_team} ->
        conn
        |> put_status(:ok)
        |> text("Teams updated successfully.")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def delete(conn, %{"teamid" => team_id}) do
    course_id = conn.assigns.course_reg.course_id

    team =
      if CourseScope.check(:team, team_id, course_id) == :ok, do: Repo.get(Team, team_id)

    if team do
      case Teams.delete_team(team) do
        {:error, {status, error_message}} ->
          conn
          |> put_status(status)
          |> text(error_message)

        {:ok, _} ->
          text(conn, "Team deleted successfully.")
      end
    else
      conn
      |> put_status(:not_found)
      |> text("Team not found!")
    end
  end

  swagger_path :index do
    get("/courses/{course_id}/admin/teams")

    summary("Fetches every team in the course")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.array(:TeamFormationOverview))
    response(400, "Bad Request")
    response(403, "Forbidden")
  end

  swagger_path :create do
    post("/courses/{course_id}/admin/teams")

    summary("Creates a new team")

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      body(:body, Schema.ref(:AdminCreateTeamPayload), "Teams to create", required: true)
    end

    response(201, "Created")
    response(400, "Bad Request")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(409, "Conflict")
  end

  swagger_path :update do
    put("/courses/{course_id}/admin/teams/{teamId}")

    summary("Updates an existing team")

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      teamId(:path, :integer, "Team ID", required: true)

      body(:body, Schema.ref(:AdminUpdateTeamPayload), "Updated team details", required: true)
    end

    response(200, "OK")
    response(400, "Bad Request")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(409, "Conflict")
  end

  swagger_path :delete do
    PhoenixSwagger.Path.delete("/courses/{course_id}/admin/teams/{teamId}")

    summary("Deletes an existing team")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      teamId(:path, :integer, "Team ID", required: true)
    end

    response(200, "OK")
    response(400, "Bad Request")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(409, "Conflict")
  end

  def swagger_definitions do
    %{
      AdminCreateTeamPayload:
        swagger_schema do
          properties do
            team(
              Schema.new do
                properties do
                  assessment_id(:integer, "Assessment ID", required: true)

                  student_ids(:array, "The teams, each a list of objects with a userId",
                    required: true,
                    items: %{type: :array, items: %{type: :object}}
                  )
                end
              end,
              "The teams to create",
              required: true
            )
          end
        end,
      AdminUpdateTeamPayload:
        swagger_schema do
          properties do
            assessmentId(:integer, "Assessment ID", required: true)

            student_ids(:array, "The teams, each a list of objects with a userId",
              required: true,
              items: %{type: :array, items: %{type: :object}}
            )
          end
        end
    }
  end
end
