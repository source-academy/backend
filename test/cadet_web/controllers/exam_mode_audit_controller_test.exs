defmodule CadetWeb.ExamModeAuditControllerTest do
  use CadetWeb.ConnCase

  import Ecto.{Changeset, Query}

  alias Cadet.Repo
  alias Cadet.Accounts.User
  alias Cadet.Courses.Course
  alias Cadet.ExamMode.Event

  test "request logging filters both resume-code spellings and preserves password filtering" do
    filtered =
      Phoenix.Logger.filter_values(%{
        "resume_code" => "private-code",
        "config" => %{"resumeCode" => "private-code", "enableExamMode" => true},
        "password" => "private-password"
      })

    assert filtered == %{
             "resume_code" => "[FILTERED]",
             "config" => %{"resumeCode" => "[FILTERED]", "enableExamMode" => true},
             "password" => "[FILTERED]"
           }
  end

  @tag authenticate: :student
  test "existing routes record observations, submissions and transitions with request metadata",
       %{
         conn: conn
       } do
    user = conn.assigns.current_user
    course_id = conn.assigns.course_id
    course = Repo.get!(Course, course_id)
    course |> change(enable_exam_mode: true) |> Repo.update!()
    conn = put_req_header(conn, "user-agent", "Exam browser/1.0")
    base = "/v2/courses/#{course_id}"

    conn |> post(base <> "/user/focus/0") |> response(200)
    conn |> post(base <> "/user/focus/1") |> response(200)
    conn |> put(base <> "/user/pause", %{"event_type" => "resumed"}) |> response(200)
    conn |> put(base <> "/user/pause") |> response(200)

    for params <- [%{}, %{"resume_code" => "incorrect"}, %{"resume_code" => 1234}] do
      conn |> post(base <> "/resume_code", params) |> response(403)
      assert Repo.get!(User, user.id).is_paused == true
    end

    conn |> post(base <> "/resume_code", %{"resume_code" => course.resume_code}) |> response(200)
    conn |> post(base <> "/resume_code", %{"resume_code" => course.resume_code}) |> response(403)
    assert Repo.get!(User, user.id).is_paused == false

    events = Event |> order_by(:id) |> Repo.all()

    assert Enum.map(events, & &1.event_type) == [
             :focus_lost,
             :focus_regained,
             :devtools_detected,
             :paused,
             :devtools_detected,
             :resume_code_submitted,
             :resume_code_submitted,
             :resume_code_submitted,
             :resume_code_submitted,
             :resumed
           ]

    for event <- events do
      assert event.user_id == user.id
      assert event.course_id == course_id
      assert event.user_agent == "Exam browser/1.0"
    end
  end

  for role <- [:staff, :admin, :student] do
    @tag authenticate: role
    test "rejects ineligible #{role} reports without changing pause state", %{conn: conn} do
      base = "/v2/courses/#{conn.assigns.course_id}"

      if unquote(role) != :student do
        Course
        |> Repo.get!(conn.assigns.course_id)
        |> change(enable_exam_mode: true)
        |> Repo.update!()
      end

      conn |> post(base <> "/user/focus/0") |> response(403)
      conn |> put(base <> "/user/pause") |> response(403)
      conn |> post(base <> "/resume_code", %{"resume_code" => "resume_code"}) |> response(403)
      assert Repo.aggregate(Event, :count) == 0
      assert Repo.get!(User, conn.assigns.current_user.id).is_paused == false
    end
  end

  test "unauthenticated requests cannot record events", %{conn: conn} do
    course = insert(:course, enable_exam_mode: true)
    base = "/v2/courses/#{course.id}"
    conn |> post(base <> "/user/focus/0") |> response(401)
    conn |> put(base <> "/user/pause") |> response(401)
    conn |> post(base <> "/resume_code", %{"resume_code" => course.resume_code}) |> response(401)
    assert Repo.aggregate(Event, :count) == 0
  end
end
