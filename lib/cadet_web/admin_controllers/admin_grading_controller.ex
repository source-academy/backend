defmodule CadetWeb.AdminGradingController do
  use CadetWeb, :controller
  use PhoenixSwagger

  alias Cadet.{Assessments, Courses}

  @doc """
  # Query Parameters
  - `pageSize`: Integer. The number of submissions to return. Default 10.
  - `offset`: Integer. The number of submissions to skip. Default 0.
  - `title`: String. Assessment title.
  - `status`: String. Submission status.
  - `isFullyGraded`: Boolean. Whether the submission is fully graded.
  - `isGradingPublished`: Boolean. Whether the grading is published.
  - `group`: Boolean. Only the groups under the grader should be returned.
  - `groupName`: String. Group name.
  - `name`: String. User name.
  - `username`: String. User username.
  - `type`: String. Assessment Config type.
  - `isManuallyGraded`: Boolean. Whether the assessment is manually graded.
  """
  def index(conn, %{"group" => group} = params)
      when group in ["true", "false"] do
    course_reg = conn.assigns[:course_reg]

    boolean_params = [:is_fully_graded, :group, :is_manually_graded]
    int_params = [:page_size, :offset]

    # Convert string keys to atoms and parse values
    params =
      params
      |> to_snake_case_atom_keys()
      |> Map.put_new(:page_size, "10")
      |> Map.put_new(:offset, "0")

    filtered_boolean_params =
      params
      |> Map.take(boolean_params)
      |> Map.keys()

    params =
      params
      |> process_map_booleans(filtered_boolean_params)
      |> process_map_integers(int_params)
      |> Assessments.parse_sort_direction()
      |> Assessments.parse_sort_by()

    case Assessments.submissions_by_grader_for_index(course_reg, params) do
      {:ok, view_model} ->
        conn
        |> put_status(:ok)
        |> put_resp_content_type("application/json")
        |> render("gradingsummaries.json", view_model)
    end
  end

  def index(conn, _) do
    index(conn, %{"group" => "false"})
  end

  def index_all_submissions(conn, _) do
    index(
      conn,
      %{
        "group" => "false",
        "pageSize" => "100000000000",
        "offset" => "0"
      }
    )
  end

  def show(conn, %{"submissionid" => submission_id}) when is_ecto_id(submission_id) do
    case Assessments.get_answers_in_submission(submission_id, conn.assigns.course_reg.course_id) do
      {:ok, {answers, assessment}} ->
        case Courses.get_course_config(assessment.course_id) do
          {:ok, course} ->
            render(conn, "show.json", course: course, answers: answers, assessment: assessment)

          {:error, {status, message}} ->
            conn
            |> put_status(status)
            |> text(message)
        end

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def update(
        conn,
        %{
          "submissionid" => submission_id,
          "questionid" => question_id,
          "grading" => raw_grading
        }
      )
      when is_ecto_id(submission_id) and is_ecto_id(question_id) do
    course_reg = conn.assigns[:course_reg]

    grading = raw_grading |> snake_casify_string_keys()

    case Assessments.update_grading_info(
           %{submission_id: submission_id, question_id: question_id},
           grading,
           course_reg
         ) do
      {:ok, _} ->
        text(conn, "OK")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def update(conn, _params) do
    conn
    |> put_status(:bad_request)
    |> text("Missing parameter")
  end

  def unsubmit(conn, %{"submissionid" => submission_id}) when is_ecto_id(submission_id) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.unsubmit_submission(submission_id, course_reg) do
      {:ok, nil} ->
        text(conn, "OK")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def unpublish_grades(conn, %{"submissionid" => submission_id}) when is_ecto_id(submission_id) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.unpublish_grading(submission_id, course_reg) do
      {:ok, nil} ->
        text(conn, "OK")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def publish_grades(conn, %{"submissionid" => submission_id}) when is_ecto_id(submission_id) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.publish_grading(submission_id, course_reg) do
      {:ok, nil} ->
        text(conn, "OK")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def publish_all_grades(conn, %{"assessmentid" => assessment_id})
      when is_ecto_id(assessment_id) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.publish_all_graded(course_reg, assessment_id) do
      {:ok, nil} ->
        text(conn, "OK")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def unpublish_all_grades(conn, %{"assessmentid" => assessment_id})
      when is_ecto_id(assessment_id) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.unpublish_all(course_reg, assessment_id) do
      {:ok, nil} ->
        text(conn, "OK")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def autograde_submission(conn, %{"submissionid" => submission_id}) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.force_regrade_submission(submission_id, course_reg) do
      {:ok, nil} ->
        send_resp(conn, :no_content, "")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def autograde_answer(conn, %{"submissionid" => submission_id, "questionid" => question_id}) do
    course_reg = conn.assigns[:course_reg]

    case Assessments.force_regrade_answer(submission_id, question_id, course_reg) do
      {:ok, nil} ->
        send_resp(conn, :no_content, "")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def grading_summary(conn, %{"course_id" => course_id}) do
    case Assessments.get_group_grading_summary(course_id) do
      {:ok, cols, summary} ->
        render(conn, "grading_summary.json", cols: cols, summary: summary)
    end
  end

  swagger_path :index do
    get("/courses/{course_id}/admin/grading")

    summary("Get a list of all submissions with current user as the grader")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)

      group(
        :query,
        :boolean,
        "Show only students in the grader's group when true",
        required: false
      )
    end

    response(200, "OK", Schema.ref(:Submissions))
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :unsubmit do
    post("/courses/{course_id}/admin/grading/{submissionId}/unsubmit")
    summary("Unsubmit submission. Can only be done by the Avenger of a student")
    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
    end

    response(200, "OK")
    response(400, "Invalid parameters")
    response(403, "Forbidden")
    response(404, "Submission not found")
  end

  swagger_path :autograde_submission do
    post("/courses/{course_id}/admin/grading/{submissionId}/autograde")
    summary("Force re-autograding of an entire submission")
    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
    end

    response(204, "Successful request")
    response(400, "Invalid parameters or submission not submitted")
    response(403, "Forbidden")
    response(404, "Submission not found")
  end

  swagger_path :autograde_answer do
    post("/courses/{course_id}/admin/grading/{submissionId}/{questionId}/autograde")
    summary("Force re-autograding of a question in a submission")
    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
      questionId(:path, :integer, "question id", required: true)
    end

    response(204, "Successful request")
    response(400, "Invalid parameters or submission not submitted")
    response(403, "Forbidden")
    response(404, "Answer not found")
  end

  swagger_path :show do
    get("/courses/{course_id}/admin/grading/{submissionId}")

    summary("Get information about a specific submission to be graded")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
    end

    response(200, "OK", Schema.ref(:GradingInfo))
    response(400, "Invalid or missing parameter(s) or submission and/or question not found")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :update do
    post("/courses/{course_id}/admin/grading/{submissionId}/{questionId}")

    summary("Update marks given to the answer of a particular question in a submission")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
      questionId(:path, :integer, "question id", required: true)
      grading(:body, Schema.ref(:Grading), "adjustments for a question", required: true)
    end

    response(200, "OK")
    response(400, "Invalid or missing parameter(s) or submission and/or question not found")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(409, "AI comments have been regenerated")
  end

  swagger_path :grading_summary do
    get("/courses/{course_id}/admin/grading/summary")

    summary("Receives a summary of grading items done by this grader")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.ref(:GradingSummary))
    response(400, "Invalid or missing parameter(s) or submission and/or question not found")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :index_all_submissions do
    get("/courses/{course_id}/admin/grading/all_submissions")

    summary("Get all submissions of the course")

    security([%{JWT: []}])

    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
    end

    response(200, "OK", Schema.ref(:Submissions))
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :publish_grades do
    post("/courses/{course_id}/admin/grading/{submissionId}/publish_grades")

    summary("Publish the grading of a submission")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
    end

    response(200, "OK")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Submission not found")
  end

  swagger_path :unpublish_grades do
    post("/courses/{course_id}/admin/grading/{submissionId}/unpublish_grades")

    summary("Unpublish the grading of a submission")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      submissionId(:path, :integer, "submission id", required: true)
    end

    response(200, "OK")
    response(401, "Unauthorised")
    response(403, "Forbidden")
    response(404, "Submission not found")
  end

  swagger_path :publish_all_grades do
    post("/courses/{course_id}/admin/grading/{assessmentid}/publish_all_grades")

    summary("Publish the grading of all graded submissions of an assessment")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentid(:path, :integer, "assessment id", required: true)
    end

    response(200, "OK")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  swagger_path :unpublish_all_grades do
    post("/courses/{course_id}/admin/grading/{assessmentid}/unpublish_all_grades")

    summary("Unpublish the grading of all graded submissions of an assessment")

    security([%{JWT: []}])

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      assessmentid(:path, :integer, "assessment id", required: true)
    end

    response(200, "OK")
    response(401, "Unauthorised")
    response(403, "Forbidden")
  end

  def swagger_definitions do
    %{
      Submissions:
        swagger_schema do
          properties do
            count(:integer, "Number of submissions that match", required: true)
            data(Schema.array(:Submission), "The requested page of them", required: true)
          end
        end,
      Submission:
        swagger_schema do
          properties do
            id(:integer, "Submission id", required: true)
            status(Schema.ref(:AssessmentStatus), "Status of the submission", required: true)
            unsubmittedAt(:string, "Last unsubmitted at", format: "date-time")
            xp(:integer, "XP earned")
            xpAdjustment(:integer, "XP adjustment given")
            xpBonus(:integer, "Bonus XP")
            isGradingPublished(:boolean, "Whether the grading is published", required: true)
            gradedCount(:integer, "Number of graded questions", required: true)
            assessment(Schema.ref(:AssessmentInfo), "The assessment", required: true)
            student(Schema.ref(:StudentInfo), "The student, if not a team submission")
            team(:object, "The team, with its id and team_members, if a team submission")
            unsubmittedBy(Schema.ref(:GraderInfo), "Who unsubmitted it")
          end
        end,
      AssessmentInfo:
        swagger_schema do
          properties do
            id(:integer, "assessment id", required: true)
            title(:string, "Title", required: true)
            assessmentNumber(:string, "Number of the assessment")
            isManuallyGraded(:boolean, "Is graded by staff")
            type(:string, "Name of the assessment type", required: true)
            maxXp(:integer, "Maximum XP", required: true)
            questionCount(:integer, "Number of questions", required: true)
          end
        end,
      StudentInfo:
        swagger_schema do
          properties do
            id(:integer, "student id", required: true)
            name(:string, "student name", required: true)
            username(:string, "student username", required: true)
            groupName(:string, "name of student's group")
            groupLeaderId(:integer, "user id of group leader")
          end
        end,
      GraderInfo:
        swagger_schema do
          properties do
            id(:integer, "grader id", required: true)
            name(:string, "grader name", required: true)
          end
        end,
      GradingInfo:
        swagger_schema do
          description("A submission to be graded")

          properties do
            assessment(Schema.ref(:GradingAssessment), "The assessment", required: true)
            answers(Schema.array(:GradingAnswer), "The answers of the submission", required: true)
            enable_llm_grading(:boolean, "Whether LLM grading is enabled for the course")
          end
        end,
      GradingAssessment:
        swagger_schema do
          properties do
            id(:integer, "assessment id", required: true)
            title(:string, "Title", required: true)
            summaryShort(:string, "Short summary")
            summaryLong(:string, "Long summary")
            coverPicture(:string, "Cover picture URL")
            number(:string, "Number of the assessment")
            story(:string, "Story")
            reading(:string, "Reading")
          end
        end,
      GradingAnswer:
        swagger_schema do
          properties do
            id(:integer, "answer id", required: true)

            prompts(:array, "Prompts for LLM grading; empty if it is disabled",
              items: %{type: :object}
            )

            ai_comments(
              :object,
              "The stored LLM response, with response and insertedAt; may be null"
            )

            student(:object, "id, name and username of the student; empty for a team submission")

            team(
              %PhoenixSwagger.Schema{
                description:
                  "The members of the team, each with id, name and username; empty without a team"
              },
              ""
            )

            question(
              Schema.ref(:Question),
              "The question, with the answer and autograding results",
              required: true
            )

            solution(
              %PhoenixSwagger.Schema{description: "The model solution, or an empty string"},
              ""
            )

            grade(Schema.ref(:Grade), "Grading information", required: true)
          end
        end,
      GradingSummary:
        swagger_schema do
          description("Summary of grading items for current user as the grader")

          properties do
            cols(schema_array(:string), "Column names", required: true)

            rows(:array, "One row per group, with the columns as keys",
              required: true,
              items: %{type: :object}
            )
          end
        end,
      Grade:
        swagger_schema do
          properties do
            grader(Schema.ref(:GraderInfo))
            gradedAt(:string, "Last graded at", format: "date-time")
            xp(:integer, "XP awarded by autograder")
            xpAdjustment(:integer, "XP adjustment given")
            comments(:string, "Comments given by grader")
          end
        end,
      Grading:
        swagger_schema do
          properties do
            grading(
              Schema.new do
                properties do
                  adjustment(:integer, "Grade adjustment given")
                  xpAdjustment(:integer, "XP adjustment given")
                  comments(:string, "Comments given by grader")

                  aiComments(
                    Schema.new do
                      properties do
                        selectedIndices(Schema.array(:integer), "Selected AI comment indices")
                        edits(:object, "Map of AI comment index to edited text")

                        responseRevision(
                          :string,
                          "Revision of the reviewed response; a stale revision is rejected"
                        )
                      end
                    end,
                    "Optional AI comment selection and edits saved atomically with the grade"
                  )
                end
              end
            )
          end
        end
    }
  end
end
