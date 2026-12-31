defmodule Cadet.Repo.Migrations.AddLlmCostsToCourses do
  use Ecto.Migration

  def up do
    alter table(:courses) do
      add_if_not_exists(:llm_input_cost, :decimal, precision: 10, scale: 6)
      add_if_not_exists(:llm_output_cost, :decimal, precision: 10, scale: 6)
    end
  end

  def down do
    alter table(:courses) do
      remove_if_exists(:llm_input_cost, :decimal)
      remove_if_exists(:llm_output_cost, :decimal)
    end
  end
end
