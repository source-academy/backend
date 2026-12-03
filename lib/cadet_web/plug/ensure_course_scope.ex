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

  alias Cadet.CourseScope
  alias Cadet.Accounts.CourseRegistration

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
          {:ok, id} -> CourseScope.check(kind, id, course_id) != :ok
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

  @doc "See `Cadet.CourseScope.owning_course/2`."
  defdelegate owning_course(kind, id), to: CourseScope
end
