defmodule CadetWeb.Plug.EnsureCourseScopeTest do
  @moduledoc """
  Every route that takes an object id must refuse an object from another
  course, even when the caller is staff or admin of the course in the URL.
  """
  use CadetWeb.ConnCase

  import Cadet.Factory

  alias Cadet.Repo
  alias Cadet.Assessments.{Answer, Assessment, Submission}
  alias Cadet.Accounts.Team
  alias Cadet.Incentives.{Achievement, GoalProgress}

  # Objects in a second course that the caller has no registration in.
  defp foreign_objects do
    other_course = insert(:course)
    config = insert(:assessment_config, %{course: other_course})

    assessment =
      insert(:assessment, %{
        course: other_course,
        config: config,
        is_published: true,
        open_at: Timex.shift(Timex.now(), days: -5),
        close_at: Timex.shift(Timex.now(), days: 5)
      })

    question = insert(:programming_question, %{assessment: assessment})
    student = insert(:course_registration, %{course: other_course, role: :student})

    submission =
      insert(:submission, %{assessment: assessment, student: student, status: :submitted})

    answer =
      insert(:answer, %{
        submission: submission,
        question: question,
        answer: %{code: "secret code"}
      })

    team = insert(:team, %{assessment: assessment})
    story = insert(:story, %{course: other_course})
    achievement = insert(:achievement, %{course: other_course})
    goal = insert(:goal, %{course: other_course})

    %{
      course: other_course,
      assessment: assessment,
      question: question,
      student: student,
      submission: submission,
      answer: answer,
      team: team,
      story: story,
      achievement: achievement,
      goal: goal
    }
  end

  @valid_achievement %{
    "title" => "mine",
    "isTask" => false,
    "position" => 0,
    "xp" => 0,
    "isVariableXp" => false
  }

  defp url(conn, path), do: "/v2/courses/#{conn.assigns[:course_id]}#{path}"

  describe "staff routes refuse objects from another course" do
    @tag authenticate: :admin
    test "grading, assessments, users, teams, stories", %{conn: conn} do
      f = foreign_objects()

      requests = [
        {:get, "/admin/grading/#{f.submission.id}", %{}},
        {:post, "/admin/grading/#{f.submission.id}/#{f.question.id}",
         %{"grading" => %{"xpAdjustment" => 10}}},
        {:post, "/admin/grading/#{f.submission.id}/autograde", %{}},
        {:post, "/admin/grading/#{f.submission.id}/#{f.question.id}/autograde", %{}},
        {:post, "/admin/grading/#{f.submission.id}/unsubmit", %{}},
        {:post, "/admin/generate-comments/#{f.answer.id}", %{}},
        {:get, "/admin/llm-stats/#{f.assessment.id}", %{}},
        {:get, "/admin/llm-stats/#{f.assessment.id}/#{f.question.id}", %{}},
        {:get, "/admin/llm-stats/#{f.assessment.id}/feedback", %{}},
        {:post, "/admin/llm-stats/#{f.assessment.id}/feedback", %{"body" => "x"}},
        {:post, "/admin/assessments/#{f.assessment.id}", %{"isPublished" => false}},
        {:get, "/admin/users/#{f.student.id}/assessments", %{}},
        {:get, "/admin/users/#{f.student.id}/assessments/#{f.assessment.id}", %{}},
        {:get, "/admin/users/#{f.student.id}/total_xp", %{}},
        {:post, "/admin/users/#{f.student.id}/goals/#{f.goal.uuid}/progress",
         %{"progress" => %{"count" => 1, "completed" => true}}},
        {:delete, "/admin/teams/#{f.team.id}", %{}},
        {:delete, "/admin/stories/#{f.story.id}", %{}}
      ]

      for {method, path, params} <- requests do
        resp = dispatch(conn, @endpoint, method, url(conn, path), params)
        assert resp.status == 403, "#{method} #{path} returned #{resp.status}"
      end

      # Nothing in the other course changed.
      assert %Assessment{is_published: true} = Repo.get(Assessment, f.assessment.id)
      assert %Submission{status: :submitted} = Repo.get(Submission, f.submission.id)
      assert %Answer{xp_adjustment: 0} = Repo.get(Answer, f.answer.id)
      assert Repo.get(Team, f.team.id)
      assert is_nil(Repo.get_by(GoalProgress, course_reg_id: f.student.id))
    end

    @tag authenticate: :admin
    test "achievement delete and update cannot reach another course", %{conn: conn} do
      f = foreign_objects()

      resp = delete(conn, url(conn, "/admin/achievements/#{f.achievement.uuid}"))
      assert resp.status == 404
      assert Repo.get(Achievement, f.achievement.uuid)

      resp =
        put(conn, url(conn, "/admin/achievements/#{f.achievement.uuid}"), %{
          "achievement" => %{"title" => "hijacked"}
        })

      assert resp.status == 400
      achievement = Repo.get(Achievement, f.achievement.uuid)
      assert achievement.course_id == f.course.id
      refute achievement.title == "hijacked"
    end

    @tag authenticate: :admin
    test "achievement cannot link prerequisites or goals from another course", %{conn: conn} do
      f = foreign_objects()
      own_uuid = Ecto.UUID.generate()

      for links <- [
            %{"prerequisiteUuids" => [f.achievement.uuid]},
            %{"goalUuids" => [f.goal.uuid]}
          ] do
        resp =
          put(conn, url(conn, "/admin/achievements/#{own_uuid}"), %{
            "achievement" => Map.merge(@valid_achievement, links)
          })

        assert response(resp, 400) == "Prerequisites and goals must be in the same course"
        refute Repo.get(Achievement, own_uuid)
      end

      # Linking within the caller's own course still works.
      own_course = Repo.get(Cadet.Courses.Course, conn.assigns[:course_id])
      own_goal = insert(:goal, %{course: own_course})

      resp =
        put(conn, url(conn, "/admin/achievements/#{own_uuid}"), %{
          "achievement" => Map.put(@valid_achievement, "goalUuids", [own_goal.uuid])
        })

      assert resp.status == 204
      assert Repo.get(Achievement, own_uuid).course_id == own_course.id
    end

    @tag authenticate: :admin
    test "missing ids pass through to the handler unchanged", %{conn: conn} do
      for path <- ["/admin/grading/0", "/admin/stories/0"] do
        resp = get(conn, url(conn, path))
        refute resp.status == 403, "#{path} was refused by the course check"
      end
    end

    @tag authenticate: :admin
    test "a user enrolled in two courses still reaches each course's own objects", %{conn: conn} do
      f = foreign_objects()
      user = conn.assigns[:current_user]
      insert(:course_registration, %{user: user, course: f.course, role: :admin})

      other_course_url = "/v2/courses/#{f.course.id}/admin/grading/#{f.submission.id}"
      assert get(conn, other_course_url).status == 200

      # The same object through the first course's URL is still refused.
      assert get(conn, url(conn, "/admin/grading/#{f.submission.id}")).status == 403
    end

    @tag authenticate: :admin
    test "team update cannot add students from another course", %{conn: conn} do
      f = foreign_objects()
      own_course = Repo.get(Cadet.Courses.Course, conn.assigns[:course_id])
      own_assessment = insert(:assessment, %{course: own_course})
      own_team = insert(:team, %{assessment: own_assessment})
      members_before = Repo.aggregate(Cadet.Accounts.TeamMember, :count)

      resp =
        put(conn, url(conn, "/admin/teams/#{own_team.id}"), %{
          "teamId" => own_team.id,
          "assessmentId" => own_assessment.id,
          "student_ids" => [[%{"userId" => f.student.id}]]
        })

      assert resp.status == 409
      assert Repo.aggregate(Cadet.Accounts.TeamMember, :count) == members_before
    end

    @tag authenticate: :admin
    test "team update cannot name a team from another course in the body", %{conn: conn} do
      f = foreign_objects()
      own_course_id = conn.assigns[:course_id]

      own_assessment =
        insert(:assessment, %{course: Repo.get(Cadet.Courses.Course, own_course_id)})

      own_team = insert(:team, %{assessment: own_assessment})

      resp =
        put(conn, url(conn, "/admin/teams/#{own_team.id}"), %{
          "teamId" => f.team.id,
          "assessmentId" => f.assessment.id,
          "student_ids" => [[]]
        })

      assert resp.status in [400, 403]
      assert Repo.get(Team, f.team.id).assessment_id == f.assessment.id
      assert Repo.get(Team, own_team.id).assessment_id == own_assessment.id
    end

    @tag authenticate: :admin
    test "team create cannot target another course's assessment", %{conn: conn} do
      f = foreign_objects()
      teams_before = Repo.aggregate(Team, :count)

      resp =
        post(conn, url(conn, "/admin/teams"), %{
          "team" => %{
            "assessment_id" => f.assessment.id,
            "student_ids" => [[%{"userId" => f.student.id}]]
          }
        })

      assert resp.status == 400
      assert Repo.aggregate(Team, :count) == teams_before
    end

    @tag authenticate: :admin
    test "story update cannot move a story into another course", %{conn: conn} do
      f = foreign_objects()
      own_course = Repo.get(Cadet.Courses.Course, conn.assigns[:course_id])
      story = insert(:story, %{course: own_course})

      resp =
        post(conn, url(conn, "/admin/stories/#{story.id}"), %{
          "story" => %{"title" => "renamed", "courseId" => f.course.id}
        })

      assert resp.status == 200
      updated = Repo.get(Cadet.Stories.Story, story.id)
      assert updated.title == "renamed"
      assert updated.course_id == own_course.id
    end

    @tag authenticate: :admin
    test "assessment config update cannot move a config into another course", %{conn: conn} do
      f = foreign_objects()
      own_course = Repo.get(Cadet.Courses.Course, conn.assigns[:course_id])
      config = insert(:assessment_config, %{course: own_course, type: "Missions", order: 1})

      resp =
        put(conn, url(conn, "/admin/config/assessment_configs"), %{
          "assessmentConfigs" => [
            %{
              "assessmentConfigId" => config.id,
              "courseId" => f.course.id,
              "type" => "Missions",
              "displayInDashboard" => true,
              "earlySubmissionXp" => 100,
              "hoursBeforeEarlyXpDecay" => 24
            }
          ]
        })

      assert resp.status == 200
      assert Repo.get(Cadet.Courses.AssessmentConfig, config.id).course_id == own_course.id
    end

    test "XML upload refuses an assessment config from another course" do
      f = foreign_objects()
      own_course = insert(:course)

      {result, _log} =
        ExUnit.CaptureLog.with_log(fn ->
          Cadet.Updater.XMLParser.parse_xml(
            "<CONTENT><TASK/></CONTENT>",
            own_course.id,
            f.assessment.config_id
          )
        end)

      assert {:error, {:bad_request, "Assessment configuration not found in this course"}} =
               result
    end
  end

  describe "student routes refuse objects from another course" do
    @tag authenticate: :student
    test "assessment, answers, versions, leaderboards", %{conn: conn} do
      f = foreign_objects()

      requests = [
        {:get, "/assessments/#{f.assessment.id}", %{}},
        {:post, "/assessments/question/#{f.question.id}/answer", %{"answer" => "x"}},
        {:get, "/assessments/question/#{f.question.id}/versions", %{}},
        {:get, "/assessments/#{f.assessment.id}/contest_score_leaderboard", %{}},
        {:get, "/assessments/#{f.assessment.id}/contest_popular_leaderboard", %{}}
      ]

      for {method, path, params} <- requests do
        resp = dispatch(conn, @endpoint, method, url(conn, path), params)
        assert resp.status == 403, "#{method} #{path} returned #{resp.status}"
      end

      assert Repo.aggregate(Submission, :count) == 1
    end
  end
end
