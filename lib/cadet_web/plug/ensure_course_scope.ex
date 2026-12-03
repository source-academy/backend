defmodule CadetWeb.Plug.EnsureCourseScope do
  @moduledoc """
  Rejects a request whose path names an object that belongs to a different
  course from the one the caller was authorized against.

  The `:course` pipeline resolves the caller's registration for the course in
  the URL. Handlers then load objects by their own id, so without this check a
  caller with rights in one course could name an object from another course.

  For each id path parameter listed in `@lookups`, this plug finds the course
  that owns the object. If the object exists and belongs to another course, the
  request is halted with 403. If it does not exist, the request continues so
  the handler can produce its usual not-found response.

  Must run after the `:course` pipeline.
  """

  import Plug.Conn
  import Ecto.Query

  alias Cadet.Repo
  alias Cadet.Accounts.{CourseRegistration, Team}
  alias Cadet.Assessments.{Answer, Assessment, Question, Submission}
  alias Cadet.Stories.Story

  @lookups [
    {"assessmentid", :assessment},
    {"submissionid", :submission},
    {"questionid", :question},
    {"answer_id", :answer},
    {"course_reg_id", :course_reg},
    {"teamid", :team},
    {"storyid", :story}
  ]

  @doc "Path parameters this plug checks."
  def checked_params, do: Enum.map(@lookups, &elem(&1, 0))

  def init(opts), do: opts

  def call(conn = %{assigns: %{course_reg: %CourseRegistration{course_id: course_id}}}, _opts) do
    foreign? =
      Enum.any?(@lookups, fn {param, kind} ->
        case Map.fetch(conn.path_params, param) do
          {:ok, id} -> owning_course(kind, id) not in [nil, course_id]
          :error -> false
        end
      end)

    if foreign? do
      conn
      |> send_resp(:forbidden, "Forbidden")
      |> halt()
    else
      conn
    end
  end

  def call(conn, _opts), do: conn

  @doc """
  Returns the id of the course that owns the object, or nil when the id is not
  a valid id or no such object exists.
  """
  def owning_course(kind, id) do
    case Integer.parse(to_string(id)) do
      {int_id, ""} -> repo_course(kind, int_id)
      _ -> nil
    end
  end

  defp repo_course(:assessment, id),
    do: Assessment |> where(id: ^id) |> select([a], a.course_id) |> Repo.one()

  defp repo_course(:submission, id) do
    Submission
    |> where(id: ^id)
    |> join(:inner, [s], a in assoc(s, :assessment))
    |> select([_, a], a.course_id)
    |> Repo.one()
  end

  defp repo_course(:question, id) do
    Question
    |> where(id: ^id)
    |> join(:inner, [q], a in assoc(q, :assessment))
    |> select([_, a], a.course_id)
    |> Repo.one()
  end

  defp repo_course(:answer, id) do
    Answer
    |> where(id: ^id)
    |> join(:inner, [ans], s in assoc(ans, :submission))
    |> join(:inner, [_, s], a in assoc(s, :assessment))
    |> select([_, _, a], a.course_id)
    |> Repo.one()
  end

  defp repo_course(:course_reg, id),
    do: CourseRegistration |> where(id: ^id) |> select([cr], cr.course_id) |> Repo.one()

  defp repo_course(:team, id) do
    Team
    |> where(id: ^id)
    |> join(:inner, [t], a in assoc(t, :assessment))
    |> select([_, a], a.course_id)
    |> Repo.one()
  end

  defp repo_course(:story, id),
    do: Story |> where(id: ^id) |> select([s], s.course_id) |> Repo.one()
end
