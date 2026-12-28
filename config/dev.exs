import Config

config :cadet, environment: :dev

# No cache, debug errors and code reloading.
config :cadet, CadetWeb.Endpoint,
  http: [port: 4000],
  debug_errors: true,
  code_reloader: true,
  check_origin: false

# Watch static and templates for browser reloading.
config :cadet, CadetWeb.Endpoint,
  live_reload: [
    patterns: [
      ~r{priv/static/.*(js|css|png|jpeg|jpg|gif|svg)$},
      ~r{priv/gettext/.*(po)$},
      ~r{lib/cadet_web/views/.*(ex)$},
      ~r{lib/cadet_web/templates/.*(eex)$}
    ]
  ],
  reloadable_compilers: [:gettext, :phoenix, :elixir, :phoenix_swagger]

# Do not include metadata nor timestamps in development logs
config :logger, :console, format: "[$level] $message\n"

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20

# Configure your database
config :cadet, Cadet.Repo,
  username: "postgres",
  password: "postgres",
  database: "cadet_dev",
  hostname: "localhost",
  pool_size: 10

config :cadet, Cadet.Auth.Guardian,
  issuer: "cadet",
  secret_key: "UiVBXJi9eJhVrcczxfqFoclJKr6m+s22LW/3e7CRzBmDZmHiprIFhJi4q5JQ7psE"

config :git_hooks,
  hooks: [
    pre_push: [
      verbose: true,
      tasks: [
        {:mix_task, :format, ["--check-formatted"]},
        {:mix_task, :credo},
        {:mix_task, :test}
      ]
    ]
  ]

import_config("dev.secrets.exs")
