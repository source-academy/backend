defmodule Cadet.ExamMode.AccessTest do
  use Cadet.DataCase

  alias Cadet.ExamMode

  test "status access skips the exam lookup while work access still queries current state" do
    course = insert(:course, enable_exam_mode: true)
    user = insert(:user, is_paused: true)
    insert(:course_registration, user: user, course: course, role: :student)
    handler = {__MODULE__, make_ref()}

    :ok =
      :telemetry.attach(
        handler,
        [:cadet, :repo, :query],
        fn _event, _measurements, _metadata, owner ->
          if self() == owner, do: send(owner, :access_query)
        end,
        self()
      )

    on_exit(fn -> :telemetry.detach(handler) end)

    assert :ok = ExamMode.authorize_access(user, :status)
    refute_received :access_query

    assert {:error, {:forbidden, "User is paused"}} =
             ExamMode.authorize_access(user, :assessment, course.id)

    assert_received :access_query
  end

  test "uses the persisted pause state and ignores stale caller fields" do
    course = insert(:course, enable_exam_mode: true)
    user = insert(:user, is_paused: false)
    insert(:course_registration, user: user, course: course, role: :student)
    user |> change(is_paused: true) |> Repo.update!()

    assert {:error, {:forbidden, "User is paused"}} =
             ExamMode.authorize_access(user, :assessment, course.id)

    assert :ok = ExamMode.authorize_access(user, :resume, course.id)
  end

  test "selection changes are evaluated from current enrollment and course code order" do
    later = insert(:course, course_short_name: "ZZ1000", enable_exam_mode: true)
    earlier = insert(:course, course_short_name: "AA1000", enable_exam_mode: true)
    user = insert(:user)
    insert(:course_registration, user: user, course: later, role: :student)
    registration = insert(:course_registration, user: user, course: earlier, role: :student)
    assert :ok = ExamMode.authorize_access(user, :assessment, earlier.id)
    assert {:error, {:forbidden, _}} = ExamMode.authorize_access(user, :assessment, later.id)
    Repo.delete!(registration)
    assert :ok = ExamMode.authorize_access(user, :assessment, later.id)
  end

  test "unclassified operations and missing or foreign course ids are denied during exams" do
    course = insert(:course, enable_exam_mode: true)
    user = insert(:user)
    insert(:course_registration, user: user, course: course, role: :student)

    for {operation, course_id} <- [
          {:future_operation, course.id},
          {:assessment, nil},
          {:configuration, "invalid"},
          {:resume, course.id + 1}
        ] do
      assert {:error, {:forbidden, _}} = ExamMode.authorize_access(user, operation, course_id)
    end

    assert :ok = ExamMode.authorize_access(user, :assessment, to_string(course.id))
  end
end
