defmodule Cadet.Accounts.ExamModeConcurrencyTest do
  use ExUnit.Case

  import Cadet.Factory
  import Ecto.Query

  alias Cadet.{Accounts, Repo}
  alias Cadet.Accounts.{CourseRegistration, User}
  alias Cadet.Courses.Course
  alias Cadet.ExamMode.Event
  alias Ecto.Adapters.SQL.Sandbox

  test "concurrent reports keep every detection and serialize pause and resume transitions" do
    :ok = Sandbox.checkout(Repo, sandbox: false)
    course = insert(:course, enable_exam_mode: true)
    user = insert(:user, latest_viewed_course: course)
    insert(:course_registration, user: user, course: course, role: :student)

    try do
      pauses = concurrently(fn -> Accounts.pause_user(user, course.id) end)
      assert Enum.all?(pauses, &match?({:ok, %{is_paused: true}}, &1))

      paused = Repo.get!(User, user.id)

      resumes =
        concurrently(fn -> Accounts.resume_user(paused, course.id, course.resume_code) end)

      assert Enum.count(resumes, &match?({:ok, %{is_paused: false}}, &1)) == 1
      assert Enum.count(resumes, &(&1 == {:error, {:forbidden, ""}})) == 3
      assert Repo.get!(User, user.id).is_paused == false

      counts =
        Event
        |> where(user_id: ^user.id)
        |> Repo.all()
        |> Enum.frequencies_by(& &1.event_type)

      assert counts == %{
               devtools_detected: 4,
               paused: 1,
               resume_code_submitted: 1,
               resumed: 1
             }
    after
      Event |> where(user_id: ^user.id) |> Repo.delete_all()
      CourseRegistration |> where(user_id: ^user.id) |> Repo.delete_all()
      Repo.delete!(Repo.get!(User, user.id))
      Repo.delete!(Repo.get!(Course, course.id))
      Sandbox.checkin(Repo)
    end
  end

  defp concurrently(operation) do
    parent = self()

    tasks =
      for _ <- 1..4 do
        Task.async(fn ->
          :ok = Sandbox.checkout(Repo, sandbox: false)
          send(parent, {:ready, self()})

          try do
            receive do
              :start -> operation.()
            end
          after
            Sandbox.checkin(Repo)
          end
        end)
      end

    for %{pid: pid} <- tasks do
      assert_receive {:ready, ^pid}, 5_000
    end

    Enum.each(tasks, &send(&1.pid, :start))
    Task.await_many(tasks)
  end
end
