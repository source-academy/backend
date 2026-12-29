defmodule Cadet.Accounts do
  @moduledoc """
  Accounts context contains domain logic for User management and Authentication
  """
  use Cadet, [:context, :display]

  import Ecto.Query
  require Logger

  alias Cadet.Accounts.{Query, User, CourseRegistration}
  alias Cadet.Auth.Provider
  alias Cadet.ExamMode

  @doc """
  Register new User entity using Cadet.Accounts.Form.Registration

  Returns {:ok, user} on success, otherwise {:error, changeset}
  """
  def register(attrs = %{username: username, provider: _provider}) when is_binary(username) do
    attrs |> insert_or_update_user()
  end

  @doc """
  Updates User entity with specified attributes. If the User does not exist yet,
  create one.
  """
  @spec insert_or_update_user(map()) :: {:ok, Ecto.Schema.t()} | {:error, Ecto.Changeset.t()}
  def insert_or_update_user(attrs = %{username: username, provider: provider})
      when is_binary(username) do
    User
    |> where(username: ^username)
    |> where(provider: ^provider)
    |> Repo.one()
    |> case do
      nil ->
        User.changeset(%User{}, attrs)

      user ->
        User.changeset(user, attrs)
    end
    |> Repo.insert_or_update()
  end

  @doc """
  Get the User entity with specified primary key.
  """
  def get_user(id) when is_ecto_id(id) do
    Repo.get(User, id)
  end

  @get_all_role ~w(admin staff)a
  @doc """
  Returns users matching a given set of criteria.
  """
  def get_users_by(filter \\ [], %CourseRegistration{course_id: course_id, role: role})
      when role in @get_all_role do
    CourseRegistration
    |> where([cr], cr.course_id == ^course_id)
    |> join(:inner, [cr], u in assoc(cr, :user))
    |> preload([cr, u], user: u)
    |> join(:left, [cr, u], g in assoc(cr, :group))
    |> preload([cr, u, g], group: g)
    |> get_users_helper(filter)
  end

  defp get_users_helper(query, []), do: Repo.all(query)

  defp get_users_helper(query, [{:group, group} | filters]),
    do: query |> where([cr, u, g], g.name == ^group) |> get_users_helper(filters)

  defp get_users_helper(query, [filter | filters]),
    do: query |> where(^[filter]) |> get_users_helper(filters)

  @spec sign_in(String.t(), Provider.token(), Provider.provider_instance()) ::
          {:error, :bad_request | :forbidden | :internal_server_error, String.t()} | {:ok, any}
  @doc """
  Sign in using given user ID
  """
  def sign_in(username, token, provider) do
    user = username |> Query.username() |> where(provider: ^provider) |> Repo.one()

    if is_nil(user) or is_nil(user.name) do
      # user is not registered in our database or does not have a name
      # (accounts pre-created by instructors do not have a name, and has to be fetched
      #  from the auth provider during sign_in)
      with {:ok, name} <- Provider.get_name(provider, token),
           {:ok, _} <- register(%{provider: provider, name: name, username: username}) do
        sign_in(username, token, provider)
      else
        {:error, :invalid_credentials, err} ->
          {:error, :forbidden, err}

        {:error, :upstream, err} ->
          {:error, :bad_request, err}

        {:error, _err} ->
          {:error, :internal_server_error}
      end
    else
      {:ok, user}
    end
  end

  @doc """
  Records a DevTools report and pauses a student in their selected exam course.
  """
  @spec pause_user(User.t(), integer() | String.t(), String.t() | nil) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t() | {atom(), String.t()}}
  def pause_user(user = %User{}, course_id, user_agent \\ nil) do
    transact_exam_user(user, course_id, fn current_user, course ->
      record_exam_event(current_user, course, :devtools_detected, user_agent)

      if current_user.is_paused do
        {:ok, current_user}
      else
        paused = set_paused(current_user, true)
        record_exam_event(paused, course, :paused, user_agent)
        {:ok, paused}
      end
    end)
  end

  @doc """
  Records an eligible code submission and resumes a paused student if the code matches.
  Incorrect submissions remain recorded; technical write failures roll back all writes.
  """
  @spec resume_user(User.t(), integer() | String.t(), term(), String.t() | nil) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t() | {atom(), String.t()}}
  def resume_user(user = %User{}, course_id, resume_code, user_agent \\ nil) do
    transact_exam_user(user, course_id, fn current_user, course ->
      if current_user.is_paused do
        record_exam_event(current_user, course, :resume_code_submitted, user_agent)
        resume_exam_user(current_user, course, resume_code, user_agent)
      else
        {:error, {:forbidden, ""}}
      end
    end)
  end

  defp resume_exam_user(user, course, resume_code, user_agent) do
    if is_binary(resume_code) and resume_code == course.resume_code do
      resumed = set_paused(user, false)
      record_exam_event(resumed, course, :resumed, user_agent)
      {:ok, resumed}
    else
      {:error, {:forbidden, ""}}
    end
  end

  defp transact_exam_user(%User{id: user_id}, course_id, operation) do
    result =
      Repo.transaction(fn ->
        user = User |> where(id: ^user_id) |> lock("FOR UPDATE") |> Repo.one()

        with %User{} <- user,
             {:ok, registration} <- ExamMode.authorize_course(user, course_id) do
          operation.(user, registration.course)
        else
          _ -> Repo.rollback({:forbidden, ""})
        end
      end)

    case result do
      {:ok, result} -> result
      {:error, reason} -> {:error, reason}
    end
  end

  defp set_paused(user, paused) do
    user
    |> User.changeset(%{is_paused: paused})
    |> Repo.update()
    |> persist_exam_result()
  end

  defp record_exam_event(user, course, event_type, user_agent) do
    user.id
    |> ExamMode.record_event(course.id, event_type, user_agent)
    |> persist_exam_result()
  end

  defp persist_exam_result({:ok, value}), do: value
  defp persist_exam_result({:error, reason}), do: Repo.rollback(reason)

  def update_latest_viewed(user = %User{id: user_id}, latest_viewed_course_id)
      when is_ecto_id(latest_viewed_course_id) do
    Logger.info("Updating latest viewed course for user #{user_id} to #{latest_viewed_course_id}")

    CourseRegistration
    |> where(user_id: ^user_id)
    |> where(course_id: ^latest_viewed_course_id)
    |> Repo.one()
    |> case do
      nil ->
        Logger.error("User #{user_id} is not enrolled in course #{latest_viewed_course_id}")
        {:error, {:bad_request, "user is not in the course"}}

      _ ->
        case user
             |> User.changeset(%{latest_viewed_course_id: latest_viewed_course_id})
             |> Repo.update() do
          result = {:ok, _} ->
            Logger.info("Successfully updated latest viewed course for user")
            result

          {:error, changeset} ->
            error_msg = full_error_messages(changeset)
            Logger.error("Failed to update latest viewed course for user: #{error_msg}")
            {:error, {:internal_server_error, error_msg}}
        end
    end
  end
end
