defmodule CadetWeb.Plug.CourseScopeCoverageTest do
  @moduledoc """
  Guards against new routes that take an object id in a course-scoped path
  without a course check.

  Every id path parameter on a `/v2/courses/:course_id/...` route must be
  either checked by `CadetWeb.Plug.EnsureCourseScope`, or listed below with the
  handler that scopes it to the caller's course. Adding a route with a new
  parameter name fails this test until one of the two is done.
  """
  use ExUnit.Case, async: true

  alias CadetWeb.Plug.EnsureCourseScope

  # Parameters whose handlers already constrain the lookup to the caller's course.
  @scoped_in_handler %{
    "assessment_config_id" => "Courses.delete_assessment_config/2 filters on course_id",
    "category_id" => "CourseDocuments.*_category/3 take course_id",
    "document_id" => "CourseDocuments.*_document/3 take course_id",
    "versionid" => "VersionManager looks up versions through the caller's own submission",
    "uuid" => "Goals and Achievements filter on course_id",
    "foldername" => "assets: folder allowlist, prefix derived from course",
    "filename" => "assets / pixelbot: name within the course's own prefix"
  }

  test "every id path parameter on a course route is course-checked" do
    covered = MapSet.new(EnsureCourseScope.checked_params() ++ Map.keys(@scoped_in_handler))

    uncovered =
      for route <- CadetWeb.Router.__routes__(),
          String.starts_with?(route.path, "/v2/courses/:course_id"),
          [_, param] <- Regex.scan(~r/[:*](\w+)/, route.path),
          param != "course_id",
          not MapSet.member?(covered, param),
          do: "#{route.verb |> to_string() |> String.upcase()} #{route.path} (:#{param})"

    assert uncovered == [],
           "Routes with an id that nothing checks against the caller's course:\n" <>
             Enum.join(uncovered, "\n") <>
             "\nAdd the parameter to EnsureCourseScope or scope it in the handler and list it here."
  end
end
