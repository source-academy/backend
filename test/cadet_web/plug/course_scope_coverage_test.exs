defmodule CadetWeb.Plug.CourseScopeCoverageTest do
  @moduledoc """
  Guards against new routes that take an object id in a course-scoped path
  without a course check.

  Every id path parameter on a `/v2/courses/:course_id/...` route must be
  either checked by `CadetWeb.Plug.EnsureCourseScope`, or listed below, route
  by route, with the handler that scopes it to the caller's course. Adding a
  route with an unchecked id fails this test until one of the two is done,
  even if the parameter name is already used elsewhere.
  """
  use ExUnit.Case, async: true

  alias CadetWeb.Plug.EnsureCourseScope

  @c "/v2/courses/:course_id"

  # {verb, path, param} => the handler code that constrains the lookup to the caller's course.
  @scoped_in_handler %{
    {:post, "#{@c}/user/focus/:state", "state"} =>
      "UserController validates the 0/1 focus enum; it is not an object id",
    {:get, "#{@c}/assessments/question/:questionid/versions/:versionid", "versionid"} =>
      "VersionManager looks up versions through the caller's own submission",
    {:put, "#{@c}/assessments/question/:questionid/versions/:versionid/name", "versionid"} =>
      "VersionManager looks up versions through the caller's own submission",
    {:post, "#{@c}/self/goals/:uuid/progress", "uuid"} =>
      "Goals.record_own_event_progress/2 (own course_reg, goal looked up in its course)",
    {:post, "#{@c}/admin/users/:course_reg_id/goals/:uuid/progress", "uuid"} =>
      "Goals.upsert_progress/3 (course_reg checked by the plug)",
    {:put, "#{@c}/admin/achievements/:uuid", "uuid"} =>
      "Achievements.upsert/1 refuses a uuid from another course",
    {:delete, "#{@c}/admin/achievements/:uuid", "uuid"} =>
      "Achievements.delete/2 filters on course_id",
    {:put, "#{@c}/admin/goals/:uuid", "uuid"} =>
      "Goals.upsert/1 refuses a uuid from another course",
    {:delete, "#{@c}/admin/goals/:uuid", "uuid"} => "Goals.delete/2 filters on course_id",
    {:get, "#{@c}/admin/assets/:foldername", "foldername"} =>
      "folder allowlist; prefix derived from course",
    {:post, "#{@c}/admin/assets/:foldername/*filename", "foldername"} =>
      "folder allowlist; prefix derived from course",
    {:post, "#{@c}/admin/assets/:foldername/*filename", "filename"} =>
      "name stays within the course's own prefix",
    {:delete, "#{@c}/admin/assets/:foldername/*filename", "foldername"} =>
      "folder allowlist; prefix derived from course",
    {:delete, "#{@c}/admin/assets/:foldername/*filename", "filename"} =>
      "name stays within the course's own prefix",
    {:delete, "#{@c}/admin/config/assessment_config/:assessment_config_id",
     "assessment_config_id"} => "Courses.delete_assessment_config/2 filters on course_id",
    {:put, "#{@c}/admin/pixelbot_documents/:document_id/rename", "document_id"} =>
      "CourseDocuments functions take course_id",
    {:delete, "#{@c}/admin/pixelbot_documents/:document_id", "document_id"} =>
      "CourseDocuments functions take course_id",
    {:put, "#{@c}/admin/pixelbot_categories/:category_id", "category_id"} =>
      "CourseDocuments functions take course_id",
    {:delete, "#{@c}/admin/pixelbot_categories/:category_id", "category_id"} =>
      "CourseDocuments functions take course_id"
  }

  test "every id path parameter on a course route is course-checked" do
    checked = MapSet.new(EnsureCourseScope.checked_params())

    uncovered =
      for route <- CadetWeb.Router.__routes__(),
          String.starts_with?(route.path, @c),
          [_, param] <- Regex.scan(~r/[:*](\w+)/, route.path),
          param != "course_id",
          not MapSet.member?(checked, param),
          not Map.has_key?(@scoped_in_handler, {route.verb, route.path, param}),
          do: "#{route.verb |> to_string() |> String.upcase()} #{route.path} (:#{param})"

    assert uncovered == [],
           "Routes with an id that nothing checks against the caller's course:\n" <>
             Enum.join(uncovered, "\n") <>
             "\nAdd the parameter to EnsureCourseScope, or scope it in the handler and list the route here."
  end
end
