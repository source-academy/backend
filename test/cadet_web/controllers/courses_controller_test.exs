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
        "enable_exam_mode" => "false",
        "is_official_course" => "true",
        "resume_code" => "resume_code",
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
        "enable_exam_mode" => "false",
        "is_official_course" => "true",
        "resume_code" => "resume_code",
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
        "enable_exam_mode" => "false",
        "is_official_course" => "true",
        "resume_code" => "resume_code",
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
        "enable_exam_mode" => "false",
        "is_official_course" => "true",
        "resume_code" => "resume_code",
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
      assert Repo.get_by!(Course, course_name: "No variant").source_variant == "default"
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
    for role <- [:admin, :staff, :student] do
      @tag authenticate: role
      test "preserves current config and protects the resume code for #{role}", %{conn: conn} do
        course_id = conn.assigns.course_id

        course = Repo.get!(Course, course_id)

        course
        |> Course.changeset(%{
          enable_exam_mode: true,
          resume_code: "exam-resume",
          enable_llm_grading: true,
          enable_pixelbot: true,
          llm_api_key: "test-api-key",
          llm_model: "test-model",
          llm_api_url: "https://example.com/llm",
          llm_course_level_prompt: "Course prompt",
          pixelbot_routing_prompt: "Routing prompt",
          pixelbot_answer_prompt: "Answer prompt",
          feedback_url: "https://example.com/feedback",
          top_leaderboard_display: 17,
          top_contest_leaderboard_display: 7,
          source_chapter: 5,
          source_variant: "default"
        })
        |> Repo.update!()

        config =
          conn |> get(build_url_config(course_id)) |> json_response(200) |> Map.fetch!("config")

        assert %{
                 "enableExamMode" => true,
                 "isOfficialCourse" => true,
                 "enableLlmGrading" => true,
                 "enablePixelbot" => true,
                 "llmModel" => "test-model",
                 "llmApiUrl" => "https://example.com/llm",
                 "llmCourseLevelPrompt" => "Course prompt",
                 "pixelbotRoutingPrompt" => "Routing prompt",
                 "pixelbotAnswerPrompt" => "Answer prompt",
                 "feedbackUrl" => "https://example.com/feedback",
                 "enableOverallLeaderboard" => true,
                 "enableContestLeaderboard" => true,
                 "topLeaderboardDisplay" => 17,
                 "topContestLeaderboardDisplay" => 7,
                 "sourceChapter" => 5
               } = config

        refute Map.has_key?(config, "llmApiKey")

        if conn.assigns.test_cr.role == :admin do
          assert config["resumeCode"] == "exam-resume"
        else
          refute Map.has_key?(config, "resumeCode")
        end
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

  @tag authenticate: :student
  test "pause and resume retain the course membership checks", %{conn: conn} do
    other_course = insert(:course)
    user_id = conn.assigns.current_user.id

    conn
    |> put("/v2/courses/#{other_course.id}/user/pause")
    |> response(403)

    conn
    |> post("/v2/courses/#{other_course.id}/resume_code", %{
      "resume_code" => other_course.resume_code
    })
    |> response(403)

    assert Repo.get!(User, user_id).is_paused == false
  end

  @tag authenticate: :student
  test "a paused student can resume only with the correct course code", %{conn: conn} do
    course_id = conn.assigns.course_id
    user_id = conn.assigns.current_user.id
    course = Repo.get!(Course, course_id)
    course |> Ecto.Changeset.change(enable_exam_mode: true) |> Repo.update!()

    conn
    |> put("/v2/courses/#{course_id}/user/pause")
    |> response(200)

    assert Repo.get!(User, user_id).is_paused == true

    conn
    |> post("/v2/courses/#{course_id}/resume_code", %{"resume_code" => "wrong-code"})
    |> response(403)

    assert Repo.get!(User, user_id).is_paused == true

    conn
    |> post("/v2/courses/#{course_id}/resume_code", %{"resume_code" => "resume_code"})
    |> response(200)

    assert Repo.get!(User, user_id).is_paused == false
  end

  defp build_url_create, do: "/v2/config/create"
  defp build_url_config(course_id), do: "/v2/courses/#{course_id}/config"
end
