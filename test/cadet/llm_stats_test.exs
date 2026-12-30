defmodule Cadet.LLMStatsTest do
  use Cadet.DataCase

  alias Cadet.LLMStats
  alias Cadet.LLMStats.LLMUsageLog

  describe "usage and feedback without prompts or users" do
    setup do
      course = insert(:course)

      assessment =
        insert(:assessment, course: course, is_published: true, llm_assessment_prompt: nil)

      question =
        insert(:programming_question,
          assessment: assessment,
          question: build(:programming_question_content, llm_prompt: nil)
        )

      student = insert(:course_registration, course: course, role: :student)
      submission = insert(:submission, assessment: assessment, student: student)
      answer = insert(:answer, submission: submission, question: question)
      user = insert(:user)

      {:ok, usage_log} =
        LLMStats.log_usage(%{
          course_id: course.id,
          assessment_id: assessment.id,
          question_id: question.id,
          answer_id: answer.id,
          submission_id: submission.id,
          user_id: user.id
        })

      {:ok,
       course: course,
       assessment: assessment,
       question: question,
       user: user,
       usage_log: usage_log}
    end

    test "course statistics include usage that relied on the course prompt only", context do
      %{course: course, assessment: assessment, question: question} = context
      insert(:assessment, course: course, is_published: true, llm_assessment_prompt: nil)

      assert [stats] = LLMStats.get_course_statistics(course.id).assessments
      assert stats.assessment_id == assessment.id
      assert stats.total_uses == 1
      assert [%{question_id: question_id, total_uses: 1}] = stats.questions
      assert question_id == question.id
    end

    test "deleting a user keeps their usage logs and feedback", context do
      %{course: course, assessment: assessment, user: user, usage_log: usage_log} = context

      {:ok, _} =
        LLMStats.submit_feedback(%{
          course_id: course.id,
          assessment_id: assessment.id,
          user_id: user.id,
          rating: 4,
          body: "Useful"
        })

      Repo.delete!(user)

      assert Repo.get!(LLMUsageLog, usage_log.id).user_id == nil

      assert [%{body: "Useful", user_name: nil}] =
               LLMStats.get_feedback(course.id, assessment.id)
    end
  end

  describe "log_usage/1" do
    test "inserts a usage log record" do
      course = insert(:course)
      assessment = insert(:assessment, course: course)
      question = insert(:question, assessment: assessment, display_order: 1)
      student = insert(:course_registration, course: course, role: :student)
      submission = insert(:submission, assessment: assessment, student: student)
      answer = insert(:answer, submission: submission, question: question)
      user = insert(:user)

      attrs = %{
        course_id: course.id,
        assessment_id: assessment.id,
        question_id: question.id,
        answer_id: answer.id,
        submission_id: submission.id,
        user_id: user.id
      }

      assert {:ok, usage_log} = LLMStats.log_usage(attrs)
      assert usage_log.course_id == course.id
      assert usage_log.assessment_id == assessment.id
      assert usage_log.question_id == question.id
      assert usage_log.answer_id == answer.id
      assert usage_log.submission_id == submission.id
      assert usage_log.user_id == user.id

      assert Repo.get(LLMUsageLog, usage_log.id)
    end
  end

  describe "get_assessment_statistics/2" do
    test "returns aggregate and per-question statistics scoped to assessment" do
      course = insert(:course)
      assessment = insert(:assessment, course: course)
      question_1 = insert(:question, assessment: assessment, display_order: 1)
      question_2 = insert(:question, assessment: assessment, display_order: 2)

      student_1 = insert(:course_registration, course: course, role: :student)
      student_2 = insert(:course_registration, course: course, role: :student)
      submission_1 = insert(:submission, assessment: assessment, student: student_1)
      submission_2 = insert(:submission, assessment: assessment, student: student_2)

      answer_11 = insert(:answer, submission: submission_1, question: question_1)
      answer_12 = insert(:answer, submission: submission_1, question: question_2)
      answer_21 = insert(:answer, submission: submission_2, question: question_1)

      user_1 = insert(:user)
      user_2 = insert(:user)

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer_11.id,
                 submission_id: submission_1.id,
                 user_id: user_1.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer_11.id,
                 submission_id: submission_1.id,
                 user_id: user_1.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer_21.id,
                 submission_id: submission_2.id,
                 user_id: user_2.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_2.id,
                 answer_id: answer_12.id,
                 submission_id: submission_1.id,
                 user_id: user_1.id
               })

      other_course = insert(:course)
      other_assessment = insert(:assessment, course: other_course)
      other_question = insert(:question, assessment: other_assessment, display_order: 1)
      other_student = insert(:course_registration, course: other_course, role: :student)
      other_submission = insert(:submission, assessment: other_assessment, student: other_student)
      other_answer = insert(:answer, submission: other_submission, question: other_question)

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: other_course.id,
                 assessment_id: other_assessment.id,
                 question_id: other_question.id,
                 answer_id: other_answer.id,
                 submission_id: other_submission.id,
                 user_id: user_1.id
               })

      stats = LLMStats.get_assessment_statistics(course.id, assessment.id)

      assert stats.total_uses == 4
      assert stats.unique_submissions == 2
      assert stats.unique_users == 2

      assert [q1_stats, q2_stats] = stats.questions

      assert q1_stats.question_id == question_1.id
      assert q1_stats.display_order == 1
      assert q1_stats.total_uses == 3
      assert q1_stats.unique_submissions == 2
      assert q1_stats.unique_users == 2

      assert q2_stats.question_id == question_2.id
      assert q2_stats.display_order == 2
      assert q2_stats.total_uses == 1
      assert q2_stats.unique_submissions == 1
      assert q2_stats.unique_users == 1
    end
  end

  describe "get_course_statistics/1" do
    test "aggregates per-course llm stats and includes question-level breakdown" do
      course = insert(:course)

      assessment =
        insert(:assessment,
          course: course,
          is_published: true,
          llm_total_input_tokens: 100,
          llm_total_output_tokens: 200,
          llm_total_cost: Decimal.new("1.50")
        )

      question_1 =
        insert(:question,
          assessment: assessment,
          display_order: 1,
          question: %{"llm_prompt" => "prompt"}
        )

      question_2 =
        insert(:question,
          assessment: assessment,
          display_order: 2,
          question: %{"llm_prompt" => "prompt2"}
        )

      student = insert(:course_registration, course: course, role: :student)
      submission = insert(:submission, assessment: assessment, student: student)
      answer1 = insert(:answer, submission: submission, question: question_1)
      answer2 = insert(:answer, submission: submission, question: question_2)

      user = insert(:user)

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer1.id,
                 submission_id: submission.id,
                 user_id: user.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_2.id,
                 answer_id: answer2.id,
                 submission_id: submission.id,
                 user_id: user.id
               })

      assert {:ok, _} =
               LLMStats.submit_feedback(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 user_id: user.id,
                 rating: 4,
                 body: "good"
               })

      assert {:ok, _} =
               LLMStats.submit_feedback(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_2.id,
                 user_id: user.id,
                 rating: 2,
                 body: "bad"
               })

      result = LLMStats.get_course_statistics(course.id)

      assert result.course_total_input_tokens == 100
      assert result.course_total_output_tokens == 200
      assert Decimal.compare(result.course_total_cost, Decimal.new("1.50")) == :eq
      assert length(result.assessments) == 1

      [assessment_stats] = result.assessments
      assert assessment_stats.total_uses == 2
      assert assessment_stats.avg_rating == 3.0
      assert length(assessment_stats.questions) == 2
    end

    test "excludes assessments without llm_assessment_prompt and llm_prompt from course statistics" do
      course = insert(:course)

      llm_assessment =
        insert(:assessment,
          course: course,
          is_published: true,
          title: "Mission With LLM",
          llm_assessment_prompt: "Use this rubric",
          llm_total_input_tokens: 10,
          llm_total_output_tokens: 20,
          llm_total_cost: Decimal.new("0.50")
        )

      # This assessment should never appear in course-level LLM stats.
      insert(:assessment,
        course: course,
        is_published: true,
        title: "Mission Without LLM",
        llm_assessment_prompt: nil,
        llm_total_input_tokens: 999,
        llm_total_output_tokens: 999,
        llm_total_cost: Decimal.new("9.99")
      )

      result = LLMStats.get_course_statistics(course.id)

      assert length(result.assessments) == 1
      [assessment_stats] = result.assessments
      assert assessment_stats.assessment_id == llm_assessment.id
      assert assessment_stats.title == "Mission With LLM"
      assert result.course_total_input_tokens == 10
      assert result.course_total_output_tokens == 20
      assert Decimal.compare(result.course_total_cost, Decimal.new("0.50")) == :eq
    end

    test "includes assessments with question-level llm_prompt even when llm_assessment_prompt is nil" do
      course = insert(:course)

      question_prompt_assessment =
        insert(:assessment,
          course: course,
          is_published: true,
          title: "Question Prompt Only",
          llm_assessment_prompt: nil,
          llm_total_input_tokens: 30,
          llm_total_output_tokens: 40,
          llm_total_cost: Decimal.new("0.70")
        )

      insert(:question,
        assessment: question_prompt_assessment,
        display_order: 1,
        question: %{"llm_prompt" => "grade with rubric"}
      )

      insert(:assessment,
        course: course,
        is_published: true,
        title: "No LLM Tags",
        llm_assessment_prompt: nil,
        llm_total_input_tokens: 999,
        llm_total_output_tokens: 999,
        llm_total_cost: Decimal.new("9.99")
      )

      result = LLMStats.get_course_statistics(course.id)

      assert length(result.assessments) == 1
      [assessment_stats] = result.assessments
      assert assessment_stats.assessment_id == question_prompt_assessment.id
      assert assessment_stats.title == "Question Prompt Only"
      assert result.course_total_input_tokens == 30
      assert result.course_total_output_tokens == 40
      assert Decimal.compare(result.course_total_cost, Decimal.new("0.70")) == :eq
    end

    test "treats null llm_total_cost as Decimal zero for course statistics" do
      course = insert(:course)

      assessment =
        insert(:assessment,
          course: course,
          is_published: true,
          title: "Null Cost Assessment",
          llm_assessment_prompt: "Use this rubric",
          llm_total_input_tokens: 10,
          llm_total_output_tokens: 20,
          llm_total_cost: nil
        )

      result = LLMStats.get_course_statistics(course.id)

      assert length(result.assessments) == 1
      [assessment_stats] = result.assessments
      assert assessment_stats.assessment_id == assessment.id
      assert Decimal.compare(assessment_stats.llm_total_cost, Decimal.new("0.0")) == :eq
      assert Decimal.compare(result.course_total_cost, Decimal.new("0.0")) == :eq
    end
  end

  describe "get_question_statistics/3" do
    test "returns statistics scoped to one question" do
      course = insert(:course)
      assessment = insert(:assessment, course: course)
      question_1 = insert(:question, assessment: assessment, display_order: 1)
      question_2 = insert(:question, assessment: assessment, display_order: 2)

      student_1 = insert(:course_registration, course: course, role: :student)
      student_2 = insert(:course_registration, course: course, role: :student)
      submission_1 = insert(:submission, assessment: assessment, student: student_1)
      submission_2 = insert(:submission, assessment: assessment, student: student_2)

      answer_11 = insert(:answer, submission: submission_1, question: question_1)
      answer_21 = insert(:answer, submission: submission_2, question: question_1)
      answer_12 = insert(:answer, submission: submission_1, question: question_2)

      user_1 = insert(:user)
      user_2 = insert(:user)

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer_11.id,
                 submission_id: submission_1.id,
                 user_id: user_1.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer_11.id,
                 submission_id: submission_1.id,
                 user_id: user_1.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 answer_id: answer_21.id,
                 submission_id: submission_2.id,
                 user_id: user_2.id
               })

      assert {:ok, _} =
               LLMStats.log_usage(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_2.id,
                 answer_id: answer_12.id,
                 submission_id: submission_1.id,
                 user_id: user_1.id
               })

      stats = LLMStats.get_question_statistics(course.id, assessment.id, question_1.id)

      assert stats.total_uses == 3
      assert stats.unique_submissions == 2
      assert stats.unique_users == 2
    end
  end

  describe "get_feedback/3" do
    test "filters by question_id when provided" do
      course = insert(:course)
      assessment = insert(:assessment, course: course)
      question_1 = insert(:question, assessment: assessment, display_order: 1)
      question_2 = insert(:question, assessment: assessment, display_order: 2)
      user_1 = insert(:user, name: "Alice")
      user_2 = insert(:user, name: "Bob")

      assert {:ok, _} =
               LLMStats.submit_feedback(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_1.id,
                 user_id: user_1.id,
                 rating: 5,
                 body: "Very helpful"
               })

      assert {:ok, _} =
               LLMStats.submit_feedback(%{
                 course_id: course.id,
                 assessment_id: assessment.id,
                 question_id: question_2.id,
                 user_id: user_2.id,
                 rating: 3,
                 body: "Could be clearer"
               })

      unfiltered = LLMStats.get_feedback(course.id, assessment.id)
      filtered = LLMStats.get_feedback(course.id, assessment.id, question_1.id)

      assert Enum.count(unfiltered) == 2
      assert Enum.count(filtered) == 1

      assert [%{question_id: qid, user_name: "Alice", rating: 5, body: "Very helpful"}] = filtered
      assert qid == question_1.id
    end
  end
end
