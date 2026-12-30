import Config

# Do not print debug messages in production
config :logger, level: :info

# Add the CloudWatch logger backend in production
config :logger, backends: [:console, {Cadet.Logger.CloudWatchLogger, :cloudwatch_logger}]

# Configure CloudWatch Logger
config :logger, :cloudwatch_logger,
  level: :info,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id],
  log_group: "cadet-logs",
  log_stream: "#{node()}-#{:os.system_time(:second)}"

config :ex_aws,
  access_key_id: [:instance_role],
  secret_access_key: [:instance_role]

config :cadet, Cadet.Mailer, adapter: Bamboo.SesAdapter
