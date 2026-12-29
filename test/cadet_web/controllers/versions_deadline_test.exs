defmodule CadetWeb.VersionsDeadlineTest do
  use CadetWeb.ConnCase

  import Ecto.Changeset

  alias Cadet.Repo
  alias Cadet.Assessments.{Answer, Submission, Version}

  @moduletag authenticate: :student

  setup %{conn: conn} do
    assessment =
      insert(:assessment,
        course: conn.assigns.test_cr.course,
        is_published: true,
        open_at: DateTime.add(DateTime.utc_now(), -2, :day),
        close_at: DateTime.add(DateTime.utc_now(), 2, :day)
      )

    question = insert(:programming_question, assessment: assessment)
    {:ok, assessment: assessment, question: question}
  end

  for state <- [:closed, :unpublished, :not_open] do
    test "#{state} assessments reject version writes without creating answers", context do
      %{conn: conn, assessment: assessment, question: question} = context

      attrs =
        case unquote(state) do
          :closed -> [close_at: DateTime.add(DateTime.utc_now(), -1, :day)]
          :unpublished -> [is_published: false]
          :not_open -> [open_at: DateTime.add(DateTime.utc_now(), 1, :day)]
        end

      assessment |> change(attrs) |> Repo.update!()
      assert conn |> post(url(conn, question), %{content: "late code"}) |> response(403)
      assert Repo.aggregate(Submission, :count) == 0
      assert Repo.aggregate(Answer, :count) == 0
      assert Repo.aggregate(Version, :count) == 0
    end
  end

  test "finalised submissions reject new answers and snapshots", context do
    %{conn: conn, assessment: assessment, question: question} = context
    insert(:submission, assessment: assessment, student: conn.assigns.test_cr, status: :submitted)
    assert conn |> post(url(conn, question), %{content: "late code"}) |> response(403)
    assert Repo.aggregate(Answer, :count) == 0
    assert Repo.aggregate(Version, :count) == 0
  end

  test "valid saves create the first answer and append snapshots without replacing it", context do
    %{conn: conn, question: question} = context
    assert conn |> post(url(conn, question), %{content: "first"}) |> response(200)
    assert conn |> post(url(conn, question), %{content: "snapshot"}) |> response(200)
    assert Repo.one!(Answer).answer == %{"code" => "first"}
    assert Repo.aggregate(Version, :count) == 2
  end

  test "closed assessment history remains readable", context do
    %{conn: conn, assessment: assessment, question: question} = context
    conn |> post(url(conn, question), %{content: "saved before closing"}) |> response(200)
    assessment |> change(close_at: DateTime.add(DateTime.utc_now(), -1, :day)) |> Repo.update!()
    version = Repo.one!(Version)
    base = String.replace_suffix(url(conn, question), "/save", "")
    conn |> get(base) |> response(200)
    conn |> get(base <> "/#{version.id}") |> response(200)
  end

  for role <- [:staff, :admin] do
    @tag authenticate: role
    test "#{role} retains the existing closed/finalised answer-write bypass", context do
      %{conn: conn, assessment: assessment, question: question} = context
      assessment |> change(close_at: DateTime.add(DateTime.utc_now(), -1, :day)) |> Repo.update!()

      insert(:submission,
        assessment: assessment,
        student: conn.assigns.test_cr,
        status: :submitted
      )

      conn |> post(url(conn, question), %{content: "staff answer"}) |> response(200)
      assert Repo.one!(Answer).answer == %{"code" => "staff answer"}
    end
  end

  defp url(conn, question),
    do: "/v2/courses/#{conn.assigns.course_id}/assessments/question/#{question.id}/versions/save"
end
