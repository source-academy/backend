defmodule Cadet.Incentives.Goals do
  @moduledoc """
  Stores `Goal`s.
  """
  use Cadet, [:context, :display]

  alias Cadet.Incentives.{Goal, GoalProgress}

  alias Cadet.Accounts.CourseRegistration

  import Ecto.Query

  @doc """
  Returns all goals.
  """
  @spec get(integer()) :: [Goal.t()]
  def get(course_id) when is_ecto_id(course_id) do
    Goal
    |> where(course_id: ^course_id)
    |> Repo.all()
  end

  @doc """
  Returns goals with progress for each course_registration.
  """
  def get_with_progress(%CourseRegistration{id: course_reg_id, course_id: course_id}) do
    Goal
    |> where(course_id: ^course_id)
    |> join(:left, [g], p in assoc(g, :progress), on: p.course_reg_id == ^course_reg_id)
    |> preload([g, p], [:achievements, progress: p])
    |> Repo.all()
  end

  @spec upsert(map()) :: {:ok, Goal.t()} | {:error, {:bad_request, String.t()}}
  @doc """
  Inserts a new goal, or updates it if it already exists.
  """
  def upsert(attrs) do
    case {attrs[:uuid] || attrs["uuid"], attrs[:course_id] || attrs["course_id"]} do
      {nil, nil} ->
        {:error, {:bad_request, "No course ID or UUID specified in Goal"}}

      {nil, _} ->
        {:error, {:bad_request, "No UUID specified in Goal"}}

      {_, nil} ->
        {:error, {:bad_request, "No course ID specified in Goal"}}

      {uuid, course_id} ->
        goal = Repo.get(Goal, uuid) || %Goal{course_id: course_id}

        if goal.course_id == course_id do
          upsert_checked(goal, attrs)
        else
          {:error, {:bad_request, "Goal already exists in different course"}}
        end
    end
  end

  defp upsert_checked(goal, attrs) do
    goal
    |> Goal.changeset(attrs)
    |> Repo.insert_or_update()
    |> case do
      result = {:ok, _} ->
        result

      {:error, changeset} ->
        {:error, {:bad_request, full_error_messages(changeset)}}
    end
  end

  @spec upsert_many([map()]) :: {:ok, [Goal.t()]} | {:error, {:bad_request, String.t()}}
  def upsert_many(many_attrs) do
    Repo.transaction(fn ->
      for attrs <- many_attrs do
        case upsert(attrs) do
          {:ok, goal} -> goal
          {:error, error} -> Repo.rollback(error)
        end
      end
    end)
  end

  @doc """
  Deletes a goal.
  """
  @spec delete(Ecto.UUID.t(), integer()) ::
          :ok | {:error, {:not_found, String.t()}}
  def delete(uuid, course_id) when is_binary(uuid) do
    case Goal
         |> where(uuid: ^uuid, course_id: ^course_id)
         |> Repo.delete_all() do
      {0, _} -> {:error, {:not_found, "Goal not found"}}
      {_, _} -> :ok
    end
  end

  @doc """
  Records one occurrence of an event (e.g. running code) towards a student's own Event goal.

  The count is kept on the server: each call adds one to the stored count, whatever the client
  sends, up to the goal's target, and the goal is completed once the target is reached. Calls
  before the goal's release or after its deadline are not counted. (The optional daily
  observeFrom/observeTo window is a time of day in the student's browser time zone and is still
  only checked by the frontend.) Other goal types, e.g. Manual goals that staff award, cannot be
  updated by the student.
  """
  def record_own_event_progress(goal_uuid, course_reg = %CourseRegistration{}) do
    case Repo.get_by(Goal, uuid: goal_uuid, course_id: course_reg.course_id) do
      nil ->
        {:error, {:bad_request, "User and goal are not in the same course"}}

      goal ->
        cond do
          not event_goal?(goal) ->
            {:error, {:forbidden, "Only event goals can be updated by the student"}}

          not within_event_dates?(goal.meta, DateTime.utc_now()) ->
            # Not an error: the frontend checks the same dates, so this only happens around the
            # boundary, and an error would make it skip the student's other goals.
            {:ok, nil}

          true ->
            add_one_occurrence(goal, course_reg.id)
        end
    end
  end

  defp event_goal?(%Goal{type: type, meta: meta}),
    do: type == "Event" or (is_map(meta) and meta["type"] == "Event")

  defp within_event_dates?(meta, now) when is_map(meta) do
    released? =
      case parse_datetime(meta["release"]) do
        nil -> true
        release -> DateTime.compare(release, now) != :gt
      end

    expired? =
      case parse_datetime(meta["deadline"]) do
        nil -> false
        deadline -> DateTime.compare(deadline, now) != :gt
      end

    released? and not expired?
  end

  defp within_event_dates?(_meta, _now), do: true

  defp parse_datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      _ -> nil
    end
  end

  defp parse_datetime(_), do: nil

  # goal_progress has had no primary key or unique index since the user_id column was dropped,
  # so an atomic ON CONFLICT upsert is not available. Instead, a transaction-scoped advisory lock
  # per (goal, student) serialises concurrent requests, including the first insert, so they can
  # neither lose an increment nor create a duplicate row.
  defp add_one_occurrence(%Goal{uuid: goal_uuid, target_count: target}, course_reg_id) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock($1)", [
        :erlang.phash2({:goal_progress, goal_uuid, course_reg_id})
      ])

      progress =
        GoalProgress
        |> where(goal_uuid: ^goal_uuid, course_reg_id: ^course_reg_id)
        |> limit(1)
        |> Repo.one()

      count = min(if(progress, do: progress.count, else: 0) + 1, target)

      (progress || %GoalProgress{})
      |> GoalProgress.changeset(%{
        count: count,
        completed: count >= target,
        goal_uuid: goal_uuid,
        course_reg_id: course_reg_id
      })
      |> Repo.insert_or_update()
      |> case do
        {:ok, result} -> result
        {:error, changeset} -> Repo.rollback({:bad_request, full_error_messages(changeset)})
      end
    end)
  end

  def upsert_progress(attrs, goal_uuid, course_reg_id) do
    if goal_uuid == nil or course_reg_id == nil do
      {:error, {:bad_request, "No UUID specified in Goal"}}
    else
      course_reg = Repo.get(CourseRegistration, course_reg_id)
      goal = Repo.get_by(Goal, uuid: goal_uuid, course_id: course_reg.course_id)

      case goal do
        nil ->
          {:error, {:bad_request, "User and goal are not in the same course"}}

        _ ->
          GoalProgress
          |> Repo.get_by(goal_uuid: goal_uuid, course_reg_id: course_reg_id)
          |> (&(&1 || %GoalProgress{})).()
          |> GoalProgress.changeset(attrs)
          |> Repo.insert_or_update()
          |> case do
            result = {:ok, _} ->
              result

            {:error, changeset} ->
              {:error, {:bad_request, full_error_messages(changeset)}}
          end
      end
    end
  end
end
