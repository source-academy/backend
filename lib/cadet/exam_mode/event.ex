defmodule Cadet.ExamMode.Event do
  @moduledoc """
  An append-only record of exam browser activity or a pause-state transition.
  """
  use Cadet, :model

  alias Cadet.Accounts.User
  alias Cadet.Courses.Course
  alias Cadet.ExamMode.EventType

  schema "user_exam_mode_events" do
    belongs_to(:user, User)
    belongs_to(:course, Course)
    field(:event_type, EventType)
    field(:user_agent, :string)

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @doc false
  def changeset(event, attrs) do
    event
    |> cast(attrs, [:user_id, :course_id, :event_type, :user_agent])
    |> validate_required([:user_id, :course_id, :event_type])
    |> foreign_key_constraint(:user_id)
    |> foreign_key_constraint(:course_id)
  end
end
