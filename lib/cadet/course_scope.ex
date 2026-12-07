defmodule Cadet.CourseScope do
  @moduledoc """
  The single rule for "does this object belong to this course".

  Objects are stored by primary key, and most of them only reach a course
  through their assessment. Code that loads an object by an id it received from
  a request must check the object is in the caller's course before acting on
  it. Both the router plug (`CadetWeb.Plug.EnsureCourseScope`) and the context
  functions that take ids use this module, so the rule lives in one place.

  An id that is malformed, out of range or names no object is treated as "not
  in another course", so the check never raises; what the caller does with such
  an id afterwards is unchanged.
  """

  import Ecto.Query

  alias Cadet.Repo
  alias Cadet.Accounts.{CourseRegistration, Team}
  alias Cadet.Assessments.{Answer, Assessment, Question, Submission}
  alias Cadet.Stories.Story

  @type kind :: :assessment | :submission | :question | :answer | :course_reg | :team | :story

  @max_id 9_223_372_036_854_775_807

  @doc """
  Returns the id of the course that owns the object, or nil when the id is not
  a valid id or no such object exists.
  """
  @spec owning_course(kind(), term()) :: integer() | nil
  def owning_course(kind, id) do
    case Integer.parse(to_string(id)) do
      {int_id, ""} when int_id > 0 and int_id <= @max_id -> repo_course(kind, int_id)
      _ -> nil
    end
  end

  @doc """
  `:ok` unless the object exists and belongs to a course other than `course_id`.
  """
  @spec check(kind(), term(), integer()) :: :ok | {:error, {:forbidden, String.t()}}
  def check(kind, id, course_id) do
    if owning_course(kind, id) in [nil, course_id] do
      :ok
    else
      {:error, {:forbidden, "Forbidden"}}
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
