defmodule Cadet.Repo.Migrations.AddLanguageConfigToCourses do
  use Ecto.Migration

  def change do
    alter table(:courses) do
      add(:language_config, :map, null: true)
    end
  end
end
