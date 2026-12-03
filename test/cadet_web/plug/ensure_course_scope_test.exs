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
        {:post, "/admin/save-final-comment/#{f.answer.id}", %{"comment" => "x"}},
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
      assert resp.status in [400, 403, 404]
      assert Repo.get(Achievement, f.achievement.uuid)

      resp =
        put(conn, url(conn, "/admin/achievements/#{f.achievement.uuid}"), %{
          "achievement" => %{"title" => "hijacked"}
        })

      assert resp.status in [400, 403, 404]
      achievement = Repo.get(Achievement, f.achievement.uuid)
      assert achievement.course_id == f.course.id
      refute achievement.title == "hijacked"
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

      resp =
        post(conn, url(conn, "/admin/teams"), %{
          "team" => %{
            "assessment_id" => f.assessment.id,
            "student_ids" => [[%{"userId" => f.student.id}]]
          }
        })

      assert resp.status == 400
      refute Repo.get_by(Team, assessment_id: f.assessment.id, id: f.team.id + 1)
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

      assert {:error, {:bad_request, "Assessment configuration not found in this course"}} =
               ExUnit.CaptureLog.with_log(fn ->
                 Cadet.Updater.XMLParser.parse_xml(
                   "<CONTENT><TASK/></CONTENT>",
                   own_course.id,
                   f.assessment.config_id
                 )
               end)
               |> elem(0)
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

  describe "self-reported goal progress" do
    @tag authenticate: :student
    test "completion follows the count; the count itself is not capped", %{conn: conn} do
      course = Repo.get(Cadet.Courses.Course, conn.assigns[:course_id])
      goal = insert(:goal, %{course: course, target_count: 5})
      cr = conn.assigns[:test_cr]

      # Counting past the target stays allowed (variable-XP achievements rely on it).
      conn
      |> post(url(conn, "/self/goals/#{goal.uuid}/progress"), %{
        "progress" => %{"count" => 7, "completed" => true}
      })

      progress = Repo.get_by(GoalProgress, goal_uuid: goal.uuid, course_reg_id: cr.id)
      assert progress.count == 7
      assert progress.completed

      conn
      |> post(url(conn, "/self/goals/#{goal.uuid}/progress"), %{
        "progress" => %{"count" => 1, "completed" => true}
      })

      progress = Repo.get_by(GoalProgress, goal_uuid: goal.uuid, course_reg_id: cr.id)
      assert progress.count == 1
      refute progress.completed
    end
  end
end
