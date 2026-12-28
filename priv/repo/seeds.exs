# Populates the development database: mix run priv/repo/seeds.exs

use Cadet, [:context, :display]

import Cadet.Factory
import Cadet.Factory
import Ecto.Query

alias Cadet.Assessments.SubmissionStatus

alias Cadet.Accounts.{
  User,
  CourseRegistration
}

if Cadet.Env.env() == :dev do
  number_of_students = 10
  number_of_assessments = 5
  number_of_questions = 3

  # Course
  admin_course =
    insert(:course, %{course_name: "Mock Admin Course", course_short_name: "CS0000S"})

  # Admin, Staff and Group
  admin_cr =
    from(cr in CourseRegistration,
      where: cr.user_id in subquery(from(u in User, where: u.name == ^"admin", select: u.id)),
      select: cr
    )
    |> Repo.one()

  admin_cr =
    if admin_cr == nil do
      admin =
        insert(:user, %{name: "Test Admin", username: "admin", latest_viewed_course: admin_course})

      insert(:course_registration, %{user: admin, course: admin_course, role: :admin})
    else
      admin_cr
    end

  avenger_course =
    insert(:course, %{course_name: "Mock Avenger Course", course_short_name: "CS1111S"})

  avenger_cr =
    from(cr in CourseRegistration,
      where: cr.user_id in subquery(from(u in User, where: u.name == ^"staff", select: u.id)),
      select: cr
    )
    |> Repo.one()

  avenger_cr =
    if avenger_cr == nil do
      avenger =
        insert(:user, %{
          name: "Test Staff",
          username: "staff",
          latest_viewed_course: avenger_course
        })

      insert(:course_registration, %{user: avenger, course: avenger_course, role: :staff})
    else
      avenger_cr
    end

  admin_group = insert(:group, %{name: "MockAdminGroup", leader: admin_cr})
  avenger_group = insert(:group, %{name: "MockAvengerGroup", leader: avenger_cr})

  groups_and_courses = [{admin_group, admin_course}, {avenger_group, avenger_course}]

  # Users
  Enum.each(groups_and_courses, fn {group, course} ->
    students =
      for i <- 1..number_of_students do
        student = insert(:user, %{latest_viewed_course: course})

        student_cr =
          insert(:course_registration, %{
            user: student,
            course: course,
            role: :student,
            group: group
          })

        student_cr
      end

    # Assessments and Submissions
    # {order, type, is_grading_auto_published, is_manually_graded}
    valid_assessment_types = [
      {1, "Missions", false, true},
      {2, "Paths", true, false},
      {3, "Quests", false, true}
    ]

    assessment_configs =
      Enum.map(valid_assessment_types, fn {order, type, is_grading_auto_published,
                                           is_manually_graded} ->
        insert(:assessment_config, %{
          type: type,
          order: order,
          course: course,
          is_grading_auto_published: is_grading_auto_published,
          is_manually_graded: is_manually_graded
        })
      end)

    for i <- 1..number_of_assessments do
      assessment =
        insert(:assessment, %{
          is_published: true,
          config: Enum.random(assessment_configs),
          course: course
        })

      questions =
        case assessment.config.type do
          "Missions" ->
            insert_list(number_of_questions, :programming_question, %{
              assessment: assessment,
              max_xp: 1_000
            })

          "Paths" ->
            insert_list(number_of_questions, :mcq_question, %{assessment: assessment, max_xp: 500})

          "Quests" ->
            insert_list(number_of_questions, :programming_question, %{
              assessment: assessment,
              max_xp: 1_000
            })
        end

      submissions =
        students
        |> Enum.map(
          &insert(:submission, %{
            assessment: assessment,
            student: &1,
            status: Enum.random(SubmissionStatus.__enum_map__())
          })
        )

      for submission <- submissions,
          question <- questions do
        case question.type do
          :programming ->
            %{id: id, answer: content} =
              insert(:answer, %{
                xp: Enum.random(0..1_000),
                question: question,
                submission: submission,
                answer: build(:programming_answer)
              })

            insert(:version, %{
              answer_id: id,
              content: content
            })

          :mcq ->
            insert(:answer, %{
              xp: Enum.random(0..500),
              question: question,
              submission: submission,
              answer: build(:mcq_answer)
            })
        end
      end
    end
  end)
end
