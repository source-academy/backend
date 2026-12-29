defmodule CadetWeb.AdminStoriesController do
  use CadetWeb, :controller
  use PhoenixSwagger

  alias Cadet.Stories.Stories

  def create(conn, %{"course_id" => course_id, "story" => story}) do
    result =
      story
      |> to_snake_case_atom_keys()
      |> Stories.create_story(course_id |> String.to_integer())

    case result do
      {:ok, _story} ->
        conn |> put_status(200) |> text("")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def update(conn, _params = %{"course_id" => course_id, "storyid" => id, "story" => story}) do
    result =
      story
      |> to_snake_case_atom_keys()
      |> Stories.update_story(id, course_id |> String.to_integer())

    case result do
      {:ok, _story} ->
        conn |> put_status(200) |> text("")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  def delete(conn, _params = %{"course_id" => course_id, "storyid" => id}) do
    result = Stories.delete_story(id, course_id |> String.to_integer())

    case result do
      {:ok, _nil} ->
        conn |> put_status(204) |> text("")

      {:error, {status, message}} ->
        conn
        |> put_status(status)
        |> text(message)
    end
  end

  swagger_path :create do
    post("/courses/{course_id}/admin/stories")

    summary("Creates a new story")

    security([%{JWT: []}])

    consumes("application/json")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)

      body(
        :body,
        Schema.new do
          properties do
            story(Schema.ref(:Story), "The story", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    response(200, "OK")
    response(400, "Bad request")
    response(403, "User not allowed to manage stories")
  end

  swagger_path :delete do
    PhoenixSwagger.Path.delete("/courses/{course_id}/admin/stories/{storyId}")

    summary("Delete a story from database by id")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      storyId(:path, :integer, "Story Id", required: true)
    end

    security([%{JWT: []}])

    response(204, "OK")
    response(403, "User not allowed to manage stories or stories from another course")
    response(404, "Story not found")
  end

  swagger_path :update do
    post("/courses/{course_id}/admin/stories/{storyId}")

    summary("Update details regarding a story")

    parameters do
      course_id(:path, :integer, "Course ID", required: true)
      storyId(:path, :integer, "Story Id", required: true)

      body(
        :body,
        Schema.new do
          properties do
            story(:object, "The fields of the story to change", required: true)
          end
        end,
        "Request body",
        required: true
      )
    end

    security([%{JWT: []}])

    consumes("application/json")

    response(200, "OK")
    response(403, "User not allowed to manage stories or stories from another course")
    response(404, "Story not found")
  end
end
