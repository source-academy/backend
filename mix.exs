defmodule Cadet.Mixfile do
  use Mix.Project

  def project do
    [
      app: :cadet,
      version: "0.0.1",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      compilers: [:leex] ++ Mix.compilers() ++ [:phoenix_swagger],
      start_permanent: Mix.env() == :prod,
      test_coverage: [tool: ExCoveralls],
      aliases: aliases(),
      deps: deps(),
      dialyzer: [
        plt_add_apps: [:mix, :ex_unit],
        plt_local_path: "priv/plts",
        plt_core_path: "priv/plts"
      ],
      releases: [
        cadet: [
          steps: [:assemble, :tar]
        ]
      ]
    ]
  end

  # Configuration for the Mix CLI
  def cli do
    [
      preferred_envs: [
        coveralls: :test,
        "coveralls.detail": :test,
        "coveralls.post": :test,
        "coveralls.html": :test
      ]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Cadet.Application, []},
      extra_applications: [:sentry, :logger, :runtime_tools]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support", "test/factories"]
  defp elixirc_paths(:dev), do: ["lib", "test/factories"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:arc, "~> 0.11"},
      {:arc_ecto, "~> 0.11"},
      {:corsica, "~> 2.1"},
      {:csv, "~> 3.2"},
      {:ecto_enum, "~> 1.4"},
      {:ex_aws, "~> 2.8", override: true},
      {:ex_aws_lambda, "~> 2.2"},
      {:ex_aws_s3, "~> 2.6"},
      {:ex_aws_secretsmanager, "~> 2.0"},
      {:ex_aws_sts, "~> 2.1"},
      {:ex_json_schema, "~> 0.11"},
      {:ex_machina, "~> 2.3"},
      {:ex_rated, "~> 2.0"},
      {:guardian, "~> 2.4"},
      {:guardian_db, "~> 2.1"},
      # hackney 1.x has open advisories (#1395). arc, sentry and tzdata still ask for
      # hackney 1.x, hence the override. sentry's hackney client works on 4.x; tzdata uses
      # Cadet.TzdataHTTPClient (config.exs); arc only calls hackney to download an
      # attachment from a URL, which needs `allow_urls: true` in cast_attachments, and we
      # never set it.
      {:hackney, "~> 4.12", override: true},
      {:httpoison, "~> 3.0", override: true},
      {:jason, "~> 1.4"},
      {:openai, "~> 0.6.2"},
      {:openid_connect, "~> 0.2"},
      {:phoenix, "~> 1.8"},
      {:phoenix_view, "~> 2.0"},
      {:phoenix_ecto, "~> 4.7"},
      {:phoenix_swagger, "~> 0.8"},
      {:plug_cowboy, "~> 2.8"},
      {:postgrex, ">= 0.0.0"},
      {:quantum, "~> 3.5"},
      {:recase, "~> 0.9", override: true},
      {:sentry, "~> 13.0"},
      {:sweet_xml, "~> 0.7"},
      {:timex, "~> 3.7"},

      # notifiations system dependencies
      {:phoenix_html, "~> 4.3"},
      {:bamboo, "~> 2.5"},
      {:bamboo_ses, "~> 0.4"},
      {:bamboo_phoenix, "~> 1.0"},
      {:oban, "~> 2.23"},

      # development dependencies
      {:configparser_ex, "~> 5.0", only: [:dev, :test]},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:faker, "~> 0.19", only: [:dev, :test]},
      {:git_hooks, "~> 0.9", only: [:dev, :test]},

      # RC to fix https://github.com/rrrene/inch_ex/pull/68
      {:inch_ex, "~> 2.1-rc", only: [:dev, :test]},

      # unit testing dependencies
      {:bypass, "~> 2.1", only: :test},
      {:excoveralls, "~> 0.8", only: :test},
      {:exvcr, "~> 0.17", only: :test},
      {:mock, "~> 0.3", only: :test},

      # Dependencies for logger unit testing
      {:mox, "~> 1.2", only: :test},
      {:logger_backends, "~> 1.0", only: :test},

      # The following are indirect dependencies, but we need to override the
      # versions due to conflicts
      {:jsx, "~> 3.1", override: true},
      {:meck, "~> 0.9", override: true},
      {:xml_builder, "~> 2.1", override: true}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to create, migrate and run the seeds file at once:
  #
  #     $ mix ecto.setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate", "test"],
      "phx.server": ["cadet.server"],
      "phx.digest": ["cadet.digest"],
      sentry_recompile: ["deps.compile sentry --force", "compile"]
    ]
  end
end
