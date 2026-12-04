defmodule Cadet.TzdataHTTPClientTest do
  # Not async: ExVCR tests mock the :hackney module globally while they run, which would
  # intercept or kill the real requests made here.
  use ExUnit.Case, async: false

  alias Cadet.TzdataHTTPClient
  alias Plug.Conn

  setup do
    %{bypass: Bypass.open()}
  end

  test "is the client tzdata uses for updates" do
    assert Application.get_env(:tzdata, :http_client) == TzdataHTTPClient
  end

  test "get returns status, headers and body, following redirects", %{bypass: bypass} do
    Bypass.expect_once(bypass, "GET", "/tzdata-latest.tar.gz", fn conn ->
      conn
      |> Conn.put_resp_header(
        "location",
        "http://localhost:#{bypass.port}/tzdata2026c.tar.gz"
      )
      |> Conn.resp(302, "")
    end)

    Bypass.expect_once(bypass, "GET", "/tzdata2026c.tar.gz", fn conn ->
      conn
      |> Conn.put_resp_header("last-modified", "Mon, 26 Oct 2026 00:00:00 GMT")
      |> Conn.resp(200, "tarball bytes")
    end)

    assert {:ok, {200, headers, "tarball bytes"}} =
             TzdataHTTPClient.get(
               "http://localhost:#{bypass.port}/tzdata-latest.tar.gz",
               [],
               follow_redirect: true
             )

    assert {"last-modified", "Mon, 26 Oct 2026 00:00:00 GMT"} in headers
  end

  test "tzdata's built-in client cannot read responses from hackney 4 (why this one exists)", %{
    bypass: bypass
  } do
    Bypass.expect_once(bypass, "GET", "/tzdata-latest.tar.gz", fn conn ->
      Conn.resp(conn, 200, "tarball bytes")
    end)

    assert_raise FunctionClauseError, fn ->
      Tzdata.HTTPClient.Hackney.get(
        "http://localhost:#{bypass.port}/tzdata-latest.tar.gz",
        [],
        []
      )
    end
  end

  test "head returns status and headers", %{bypass: bypass} do
    Bypass.expect_once(bypass, "HEAD", "/tzdata-latest.tar.gz", fn conn ->
      conn
      |> Conn.put_resp_header("last-modified", "Mon, 26 Oct 2026 00:00:00 GMT")
      |> Conn.resp(200, "")
    end)

    assert {:ok, {200, headers}} =
             TzdataHTTPClient.head("http://localhost:#{bypass.port}/tzdata-latest.tar.gz", [], [])

    assert {"last-modified", "Mon, 26 Oct 2026 00:00:00 GMT"} in headers
  end

  test "connection errors are returned, not raised" do
    # Port 1 is reserved and nothing listens on it, so the connection is refused.
    assert {:error, _} = TzdataHTTPClient.get("http://localhost:1/tzdata-latest.tar.gz", [], [])
  end
end
