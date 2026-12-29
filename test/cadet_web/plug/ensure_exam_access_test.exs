defmodule CadetWeb.Plug.EnsureExamAccessTest do
  use CadetWeb.ConnCase

  import Ecto.Changeset

  alias Cadet.Repo
  alias Cadet.Accounts.User
  alias Cadet.Assessments.{Answer, Submission, Version}
  alias Cadet.Courses.Course
  alias Cadet.ExamMode.Event

  @moduletag authenticate: :student

  setup %{conn: conn} do
    course = Repo.get!(Course, conn.assigns.course_id)
    course = course |> change(enable_exam_mode: true) |> Repo.update!()

    assessment =
      insert(:assessment,
        course: course,
        is_published: true,
        open_at: DateTime.add(DateTime.utc_now(), -1, :day)
      )

    question = insert(:programming_question, assessment: assessment)
    {:ok, course: course, assessment: assessment, question: question}
  end

  test "exam students can save, read history and perform session metadata operations", context do
    %{conn: conn, course: course, assessment: assessment, question: question} = context
    base = "/v2/courses/#{course.id}"
    conn |> get("/v2/user") |> response(200)
    conn |> get("/v2/user/latest_viewed_course") |> response(200)
    conn |> get(base <> "/config") |> response(200)
    conn |> get(base <> "/assessments") |> response(200)
    conn |> get(base <> "/assessments/#{assessment.id}") |> response(200)

    conn
    |> post(base <> "/assessments/question/#{question.id}/answer", %{answer: "saved"})
    |> response(200)

    conn |> get(base <> "/assessments/question/#{question.id}/versions") |> response(200)

    conn
    |> put("/v2/user/latest_viewed_course", %{courseId: to_string(course.id)})
    |> response(200)

    conn |> get(base <> "/notifications") |> response(200)
    conn |> put(base <> "/user/research_agreement", %{agreedToResearch: false}) |> response(200)
    assert Repo.one!(Answer).answer == %{"code" => "saved"}
  end

  test "unrelated actions are blocked before validation or side effects", %{
    conn: conn,
    course: course
  } do
    for {method, path} <- [
          {:post, "/v2/config/create"},
          {:get, "/v2/devices"},
          {:post, "/v2/devices"},
          {:post, "/v2/devices/1"},
          {:delete, "/v2/devices/1"},
          {:get, "/v2/devices/1/ws_endpoint"},
          {:post, "/v2/chats"},
          {:post, "/v2/chats/message"},
          {:post, "/v2/rag_chat"},
          {:post, "/v2/rag_chat/message"},
          {:get, "/v2/courses/#{course.id}/stories"},
          {:get, "/v2/courses/#{course.id}/achievements"},
          {:get, "/v2/courses/#{course.id}/self/goals"},
          {:get, "/v2/courses/#{course.id}/leaderboards/xp"},
          {:put, "/v2/courses/#{course.id}/user/game_states"},
          {:get, "/v2/courses/#{course.id}/all_contests"}
        ] do
      response = dispatch(conn, @endpoint, method, path, %{})
      assert response.status == 403, "#{method} #{path} returned #{response.status}"
      assert response.resp_body == "Exam mode restricts this action"
    end

    assert Repo.aggregate(Answer, :count) == 0
    assert Repo.aggregate(Event, :count) == 0
  end

  test "cannot escape through another enrolled course, even as its admin", %{conn: conn} do
    user = conn.assigns.current_user
    other = insert(:course)
    insert(:course_registration, user: user, course: other, role: :admin)

    conn |> get("/v2/courses/#{other.id}/config") |> response(403)
    conn |> get("/v2/courses/#{other.id}/admin/config/assessment_configs") |> response(403)
    conn |> put("/v2/user/latest_viewed_course", %{courseId: other.id}) |> response(403)
    assert Repo.get!(User, user.id).latest_viewed_course_id == conn.assigns.course_id
  end

  test "paused students cannot read or write assessment work but can recover", context do
    %{conn: conn, course: course, assessment: assessment, question: question} = context
    base = "/v2/courses/#{course.id}"
    conn |> put(base <> "/user/pause") |> response(200)

    for {method, path, params} <- [
          {:get, "/assessments", %{}},
          {:get, "/assessments/#{assessment.id}", %{}},
          {:post, "/assessments/#{assessment.id}/unlock", %{password: "x"}},
          {:post, "/assessments/#{assessment.id}/submit", %{}},
          {:post, "/assessments/question/#{question.id}/answer", %{answer: "blocked"}},
          {:post, "/assessments/question/#{question.id}/versions/save", %{content: "blocked"}},
          {:get, "/assessments/question/#{question.id}/versions", %{}},
          {:put, "/assessments/question/#{question.id}/versions/1/name", %{name: "blocked"}},
          {:get, "/notifications", %{}},
          {:put, "/user/research_agreement", %{agreedToResearch: true}}
        ] do
      response = dispatch(conn, @endpoint, method, base <> path, params)
      assert response.status == 403
      assert response.resp_body == "User is paused"
    end

    assert Repo.aggregate(Submission, :count) == 0
    assert Repo.aggregate(Answer, :count) == 0
    assert Repo.aggregate(Version, :count) == 0
    conn |> get("/v2/user") |> response(200)
    conn |> get("/v2/user/latest_viewed_course") |> response(200)
    conn |> get(base <> "/config") |> response(200)
    conn |> post(base <> "/user/focus/0") |> response(200)
    conn |> put(base <> "/user/pause") |> response(200)
    conn |> post(base <> "/resume_code", %{resume_code: "incorrect"}) |> response(403)
    conn |> post(base <> "/resume_code", %{resume_code: course.resume_code}) |> response(200)

    conn
    |> post(base <> "/assessments/question/#{question.id}/answer", %{answer: "resumed"})
    |> response(200)

    assert Repo.one!(Answer).answer == %{"code" => "resumed"}
  end

  test "ending the exam lifts restrictions but cannot reopen the closed version-save loophole",
       context do
    %{conn: conn, course: course, assessment: assessment, question: question} = context
    base = "/v2/courses/#{course.id}"
    conn |> put(base <> "/user/pause") |> response(200)
    course |> change(enable_exam_mode: false) |> Repo.update!()
    assessment |> change(close_at: DateTime.add(DateTime.utc_now(), -1, :day)) |> Repo.update!()
    conn |> get("/v2/devices") |> response(200)

    conn
    |> post(base <> "/assessments/question/#{question.id}/answer", %{answer: "late"})
    |> response(403)

    conn
    |> post(base <> "/assessments/question/#{question.id}/versions/save", %{content: "late"})
    |> response(403)

    assert Repo.aggregate(Answer, :count) == 0
    assert Repo.get!(User, conn.assigns.current_user.id).is_paused == true
    assert Repo.aggregate(Event, :count) == 2
  end

  for role <- [:staff, :admin] do
    @tag authenticate: role
    test "#{role} retains access when not enrolled as an exam student", %{
      conn: conn,
      course: course
    } do
      conn |> get("/v2/devices") |> response(200)
      conn |> get("/v2/courses/#{course.id}/stories") |> response(200)
    end
  end

  test "non-official courses cannot impose exam restrictions", %{conn: conn, course: course} do
    course |> change(is_official_course: false) |> Repo.update!()
    conn |> get("/v2/devices") |> response(200)
  end

  test "anonymous work requests retain authentication errors", %{course: course} do
    build_conn() |> get("/v2/courses/#{course.id}/assessments") |> response(401)
  end
end
