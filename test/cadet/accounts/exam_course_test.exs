defmodule Cadet.Accounts.ExamCourseTest do
  use Cadet.DataCase

  alias Cadet.Accounts.CourseRegistrations

  setup do
    {:ok, user: insert(:user)}
  end

  test "selects by course code and preloads every assessment config", %{user: user} do
    exam_registration(user, "CS2000", %{course_name: "A course"})
    expected = exam_registration(user, "CS1000", %{course_name: "Z course"})

    for order <- [3, 1, 2] do
      insert(:assessment_config, course: expected.course, order: order, type: "Type #{order}")
    end

    result = CourseRegistrations.get_exam_mode_course(user)
    assert result.id == expected.id
    assert Enum.map(result.course.assessment_config, & &1.order) == [1, 2, 3]
    assert Ecto.assoc_loaded?(result.group)
  end

  test "breaks equal-code ties by course id rather than registration id", %{user: user} do
    first = insert(:course, course_short_name: "CS1000", enable_exam_mode: true)
    second = insert(:course, course_short_name: "CS1000", enable_exam_mode: true)
    insert(:course_registration, user: user, course: second, role: :student)
    expected = insert(:course_registration, user: user, course: first, role: :student)

    assert CourseRegistrations.get_exam_mode_course(user).id == expected.id
  end

  test "places missing and empty course codes after named courses", %{user: user} do
    exam_registration(user, nil)
    exam_registration(user, "")
    expected = exam_registration(user, "Z")

    assert CourseRegistrations.get_exam_mode_course(user).id == expected.id
  end

  test "uses course id when all codes are missing", %{user: user} do
    expected = exam_registration(user, nil)
    exam_registration(user, "")

    assert CourseRegistrations.get_exam_mode_course(user).id == expected.id
  end

  test "uses case-sensitive lexicographic ordering", %{user: user} do
    exam_registration(user, "a")
    expected = exam_registration(user, "Z")

    assert CourseRegistrations.get_exam_mode_course(user).id == expected.id
  end

  test "only considers the student's own official exam courses", %{user: user} do
    for {role, enabled, official} <- [
          {:admin, true, true},
          {:staff, true, true},
          {:student, false, true},
          {:student, true, false}
        ] do
      course =
        insert(:course,
          course_short_name: "A",
          enable_exam_mode: enabled,
          is_official_course: official
        )

      insert(:course_registration, user: user, course: course, role: role)
    end

    exam_registration(insert(:user), "A")
    expected = exam_registration(user, "Z")

    assert CourseRegistrations.get_exam_mode_course(user).id == expected.id
  end

  test "returns nil when no exam course applies", %{user: user} do
    assert CourseRegistrations.get_exam_mode_course(user) == nil
  end

  defp exam_registration(user, code, attrs \\ %{}) do
    course = insert(:course, Map.merge(%{course_short_name: code, enable_exam_mode: true}, attrs))
    insert(:course_registration, user: user, course: course, role: :student)
  end
end
