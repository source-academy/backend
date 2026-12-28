defmodule Cadet.HTTPDefaultsTest do
  # Not async: ExVCR tests mock the :hackney module globally while they run, and this
  # test changes application env.
  use ExUnit.Case, async: false

  alias Cadet.HTTPDefaults
  alias Plug.Conn

  defmodule SlowServer do
    @moduledoc false
    # Answers after 600 ms. (Bypass is not used here: it fails the test when a client
    # gives up on a request that is still being handled, which is the point of this test.)
    def init(opts), do: opts

    def call(conn, _opts) do
      Process.sleep(600)
      Conn.send_resp(conn, 200, "slow")
    end
  end

  setup do
    # Port 0: the operating system picks a free port, read back from the listener.
    start_supervised!(
      {Plug.Cowboy,
       scheme: :http,
       plug: SlowServer,
       options: [port: 0, ip: {127, 0, 0, 1}, ref: __MODULE__.SlowServerListener]}
    )

    port = :ranch.get_port(__MODULE__.SlowServerListener)

    previous = Application.get_env(:cadet, :default_http_recv_timeout)
    Application.put_env(:cadet, :default_http_recv_timeout, 200)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:cadet, :default_http_recv_timeout, previous),
        else: Application.delete_env(:cadet, :default_http_recv_timeout)
    end)

    %{url: "http://127.0.0.1:#{port}/slow"}
  end

  test "is installed when the application starts" do
    assert (&HTTPDefaults.default_recv_timeout/2) in Application.get_env(:hackney, :middleware)
  end

  test "install is idempotent" do
    before = Application.get_env(:hackney, :middleware)
    HTTPDefaults.install()
    assert Application.get_env(:hackney, :middleware) == before
  end

  test "a request without recv_timeout gets the default", %{url: url} do
    assert {:error, %HTTPoison.Error{reason: :timeout}} = HTTPoison.get(url)
  end

  test "a request that sets recv_timeout keeps its own", %{url: url} do
    assert {:ok, %HTTPoison.Response{status_code: 200, body: "slow"}} =
             HTTPoison.get(url, [], recv_timeout: 2_000)
  end
end
