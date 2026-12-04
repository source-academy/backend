defmodule Cadet.Repo.Migrations.DropTokenExchangeTable do
  use Ecto.Migration

  # The table held short-lived codes for the SAML-based VS Code login, which was removed
  # together with the code that read and wrote it (#1398).
  def up do
    drop(table(:token_exchange))
  end

  def down do
    create table(:token_exchange) do
      add(:code, :string, null: false)
      add(:generated_at, :utc_datetime_usec, null: false)
      add(:expires_at, :utc_datetime_usec, null: false)
      add(:user_id, references(:users), null: false)
      timestamps()
    end
  end
end
