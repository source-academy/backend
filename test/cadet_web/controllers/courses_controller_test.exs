defmodule CadetWeb.CoursesControllerTest do
  use CadetWeb.ConnCase

  import Ecto.Query

  alias Cadet.Repo
  alias Cadet.Accounts.{User, CourseRegistration}
  alias Cadet.Courses.{Course, LanguageConfig}
  alias CadetWeb.CoursesController

  test "swagger" do
    CoursesController.swagger_definitions()
    CoursesController.swagger_path_index(nil)
    CoursesController.swagger_path_create(nil)
  end

  describe "POST /v2/config/create" do
    @tag authenticate: :admin
    test "succeeds", %{conn: conn} do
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

    @tag authenticate: :student
    test "fails when more than 5 course admin", %{conn: conn} do
      user = conn.assigns.current_user
      insert_list(5, :course_registration, %{user: user, role: :admin})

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

    @tag authenticate: :student
    test "when course creation is restricted, non-super-admin is rejected with opaque 403", %{
      conn: conn
    } do
      original = Application.get_env(:cadet, :restrict_course_creation, false)
      Application.put_env(:cadet, :restrict_course_creation, true)
      on_exit(fn -> Application.put_env(:cadet, :restrict_course_creation, original) end)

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

      assert response(resp, 403) == "Forbidden"
      # no course should have been created
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1
    end

    @tag authenticate: :student
    test "when course creation is restricted, super admin can create a course", %{conn: conn} do
      original = Application.get_env(:cadet, :restrict_course_creation, false)
      Application.put_env(:cadet, :restrict_course_creation, true)
      on_exit(fn -> Application.put_env(:cadet, :restrict_course_creation, original) end)

      user = conn.assigns.current_user
      {:ok, user} = user |> User.changeset(%{super_admin: true}) |> Repo.update()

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
    test "succeeds without a language, offering none", %{conn: conn} do
      user = conn.assigns.current_user

      params = %{
        "course_name" => "Software Engineering",
        "viewable" => "true",
        "enable_game" => "true",
        "enable_achievements" => "true",
        "enable_overall_leaderboard" => "true",
        "enable_contest_leaderboard" => "true",
        "top_leaderboard_display" => "100",
        "top_contest_leaderboard_display" => "10",
        "enable_stories" => "false"
      }

      conn |> post("/v2/config/create", params) |> response(200)

      course = Repo.get_by!(Course, course_name: "Software Engineering")

      assert course.language_config == LanguageConfig.empty()
      assert course.source_chapter == 1
      assert course.source_variant == "default"
      assert Repo.get!(User, user.id).latest_viewed_course_id == course.id
    end

    @tag authenticate: :admin
    test "a null language configuration or chapter gets the default, a false chapter does not", %{
      conn: conn
    } do
      params = %{
        "course_name" => "Null values",
        "viewable" => "true",
        "enable_game" => "true",
        "enable_achievements" => "true",
        "enable_overall_leaderboard" => "true",
        "enable_contest_leaderboard" => "true",
        "top_leaderboard_display" => "100",
        "top_contest_leaderboard_display" => "10",
        "enable_stories" => "false",
        "source_chapter" => nil,
        "language_config" => nil
      }

      conn |> post(build_url_create(), params) |> response(200)

      course = Repo.get_by!(Course, course_name: "Null values")
      assert course.language_config == LanguageConfig.empty()
      assert course.source_chapter == 1

      false_chapter = %{params | "course_name" => "False chapter", "source_chapter" => false}
      conn |> post(build_url_create(), false_chapter) |> response(400)
    end

    @tag authenticate: :admin
    test "succeeds without a variant, as the frontend form sends it", %{conn: conn} do
      params = %{
        "course_name" => "No variant",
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
        "module_help_text" => "Help Text"
      }

      resp = post(conn, build_url_create(), params)

      assert response(resp, 200) == "OK"
      course = Repo.get_by!(Course, course_name: "No variant")
      assert course.source_variant == "default"
      assert course.language_config == LanguageConfig.empty()
    end

    @tag authenticate: :admin
    test "a null or empty variant also gets the default", %{conn: conn} do
      for {variant, name} <- [{nil, "Null variant"}, {"", "Empty variant"}] do
        params = %{
          "course_name" => name,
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
          "source_variant" => variant,
          "module_help_text" => "Help Text"
        }

        resp = post(conn, build_url_create(), params)

        assert response(resp, 200) == "OK"
        assert Repo.get_by!(Course, course_name: name).source_variant == "default"
      end
    end
  end

  describe "POST /v2/config/create, without the restriction" do
    @tag authenticate: :student
    test "a student who is not admin of any course is rejected with opaque 403", %{conn: conn} do
      user = conn.assigns.current_user

      resp = post(conn, build_url_create(), %{"course_name" => "Student course"})

      assert response(resp, 403) == "Forbidden"
      assert CourseRegistration |> where(user_id: ^user.id) |> Repo.all() |> length() == 1
    end

    @tag authenticate: :staff
    test "staff who are not admin of any course are rejected with opaque 403", %{conn: conn} do
      resp = post(conn, build_url_create(), %{"course_name" => "Staff course"})

      assert response(resp, 403) == "Forbidden"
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
    for {role, input_cost, output_cost} <- [{:student, nil, nil}, {:staff, 1.5, 6.0}] do
      @tag authenticate: role
      test "shows LLM cost rates to staff only, as #{role}", %{conn: conn} do
        course = Repo.get!(Course, conn.assigns.course_id)

        course
        |> Ecto.Changeset.change(
          llm_input_cost: Decimal.new("1.5"),
          llm_output_cost: Decimal.new("6")
        )
        |> Repo.update!()

        config =
          conn |> get(build_url_config(course.id)) |> json_response(200) |> Map.get("config")

        assert config["llmInputCost"] == unquote(input_cost)
        assert config["llmOutputCost"] == unquote(output_cost)
      end
    end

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
                 "hasLlmContent" => false,
                 "sourceChapter" => 1,
                 "sourceVariant" => "default",
                 "moduleHelpText" => "Help Text",
                 "languageConfig" => nil,
                 "assessmentTypes" => ["Missions", "Quests", "Paths"]
               }
             } = resp
    end

    @tag authenticate: :student
    test "returns hasLlmContent true when assessment has non-empty llm_assessment_prompt", %{
      conn: conn
    } do
      course_id = conn.assigns[:course_id]
      course = Repo.get(Course, course_id)

      insert(:assessment, course: course, llm_assessment_prompt: "Use this grading rubric")

      resp = conn |> get(build_url_config(course_id)) |> json_response(200)

      assert %{
               "config" => %{
                 "hasLlmContent" => true
               }
             } = resp
    end

    @tag authenticate: :student
    test "returns hasLlmContent true when any question has non-empty llm_prompt", %{conn: conn} do
      course_id = conn.assigns[:course_id]
      course = Repo.get(Course, course_id)
      assessment = insert(:assessment, course: course, llm_assessment_prompt: nil)

      insert(:question,
        assessment: assessment,
        question: build(:programming_question_content, llm_prompt: "Provide AI feedback")
      )

      resp = conn |> get(build_url_config(course_id)) |> json_response(200)

      assert %{
               "config" => %{
                 "hasLlmContent" => true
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
