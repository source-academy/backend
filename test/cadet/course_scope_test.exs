defmodule Cadet.CourseScopeTest do
  @moduledoc """
  The grading, publishing, answering and team-update context functions enforce
  the course rule themselves, so they stay safe even when called without the
  router plug (jobs, new controllers, other call sites).
  """
  use Cadet.DataCase

  import Cadet.Factory

  alias Cadet.{Assessments, CourseScope}
  alias Cadet.Accounts.Teams
  alias Cadet.Assessments.{Submission, VersionManager}

  @forbidden {:error, {:forbidden, "Forbidden"}}

  setup do
    own_course = insert(:course)
    admin = insert(:course_registration, %{course: own_course, role: :admin})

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

    insert(:answer, %{submission: submission, question: question, answer: %{code: "x"}})

    %{
      admin: admin,
      own_course: own_course,
      assessment: assessment,
      question: Repo.preload(question, :assessment),
      submission: submission
    }
  end

  describe "check/3" do
    test "passes for the owning course and for ids that name nothing", %{
      assessment: assessment
    } do
      assert CourseScope.check(:assessment, assessment.id, assessment.course_id) == :ok
      assert CourseScope.check(:assessment, 0, assessment.course_id) == :ok
      assert CourseScope.check(:assessment, "not-an-id", assessment.course_id) == :ok
      assert CourseScope.check(:assessment, "99999999999999999999", assessment.course_id) == :ok
    end

    test "refuses another course", %{assessment: assessment, own_course: own_course} do
      assert CourseScope.check(:assessment, assessment.id, own_course.id) == @forbidden
    end
  end

  describe "context functions refuse objects from another course" do
    test "grading", %{admin: admin, submission: s, question: q} do
      assert Assessments.get_answers_in_submission(s.id, admin.course_id) == @forbidden
      assert Assessments.unsubmit_submission(s.id, admin) == @forbidden
      assert Assessments.publish_grading(s.id, admin) == @forbidden
      assert Assessments.unpublish_grading(s.id, admin) == @forbidden
      assert Assessments.force_regrade_submission(s.id, admin) == @forbidden
      assert Assessments.force_regrade_answer(s.id, q.id, admin) == @forbidden

      assert Assessments.update_grading_info(
               %{submission_id: s.id, question_id: q.id},
               %{"xp_adjustment" => 10},
               admin
             ) == @forbidden

      assert %Submission{status: :submitted} = Repo.get(Submission, s.id)
    end

    test "publish/unpublish all", %{admin: admin, assessment: a} do
      assert Assessments.publish_all_graded(admin, a.id) == @forbidden
      assert Assessments.unpublish_all(admin, a.id) == @forbidden
    end

    test "answering and saving versions", %{admin: admin, question: q} do
      assert Assessments.answer_question(q, admin, "x", false) == @forbidden
      assert VersionManager.save_version(q, admin, "x") == @forbidden
      refute Repo.get_by(Submission, student_id: admin.id)
    end

    test "contest voting question is only found in its own course", %{
      admin: admin,
      assessment: a
    } do
      insert(:voting_question, %{assessment: a})
      assert Assessments.get_contest_voting_question(a.id, admin.course_id) == nil
      assert Assessments.get_contest_voting_question(a.id, a.course_id)
    end

    test "the same calls still work from the owning course", %{submission: s, assessment: a} do
      owner_admin =
        insert(:course_registration, %{course: Repo.preload(a, :course).course, role: :admin})

      assert {:ok, {[_answer], _assessment}} =
               Assessments.get_answers_in_submission(s.id, owner_admin.course_id)

      assert {:ok, nil} = Assessments.unsubmit_submission(s.id, owner_admin)
      assert %Submission{status: :attempted} = Repo.get(Submission, s.id)
      assert {:ok, nil} = Assessments.publish_all_graded(owner_admin, a.id)
      assert {:ok, nil} = Assessments.unpublish_all(owner_admin, a.id)
    end

    test "a team cannot be updated through another course", %{
      admin: admin,
      assessment: a,
      own_course: own_course
    } do
      team = insert(:team, %{assessment: a})

      own_config = insert(:assessment_config, %{course: own_course})
      own_assessment = insert(:assessment, %{course: own_course, config: own_config})

      assert Teams.update_team(team, own_assessment.id, [[]], admin.course_id) ==
               {:error, {:forbidden, "Forbidden"}}

      assert Repo.reload(team).assessment_id == a.id

      assert Teams.update_team(team, a.id, [[]], admin.course_id) ==
               {:error, {:forbidden, "Forbidden"}}
    end
  end
end
