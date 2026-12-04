defmodule CadetWeb.CoursesControllerTest do
  use CadetWeb.ConnCase

  import Ecto.Query

  alias Cadet.Repo
  alias Cadet.Accounts.{User, CourseRegistration}
  alias Cadet.Courses.Course
  alias CadetWeb.CoursesController

  test "swagger" do
    CoursesController.swagger_definitions()
    CoursesController.swagger_path_index(nil)
    CoursesController.swagger_path_create(nil)
  end

  @valid_course %{
    "course_name" => "CS1101S Programming Methodology (AY20/21 Sem 1)",
    "course_short_name" => "CS1101S",
    "viewable" => "true",
    "enable_game" => "true",
    "enable_achievements" => "true",
    "enable_overall_leaderboard" => "true",
    "enable_contest_leaderboard" => "true",
    "top_leaderboard_display" => "100",
    "top_contest_leaderboard_display" => "10",
    "enable_stories" => "true",
    "source_chapter" => "1",
    "source_variant" => "default",
    "module_help_text" => "Help Text"
  }

  describe "POST /v2/config/create" do
    @tag authenticate: :admin
    test "succeeds for a course admin", %{conn: conn} do
      user = conn.assigns.current_user
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1

      params = %{
        "course_name" => "CS1101S Programming Methodology (AY20/21 Sem 1)",
        "course_short_name" => "CS1101S",
        "viewable" => "true",
        "enable_game" => "true",
        "enable_achievements" => "true",
        "enable_overall_leaderboard" => "true",
        "enable_contest_leaderboard" => "true",
        "top_leaderboard_display" => "100",
        "top_contest_leaderboard_display" => "10",
        "enable_stories" => "true",
        "source_chapter" => "1",
        "source_variant" => "default",
        "module_help_text" => "Help Text"
      }

      resp = post(conn, build_url_create(), params)

      assert response(resp, 200) == "OK"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 2
    end

    @tag authenticate: :admin
    test "fails when there are missing parameters", %{conn: conn} do
      user = conn.assigns.current_user
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1

      params = %{
        "course_name" => "CS1101S Programming Methodology (AY20/21 Sem 1)",
        "course_short_name" => "CS1101S",
        "viewable" => "true",
        "enable_achievements" => "true",
        "enable_stories" => "true",
        "source_variant" => "default",
        "module_help_text" => "Help Text"
      }

      conn = post(conn, build_url_create(), params)

      assert response(conn, 400) == "Invalid parameter(s)"
    end

    @tag authenticate: :admin
    test "fails when there are invalid parameters", %{conn: conn} do
      user = conn.assigns.current_user
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1

      params = %{
        "course_name" => "CS1101S Programming Methodology (AY20/21 Sem 1)",
        "course_short_name" => "CS1101S",
        "viewable" => "boolean",
        "enable_game" => "true",
        "enable_achievements" => "true",
        "enable_stories" => "true",
        "source_chapter" => "1",
        "source_variant" => "default",
        "module_help_text" => "Help Text"
      }

      conn = post(conn, build_url_create(), params)

      assert response(conn, 400) == "Invalid parameter(s)"
    end

    @tag authenticate: :admin
    test "fails when already admin of 5 courses", %{conn: conn} do
      user = conn.assigns.current_user
      # Already admin of the course from the test setup, so 5 in total.
      insert_list(4, :course_registration, %{user: user, role: :admin})

      params = %{
        "course_name" => "CS1101S Programming Methodology (AY20/21 Sem 1)",
        "course_short_name" => "CS1101S",
        "viewable" => "true",
        "enable_game" => "true",
        "enable_achievements" => "true",
        "enable_stories" => "true",
        "source_chapter" => "1",
        "source_variant" => "default",
        "module_help_text" => "Help Text"
      }

      conn = post(conn, build_url_create(), params)

      assert response(conn, 403) == "User not allowed to be admin of more than 5 courses."
    end

    @tag authenticate: :student
    test "super admin can be admin of more than 5 courses", %{conn: conn} do
      user = conn.assigns.current_user
      {:ok, user} = user |> User.changeset(%{super_admin: true}) |> Repo.update()
      insert_list(5, :course_registration, %{user: user, role: :admin})

      params = %{
        "course_name" => "CS1101S Programming Methodology (AY20/21 Sem 1)",
        "course_short_name" => "CS1101S",
        "viewable" => "true",
        "enable_game" => "true",
        "enable_achievements" => "true",
        "enable_overall_leaderboard" => "true",
        "enable_contest_leaderboard" => "true",
        "top_leaderboard_display" => "100",
        "top_contest_leaderboard_display" => "10",
        "enable_stories" => "true",
        "source_chapter" => "1",
        "source_variant" => "default",
        "module_help_text" => "Help Text"
      }

      resp = post(conn, build_url_create(), params)

      assert response(resp, 200) == "OK"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 7
    end

    @tag authenticate: :admin
    test "succeeds with the fields the frontend form sends (no variant)", %{conn: conn} do
      user = conn.assigns.current_user

      params = %{
        "courseName" => "Local Test Course",
        "courseShortName" => "LTC1101",
        "viewable" => true,
        "enableGame" => true,
        "enableAchievements" => true,
        "enableLlmGrading" => false,
        "enableStories" => false,
        "sourceChapter" => 1,
        "moduleHelpText" => "",
        "llmApiKey" => ""
      }

      resp = post(conn, build_url_create(), params)

      assert response(resp, 200) == "OK"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 2
    end

    @tag authenticate: :admin
    test "succeeds when admin of 4 courses", %{conn: conn} do
      user = conn.assigns.current_user
      insert_list(3, :course_registration, %{user: user, role: :admin})

      resp = post(conn, build_url_create(), @valid_course)

      assert response(resp, 200) == "OK"
    end

    @tag authenticate: :admin
    test "a null or empty variant also gets the default", %{conn: conn} do
      for {variant, name} <- [{nil, "Null variant"}, {"", "Empty variant"}] do
        params =
          @valid_course |> Map.put("source_variant", variant) |> Map.put("course_name", name)

        assert conn |> post(build_url_create(), params) |> response(200) == "OK"
        assert Repo.get_by!(Course, course_name: name).source_variant == "default"
      end
    end

    @tag authenticate: :student
    test "a student cannot create a course", %{conn: conn} do
      user = conn.assigns.current_user
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1

      resp = post(conn, build_url_create(), @valid_course)

      assert response(resp, 403) == "Forbidden"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1
    end

    @tag authenticate: :staff
    test "staff who are not admin of any course cannot create a course", %{conn: conn} do
      user = conn.assigns.current_user

      resp = post(conn, build_url_create(), @valid_course)

      assert response(resp, 403) == "Forbidden"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1
    end

    @tag authenticate: :student
    test "a student who is admin of another course can create a course", %{conn: conn} do
      user = conn.assigns.current_user
      insert(:course_registration, %{user: user, role: :admin})

      resp = post(conn, build_url_create(), @valid_course)

      assert response(resp, 200) == "OK"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 3
    end

    @tag authenticate: :student
    test "a super admin can create a course without being admin of any", %{conn: conn} do
      user = conn.assigns.current_user
      {:ok, user} = user |> User.changeset(%{super_admin: true}) |> Repo.update()

      resp = post(conn, build_url_create(), @valid_course)

      assert response(resp, 200) == "OK"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 2
    end
  end

  describe "GET /v2/courses/course_id/config, unauthenticated" do
    test "unauthorized", %{conn: conn} do
      course = insert(:course)
      conn = get(conn, build_url_config(course.id))
      assert response(conn, 401) == "Unauthorised"
    end
  end

  describe "GET /v2/courses/course_id/config" do
    @tag authenticate: :student
    test "succeeds", %{conn: conn} do
      course_id = conn.assigns[:course_id]
      course = Repo.get(Course, course_id)

      insert(:assessment_config, %{order: 3, type: "Paths", course: course})
      insert(:assessment_config, %{order: 1, type: "Missions", course: course})
      insert(:assessment_config, %{order: 2, type: "Quests", course: course})

      resp = conn |> get(build_url_config(course_id)) |> json_response(200)

      assert %{
               "config" => %{
                 "courseName" => "Programming Methodology",
                 "courseShortName" => "CS1101S",
                 "viewable" => true,
                 "enableGame" => true,
                 "enableAchievements" => true,
                 "enableStories" => false,
                 "sourceChapter" => 1,
                 "sourceVariant" => "default",
                 "moduleHelpText" => "Help Text",
                 "assessmentTypes" => ["Missions", "Quests", "Paths"]
               }
             } = resp
    end

    @tag authenticate: :student
    test "returns with error for user not belonging to the specified course", %{conn: conn} do
      course_id = conn.assigns[:course_id]

      conn =
        conn
        |> get(build_url_config(course_id + 1))

      assert response(conn, 403) == "Forbidden"
    end
  end

  defp build_url_create, do: "/v2/config/create"
  defp build_url_config(course_id), do: "/v2/courses/#{course_id}/config"
end
