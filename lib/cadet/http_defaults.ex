defmodule Cadet.HTTPDefaults do
  @moduledoc """
  Restores hackney 1.x's default receive timeout for outbound HTTP requests.

  hackney 1.x gave up waiting for a response after 5 seconds unless a request set its own
  `recv_timeout`. hackney 4 waits indefinitely instead, so a server that accepts the
  connection and then stalls (an identity provider during login, or OpenID discovery at
  boot) would hang the request. This installs a hackney middleware that adds
  `recv_timeout: 5000` to every request that does not set one. Requests that do set one,
  such as ExAws (`config :ex_aws, :hackney_opts`), keep theirs.

  Installed from `Cadet.Application.start/2`. The middleware is a function, so it is set at
  runtime rather than in `config/*.exs` (a release cannot store functions in its config).
  """

  @default_recv_timeout 5_000

  @doc "Adds the middleware to hackney's global middleware chain (idempotent)."
  @spec install() :: :ok
  def install do
    middleware = &__MODULE__.default_recv_timeout/2
    existing = Application.get_env(:hackney, :middleware, [])

    unless middleware in existing do
      Application.put_env(:hackney, :middleware, [middleware | existing])
    end

    :ok
  end

  @doc false
  def default_recv_timeout(%{options: options} = request, next) when is_list(options) do
    if List.keymember?(options, :recv_timeout, 0) do
      next.(request)
    else
      timeout = Application.get_env(:cadet, :default_http_recv_timeout, @default_recv_timeout)
      next.(%{request | options: [{:recv_timeout, timeout} | options]})
    end
  end

  def default_recv_timeout(request, next), do: next.(request)
end
