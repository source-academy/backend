defmodule CadetWeb.UserControllerTest do
  use CadetWeb.ConnCase

  import Ecto.Query

  import Cadet.{Factory, TestEntityHelper}

  alias CadetWeb.UserController
  alias Cadet.Accounts.{User, CourseRegistration}
  alias Cadet.{Repo, Courses}

  test "swagger" do
    assert is_map(UserController.swagger_definitions())
    assert is_map(UserController.swagger_path_index(nil))
    assert is_map(UserController.swagger_path_get_latest_viewed(nil))
    assert is_map(UserController.swagger_path_update_latest_viewed(nil))
    assert is_map(UserController.swagger_path_update_game_states(nil))
    assert is_map(UserController.swagger_path_update_research_agreement(nil))
    assert is_map(UserController.swagger_path_combined_total_xp(nil))
  end

  describe "GET v2/user" do
    @tag authenticate: :student
    test "both user endpoints select the same course when exams overlap", %{conn: conn} do
      user = conn.assigns.current_user

      for code <- ["CS2000", "CS1000"] do
        course = insert(:course, course_short_name: code, enable_exam_mode: true)
        insert(:course_registration, user: user, course: course, role: :student)
      end

      response = conn |> get("/v2/user") |> json_response(200)
      latest = conn |> get("/v2/user/latest_viewed_course") |> json_response(200)

      assert response["courseConfiguration"]["courseShortName"] == "CS1000"
      assert latest["courseConfiguration"]["courseShortName"] == "CS1000"
      assert [%{"courseId" => course_id}] = response["user"]["courses"]
      assert course_id == response["courseRegistration"]["courseId"]
      assert course_id == latest["courseRegistration"]["courseId"]
    end

    for role <- [:student, :staff, :admin] do
      @tag authenticate: role
      test "exam course selection respects the #{role} role", %{conn: conn} do
        user = conn.assigns.current_user
        exam_course = insert(:course, enable_exam_mode: true, is_official_course: true)
        role = conn.assigns.test_cr.role
        insert(:course_registration, user: user, course: exam_course, role: role)

        response = conn |> get("/v2/user") |> json_response(200)
        latest = conn |> get("/v2/user/latest_viewed_course") |> json_response(200)

        if role == :student do
          assert response["courseRegistration"]["courseId"] == exam_course.id
          assert latest["courseRegistration"]["courseId"] == exam_course.id
          assert [%{"courseId" => id}] = response["user"]["courses"]
          assert id == exam_course.id
        else
          assert response["courseRegistration"]["courseId"] == user.latest_viewed_course_id
          assert latest["courseRegistration"]["courseId"] == user.latest_viewed_course_id
          assert length(response["user"]["courses"]) == 2
        end
      end
    end

    @tag authenticate: :student, group: true
    test "success, student non-story fields", %{conn: conn} do
      user = conn.assigns.current_user
      course = user.latest_viewed_course
      config2 = insert(:assessment_config, %{order: 2, type: "test type 2", course: course})
      config3 = insert(:assessment_config, %{order: 3, type: "test type 3", course: course})
      config1 = insert(:assessment_config, %{order: 1, type: "test type 1", course: course})

      cr =
        CourseRegistration
        |> preload(:group)
        |> Repo.get_by(course_id: course.id, user_id: user.id)

      another_cr = insert(:course_registration, %{user: user, role: :admin})
      assessment = insert(:assessment, %{is_published: true, course: course})
      question = insert(:question, %{assessment: assessment})

      submission =
        insert(:submission, %{
          assessment: assessment,
          student: cr,
          status: :submitted,
          xp_bonus: 100,
          is_grading_published: true
        })

      insert(:answer, %{
        question: question,
        submission: submission,
        xp: 20,
        xp_adjustment: -10
      })

      not_submitted_assessment = insert(:assessment, %{is_published: true, course: course})
      not_submitted_question = insert(:question, assessment: not_submitted_assessment)

      not_submitted_submission =
        insert(:submission, %{assessment: not_submitted_assessment, student: cr})

      insert(
        :answer,
        question: not_submitted_question,
        submission: not_submitted_submission
      )

      resp =
        conn
        |> get("/v2/user")
        |> json_response(200)
        |> put_in(["courseRegistration", "story"], nil)

      expected = %{
        "user" => %{
          "userId" => user.id,
          "name" => user.name,
          "courses" => [
            %{
              "courseId" => user.latest_viewed_course_id,
              "courseShortName" => "CS1101S",
              "courseName" => "Programming Methodology",
              "viewable" => true,
              "role" => "#{cr.role}"
            },
            %{
              "courseId" => another_cr.course_id,
              "courseShortName" => "CS1101S",
              "courseName" => "Programming Methodology",
              "viewable" => true,
              "role" => "#{another_cr.role}"
            }
          ],
          "isPaused" => false
        },
        "courseRegistration" => %{
          "courseRegId" => cr.id,
          "courseId" => course.id,
          "role" => "#{cr.role}",
          "group" => cr.group.name,
          "xp" => 110,
          "maxXp" => question.max_xp,
          "gameStates" => %{},
          "story" => nil,
          "agreedToResearch" => nil
        },
        "courseConfiguration" => %{
          "enableAchievements" => true,
          "enableGame" => true,
          "enableStories" => false,
          "courseShortName" => "CS1101S",
          "moduleHelpText" => "Help Text",
          "courseName" => "Programming Methodology",
          "sourceChapter" => 1,
          "sourceVariant" => "default",
          "viewable" => true,
          "enableExamMode" => false,
          "isOfficialCourse" => true,
          "enableContestLeaderboard" => true,
          "enableOverallLeaderboard" => true,
          "topLeaderboardDisplay" => 100,
          "topContestLeaderboardDisplay" => 10,
          "assetsPrefix" => Courses.assets_prefix(course)
        },
        "assessmentConfigurations" => [
          %{
            "type" => "test type 1",
            "displayInDashboard" => true,
            "isMinigame" => false,
            "isManuallyGraded" => true,
            "assessmentConfigId" => config1.id,
            "earlySubmissionXp" => 200,
            "hoursBeforeEarlyXpDecay" => 48,
            "hasVotingFeatures" => false,
            "hasTokenCounter" => false,
            "isGradingAutoPublished" => false,
            "isAutosaveEnabled" => true
          },
          %{
            "type" => "test type 2",
            "displayInDashboard" => true,
            "isMinigame" => false,
            "isManuallyGraded" => true,
            "assessmentConfigId" => config2.id,
            "earlySubmissionXp" => 200,
            "hoursBeforeEarlyXpDecay" => 48,
            "hasVotingFeatures" => false,
            "hasTokenCounter" => false,
            "isGradingAutoPublished" => false,
            "isAutosaveEnabled" => true
          },
          %{
            "type" => "test type 3",
            "displayInDashboard" => true,
            "isMinigame" => false,
            "isManuallyGraded" => true,
            "assessmentConfigId" => config3.id,
            "earlySubmissionXp" => 200,
            "hoursBeforeEarlyXpDecay" => 48,
            "hasVotingFeatures" => false,
            "hasTokenCounter" => false,
            "isGradingAutoPublished" => false,
            "isAutosaveEnabled" => true
          }
        ]
      }

      assert expected == resp
    end

    @tag sign_in: %{latest_viewed_course: nil}
    test "lists enrollments when no latest course is selected", %{conn: conn} do
      registration = insert(:course_registration, user: conn.assigns.current_user, role: :student)

      response = conn |> get("/v2/user") |> json_response(200)

      assert [%{"courseId" => course_id}] = response["user"]["courses"]
      assert course_id == registration.course_id
      assert response["courseRegistration"] == nil
      assert response["courseConfiguration"] == nil
    end

    @tag sign_in: %{latest_viewed_course: nil}
    test "success, no latest_viewed_course", %{conn: conn} do
      user = conn.assigns.current_user

      resp =
        conn
        |> get("/v2/user")
        |> json_response(200)

      expected = %{
        "user" => %{
          "userId" => user.id,
          "name" => user.name,
          "courses" => [],
          "isPaused" => false
        },
        "courseRegistration" => nil,
        "courseConfiguration" => nil,
        "assessmentConfigurations" => nil
      }

      assert expected == resp
    end

    test "unauthorized", %{conn: conn} do
      conn = get(conn, "/v2/user", nil)
      assert response(conn, 401) =~ "Unauthorised"
    end
  end

  describe "GET /v2/courses/{course_id}/user/total_xp" do
    @tag authenticate: :student, group: true
    test "achievement, one completed goal", %{
      conn: conn
    } do
      test_cr = conn.assigns.test_cr
      course = conn.assigns.test_cr.course

      assessment = insert(:assessment, %{is_published: true, course: course})
      question = insert(:question, %{assessment: assessment})

      submission =
        insert(:submission, %{
          assessment: assessment,
          student: test_cr,
          status: :submitted,
          xp_bonus: 100,
          is_grading_published: true
        })

      insert(:answer, %{
        question: question,
        submission: submission,
        xp: 20,
        xp_adjustment: -10
      })

      goal =
        insert(
          :goal,
          Map.merge(
            goal_literal(1),
            %{
              course: course,
              progress: [
                %{
                  count: 1,
                  completed: true,
                  course_reg_id: test_cr.id
                }
              ]
            }
          )
        )

      insert(:achievement, %{
        course: course,
        title: "Rune Master",
        is_task: true,
        is_variable_xp: false,
        position: 1,
        xp: 100,
        card_tile_url:
          "https://source-academy-assets.s3-ap-southeast-1.amazonaws.com/achievement/card-tile/rune-master-tile.png",
        goals: [
          %{goal_uuid: goal.uuid}
        ]
      })

      resp =
        conn
        |> get("/v2/courses/#{course.id}/user/total_xp")
        |> json_response(200)

      assert resp["totalXp"] == 210
    end
  end

  describe "GET /v2/user/latest_viewed_course" do
    @tag authenticate: :student, group: true
    test "success, student non-story fields", %{conn: conn} do
      user = conn.assigns.current_user
      course = user.latest_viewed_course

      cr =
        CourseRegistration
        |> preload(:group)
        |> Repo.get_by(course_id: course.id, user_id: user.id)

      _another_cr = insert(:course_registration, %{user: user})
      assessment = insert(:assessment, %{is_published: true, course: course})
      question = insert(:question, %{assessment: assessment})

      submission =
        insert(:submission, %{
          assessment: assessment,
          student: cr,
          status: :submitted,
          xp_bonus: 100,
          is_grading_published: true
        })

      insert(:answer, %{
        question: question,
        submission: submission,
        xp: 20,
        xp_adjustment: -10
      })

      not_submitted_assessment = insert(:assessment, %{is_published: true, course: course})
      not_submitted_question = insert(:question, assessment: not_submitted_assessment)

      not_submitted_submission =
        insert(:submission, %{assessment: not_submitted_assessment, student: cr})

      insert(
        :answer,
        question: not_submitted_question,
        submission: not_submitted_submission
      )

      resp =
        conn
        |> get("/v2/user/latest_viewed_course")
        |> json_response(200)
        |> put_in(["courseRegistration", "story"], nil)

      expected = %{
        "courseRegistration" => %{
          "courseRegId" => cr.id,
          "courseId" => course.id,
          "role" => "#{cr.role}",
          "group" => cr.group.name,
          "xp" => 110,
          "maxXp" => question.max_xp,
          "gameStates" => %{},
          "story" => nil,
          "agreedToResearch" => nil
        },
        "courseConfiguration" => %{
          "enableAchievements" => true,
          "enableGame" => true,
          "courseShortName" => "CS1101S",
          "enableStories" => false,
          "moduleHelpText" => "Help Text",
          "courseName" => "Programming Methodology",
          "sourceChapter" => 1,
          "sourceVariant" => "default",
          "viewable" => true,
          "enableExamMode" => false,
          "isOfficialCourse" => true,
          "enableContestLeaderboard" => true,
          "enableOverallLeaderboard" => true,
          "topLeaderboardDisplay" => 100,
          "topContestLeaderboardDisplay" => 10,
          "assetsPrefix" => Courses.assets_prefix(course)
        },
        "assessmentConfigurations" => []
      }

      assert expected == resp
    end

    @tag sign_in: %{latest_viewed_course: nil}
    test "success, no latest_viewed_course", %{conn: conn} do
      resp =
        conn
        |> get("/v2/user/latest_viewed_course")
        |> json_response(200)

      expected = %{
        "courseRegistration" => nil,
        "courseConfiguration" => nil,
        "assessmentConfigurations" => nil
      }

      assert expected == resp
    end

    test "unauthorized", %{conn: conn} do
      conn = get(conn, "/v2/user/latest_viewed_course", nil)
      assert response(conn, 401) =~ "Unauthorised"
    end
  end

  describe "PUT /v2/user/latest_viewed_course/{course_id}" do
    @tag authenticate: :student
    test "success, updating latest course", %{conn: conn} do
      user = conn.assigns.current_user
      new_course = insert(:course)
      insert(:course_registration, %{user: user, course: new_course})

      conn
      |> put("/v2/user/latest_viewed_course", %{"courseId" => new_course.id})
      |> response(200)

      updated_user = Repo.get(User, user.id)

      assert new_course.id == updated_user.latest_viewed_course_id
    end

    @tag authenticate: :student
    test "fail, user not in course", %{conn: conn} do
      new_course = insert(:course)

      assert conn
             |> put("/v2/user/latest_viewed_course", %{"courseId" => new_course.id})
             |> response(400) == "user is not in the course"
    end
  end

  describe "PUT /v2/courses/{course_id}/user/game_states" do
    @tag authenticate: :student
    test "success, updating game state", %{conn: conn} do
      user = conn.assigns.current_user
      course_id = conn.assigns.course_id

      new_game_states = %{
        "gameSaveStates" => %{"1" => %{}, "2" => %{}},
        "userSaveState" => %{}
      }

      conn
      |> put(build_url(course_id) <> "/game_states", %{"gameStates" => new_game_states})
      |> response(200)

      updated_cr = Repo.get_by(CourseRegistration, course_id: course_id, user_id: user.id)

      assert new_game_states == updated_cr.game_states
    end

    @tag authenticate: :student
    test "fail due to invalid changeset", %{conn: conn} do
      course_id = conn.assigns.course_id

      new_game_states = 1

      assert conn
             |> put(build_url(course_id) <> "/game_states", %{"gameStates" => new_game_states})
             |> response(400) == "game_states is invalid"
    end
  end

  describe "PUT /v2/courses/{course_id}/user/research_agreement" do
    @tag authenticate: :student
    test "success, updating research agreement", %{conn: conn} do
      user = conn.assigns.current_user
      course_id = conn.assigns.course_id

      params = %{
        "agreedToResearch" => true
      }

      assert is_nil(
               CourseRegistration
               |> Repo.get_by(course_id: course_id, user_id: user.id)
               |> Map.fetch!(:agreed_to_research)
             )

      conn
      |> put(build_url(course_id) <> "/research_agreement", params)
      |> response(200)

      updated_cr = Repo.get_by(CourseRegistration, course_id: course_id, user_id: user.id)
      assert updated_cr.agreed_to_research == true
    end

    @tag authenticate: :student
    test "fail, due to invalid changeset", %{conn: conn} do
      course_id = conn.assigns.course_id

      params = %{
        "agreedToResearch" => 1
      }

      assert conn
             |> put(build_url(course_id) <> "/research_agreement", params)
             |> response(400) == "agreed_to_research is invalid"
    end
  end

  @tag authenticate: :student
  test "focus reports validate the state and stay within the authenticated course", %{conn: conn} do
    course_id = conn.assigns.course_id
    user_id = conn.assigns.current_user.id
    course = Repo.get!(Cadet.Courses.Course, course_id)
    course |> Ecto.Changeset.change(enable_exam_mode: true) |> Repo.update!()

    for state <- [0, 1] do
      conn
      |> post("/v2/courses/#{course_id}/user/focus/#{state}")
      |> response(200)

      assert Repo.get_by(Cadet.ExamMode.Event,
               user_id: user_id,
               course_id: course_id,
               event_type: if(state == 0, do: :focus_lost, else: :focus_regained)
             )
    end

    conn
    |> post("/v2/courses/#{course_id}/user/focus/2")
    |> response(403)

    other_course = insert(:course)

    conn
    |> post("/v2/courses/#{other_course.id}/user/focus/0")
    |> response(403)

    assert Repo.aggregate(Cadet.ExamMode.Event, :count) == 2
  end

  @tag authenticate: :student
  test "focus reports use authenticated identity, server time and the user-agent header", %{
    conn: conn
  } do
    course_id = conn.assigns.course_id
    user_id = conn.assigns.current_user.id
    course = Repo.get!(Cadet.Courses.Course, course_id)
    course |> Ecto.Changeset.change(enable_exam_mode: true) |> Repo.update!()
    other_user = insert(:user)
    before = DateTime.utc_now()

    conn
    |> put_req_header("user-agent", "Exam browser/1.0")
    |> post("/v2/courses/#{course_id}/user/focus/0", %{
      "user_id" => other_user.id,
      "event_type" => "resumed",
      "inserted_at" => "2000-01-01T00:00:00Z",
      "user_agent" => "Forged browser"
    })
    |> response(200)

    event = Repo.one!(Cadet.ExamMode.Event)
    assert event.user_id == user_id
    assert event.course_id == course_id
    assert event.event_type == :focus_lost
    assert event.user_agent == "Exam browser/1.0"
    assert DateTime.compare(event.inserted_at, before) in [:eq, :gt]
  end

  @tag authenticate: :student
  test "focus reports outside exam mode do not produce audit events", %{conn: conn} do
    conn
    |> post("/v2/courses/#{conn.assigns.course_id}/user/focus/0")
    |> response(403)

    assert Repo.aggregate(Cadet.ExamMode.Event, :count) == 0
  end

  defp build_url(course_id), do: "/v2/courses/#{course_id}/user"
end
