defmodule CadetWeb.AnswerController do
  use CadetWeb, :controller

  use PhoenixSwagger

  alias Cadet.Assessments

  # These roles can save and finalise answers for
  # closed assessments and submitted answers
  @bypass_closed_roles ~w(staff admin)a

  def submit(conn, %{"questionid" => question_id, "answer" => answer})
      when is_ecto_id(question_id) do
    course_reg = conn.assigns[:course_reg]
    can_bypass? = course_reg.role in @bypass_closed_roles

    with {:question, question} when not is_nil(question) <-
           {:question, Assessments.get_question(question_id)},
         {:is_open?, true} <-
           {:is_open?, can_bypass? or Assessments.is_open?(question.assessment)},
         {:ok, _nil} <- Assessments.answer_question(question, course_reg, answer, can_bypass?) do
      text(conn, "OK")
    else
      {:question, nil} ->
        conn
        |> put_status(:not_found)
        |> text("Question not found")

      {:is_open?, false} ->
        conn
        |> put_status(:forbidden)
        |> text("Assessment not open")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def submit(conn, _params) do
    send_resp(conn, :bad_request, "Missing or invalid parameter(s)")
  end

  def check_last_modified(conn, %{
        "questionid" => question_id,
        "lastModifiedAt" => last_modified_at
      })
      when is_ecto_id(question_id) do
    course_reg = conn.assigns[:course_reg]
    can_bypass? = course_reg.role in @bypass_closed_roles

    with {:question, question} when not is_nil(question) <-
           {:question, Assessments.get_question(question_id)},
         {:is_open?, true} <-
           {:is_open?, can_bypass? or Assessments.is_open?(question.assessment)},
         {:ok, last_modified} <-
           Assessments.has_last_modified_answer?(
             question,
             course_reg,
             last_modified_at,
             can_bypass?
           ) do
      conn
      |> put_status(:ok)
      |> put_resp_content_type("application/json")
      |> render("lastModified.json", lastModified: last_modified)
    else
      {:question, nil} ->
        conn
        |> put_status(:not_found)
        |> text("Question not found")

      {:is_open?, false} ->
        conn
        |> put_status(:forbidden)
        |> text("Assessment not open")

      {:error, _} ->
        conn
        |> put_status(:forbidden)
        |> text("Forbidden")
    end
  end

  swagger_path :submit do
    post("/courses/{course_id}/assessments/question/{questionId}/answer")

    summary("Submit an answer to a question")

    description(
      "For MCQ, answer contains choice_id. For programming question, this is a string containing the student's code."
    )

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      questionId(:path, :integer, "question id", required: true)
      answer(:body, Schema.ref(:Answer), "answer", required: true)
    end

    response(200, "OK")
    response(400, "Invalid parameters")
    response(403, "User not permitted to answer questions or assessment not open")
    response(404, "Question not found")
  end

  swagger_path :check_last_modified do
    post("/courses/{course_id}/assessments/question/{questionId}/answerLastModified")

    summary("Check whether the time an answer was last modified differs from the given one")

    security([%{JWT: []}])

    consumes("application/json")
    produces("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      questionId(:path, :integer, "question id", required: true)

      body(
        :body,
        Schema.new do
          properties do
            lastModifiedAt(
              :string,
              "The lastModifiedAt that the client has, exactly as it was sent",
              required: true,
              format: "date-time"
            )
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK", Schema.ref(:LastModified))
    response(400, "Missing or invalid parameter(s)")
    response(401, "Unauthorised")
    response(403, "Assessment not open")
    response(404, "Question not found")
  end

  def swagger_definitions do
    %{
      LastModified:
        swagger_schema do
          properties do
            lastModified(:boolean, "Whether the stored time differs from the given one",
              required: true
            )
          end
        end,
      Answer:
        swagger_schema do
          properties do
            answer(
              %PhoenixSwagger.Schema{
                description: "answer of appropriate type depending on question type"
              },
              "",
              required: true
            )
          end
        end
    }
  end
end
