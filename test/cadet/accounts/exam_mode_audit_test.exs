defmodule Cadet.Accounts.ExamModeAuditTest do
  use Cadet.DataCase

  import Mock

  alias Cadet.{Accounts, ExamMode}
  alias Cadet.Accounts.User
  alias Cadet.ExamMode.Event

  setup do
    course = insert(:course, enable_exam_mode: true)
    user = insert(:user, latest_viewed_course: course)
    registration = insert(:course_registration, user: user, course: course, role: :student)
    {:ok, user: user, course: course, registration: registration}
  end

  test "records every detection but only one pause transition using fresh persisted state", %{
    user: user,
    course: course
  } do
    for _ <- 1..2 do
      assert {:ok, paused} = Accounts.pause_user(user, course.id, "Exam browser")
      assert paused.is_paused == true
    end

    assert event_types() == [:devtools_detected, :paused, :devtools_detected]

    for event <- Repo.all(Event) do
      assert event.user_id == user.id
      assert event.course_id == course.id
      assert event.user_agent == "Exam browser"
    end
  end

  test "records a successful submission and resume only once despite a stale paused caller", %{
    user: user,
    course: course
  } do
    assert {:ok, paused} = Accounts.pause_user(user, course.id)
    Repo.delete_all(Event)

    assert {:ok, resumed} =
             Accounts.resume_user(paused, course.id, course.resume_code, "Resume browser")

    assert resumed.is_paused == false
    assert event_types() == [:resume_code_submitted, :resumed]
    assert Enum.all?(Repo.all(Event), &(&1.user_agent == "Resume browser"))

    assert {:error, {:forbidden, ""}} =
             Accounts.resume_user(paused, course.id, course.resume_code)

    assert event_types() == [:resume_code_submitted, :resumed]
  end

  test "commits each incorrect, missing or malformed eligible submission without resuming", %{
    user: user,
    course: course
  } do
    assert {:ok, paused} = Accounts.pause_user(user, course.id)
    Repo.delete_all(Event)
    codes = ["incorrect", nil, "", 1234, true, [], %{}]

    for code <- codes do
      assert {:error, {:forbidden, ""}} = Accounts.resume_user(paused, course.id, code)
      assert Repo.get!(User, user.id).is_paused == true
    end

    assert event_types() == List.duplicate(:resume_code_submitted, length(codes))
  end

  test "does not audit resume requests when the persisted user is not paused", %{
    user: user,
    course: course
  } do
    assert {:error, {:forbidden, ""}} =
             Accounts.resume_user(%{user | is_paused: true}, course.id, course.resume_code)

    assert event_types() == []
    assert Repo.get!(User, user.id).is_paused == false
  end

  test "rejects another enrolled course's code and detection without recording events", %{
    user: user,
    course: course
  } do
    other = insert(:course, enable_exam_mode: true, course_short_name: "ZZ1000")
    insert(:course_registration, user: user, course: other, role: :student)
    assert {:ok, paused} = Accounts.pause_user(user, course.id)
    Repo.delete_all(Event)

    assert {:error, {:forbidden, ""}} = Accounts.pause_user(paused, other.id)

    assert {:error, {:forbidden, ""}} =
             Accounts.resume_user(paused, other.id, other.resume_code)

    assert event_types() == []
    assert Repo.get!(User, user.id).is_paused == true
  end

  test "requires current student enrollment in the selected official exam course", %{
    user: user,
    course: course,
    registration: registration
  } do
    user |> change(is_paused: true) |> Repo.update!()

    for role <- [:staff, :admin] do
      registration |> change(role: role) |> Repo.update!()
      assert_ineligible(user, course)
    end

    registration |> change(role: :student) |> Repo.update!()

    for attrs <- [[enable_exam_mode: false], [enable_exam_mode: true, is_official_course: false]] do
      course |> change(attrs) |> Repo.update!()
      assert_ineligible(user, course)
    end

    course |> change(enable_exam_mode: true, is_official_course: true) |> Repo.update!()
    Repo.delete!(registration)
    assert_ineligible(user, course)
  end

  for {event_type, paused} <- [paused: false, resumed: true] do
    test "rolls back all writes when the #{event_type} audit insert fails", %{
      user: user,
      course: course
    } do
      user = user |> change(is_paused: unquote(paused)) |> Repo.update!()
      failure = Event.changeset(%Event{}, %{})

      with_mock ExamMode, [:passthrough],
        record_event: fn user_id, course_id, event_type, user_agent ->
          if event_type == unquote(event_type) do
            {:error, failure}
          else
            :meck.passthrough([user_id, course_id, event_type, user_agent])
          end
        end do
        result =
          if unquote(paused) do
            Accounts.resume_user(user, course.id, course.resume_code)
          else
            Accounts.pause_user(user, course.id)
          end

        assert {:error, ^failure} = result
      end

      assert Repo.get!(User, user.id).is_paused == unquote(paused)
      assert event_types() == []
    end
  end

  test "rolls back the detection when persisting the pause fails", %{user: user, course: course} do
    with_mock Repo, [:passthrough],
      update: fn changeset -> {:error, add_error(changeset, :is_paused, "cannot update")} end do
      assert {:error, %Ecto.Changeset{}} = Accounts.pause_user(user, course.id)
    end

    assert Repo.get!(User, user.id).is_paused == false
    assert event_types() == []
  end

  defp assert_ineligible(user, course) do
    assert {:error, {:forbidden, ""}} = Accounts.pause_user(user, course.id)

    assert {:error, {:forbidden, ""}} =
             Accounts.resume_user(user, course.id, course.resume_code)

    assert Repo.get!(User, user.id).is_paused == true
    assert event_types() == []
  end

  defp event_types do
    Event |> order_by(:id) |> Repo.all() |> Enum.map(& &1.event_type)
  end
end
