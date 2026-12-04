defmodule Cadet.Test.FakeS3 do
  @moduledoc """
  A local stand-in for the S3 multipart upload API, for tests of code that uploads with
  `ExAws.S3.upload/3`. Points ExAws's S3 config at a Bypass server for the current test and
  records every request it receives, so a test can assert on the exact requests sent.

  Use only from tests that are not `async: true`: ExVCR tests mock `:hackney` globally while
  they run, which would intercept these requests.

  Supported, with S3's ETags: HEAD on an object (404 until an upload completes, then 200 with
  the object's ETag), initiate multipart upload (`POST ?uploads`), upload part
  (`PUT ?partNumber=N&uploadId=...`, ETag = MD5 of the part) and complete multipart upload
  (`POST ?uploadId=...`, object ETag = MD5 of the parts' MD5 digests, "-", number of parts).

  Options:
  - `keep_alive_whitespace: true`: the complete response starts with whitespace, as S3 sends
    while it is still completing a large upload.
  - `stored_etag: etag`: after the upload completes, HEAD reports this ETag instead, as if a
    different object had been stored at the key.
  """

  import ExUnit.Assertions
  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Plug.Conn

  @upload_id "fake-upload-id"

  @doc """
  Starts the fake for the current test and returns it. The previous `:ex_aws, :s3` config is
  restored when the test exits.
  """
  def start(opts \\ []) do
    bypass = Bypass.open()
    {:ok, log} = Agent.start_link(fn -> [] end)
    # nil until an upload completes, then the stored object's ETag
    {:ok, stored} = Agent.start_link(fn -> nil end)

    previous = Application.get_env(:ex_aws, :s3)

    Application.put_env(:ex_aws, :s3,
      scheme: "http://",
      host: "localhost",
      port: bypass.port,
      region: "ap-southeast-1"
    )

    on_exit(fn ->
      if previous,
        do: Application.put_env(:ex_aws, :s3, previous),
        else: Application.delete_env(:ex_aws, :s3)
    end)

    Bypass.expect(bypass, fn conn -> handle(conn, log, stored, opts) end)

    %{bypass: bypass, log: log}
  end

  @doc "The requests received so far, oldest first, as `{method, path, query, body}`."
  def requests(%{log: log}), do: log |> Agent.get(& &1) |> Enum.reverse()

  @doc "S3's ETag for one part with `contents`: the hex MD5."
  def part_etag(contents), do: :crypto.hash(:md5, contents) |> Base.encode16(case: :lower)

  @doc """
  Asserts that exactly one object was uploaded, to `path` (`/bucket/key`), with `contents`:
  an existence check, then initiate, one part with the file's bytes, and complete.
  """
  def assert_uploaded(fake, path, contents) do
    assert [
             {"HEAD", ^path, _, ""},
             {"POST", ^path, %{"uploads" => _}, ""},
             {"PUT", ^path, %{"partNumber" => "1", "uploadId" => @upload_id}, part},
             {"POST", ^path, %{"uploadId" => @upload_id}, complete}
           ] = requests(fake)

    assert part == contents

    assert complete ==
             "<CompleteMultipartUpload><Part><PartNumber>1</PartNumber>" <>
               "<ETag>&quot;#{part_etag(contents)}&quot;</ETag></Part></CompleteMultipartUpload>"
  end

  defp handle(conn, log, stored, opts) do
    {:ok, body, conn} = read_all(conn, "")
    query = Conn.fetch_query_params(conn).query_params
    Agent.update(log, &[{conn.method, conn.request_path, query, body} | &1])

    case {conn.method, query} do
      {"HEAD", _} ->
        case Agent.get(stored, & &1) do
          nil -> Conn.resp(conn, 404, "")
          etag -> conn |> Conn.put_resp_header("etag", "\"#{etag}\"") |> Conn.resp(200, "")
        end

      {"POST", %{"uploads" => _}} ->
        xml(conn, """
        <?xml version="1.0" encoding="UTF-8"?>
        <InitiateMultipartUploadResult><Bucket>b</Bucket><Key>k</Key><UploadId>#{@upload_id}</UploadId></InitiateMultipartUploadResult>
        """)

      {"PUT", %{"partNumber" => _, "uploadId" => @upload_id}} ->
        conn |> Conn.put_resp_header("etag", "\"#{part_etag(body)}\"") |> Conn.resp(200, "")

      {"POST", %{"uploadId" => @upload_id}} ->
        etag = opts[:stored_etag] || object_etag(body)
        Agent.update(stored, fn _ -> etag end)
        prefix = if opts[:keep_alive_whitespace], do: "\n  \n", else: ""

        xml(
          conn,
          prefix <>
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <CompleteMultipartUploadResult><Location>loc</Location><Bucket>b</Bucket><Key>k</Key><ETag>"#{etag}"</ETag></CompleteMultipartUploadResult>
            """
        )

      _ ->
        Conn.resp(conn, 400, "unexpected request")
    end
  end

  # The object's ETag from the part ETags listed in the complete request.
  defp object_etag(complete_body) do
    digests =
      ~r/<ETag>(?:&quot;|")?([0-9a-f]{32})(?:&quot;|")?<\/ETag>/
      |> Regex.scan(complete_body, capture: :all_but_first)
      |> Enum.map(fn [hex] -> Base.decode16!(hex, case: :lower) end)

    "#{:crypto.hash(:md5, digests) |> Base.encode16(case: :lower)}-#{length(digests)}"
  end

  defp read_all(conn, acc) do
    case Conn.read_body(conn) do
      {:ok, chunk, conn} -> {:ok, acc <> chunk, conn}
      {:more, chunk, conn} -> read_all(conn, acc <> chunk)
    end
  end

  defp xml(conn, body) do
    conn |> Conn.put_resp_content_type("application/xml") |> Conn.resp(200, body)
  end
end
