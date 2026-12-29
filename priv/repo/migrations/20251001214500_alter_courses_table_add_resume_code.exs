defmodule Cadet.Repo.Migrations.AlterCoursesTableAddResumeCode do
  use Ecto.Migration

  def change do
    alter table(:courses) do
      add(:resume_code, :string,
        null: false,
        default: fragment("(floor(random() * 9000) + 1000)::integer::text")
      )
    end
  end
end
