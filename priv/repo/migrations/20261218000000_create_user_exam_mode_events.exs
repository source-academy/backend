defmodule Cadet.Repo.Migrations.CreateUserExamModeEvents do
  use Ecto.Migration

  alias Cadet.ExamMode.EventType

  def up do
    EventType.create_type()

    create table(:user_exam_mode_events) do
      add(:user_id, references(:users), null: false)
      add(:course_id, references(:courses), null: false)
      add(:event_type, :exam_mode_event_type, null: false)
      add(:user_agent, :text)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  def down do
    drop(table(:user_exam_mode_events))
    EventType.drop_type()
  end
end
