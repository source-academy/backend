defmodule CadetWeb.IncentivesControllerTest do
  use CadetWeb.ConnCase

  import Cadet.{Factory, TestEntityHelper}

  alias Cadet.Repo
  alias CadetWeb.IncentivesController
  alias Cadet.Incentives.{Goals, GoalProgress}
  alias Ecto.UUID

  test "swagger" do
    assert is_map(IncentivesController.swagger_definitions())
    assert is_map(IncentivesController.swagger_path_index_achievements(nil))
    assert is_map(IncentivesController.swagger_path_index_goals(nil))
    assert is_map(IncentivesController.swagger_path_update_progress(nil))
  end

  describe "GET v2/coures/:course_id/achievements" do
    @tag authenticate: :student
    test "succeeds if authenticated", %{conn: conn} do
      course = conn.assigns.test_cr.course
      insert(:achievement, Map.merge(achievement_literal(0), %{course: course}))

      resp = conn |> get(build_url_achievements(course.id)) |> json_response(200)

      assert [achievement_json_literal(0)] = resp
    end

    test "401 if unauthenticated", %{conn: conn} do
      course = insert(:course)
      conn |> get(build_url_achievements(course.id)) |> response(401)
    end
  end

  describe "GET v2/coures/:course_id/self/goals" do
    @tag authenticate: :student
    test "succeeds if authenticated", %{conn: conn} do
      course = conn.assigns.test_cr.course
      insert(:goal, Map.merge(goal_literal(0), %{course: course}))

      resp = conn |> get(build_url_goals(course.id)) |> json_response(200)

      assert [goal_json_literal(0)] = resp
    end

    @tag authenticate: :student
    test "includes user's progress", %{conn: conn} do
      course_reg = conn.assigns.test_cr
      goal = insert(:goal, Map.merge(goal_literal(0), %{course: course_reg.course}))

      {:ok, progress} =
        %GoalProgress{
          goal_uuid: goal.uuid,
          course_reg_id: course_reg.id,
          count: 123,
          completed: true
        }
        |> Repo.insert()

      [resp_goal] = conn |> get(build_url_goals(course_reg.course_id)) |> json_response(200)

      assert goal_json_literal(0) = resp_goal
      assert resp_goal["count"] == progress.count
      assert resp_goal["completed"] == progress.completed
    end

    test "401 if unauthenticated", %{conn: conn} do
      course = insert(:course)
      conn |> get(build_url_goals(course.id)) |> response(401)
    end
  end

  describe "POST v2/coures/:course_id/self/goals/:uuid/progress" do
    @tag authenticate: :student
    test "counts one occurrence per request, ignoring the client's values", %{conn: conn} do
      course_reg = conn.assigns.test_cr
      goal = insert_goal(course_reg, "Event", 2)

      assert response(post_progress(conn, course_reg, goal, %{count: 100, completed: true}), 204)
      assert [%{progress: [%{count: 1, completed: false}]}] = Goals.get_with_progress(course_reg)

      assert response(post_progress(conn, course_reg, goal, %{count: 0, completed: false}), 204)
      assert [%{progress: [%{count: 2, completed: true}]}] = Goals.get_with_progress(course_reg)

      # Capped at the target: achievements only give XP when count equals the target.
      assert response(post_progress(conn, course_reg, goal, %{count: 0, completed: false}), 204)
      assert [%{progress: [%{count: 2, completed: true}]}] = Goals.get_with_progress(course_reg)
    end

    @tag authenticate: :student
    test "a goal with target 1 is completed by the first event", %{conn: conn} do
      course_reg = conn.assigns.test_cr
      goal = insert_goal(course_reg, "Event", 1)

      assert response(post_progress(conn, course_reg, goal, %{count: 0, completed: false}), 204)
      assert [%{progress: [%{count: 1, completed: true}]}] = Goals.get_with_progress(course_reg)
    end

    @tag authenticate: :student
    test "events before the release or after the deadline are not counted", %{conn: conn} do
      course_reg = conn.assigns.test_cr
      future = DateTime.utc_now() |> DateTime.add(1, :day) |> DateTime.to_iso8601()
      past = DateTime.utc_now() |> DateTime.add(-1, :day) |> DateTime.to_iso8601()

      for meta <- [
            %{"type" => "Event", "release" => future},
            %{"type" => "Event", "deadline" => past}
          ] do
        goal = insert_goal(course_reg, "Event", 3, meta)
        assert response(post_progress(conn, course_reg, goal, %{count: 3, completed: true}), 204)

        assert Repo.get_by(GoalProgress, goal_uuid: goal.uuid, course_reg_id: course_reg.id) ==
                 nil
      end

      open_goal =
        insert_goal(course_reg, "Event", 3, %{
          "type" => "Event",
          "release" => past,
          "deadline" => future
        })

      assert response(
               post_progress(conn, course_reg, open_goal, %{count: 3, completed: true}),
               204
             )

      assert %GoalProgress{count: 1, completed: false} =
               Repo.get_by(GoalProgress, goal_uuid: open_goal.uuid, course_reg_id: course_reg.id)
    end

    @tag authenticate: :student
    test "403 for goals that are not event goals, e.g. staff awarded manual goals", %{
      conn: conn
    } do
      course_reg = conn.assigns.test_cr
      goal = insert_goal(course_reg, "Manual", 1)

      assert response(post_progress(conn, course_reg, goal, %{count: 1, completed: true}), 403)
      assert [%{progress: []}] = Goals.get_with_progress(course_reg)
    end

    @tag authenticate: :student
    test "metadata cannot turn a manual goal into a student-updatable event goal", %{conn: conn} do
      course_reg = conn.assigns.test_cr
      goal = insert_goal(course_reg, "Manual", 1, %{"type" => "Event"})

      assert response(post_progress(conn, course_reg, goal, %{count: 1, completed: true}), 403)
      assert [%{progress: []}] = Goals.get_with_progress(course_reg)
    end

    @tag authenticate: :student
    test "400 for a goal in another course", %{conn: conn} do
      course_reg = conn.assigns.test_cr
      other = insert(:course)

      goal =
        insert(
          :goal,
          Map.merge(goal_literal(5), %{course: other, course_id: other.id, type: "Event"})
        )

      assert response(post_progress(conn, course_reg, goal, %{count: 1, completed: true}), 400)
      assert Repo.get_by(GoalProgress, goal_uuid: goal.uuid) == nil
    end

    test "401 if unauthenticated", %{conn: conn} do
      course = insert(:course)
      uuid = UUID.generate()

      goal =
        insert(
          :goal,
          Map.merge(goal_literal(5), %{course: course, course_id: course.id, uuid: uuid})
        )

      conn
      |> post(build_url_goals(course.id, goal.uuid), %{
        "progress" => %{count: 100, completed: false, course_reg_id: 1, uuid: goal.uuid}
      })
      |> response(401)
    end
  end

  defp insert_goal(course_reg, type, target_count, meta \\ %{}) do
    insert(
      :goal,
      Map.merge(goal_literal(5), %{
        course: course_reg.course,
        course_id: course_reg.course_id,
        uuid: UUID.generate(),
        type: type,
        target_count: target_count,
        meta: meta
      })
    )
  end

  defp post_progress(conn, course_reg, goal, values) do
    post(conn, build_url_goals(course_reg.course_id, goal.uuid), %{
      "progress" => Map.merge(values, %{course_reg_id: course_reg.id, uuid: goal.uuid})
    })
  end

  defp build_url_achievements(course_id),
    do: "/v2/courses/#{course_id}/achievements"

  defp build_url_goals(course_id),
    do: "/v2/courses/#{course_id}/self/goals"

  defp build_url_goals(course_id, uuid),
    do: "/v2/courses/#{course_id}/self/goals/#{uuid}/progress"
end
