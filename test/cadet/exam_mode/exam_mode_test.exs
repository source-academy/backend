defmodule Cadet.ExamModeTest do
  use Cadet.DataCase

  alias Cadet.ExamMode
  alias Cadet.ExamMode.Event
  alias Cadet.Accounts.CourseRegistration

  setup do
    course = insert(:course, enable_exam_mode: true)
    user = insert(:user)
    insert(:course_registration, user: user, course: course, role: :student)
    {:ok, user: user, course: course}
  end

  test "records focus events with a server timestamp and optional browser", %{
    user: user,
    course: course
  } do
    before = DateTime.utc_now()

    assert {:ok, lost} = ExamMode.record_focus_change(user, course.id, 0, "Exam browser")
    assert {:ok, regained} = ExamMode.record_focus_change(user, to_string(course.id), 1)
    assert lost.event_type == :focus_lost
    assert regained.event_type == :focus_regained
    assert lost.user_id == user.id
    assert lost.course_id == course.id
    assert lost.user_agent == "Exam browser"
    assert regained.user_agent == nil
    assert DateTime.compare(lost.inserted_at, before) in [:eq, :gt]
    assert DateTime.compare(regained.inserted_at, DateTime.utc_now()) in [:eq, :lt]
    assert Repo.get!(Event, lost.id) == lost
  end

  test "rejects invalid focus states without recording an event", %{user: user, course: course} do
    for state <- [2, -1, nil, "0", :paused, :resumed] do
      assert {:error, {:forbidden, _}} = ExamMode.record_focus_change(user, course.id, state)
    end

    assert Repo.aggregate(Event, :count) == 0
  end

  test "accepts reports only for the selected exam course", %{user: user, course: course} do
    earlier = insert(:course, course_short_name: "AA1000", enable_exam_mode: true)
    insert(:course_registration, user: user, course: earlier, role: :student)

    assert {:error, {:forbidden, _}} = ExamMode.record_focus_change(user, course.id, 0)
    assert {:ok, event} = ExamMode.record_focus_change(user, earlier.id, 0)
    assert event.course_id == earlier.id
    assert Repo.aggregate(Event, :count) == 1
  end

  test "requires student enrollment in an official exam course", %{user: user, course: course} do
    registration = Repo.get_by!(CourseRegistration, user_id: user.id)

    for role <- [:admin, :staff] do
      registration |> change(role: role) |> Repo.update!()
      assert {:error, {:forbidden, _}} = ExamMode.record_focus_change(user, course.id, 0)
    end

    registration |> change(role: :student) |> Repo.update!()

    for attrs <- [[enable_exam_mode: false], [enable_exam_mode: true, is_official_course: false]] do
      course |> change(attrs) |> Repo.update!()
      assert {:error, {:forbidden, _}} = ExamMode.record_focus_change(user, course.id, 0)
    end

    assert Repo.aggregate(Event, :count) == 0
  end

  test "event changesets require identity, course and a known event type", %{
    user: user,
    course: course
  } do
    attrs = %{user_id: user.id, course_id: course.id, event_type: :focus_lost}
    assert Event.changeset(%Event{}, attrs).valid? == true

    for field <- [:user_id, :course_id, :event_type] do
      assert Event.changeset(%Event{}, Map.delete(attrs, field)).valid? == false
    end

    assert Event.changeset(%Event{}, %{attrs | event_type: "invented"}).valid? == false
  end
end
