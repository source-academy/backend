defmodule Cadet.TzdataHTTPClient do
  @moduledoc """
  HTTP client for tzdata's automatic time zone database updates, built on HTTPoison.

  tzdata's built-in client (`Tzdata.HTTPClient.Hackney`) expects hackney 1.x, which returns a
  reference and fetches the body separately. hackney 2 and later return the body directly, so
  that client fails on every update. This one uses HTTPoison's public API instead, so it does
  not depend on hackney's internals. Configured in `config/config.exs`.
  """

  @behaviour Tzdata.HTTPClient

  @impl true
  def get(url, headers, options) do
    case HTTPoison.get(url, headers, options) do
      {:ok, %HTTPoison.Response{status_code: status, headers: headers, body: body}} ->
        {:ok, {status, headers, body}}

      {:error, error} ->
        {:error, error}
    end
  end

  @impl true
  def head(url, headers, options) do
    case HTTPoison.head(url, headers, options) do
      {:ok, %HTTPoison.Response{status_code: status, headers: headers}} ->
        {:ok, {status, headers}}

      {:error, error} ->
        {:error, error}
    end
  end
end
